import Foundation

public struct GarminSync: Sendable {
    public var samples: [HealthSample]
    public var daily: [DailyHealth]
    public var tokens: String?
    public var fetchedAt: Date
    public var warnings: [String]
    public var lastDeviceSync: String?
}

public struct GarminLoginResult: Sendable {
    public var tokens: String
    public var displayName: String?
}

public enum GarminError: LocalizedError {
    case helperMissing(String)
    case dependencyMissing(String)
    case needsMFA(clientState: String)
    case login(String)
    case notSignedIn
    case process(String)
    case timedOut(TimeInterval)

    public var errorDescription: String? {
        switch self {
        case .helperMissing(let path): return "Garmin helper not found at \(path). Reinstall the app."
        case .dependencyMissing(let detail): return "Garmin support is not set up yet. Run scripts/setup-garmin.sh. \(detail)"
        case .needsMFA: return "Garmin asked for a verification code."
        case .login(let message): return message
        case .notSignedIn: return "Not signed in to Garmin."
        case .process(let message): return message
        case .timedOut(let seconds): return "Garmin took longer than \(Int(seconds)) s to answer. It will retry."
        }
    }
}

/// Wraps the bundled Python helper. It is the only Garmin code in the app.
public struct GarminClient: Sendable {
    public var helperURL: URL
    public var pythonURL: URL

    public init(helperURL: URL, pythonURL: URL) {
        self.helperURL = helperURL
        self.pythonURL = pythonURL
    }

