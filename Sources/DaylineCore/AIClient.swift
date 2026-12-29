import Foundation

// MARK: - Transport

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    /// An insight is a few kilobytes. A custom endpoint that streams forever
    /// must not be allowed to grow the app's memory until the 90 s timeout.
    public static let maxResponseBytes = 1_048_576

    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AIError.transport("No HTTP response")
        }
        if http.expectedContentLength > Int64(Self.maxResponseBytes) {
            throw AIError.transport("The provider response was larger than 1 MB.")
        }
        var data = Data()
        data.reserveCapacity(min(Self.maxResponseBytes, max(0, Int(http.expectedContentLength))))
        for try await byte in bytes {
            try Task.checkCancellation()
            data.append(byte)
            if data.count > Self.maxResponseBytes {
                throw AIError.transport("The provider response was larger than 1 MB.")
            }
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

    static let cutOffMessage = "the answer was cut off by the token limit"

    /// The provider stopped at the token limit before finishing its answer.
    public var isCutOff: Bool {
        if case .decoding(let message) = self { return message == AIError.cutOffMessage }
        return false
    }

    public var errorDescription: String? {
        switch self {
        case .missingKey: return "Add an API key in Settings → AI."
        case .badURL: return "The base URL is not valid."
        case .transport(let message): return "Could not reach the provider: \(message)"
        case .http(let code, let body):
            // The body is provider-controlled. A proxy can echo the request
            // (including headers) or internal URLs, so show only the message
            // the provider itself labelled as an error.
            let detail = AIError.providerMessage(from: body)
            return detail.isEmpty
                ? "Provider returned HTTP \(code)."
                : "Provider returned HTTP \(code). \(detail)"
        case .decoding(let message): return "Could not read the provider response: \(message)"
        case .empty: return "The provider returned an empty answer."
        }
    }

    /// Pull `error.message` / `message` out of a JSON error body and collapse
    /// it to one bounded line. Anything else in the body stays out of the UI.
    static func providerMessage(from body: String) -> String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let data = trimmed.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let nested = (root["error"] as? [String: Any])?["message"] as? String
            let direct = root["message"] as? String
            if let message = nested ?? direct {
                return sanitized(message)
            }
        }
        return ""
    }

    private static func sanitized(_ message: String) -> String {
        let singleLine = message
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(singleLine.prefix(160))
    }
}

// MARK: - Keychain

public enum Keychain {
    public static let service = "com.gunther.dayline"
    /// The one Garmin token account, so no string literal drifts between the
    /// sync, login and sign-out paths.
    public static let garminTokensAccount = "garmin.tokens"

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

    /// The result of reading a Keychain item. "Missing" and "the Keychain
    /// refused the read" are different facts: an ad-hoc signature changes the
    /// code hash on every build, so macOS may prompt for, or deny, access to a
    /// token that still exists. Treating that as "no item" signed the user out
    /// of Garmin on the next launch.
    public enum ReadResult: Equatable, Sendable {
        case value(String)
        case missing
        case failed(OSStatus)
    }

    public static func read(_ account: String) -> ReadResult {
        var failure: OSStatus = errSecItemNotFound
        for protection in [true, false] {
            var q = query(account, dataProtection: protection)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            let status = SecItemCopyMatching(q as CFDictionary, &item)
            if status == errSecSuccess, let data = item as? Data {
                return .value(String(data: data, encoding: .utf8) ?? "")
            }
            if status != errSecItemNotFound {
                failure = status
            }
        }
        return failure == errSecItemNotFound ? .missing : .failed(failure)
    }

    public static func get(_ account: String) -> String? {
        if case .value(let value) = read(account) { return value }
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
        let week = Self.weekNumber(monday, calendar: calendar)
        return InsightPeriod(start: monday, end: sunday, label: "Week \(week)")
    }

