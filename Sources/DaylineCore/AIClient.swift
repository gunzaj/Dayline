import Foundation

// MARK: - Transport

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AIError.transport("No HTTP response")
        }
        return (data, http)
    }
}

public enum AIError: LocalizedError {
    case missingKey
    case badURL
    case transport(String)
    case http(Int, String)
    case decoding(String)
    case empty

    public var errorDescription: String? {
        switch self {
        case .missingKey: return "Add an API key in Settings → AI."
        case .badURL: return "The base URL is not valid."
        case .transport(let message): return "Could not reach the provider: \(message)"
        case .http(let code, let body): return "Provider returned HTTP \(code). \(String(body.prefix(240)))"
        case .decoding(let message): return "Could not read the provider response: \(message)"
        case .empty: return "The provider returned an empty answer."
        }
    }
}

// MARK: - Keychain

public enum Keychain {
    public static let service = "com.gunther.dayline"

    private static func query(_ account: String, dataProtection: Bool) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if dataProtection {
            q[kSecUseDataProtectionKeychain as String] = true
        }
        return q
    }

    /// Updates the item where it already lives, otherwise adds it to the
    /// data-protection keychain. Returns false so callers cannot claim a token
    /// was stored when the Keychain refused it.
    @discardableResult
    public static func set(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let updateAttributes: [String: Any] = [kSecValueData as String: data]
        for protection in [true, false] {
            let status = SecItemUpdate(query(account, dataProtection: protection) as CFDictionary,
                                       updateAttributes as CFDictionary)
            if status == errSecSuccess { return true }
        }
        var add = query(account, dataProtection: true)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(add as CFDictionary, nil) == errSecSuccess { return true }

        // An ad-hoc build without a team identifier can be refused by the
        // data-protection keychain; the file-based keychain still works there.
        var legacy = query(account, dataProtection: false)
        legacy[kSecValueData as String] = data
        legacy[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(legacy as CFDictionary, nil) == errSecSuccess
    }

    public static func get(_ account: String) -> String? {
        for protection in [true, false] {
            var q = query(account, dataProtection: protection)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
               let data = item as? Data {
                return String(data: data, encoding: .utf8)
            }
        }
        return nil
    }

    @discardableResult
    public static func delete(_ account: String) -> Bool {
        var deleted = false
        for protection in [true, false] {
            if SecItemDelete(query(account, dataProtection: protection) as CFDictionary) == errSecSuccess {
                deleted = true
            }
        }
        return deleted
    }
}

// MARK: - Prompt

public struct InsightPeriod: Sendable {
    public var start: Date
    public var end: Date
    public var label: String
    public var question: String?

    public init(start: Date, end: Date, label: String, question: String? = nil) {
        self.start = start
        self.end = end
        self.label = label
        self.question = question
    }

    public static func week(containing date: Date, calendar: Calendar = .current) -> InsightPeriod {
        let monday = DayKey.monday(of: date, calendar: calendar)
        // Include the weekend: a Tuesday–Saturday schedule does its last
        // workday there, and the range end is inclusive.
        let sunday = DayKey.adding(days: 6, to: monday, calendar: calendar)
        let week = calendar.component(.weekOfYear, from: monday)
        return InsightPeriod(start: monday, end: sunday, label: "Week \(week)")
    }

    /// The weekly insight becomes due once the last configured workday is
    /// mostly over. A Monday–Friday week is ready on Friday afternoon, a
    /// Tuesday–Saturday week on Saturday, and a schedule with no workdays
    /// never gets one. Days after the last workday reuse that same week.
    public static func due(state: AppState, now: Date,
                           calendar: Calendar = .current) -> InsightPeriod? {
        let monday = DayKey.monday(of: now, calendar: calendar)
        var lastWorkday: Date?
        for offset in 0..<7 {
            let date = DayKey.adding(days: offset, to: monday, calendar: calendar)
            if state.settings.schedule(for: date, calendar: calendar) != nil {
                lastWorkday = date
            }
        }
        guard let last = lastWorkday,
              now >= last.addingTimeInterval(15 * 3600) else { return nil }
        return week(containing: last, calendar: calendar)
    }