    public static func locate(storeDirectory: URL) -> GarminClient? {
        let fm = FileManager.default
        let venv = storeDirectory
            .appendingPathComponent("Garmin", isDirectory: true)
            .appendingPathComponent("venv", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("python3")
        // Only trusted locations: the app bundle, an explicit developer
        // override, and the source tree this binary was built from. Never the
        // current working directory, which another program can control.
        var candidates: [URL] = [
            Bundle.main.resourceURL?.appendingPathComponent("garmin/garmin_helper.py"),
            Bundle.main.resourceURL?.appendingPathComponent("garmin_helper.py"),
            ProcessInfo.processInfo.environment["DAYLINE_GARMIN_HELPER"].map {
                URL(fileURLWithPath: $0)
            },
        ].compactMap { $0 }
        #if DEBUG
        // The source-tree fallback is for running the debug binary during
        // development. A release build reaches the helper through the app
        // bundle or the explicit override above, never a path compiled into
        // the binary.
        candidates.append(URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/garmin_helper.py"))
        #endif
        guard let helper = candidates.first(where: { fm.fileExists(atPath: $0.path) }) else { return nil }
        let python: URL
        if fm.isExecutableFile(atPath: venv.path) {
            python = venv
        } else if fm.isExecutableFile(atPath: "/opt/homebrew/bin/python3.13") {
            python = URL(fileURLWithPath: "/opt/homebrew/bin/python3.13")
        } else if fm.isExecutableFile(atPath: "/usr/local/bin/python3.13") {
            python = URL(fileURLWithPath: "/usr/local/bin/python3.13")
        } else {
            python = URL(fileURLWithPath: "/usr/bin/python3")
        }
        return GarminClient(helperURL: helper, pythonURL: python)
    }

    public func login(email: String, password: String, mfa: String? = nil,
                      clientState: String? = nil) async throws -> GarminLoginResult {
        var payload: [String: Any] = ["email": email, "password": password]
        if let mfa { payload["mfa"] = mfa }
        if let clientState { payload["clientState"] = clientState }
        let result = try await run(command: "login", payload: payload, timeout: 120)
        if let need = result["needMFA"] as? Bool, need {
            // The helper normally sends the resumable session as a JSON string,
            // but accept a raw object too so MFA can never fail silently.
            if let state = result["clientState"] as? String {
                throw GarminError.needsMFA(clientState: state)
            }
            if let object = result["clientState"],
               JSONSerialization.isValidJSONObject(object),
               let data = try? JSONSerialization.data(withJSONObject: object),
               let state = String(data: data, encoding: .utf8) {
                throw GarminError.needsMFA(clientState: state)
            }
            throw GarminError.login(
                result["error"] as? String
                    ?? "Garmin asked for a verification code, but the helper returned no session to resume.")
        }
        if let code = result["errorCode"] as? String, code == "dependency_missing" {
            throw GarminError.dependencyMissing(result["detail"] as? String ?? "")
        }
        guard let tokens = result["tokens"] as? String, !tokens.isEmpty else {
            throw GarminError.login(result["error"] as? String ?? "Garmin login failed.")
        }
        return GarminLoginResult(tokens: tokens, displayName: result["displayName"] as? String)
    }

    public func sync(tokens: String, daysBack: Int = 0) async throws -> GarminSync {
        let days = max(0, daysBack)
        // Every extra day costs seven sequential Garmin requests, so a fixed
        // timeout makes the first sync impossible to finish.
        let timeout = 60 + 30 * Double(days + 1)
        let result = try await run(command: "sync", payload: ["tokens": tokens],
                                   extraArgs: ["--days", String(days)],
                                   timeout: timeout)
        if let code = result["errorCode"] as? String, code == "dependency_missing" {
            throw GarminError.dependencyMissing(result["detail"] as? String ?? "")
        }
        guard result["ok"] as? Bool == true else {
            if (result["errorCode"] as? String) == "no_tokens" { throw GarminError.notSignedIn }
            throw GarminError.login(result["error"] as? String ?? "Garmin sync failed.")
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFraction = ISO8601DateFormatter()
        func parseDate(_ raw: Any?) -> Date? {
            guard let string = raw as? String else { return nil }
            return iso.date(from: string) ?? isoNoFraction.date(from: string)
        }

        var samples: [HealthSample] = []
        if let rawSamples = result["samples"] as? [[String: Any]] {
            for row in rawSamples {
                guard let at = parseDate(row["at"]) else { continue }
                samples.append(HealthSample(at: at,
                                            stress: row["stress"] as? Int,
                                            bodyBattery: row["bodyBattery"] as? Int,
                                            steps: row["steps"] as? Int,
                                            heartRate: row["heartRate"] as? Int))
            }
        }
        var daily: [DailyHealth] = []
        if let rawDaily = result["daily"] as? [[String: Any]] {
            for row in rawDaily {
                guard let key = row["dayKey"] as? String else { continue }
                daily.append(DailyHealth(dayKey: key,
                                         sleepScore: row["sleepScore"] as? Int,
                                         sleepMinutes: row["sleepMinutes"] as? Int,
                                         hrvStatus: row["hrvStatus"] as? String,
                                         bodyBatteryWake: row["bodyBatteryWake"] as? Int,
                                         restingHeartRate: row["restingHeartRate"] as? Int,
                                         stressAverage: row["stressAverage"] as? Int,
                                         bodyBatteryEnd: row["bodyBatteryEnd"] as? Int,
                                         steps: row["steps"] as? Int))
            }
        }
        return GarminSync(samples: samples, daily: daily,
                          tokens: result["tokens"] as? String,
                          fetchedAt: parseDate(result["fetchedAt"]) ?? Date(),
                          warnings: Self.sanitize(warnings: (result["warnings"] as? [String]) ?? []),
                          lastDeviceSync: result["lastDeviceSync"] as? String)
    }

    /// Helper warnings are exception text. They are shown in Settings, stored in
    /// state and copied into diagnostics, so anything that looks like an
    /// account or a signed request URL is redacted first.
    public static func sanitize(warnings: [String]) -> [String] {
        let patterns = [
            ("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", "<email>"),
            ("https?://\\S+", "<link>"),
        ]
        return warnings.prefix(8).map { warning in
            var text = warning
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for (pattern, replacement) in patterns {
                text = text.replacingOccurrences(of: pattern, with: replacement,
                                                 options: .regularExpression)
            }
            return String(text.prefix(200))
        }
        .filter { !$0.isEmpty }
    }

    // MARK: Process

    private final class RunBox: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var cancelled = false
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }
        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }
    }