    /// ISO week number. The label must not follow the Mac's region settings,
    /// or the same Monday is called a different week after a region change.
    static func weekNumber(_ date: Date, calendar: Calendar) -> Int {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        return iso.component(.weekOfYear, from: date)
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
        lines.append("Targets: standing \(settings.standingTargetMinutes) min, \(settings.breaksTarget) breaks, lunch \(settings.lunchTargetMinutes) min, breathing \(settings.targets.breathing).")
        lines.append("")

        // Bound what leaves the Mac: journal text is the most sensitive part of
        // the dataset and a long period could otherwise upload an entire diary.
        var journalBudget = Tuning.journalBudget

        // One pass over the state. Without an index, every empty day scanned
        // all 38k health samples and every break, and a 90-day request spent
        // more than a second just rebuilding those maps.
        let index = Summarizer.Index(state: state)

        var cursor = DayKey.startOfDay(period.start)
        let end = DayKey.startOfDay(period.end)
        while cursor <= end {
            let key = DayKey.make(cursor)
            let m = Summarizer.metrics(dayKey: key, state: state, index: index)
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
                if let sleep = index.daily[key]?.sleepScore { parts.append("sleep score \(sleep)") }
                if let hrv = index.daily[key]?.hrvStatus { parts.append("hrv \(hrv)") }
                // The numbers are the measurement; the words and drivers are
                // optional, and a check-in without them still counts.
                if let energy = m.energy, let mood = m.mood {
                    // A word typed by the person is free text and stays here.
                    let shared = MoodVocabulary.shareable(m.moodWords)
                    let words = shared.isEmpty ? (m.quadrant?.shortName ?? "") : shared.joined(separator: "+")
                    parts.append("mood \(words) (energy \(energy)/4, pleasantness \(mood)/4)")
                }
                if !m.moodDrivers.isEmpty {
                    parts.append("mood drivers \(m.moodDrivers.map(\.rawValue).joined(separator: "+"))")
                }
                parts.append("goals \(m.goalsHit)/\(m.goalsTotal)")
                lines.append("- " + parts.joined(separator: ", "))

                if settings.ai.shareJournalText, journalBudget > 0 {
                    for entry in (index.journal[key] ?? []).sorted(by: { $0.at < $1.at }) {
                        var text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty {
                            if text.count > Tuning.journalEntryBudget {
                                text = String(text.prefix(Tuning.journalEntryBudget)) + "…"
                            }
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

    // MARK: Reflection paragraph

    public static func reflectionSystem() -> String {
        return """
        You are the reflective voice inside Dayline, a personal workday coach. The person has just \
        closed their workday and written an end-of-day reflection. You get that one day's numbers \
        and, if they allow it, what they wrote.

        Write one paragraph of 3 to 5 sentences, addressed to them as "you", that reads the day back: \
        what the day was like, how what they reported fits or contrasts with the numbers, and one \
        thing worth carrying into tomorrow.

        Rules:
        - Only use what is in the data. Do not invent events, feelings or causes.
        - No praise, no moralising, no medical advice, no productivity clichés.
        - Plain language. No emojis, no headings, no lists, no markdown, no quotation marks around the paragraph.
        - Answer with the paragraph only.
        """
    }

    /// The same one-line-per-day dataset as an insight, for a single day, so
    /// the journal and calendar-title toggles apply here unchanged.
    public static func reflectionUserMessage(state: AppState, dayKey: String) -> String {
        let date = DayKey.date(from: dayKey) ?? Date()
        let period = InsightPeriod(start: date, end: date, label: "Day " + dayKey)
        return """
        Here is my day.

        \(dataset(state: state, period: period))

        Write the paragraph described in the system prompt.
        """
    }

    /// Models add quotes, a label or line breaks however firmly they are told
    /// not to. One paragraph, bounded, or nothing.
    public static func cleanParagraph(_ raw: String, limit: Int = 900) -> String? {
        var text = raw.replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("```") }
            .joined(separator: " ")
        for marker in ["**", "__", "`"] {
            text = text.replacingOccurrences(of: marker, with: "")
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'‘’ \t"))
        guard text.count >= 20 else { return nil }
        if text.count > limit {
            let clipped = String(text.prefix(limit))
            // Stop at the last full sentence inside the limit.
            if let end = clipped.lastIndex(where: { ".!?".contains($0) }) {
                text = String(clipped[...end])
            } else {
                text = clipped + "…"
            }
        }
        return text
    }

    // MARK: Break planning

    public static func breakSystem() -> String {
        return """
        You are the break planner inside Dayline, a personal workday coach for one remote worker. \
        Dayline already decides when a break happens; you only choose which exercise fills each free \
        gap on their calendar.

        Rules:
        - Choose only from the "Available exercises" list, by id. Never invent an exercise or an id.
        - Only choose an exercise whose minimum minutes fit the gap. The app sets the actual length.
        - Up to three exercises per gap, in the order they should happen in that gap.
        - Stress, a rough night or low Body Battery outranks the seated timer. Say which measurement drove it.
        - Do not repeat the kind of the last break twice in a row when another one fits.
        - Give every exercise a turn. Prefer the ones with the oldest "last done", and do not use \
        the same exercise more than twice in a day.
        - Never choose an exercise listed under "Do not suggest today".
        - standing-block and walking-pad exist to reach the standing target. Once "standing deficit" \
        is 0, do not choose them. Calls listed under "Calls on your feet" already count toward it: \
        when they cover the deficit, do not choose them either, and never put one right after such a call.
        - Never moralise, diagnose or give medical, injury or safety advice.
        - Use the gap start exactly as given, as HH:mm.
        - Plain language in "why": one short sentence, at most 140 characters. No emojis, no markdown.
        - Answer with strict JSON only.

        Shape:
        {"note": "one short sentence about the day, optional",
         "gaps": [{"start": "10:30",
                   "items": [{"exerciseId": "breathing-box",
                              "why": "Stress 62 and five hours of sleep. Start gentle.",
                              "confidence": 0.7}]}]}

        When the request asks for one exercise instead of a day plan, return only:
        {"exerciseId": "breathing-box", "why": "One short sentence.", "confidence": 0.7}
        """
    }

    /// Today plus the trailing six days, then the live block and the catalog.
    /// The dataset deliberately has no check-in note, no attendees and no event
    /// description, and journal text only when the user shares it.
    public static func breakDataset(state: AppState, now: Date, plan: DayPlan,
                                    health: HealthSnapshot,
                                    focus: TimeRange? = nil,
                                    excluding: [String] = []) -> String {
        let settings = state.settings
        let key = DayKey.make(now)
        let index = Summarizer.Index(state: state)
        var lines: [String] = []

        func dayLine(_ dayKey: String) -> String {
            let date = DayKey.date(from: dayKey) ?? now
            let m = Summarizer.metrics(dayKey: dayKey, state: state, index: index)
            var parts: [String] = ["\(dayKey) \(Fmt.weekdayShort.string(from: date))"]
            if m.isOff { parts.append("day off") }
            parts.append("meetings \(String(format: "%.1f", m.meetingHours))h")
            parts.append("longest run \(Fmt.compactDuration(m.longestBackToBackMinutes))")
            parts.append("standing \(m.movedMinutes)m of \(settings.standingTargetMinutes)m")
            parts.append("breaks \(m.breaksTaken)")
            if m.breaksSkipped > 0 { parts.append("skipped \(m.breaksSkipped)") }
            if m.snoozes > 0 { parts.append("snoozes \(m.snoozes)") }
            parts.append("lunch \(m.lunchMinutes)m")
            parts.append("longest seated \(m.longestSeatedMinutes)m")
            if let stress = m.stressAverage { parts.append("stress avg \(stress)") }
            if let start = m.bodyBatteryStart {
                parts.append("battery \(start)→\(m.bodyBatteryEnd.map(String.init) ?? "?")")
            }
            if let sleep = index.daily[dayKey]?.sleepScore { parts.append("sleep score \(sleep)") }
            if let hrv = index.daily[dayKey]?.hrvStatus { parts.append("hrv \(hrv)") }
            // The numbers are useful even when the check-in had no word, so
            // keep them separate from the optional word.
            if let energy = m.energy, let mood = m.mood {
                parts.append("energy \(energy)/4, pleasantness \(mood)/4")
            }
            // A word typed by the person is free text, like the note, and
            // is never sent. Built-in words and drivers come from fixed lists.
            let sharedWords = MoodVocabulary.shareable(m.moodWords)
            if !sharedWords.isEmpty { parts.append("mood \(sharedWords.joined(separator: "+"))") }
            if !m.moodDrivers.isEmpty {
                parts.append("mood drivers \(m.moodDrivers.map(\.rawValue).joined(separator: "+"))")
            }
            return "- " + parts.joined(separator: ", ")
        }

        lines.append("Today: \(key) \(Fmt.weekdayShort.string(from: now)). Now \(Fmt.time24.string(from: now)).")
        lines.append("Work hours \(Fmt.time24.string(from: plan.workStart))-\(Fmt.time24.string(from: plan.workEnd))."
                     + " Target standing \(settings.standingTargetMinutes) min, \(settings.breaksTarget) breaks, lunch \(settings.lunchTargetMinutes) min.")
        if let lunch = plan.lunchWindow {
            let taken = (state.day(key)?.lunchMinutes ?? 0) >= settings.lunchTargetMinutes
                || (state.day(key)?.lunchSkipped ?? false)
                || state.day(key)?.lunchAwayAt != nil
            lines.append("Lunch window \(Fmt.time24.string(from: lunch.start))-\(Fmt.time24.string(from: lunch.end)), "
                         + (taken ? "already handled." : "not taken yet."))
        }

        let upcoming = plan.freeGaps.filter { $0.end > now }
        if upcoming.isEmpty {
            lines.append("Free gaps today: none left.")
        } else {
            let rendered = upcoming.map { gap -> String in
                let from = max(gap.start, now)
                return "\(Fmt.time24.string(from: gap.start))-\(Fmt.time24.string(from: gap.end))"
                    + " (\(TimeRange.minutesBetween(from, gap.end)) min left)"
            }
            lines.append("Free gaps today: " + rendered.joined(separator: ", ") + ".")
        }
        if let focus {
            let remaining = TimeRange.minutesBetween(max(focus.start, now), focus.end)
            lines.append("Current gap: \(Fmt.time24.string(from: focus.start))-\(Fmt.time24.string(from: focus.end)), "
                         + "\(remaining) min left, ends \(Fmt.time24.string(from: focus.end)).")
        }

        var live: [String] = []
        if let stress = health.stress { live.append("stress \(stress)") }
        if let battery = health.bodyBattery { live.append("body battery \(battery)") }
        if let day = state.day(key) {
            live.append("seated \(day.seatedMinutes) min")
            live.append("standing \(day.standingMinutes) of \(day.targets.standingMinutes) min")
            if let lastEnd = day.lastBreakEnd {
                live.append("last break at \(Fmt.time24.string(from: lastEnd))")
            }
        }
        if let lastBreak = state.breaks(on: key)
            .filter({ $0.startedAt != nil || $0.outcome != .planned })
            .max(by: { ($0.startedAt ?? $0.plannedAt) < ($1.startedAt ?? $1.plannedAt) }) {
            live.append("last break \(lastBreak.kind.rawValue) \(lastBreak.exerciseID)")
        } else if let kind = state.day(key)?.lastBreakKind {
            live.append("last break kind \(kind.rawValue)")
        }
        if let day = state.day(key) {
            let behind = max(0, day.targets.standingMinutes - day.standingMinutes)
            live.append("standing deficit \(behind) min")
        }
        if !live.isEmpty { lines.append("Current: " + live.joined(separator: ", ") + ".") }
        let onFeet = plan.standingSuggestions.filter { $0.event.end > now }
        if !onFeet.isEmpty {
            let rendered = onFeet.map { call -> String in
                let minutes = TimeRange.minutesBetween(max(call.event.start, now), call.event.end)
                return "\(Fmt.time24.string(from: call.event.start)) \(call.target == .pad ? "walking" : "standing") \(minutes) min"
            }
            lines.append("Calls on your feet still ahead: " + rendered.joined(separator: ", ") + ".")
        }

        // What today already holds, so the answer is not the walk that was
        // just done or the exercise that was just turned down.
        let windowStart = DayKey.make(DayKey.adding(days: -ExerciseHistory.windowDays, to: now))
        let history = ExerciseHistory(events: state.breaks.filter { $0.dayKey >= windowStart },
                                      todayKey: key)
        var doneToday: [String: (sessions: Int, minutes: Int)] = [:]
        for event in state.breaks(on: key) where event.outcome == .done && event.minutes > 0 {
            doneToday[event.exerciseID, default: (0, 0)].sessions += 1
            doneToday[event.exerciseID, default: (0, 0)].minutes += event.minutes
        }
        if !doneToday.isEmpty {
            let rendered = doneToday.keys.sorted().map { id -> String in
                let entry = doneToday[id] ?? (0, 0)
                return "\(id) \(entry.sessions)x \(entry.minutes) min"
            }
            lines.append("Done today: " + rendered.joined(separator: ", ") + ".")
        }
        // What the person told the coach matters today. They typed it into
        // a conversation with this same provider, so it is not held back.
        let priorities = state.dayChats[key]?.priorities ?? []
        if !priorities.isEmpty {
            lines.append("What matters to me today: "
                         + priorities.map(\.text).joined(separator: "; ") + ".")
        }
        // What the person asked for, so the answer can close the gap that
        // matters to them and not just the one the numbers show.
        let wanted = state.activityPaces(now: now)
        if !wanted.isEmpty {
            let rendered = wanted.map { pace -> String in
                let state = pace.isMet ? "met" : (pace.isDue ? "due" : "on pace")
                return "\(pace.id) \(pace.summary) (\(state))"
            }
            lines.append("Activity targets (exercise id): " + rendered.joined(separator: ", ") + ".")
        }
        // Hard sets are held back on a low-energy day; so is whatever was
        // turned down today.
        let lowEnergy = BreakEngine.lowEnergyReason(settings: settings, health: health) != nil
        let held = ExerciseLibrary.suggestable(settings: settings)
            .filter { history.turnedDownToday($0) || (lowEnergy && $0.intensity >= 3) }.map(\.id)
        if !held.isEmpty {
            lines.append("Do not suggest today (turned down or too hard for today's energy): "
                         + held.sorted().joined(separator: ", ") + ".")
        }
        func lastDone(_ id: String) -> String {
            if let count = history.doneToday[id] { return "today \(count)x" }
            guard let date = history.lastDone[id] else {
                return "not in \(ExerciseHistory.windowDays) days"
            }
            let days = Calendar.current.dateComponents(
                [.day], from: DayKey.startOfDay(date), to: DayKey.startOfDay(now)).day ?? 0
            return days <= 1 ? "yesterday" : "\(days) days ago"
        }

        // The catalog is the important part: the model must choose from it.
        lines.append("")
        lines.append("Available exercises (id | name | kind | minutes low-high | equipment | intensity 1-3 | last done):")
        // An exercise the user just turned down is not offered to the model
        // at all, so the answer cannot be the same pick again.
        for ex in ExerciseLibrary.plannable(settings: settings)
        where !excluding.contains(ex.id) {
            let equipment = ex.equipment?.rawValue ?? "none"
            lines.append("- \(ex.id) | \(ex.name) | \(ex.kind.rawValue) | \(ex.minutesLow)-\(ex.minutesHigh) | \(equipment) | \(ex.intensity) | \(lastDone(ex.id))")
        }

        lines.append("")
        lines.append("Last seven days:")
        var cursor = DayKey.adding(days: -6, to: DayKey.startOfDay(now))
        let today = DayKey.startOfDay(now)
        var journalBudget = Tuning.journalBudget
        while cursor <= today {
            let dayKey = DayKey.make(cursor)
            lines.append(dayLine(dayKey))
            if settings.ai.shareJournalText, journalBudget > 0 {
                for entry in (index.journal[dayKey] ?? []).sorted(by: { $0.at < $1.at }) {
                    var text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    if text.count > Tuning.journalEntryBudget {
                        text = String(text.prefix(Tuning.journalEntryBudget)) + "…"
                    }
                    let line = "  journal \(Fmt.time24.string(from: entry.at)): "
                        + text.replacingOccurrences(of: "\n", with: " ")
                    if line.count <= journalBudget {
                        lines.append(line)
                        journalBudget -= line.count
                    }
                }
            }
            cursor = DayKey.adding(days: 1, to: cursor)
        }

        if settings.ai.shareCalendarTitles {
            let titled = plan.events.filter(\.blocksTime)
            if !titled.isEmpty {
                lines.append("")
                lines.append("Today's calendar:")
                for event in titled.sorted(by: { $0.start < $1.start }) {
                    lines.append("- \(Fmt.time24.string(from: event.start))-\(Fmt.time24.string(from: event.end)): \(event.title)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func breakUserMessage(state: AppState, now: Date, plan: DayPlan,
                                        health: HealthSnapshot,
                                        focus: TimeRange? = nil,
                                        excluding: [String] = []) -> String {
        if let focus {
            let turnedDown = excluding.isEmpty ? ""
                : " Do not suggest \(excluding.sorted().joined(separator: ", ")): turned down or already covered today."
            return """
            Here is my data. Suggest one exercise for the current gap, and nothing else.\(turnedDown)

            \(breakDataset(state: state, now: now, plan: plan, health: health, focus: focus,
                           excluding: excluding))

            Return only {"exerciseId": ..., "why": ..., "confidence": ...} described in the system prompt.
            """
        }
        return """
        Here is my data. Plan the breaks for today's free gaps.

        \(breakDataset(state: state, now: now, plan: plan, health: health))

        Return the JSON object described in the system prompt.
        """
    }
}

// MARK: - Client

public final class AIClient: Sendable {
    private let transport: HTTPTransport
    private let keyLookup: @Sendable (AIProvider) -> String?

    /// `keyLookup` defaults to the Keychain. The checks pass a stub: their
    /// binary changes with every build, so macOS would ask for the login
    /// keychain password on each run if they read the real item.
    public init(transport: HTTPTransport = URLSessionTransport(),
                keyLookup: @escaping @Sendable (AIProvider) -> String? = { Keychain.get($0.keychainAccount) }) {
        self.transport = transport
        self.keyLookup = keyLookup
    }

    public func apiKey(for provider: AIProvider) -> String? {
        keyLookup(provider)
    }

    public func testConnection(settings: AISettings, apiKey: String) async throws -> String {
        let request = try Self.buildRequest(settings: settings, apiKey: apiKey,
                                            system: "You are a connection test.",
                                            user: "Reply with exactly: OK",
                                            maxTokens: 64, quick: true)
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
        let user = AIPrompt.userMessage(state: state, period: period)
        let text = try await askWithHeadroomRetry(settings: settings,
                                                  maxTokens: Self.insightTokens) { maxTokens in
            let request = try Self.buildRequest(settings: settings, apiKey: key,
                                                system: AIPrompt.system(), user: user,
                                                maxTokens: maxTokens)
            let (data, http) = try await self.sendWithRetry(request)
            try Self.checkHTTP(http, data: data)
            return try Self.extractText(provider: settings.provider, data: data)
        }
        return try Self.parseInsight(text, period: period, settings: settings)
    }

    /// One paragraph reading a closed day back to the person who lived it.
    public func reflectionParagraph(state: AppState, dayKey: String) async throws -> String {
        let settings = state.settings.ai
        let key = apiKey(for: settings.provider) ?? ""
        if key.isEmpty, settings.provider != .custom {
            throw AIError.missingKey
        }
        let user = AIPrompt.reflectionUserMessage(state: state, dayKey: dayKey)
        let text = try await askWithHeadroomRetry(settings: settings, maxTokens: 400) { maxTokens in
            let request = try Self.buildRequest(settings: settings, apiKey: key,
                                                system: AIPrompt.reflectionSystem(), user: user,
                                                maxTokens: maxTokens, timeout: 60)
            let (data, http) = try await self.sendWithRetry(request)
            try Self.checkHTTP(http, data: data)
            return try Self.extractText(provider: settings.provider, data: data)
        }
        guard let paragraph = AIPrompt.cleanParagraph(text) else { throw AIError.empty }
        return paragraph
    }

    /// Asks for today's break plan and validates it. An answer with no usable
    /// item comes back as a plan with an empty `items` array; the caller records
    /// that as `.empty` rather than retrying.
    public func planBreaks(state: AppState, now: Date, plan: DayPlan,
                           health: HealthSnapshot) async throws -> BreakPlan {
        let settings = state.settings.ai
        let key = apiKey(for: settings.provider) ?? ""
        if key.isEmpty, settings.provider != .custom {
            throw AIError.missingKey
        }
        let user = AIPrompt.breakUserMessage(state: state, now: now, plan: plan, health: health)
        func ask(maxTokens: Int) async throws -> String {
            let request = try Self.buildRequest(settings: settings, apiKey: key,
                                                system: AIPrompt.breakSystem(), user: user,
                                                maxTokens: maxTokens, timeout: 90,
                                                model: settings.effectivePlanningModel, quick: true)
            let (data, http) = try await sendWithRetry(request)
            try Self.checkHTTP(http, data: data)
            return try Self.extractText(provider: settings.provider, data: data)
        }
        let text = try await askWithHeadroomRetry(settings: settings, maxTokens: Self.planTokens,
                                                  ask)
        return BreakPlanBuilder.validate(raw: text, plan: plan, state: state, now: now)
    }

    /// One on-demand suggestion for the gap containing `now`. No retry: the
    /// user is waiting and the rules already have a pick on screen.
    public func adviseBreak(state: AppState, now: Date, plan: DayPlan,
                             health: HealthSnapshot,
                             excluding: [String] = []) async throws -> BreakPlanItem {
        let settings = state.settings.ai
        let key = apiKey(for: settings.provider) ?? ""
        if key.isEmpty, settings.provider != .custom {
            throw AIError.missingKey
        }
        guard let focus = plan.gap(at: now), focus.end > now else { throw AIError.empty }
        let request = try Self.buildRequest(settings: settings, apiKey: key,
                                            system: AIPrompt.breakSystem(),
                                            user: AIPrompt.breakUserMessage(state: state, now: now,
                                                                            plan: plan, health: health,
                                                                            focus: focus,
                                                                            excluding: excluding),
                                            maxTokens: 600, timeout: 20,
                                            model: settings.effectivePlanningModel, quick: true)
        let (data, http) = try await transport.send(request)
        try Self.checkHTTP(http, data: data)
        let text = try Self.extractText(provider: settings.provider, data: data)
        guard let item = BreakPlanBuilder.validateAdvice(raw: text, plan: plan, state: state,
                                                         now: now, excluding: excluding) else {
            throw AIError.decoding("no usable exercise in the answer")
        }
        return item
    }

    /// One turn of the coach chat. The context is rebuilt from the state for
    /// every turn; `history` is the conversation so far, ending with the
    /// person's newest line.
    public func chat(state: AppState, now: Date, plan: DayPlan?, health: HealthSnapshot,
                     snapshot: ChatPlanSnapshot, history: [ChatMessage]) async throws -> ChatReply {
        let settings = state.settings.ai
        let key = apiKey(for: settings.provider) ?? ""
        if key.isEmpty, settings.provider != .custom {
            throw AIError.missingKey
        }
        let system = AIPrompt.chatSystem() + "\n\nContext:\n"
            + AIPrompt.chatContext(state: state, now: now, plan: plan, health: health, snapshot: snapshot)
        let turns = AIPrompt.chatHistory(history)
        guard turns.last?.role == "user" else { throw AIError.empty }
        let text = try await askWithHeadroomRetry(settings: settings, maxTokens: Self.chatTokens) { maxTokens in
            // Low effort: the person is waiting, and a reply is a few sentences.
            let request = try Self.buildRequest(settings: settings, apiKey: key, system: system,
                                                messages: turns, maxTokens: maxTokens, timeout: 60,
                                                quick: true)
            let (data, http) = try await self.sendWithRetry(request)
            try Self.checkHTTP(http, data: data)
            return try Self.extractText(provider: settings.provider, data: data)
        }
        guard let reply = ChatReply.parse(text, snapshot: snapshot) else {
            throw AIError.decoding("no reply in the answer")
        }
        return reply
    }

    /// A custom endpoint gets no reasoning headroom by default, because a
    /// small local model can reject a large limit. A model that thinks first
    /// then spends the whole budget before its answer, so a cut-off answer is
    /// asked for once more with the headroom added. Built-in providers always
    /// get the headroom and are not asked twice.
    func askWithHeadroomRetry(settings: AISettings, maxTokens: Int,
                              _ ask: (Int) async throws -> String) async throws -> String {
        do {
            return try await ask(maxTokens)
        } catch let error as AIError where settings.provider == .custom && error.isCutOff {
            return try await ask(maxTokens + Self.thinkingHeadroom)
        }
    }

    /// A transient 429, 5xx or dropped connection is retried twice with a
    /// short backoff instead of losing the whole period's insight. Permanent
    /// failures (a bad URL, a rejected key, TLS trust) are surfaced at once,
    /// and a long `Retry-After` is not slept through while the user waits.
    func sendWithRetry(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            do {
                let (data, http) = try await transport.send(request)
                let code = http.statusCode
                guard (code == 429 || code >= 500), attempt < 2 else {
                    return (data, http)
                }
                guard let wait = Self.retryDelay(http: http, attempt: attempt) else {
                    // Retry-After asked for longer than we are willing to
                    // block; let the caller show the provider's message.
                    return (data, http)
                }
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                continue
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as AIError {
                throw error
            } catch {
                guard attempt < 2, Self.isTransient(error) else { throw error }
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                continue
            }
        }
    }

    /// Seconds to wait before the next attempt, or nil when the provider asks
    /// for more than `maxRetryAfter`. An unusable header falls back to the
    /// normal backoff.
    public static func retryDelay(http: HTTPURLResponse, attempt: Int) -> TimeInterval? {
        let maxRetryAfter: TimeInterval = 15
        let fallback = TimeInterval(attempt + 1) * 1.5
        guard let raw = http.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespaces), !raw.isEmpty else {
            return fallback
        }
        if let seconds = TimeInterval(raw) {
            guard seconds <= maxRetryAfter else { return nil }
            return max(0.5, seconds)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: raw) else { return fallback }
        let seconds = date.timeIntervalSinceNow
        guard seconds <= maxRetryAfter else { return nil }
        return max(0.5, seconds)
    }

    static func isTransient(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet,
             .resourceUnavailable, .internationalRoamingOff,
             .callIsActive, .dataNotAllowed:
            return true
        default:
            // .cancelled, .badURL, .unsupportedURL and the TLS trust failures
            // are not going to succeed on a second try.
            return false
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
                                    system: String, user: String,
                                    maxTokens: Int = 1400, timeout: TimeInterval = 90,
                                    model: String? = nil,
                                    quick: Bool = false) throws -> URLRequest {
        try buildRequest(settings: settings, apiKey: apiKey, system: system,
                         messages: [(role: "user", content: user)],
                         maxTokens: maxTokens, timeout: timeout, model: model, quick: quick)
    }

    /// `messages` alternate between "user" and "assistant" and start with
    /// the user, which every provider accepts.
    public static func buildRequest(settings: AISettings, apiKey: String,
                                    system: String, messages: [(role: String, content: String)],
                                    maxTokens: Int = 1400, timeout: TimeInterval = 90,
                                    model: String? = nil,
                                    quick: Bool = false) throws -> URLRequest {
        guard let url = endpoint(for: settings) else { throw AIError.badURL }
        let turns: [[String: Any]] = messages.map { ["role": $0.role, "content": $0.content] }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let chosenModel = model ?? settings.effectiveModel

        let payload: [String: Any]
        switch settings.provider {
        case .anthropic:
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            // Current Claude models reject sampling parameters, so none is
            // sent. They also think before answering, and that thinking is
            // billed against `max_tokens`: without headroom a 400-token answer
            // would be cut off before its first word.
            var body: [String: Any] = [
                "model": chosenModel,
                "system": system,
                "messages": turns,
            ]
            if AIProvider.isLegacyAnthropicModel(chosenModel) {
                body["max_tokens"] = maxTokens
            } else {
                body["max_tokens"] = maxTokens + Self.thinkingHeadroom
                // A ranking or a connection test does not need deep thought,
                // and the on-demand answer has a 20-second timeout.
                if quick { body["output_config"] = ["effort": "low"] }
            }
            payload = body
        case .openai:
            if !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            // OpenAI's reasoning models accept neither `max_tokens` nor a
            // custom temperature; `max_completion_tokens` works on all of
            // their chat models and also has to cover the reasoning.
            payload = [
                "model": chosenModel,
                "max_completion_tokens": maxTokens + Self.thinkingHeadroom,
                "messages": [["role": "system", "content": system]] + turns,
            ]
        case .custom:
            if !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            // Local and third-party servers implement the original Chat
            // Completions shape most reliably.
            payload = [
                "model": chosenModel,
                "temperature": 0.4,
                "max_tokens": maxTokens,
                "messages": [["role": "system", "content": system]] + turns,
            ]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])
        return request
    }

    /// Room for a model's own reasoning on top of the visible answer.
    public static let thinkingHeadroom = 6000
    /// The visible part of a day's plan: up to three items for each free gap.
    public static let planTokens = 2400
    /// The visible part of a coach reply: a few sentences, a question, the
    /// priorities and up to three actions.
    public static let chatTokens = 1200
    /// The visible part of an insight: five observations, two suggestions and
    /// the date keys they come from.
    public static let insightTokens = 1400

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
            switch root["stop_reason"] as? String {
            case "max_tokens":
                throw AIError.decoding(AIError.cutOffMessage)
            case "refusal":
                throw AIError.transport("The provider declined to answer.")
            default:
                break
            }
            if let content = root["content"] as? [[String: Any]] {
                let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !text.isEmpty { return text }
            }
        } else {
            // OpenAI-compatible servers disagree on how a blocked or empty
            // answer is shaped. Report the reason instead of "no text".
            if let first = (root["choices"] as? [[String: Any]])?.first {
                switch first["finish_reason"] as? String {
                case "length":
                    throw AIError.decoding(AIError.cutOffMessage)
                case "content_filter":
                    throw AIError.transport("The provider filtered the answer.")
                default:
                    break
                }
                if let message = first["message"] as? [String: Any] {
                    if let refusal = message["refusal"] as? String, !refusal.isEmpty {
                        throw AIError.transport("The provider declined to answer.")
                    }
                    if let content = message["content"] as? String, !content.isEmpty {
                        return content
                    }
                    if let parts = message["content"] as? [[String: Any]] {
                        let text = parts.compactMap {
                            ($0["text"] as? String) ?? ($0["content"] as? String)
                        }.joined(separator: "\n")
                        if !text.isEmpty { return text }
                    }
                }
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