    public static func lastDays(_ days: Int, endingAt: Date = Date()) -> InsightPeriod {
        let end = DayKey.startOfDay(endingAt)
        let start = DayKey.adding(days: -(days - 1), to: end)
        return InsightPeriod(start: start, end: end, label: "Last \(days) days")
    }
}

public enum AIPrompt {

    public static func system() -> String {
        return """
        You are the analyst inside Dayline, a personal workday coach. You read a single remote worker's \
        day-level data: calendar load, breaks, standing time, Garmin stress and Body Battery, sleep, and \
        their own mood check-ins and journal. Find patterns the person would not notice themselves.

        Rules:
        - Be specific and concrete. Tie every observation to the days it comes from, using the date keys.
        - Never moralise, diagnose, or give medical advice. No productivity clichés.
        - 3 to 5 observations, then 1 to 2 suggestions. Each observation is 1-2 sentences.
        - If the data is too thin to support a claim, say so instead of inventing a pattern.
        - Plain language. No emojis, no headings, no markdown.
        - Answer with strict JSON only: {"observations": ["..."], "suggestions": ["..."], "days": ["2026-11-24", ...]}
        """
    }

    public static func dataset(state: AppState, period: InsightPeriod) -> String {
        let settings = state.settings
        var lines: [String] = []
        lines.append("Period: \(period.label), \(DayKey.make(period.start)) to \(DayKey.make(period.end)).")
        lines.append("Targets: standing \(settings.standingTargetMinutes) min, \(settings.breaksTarget) breaks, lunch \(settings.lunchTargetMinutes) min, breathing \(settings.breathingTarget).")
        lines.append("")

        // Bound what leaves the Mac: journal text is the most sensitive part of
        // the dataset and a long period could otherwise upload an entire diary.
        var journalBudget = 6_000

        var cursor = DayKey.startOfDay(period.start)
        let end = DayKey.startOfDay(period.end)
        while cursor <= end {
            let key = DayKey.make(cursor)
            let m = Summarizer.metrics(dayKey: key, state: state)
            if m.isWorkday || m.hasData {
                var parts: [String] = []
                parts.append("\(key) \(Fmt.weekdayShort.string(from: cursor))")
                if m.isOff { parts.append("day off") }
                parts.append("meetings \(String(format: "%.1f", m.meetingHours))h")
                parts.append("longest run \(Fmt.compactDuration(m.longestBackToBackMinutes))")
                parts.append("standing \(m.movedMinutes)m")
                parts.append("breaks \(m.breaksTaken)")
                if m.breaksSkipped > 0 { parts.append("skipped \(m.breaksSkipped)") }
                parts.append("lunch \(m.lunchMinutes)m")
                parts.append("longest seated \(m.longestSeatedMinutes)m")
                if let stress = m.stressAverage { parts.append("stress avg \(stress)") }
                if let start = m.bodyBatteryStart { parts.append("battery \(start)→\(m.bodyBatteryEnd.map(String.init) ?? "?")") }
                if let sleep = state.dailyHealth(key)?.sleepScore { parts.append("sleep score \(sleep)") }
                if let hrv = state.dailyHealth(key)?.hrvStatus { parts.append("hrv \(hrv)") }
                if let word = m.moodWord { parts.append("mood \(word) (energy \(m.energy ?? 0)/4, pleasantness \(m.mood ?? 0)/4)") }
                parts.append("goals \(m.goalsHit)/5")
                lines.append("- " + parts.joined(separator: ", "))

                if settings.ai.shareJournalText, journalBudget > 0 {
                    for entry in state.journal(on: key) {
                        var text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty {
                            if text.count > 700 { text = String(text.prefix(700)) + "…" }
                            let line = "  journal \(Fmt.time.string(from: entry.at)) [\(entry.kind.rawValue)]: \(text.replacingOccurrences(of: "\n", with: " "))"
                            if line.count <= journalBudget {
                                lines.append(line)
                                journalBudget -= line.count
                            }
                        }
                        for answer in entry.promptAnswers where !answer.answer.isEmpty && journalBudget > 0 {
                            let line = "  prompt '\(answer.prompt)': \(answer.answer.replacingOccurrences(of: "\n", with: " "))"
                            if line.count <= journalBudget {
                                lines.append(line)
                                journalBudget -= line.count
                            }
                        }
                    }
                }
                if settings.ai.shareCalendarTitles, let planEvents = state.planEvents(for: key) {
                    for e in planEvents where e.blocksTime {
                        lines.append("  meeting: \(e.title) \(Fmt.time.string(from: e.start))-\(Fmt.time.string(from: e.end))")
                    }
                }
            }
            cursor = DayKey.adding(days: 1, to: cursor)
        }

        if let question = period.question, !question.isEmpty {
            lines.append("")
            lines.append("The person asks: \(question)")
            lines.append("Answer that question first in the observations, then add any other clear pattern.")
        }
        return lines.joined(separator: "\n")
    }