    private final class PipeBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func append(_ chunk: Data) {
            lock.lock(); data.append(chunk); lock.unlock()
        }
        func read() -> Data {
            lock.lock(); defer { lock.unlock() }
            return data
        }
    }

    private func run(command: String, payload: [String: Any],
                     extraArgs: [String] = [],
                     timeout: TimeInterval = 45) async throws -> [String: Any] {
        let helper = helperURL
        let python = pythonURL
        guard FileManager.default.fileExists(atPath: helper.path) else {
            throw GarminError.helperMissing(helper.path)
        }
        let inputData = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        let process = Process()
        let box = RunBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    if box.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    process.executableURL = python
                    process.arguments = [helper.path, command] + extraArgs
                    // Pass only what Python needs. Inheriting the full environment
                    // would leak GARMINTOKENS, PYTHONPATH and PYTHONHOME into the
                    // helper and could make it import a different library.
                    let inherited = ProcessInfo.processInfo.environment
                    var env: [String: String] = [:]
                    for key in ["PATH", "HOME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE",
                                "SSL_CERT_FILE", "SSL_CERT_DIR"] {
                        if let value = inherited[key] { env[key] = value }
                    }
                    env["PYTHONUNBUFFERED"] = "1"
                    env["PYTHONDONTWRITEBYTECODE"] = "1"
                    process.environment = env

                    let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
                    process.standardInput = stdin
                    process.standardOutput = stdout
                    process.standardError = stderr

                    do {
                        try process.run()
                    } catch {
                        continuation.resume(throwing: GarminError.process("Could not start Python: \(error.localizedDescription)"))
                        return
                    }

                    if box.isCancelled { process.terminate() }

                    do {
                        try stdin.fileHandleForWriting.write(contentsOf: inputData)
                        try stdin.fileHandleForWriting.close()
                    } catch {
                        // The helper exited before reading its input. Report a
                        // normal failure instead of letting the call hang or,
                        // without SIGPIPE ignored, killing the app.
                        try? stdin.fileHandleForWriting.close()
                        process.terminate()
                        guard box.claim() else { return }
                        continuation.resume(throwing: GarminError.process(
                            "The Garmin helper closed its input before the request was sent."))
                        return
                    }

                    // Drain both pipes at the same time. Reading stdout to the end
                    // before touching stderr can deadlock when the helper fills the
                    // stderr buffer while writing a warning.
                    let out = PipeBuffer(), err = PipeBuffer()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global(qos: .utility).async {
                        out.append(stdout.fileHandleForReading.readDataToEndOfFile())
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .utility).async {
                        err.append(stderr.fileHandleForReading.readDataToEndOfFile())
                        group.leave()
                    }

                    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
                    timer.schedule(deadline: .now() + max(2, timeout))
                    timer.setEventHandler {
                        guard box.claim() else { return }
                        process.terminate()
                        // A Python helper can ignore SIGTERM (blocked in a
                        // network read). Escalate so the pipe readers and
                        // waitUntilExit below cannot block forever.
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                        }
                        continuation.resume(throwing: box.isCancelled
                                            ? CancellationError()
                                            : GarminError.timedOut(timeout))
                    }
                    timer.resume()

                    group.wait()
                    process.waitUntilExit()
                    timer.cancel()

                    guard box.claim() else { return }
                    if box.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    let outText = String(data: out.read(), encoding: .utf8) ?? ""
                    // stderr is drained above so the helper cannot block, but
                    // its text is not surfaced: a traceback can contain the
                    // account email or request URLs.
                    _ = err.read()

                    let lines = outText.split(separator: "\n").map(String.init)
                    for line in lines.reversed() {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        guard trimmed.hasPrefix("{"),
                              let data = trimmed.data(using: .utf8),
                              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            continue
                        }
                        continuation.resume(returning: object)
                        return
                    }
                    continuation.resume(throwing: GarminError.process(
                        "Garmin helper gave no JSON (exit \(process.terminationStatus))."))
                }
            }
        } onCancel: {
            // Stop a stuck helper when the app quits or the user starts a new
            // sync. The waiting task resumes with CancellationError once the
            // process exits.
            box.cancel()
            if process.isRunning {
                process.terminate()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }
            }
        }
    }
}