    public static func userMessage(state: AppState, period: InsightPeriod) -> String {
        return """
        Here is my data.

        \(dataset(state: state, period: period))

        Return the JSON object described in the system prompt.
        """
    }
}

// MARK: - Client

public final class AIClient {
    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionTransport()) {
        self.transport = transport
    }

    public func apiKey(for provider: AIProvider) -> String? {
        Keychain.get(provider.keychainAccount)
    }

    public func testConnection(settings: AISettings, apiKey: String) async throws -> String {
        let request = try Self.buildRequest(settings: settings, apiKey: apiKey,
                                            system: "You are a connection test.",
                                            user: "Reply with exactly: OK")
        let (data, http) = try await sendWithRetry(request)
        try Self.checkHTTP(http, data: data)
        let text = try Self.extractText(provider: settings.provider, data: data)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func insights(state: AppState, period: InsightPeriod) async throws -> Insight {
        let settings = state.settings.ai
        // A custom endpoint may be a local server with no key at all; the
        // built-in providers always need one.
        let key = apiKey(for: settings.provider) ?? ""
        if key.isEmpty, settings.provider != .custom {
            throw AIError.missingKey
        }
        let request = try Self.buildRequest(settings: settings, apiKey: key,
                                            system: AIPrompt.system(),
                                            user: AIPrompt.userMessage(state: state, period: period))
        let (data, http) = try await sendWithRetry(request)
        try Self.checkHTTP(http, data: data)
        let text = try Self.extractText(provider: settings.provider, data: data)
        return try Self.parseInsight(text, period: period, settings: settings)
    }

    /// A transient 429, 5xx or dropped connection is retried twice with a
    /// short backoff instead of losing the whole period's insight.
    private func sendWithRetry(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            do {
                let (data, http) = try await transport.send(request)
                if (http.statusCode == 429 || http.statusCode >= 500), attempt < 2 {
                    attempt += 1
                    try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                    continue
                }
                return (data, http)
            } catch {
                if attempt < 2, !(error is CancellationError) {
                    attempt += 1
                    try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                    continue
                }
                throw error
            }
        }
    }

    // MARK: Request building (public for checks)

    public static func endpoint(for settings: AISettings) -> URL? {
        switch settings.provider {
        case .anthropic:
            return URL(string: "https://api.anthropic.com/v1/messages")
        case .openai:
            return URL(string: "https://api.openai.com/v1/chat/completions")
        case .custom:
            var raw = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty { return nil }
            if raw.hasSuffix("/") { raw.removeLast() }
            let full = raw.hasSuffix("/chat/completions") ? raw : raw + "/chat/completions"
            guard let url = URL(string: full) else { return nil }
            // The API key travels in a header, so cleartext is only acceptable
            // to a server on this machine and only over plain HTTP.
            let scheme = url.scheme?.lowercased()
            if scheme != "https" {
                let host = url.host?.lowercased()
                guard scheme == "http",
                      host == "localhost" || host == "127.0.0.1" || host == "::1" else {
                    return nil
                }
            }
            return url
        }
    }

    public static func buildRequest(settings: AISettings, apiKey: String,
                                    system: String, user: String) throws -> URLRequest {
        guard let url = endpoint(for: settings) else { throw AIError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any]
        switch settings.provider {
        case .anthropic:
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            payload = [
                "model": settings.effectiveModel,
                "max_tokens": 1400,
                "temperature": 0.4,
                "system": system,
                "messages": [["role": "user", "content": user]],
            ]
        case .openai, .custom:
            if !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            payload = [
                "model": settings.effectiveModel,
                "temperature": 0.4,
                "max_tokens": 1400,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user", "content": user],
                ],
            ]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])
        return request
    }

    public static func checkHTTP(_ http: HTTPURLResponse, data: Data) throws {
        guard (200..<300).contains(http.statusCode) else {
            throw AIError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }

    public static func extractText(provider: AIProvider, data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError.decoding("not JSON")
        }
        if provider == .anthropic {
            if (root["stop_reason"] as? String) == "max_tokens" {
                throw AIError.decoding("the answer was cut off by the token limit")
            }
            if let content = root["content"] as? [[String: Any]] {
                let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !text.isEmpty { return text }
            }
        } else {
            if let choices = root["choices"] as? [[String: Any]],
               let first = choices.first,
               (first["finish_reason"] as? String) == "length" {
                throw AIError.decoding("the answer was cut off by the token limit")
            }
            if let choices = root["choices"] as? [[String: Any]],
               let message = choices.first?["message"] as? [String: Any],
               let content = message["content"] as? String {
                return content
            }
        }
        if let error = root["error"] as? [String: Any], let message = error["message"] as? String {
            throw AIError.transport(message)
        }
        throw AIError.decoding("no text in response")
    }

    public static func parseInsight(_ text: String, period: InsightPeriod,
                                    settings: AISettings) throws -> Insight {
        // Scan for balanced objects instead of taking everything between the
        // first `{` and the last `}`: the model may wrap the answer in prose or
        // return a second object, and a truncated tail must not poison a valid
        // one.
        for json in balancedObjects(in: text) {
            guard let data = json.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let observations = root["observations"] as? [String],
                  !observations.isEmpty else {
                continue
            }
            let suggestions = (root["suggestions"] as? [String]) ?? []
            let days = (root["days"] as? [String]) ?? []
            return Insight(periodStart: period.start, periodEnd: period.end,
                           periodLabel: period.label,
                           provider: settings.provider.shortTitle,
                           model: settings.effectiveModel,
                           observations: observations,
                           suggestions: suggestions,
                           basedOnDays: days,
                           question: period.question)
        }
        if text.contains("{") { throw AIError.decoding("invalid or incomplete JSON") }
        throw AIError.decoding("expected a JSON object")
    }

    /// Every top-level `{...}` slice, respecting strings and escapes.
    static func balancedObjects(in text: String) -> [String] {
        var results: [String] = []
        var depth = 0
        var start: String.Index?
        var inString = false
        var escaped = false
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                switch ch {
                case "\"":
                    inString = true
                case "{":
                    if depth == 0 { start = index }
                    depth += 1
                case "}":
                    if depth > 0 {
                        depth -= 1
                        if depth == 0, let begin = start {
                            results.append(String(text[begin...index]))
                            start = nil
                        }
                    }
                default:
                    break
                }
            }
            index = text.index(after: index)
        }
        return results
    }
}
