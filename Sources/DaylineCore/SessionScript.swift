import Foundation

/// A guided session as a timeline: get ready, then each step or set in turn.
/// The screen and the voice both read it, so they cannot disagree, and it
/// needs no tapping. Pure, so the timing can be checked without a window.
public struct SessionScript: Equatable, Sendable {
    public struct Segment: Equatable, Sendable, Identifiable {
        public enum Kind: Equatable, Sendable { case ready, step, reps, rest }

        public var id: Int
        public var kind: Kind
        /// The large line on screen.
        public var title: String
        /// "Step 2 of 5", "Set 1 of 3 · left hand".
        public var caption: String
        /// What the voice says when it begins.
        public var spoken: String
        public var start: TimeInterval
        public var seconds: TimeInterval
        /// Reps paced in this segment, for `.reps`.
        public var reps: Int = 0
        /// Whether these reps go into the log. "10 per hand" logs ten, not
        /// twenty, so only the second hand counts.
        public var logsReps = false

        public var end: TimeInterval { start + seconds }
        var secondsPerRep: TimeInterval { seconds / TimeInterval(max(1, reps)) }

        /// Reps finished this far into the segment.
        public func repsDone(at elapsed: TimeInterval) -> Int {
            guard reps > 0 else { return 0 }
            // A hair of tolerance: 9.0 / 3.0 must be 3, whatever the clock's
            // last binary digit says.
            return min(reps, max(0, Int((elapsed - start) / secondsPerRep + 0.0001)))
        }
    }

    public struct Moment: Equatable, Sendable {
        public var segment: Segment
        public var next: Segment?
        public var secondsLeft: Int
        /// 0...1 through this segment.
        public var progress: Double
        /// Reps finished in this segment.
        public var reps: Int
    }

    public private(set) var segments: [Segment]

    public var total: TimeInterval { segments.last?.end ?? 0 }

    /// Time to stand up and step back from the desk.
    public static let readySeconds: TimeInterval = 8
    /// The same pace `Activity.sessionMinutes` plans with.
    public static let secondsPerRep: TimeInterval = 3
    /// Squeezing a grip is quicker than a squat.
    static let secondsPerGrip: TimeInterval = 2

    public func moment(at elapsed: TimeInterval) -> Moment? {
        guard let first = segments.first else { return nil }
        let index = segments.lastIndex { $0.start <= elapsed } ?? 0
        let segment = elapsed < 0 ? first : segments[index]
        let into = min(segment.seconds, max(0, elapsed - segment.start))
        return Moment(segment: segment,
                      next: segments.indices.contains(index + 1) ? segments[index + 1] : nil,
                      secondsLeft: Int(max(0, segment.seconds - into).rounded(.up)),
                      progress: segment.seconds > 0 ? into / segment.seconds : 1,
                      reps: segment.repsDone(at: elapsed))
    }

    /// Reps for the log, up to this point.
    public func repsLogged(at elapsed: TimeInterval) -> Int {
        segments.filter(\.logsReps).reduce(0) { $0 + $1.repsDone(at: elapsed) }
    }

    // MARK: Building

    /// nil for what needs no steps: breathing has its own square, and a
    /// standing block or a walk is a countdown. Steps fill `seconds`; reps
    /// take as long as they take, and are cut only by `limit`, a hard end.
    public static func make(for exercise: ExerciseDef, seconds: TimeInterval,
                            limit: TimeInterval? = nil) -> SessionScript? {
        switch exercise.guidance {
        case .stepCards, .poseSequence:
            return steps(exercise, seconds: seconds)
        case .repCounter, .setsReps:
            let script = reps(exercise)
            return limit.map { script.cut(to: $0) } ?? script
        case .breathingSquare, .countdown, .intervalTimer, .lunchTimer:
            return nil
        }
    }

    private init(_ segments: [Segment]) {
        var clock: TimeInterval = 0
        self.segments = segments.enumerated().map { index, segment in
            var placed = segment
            placed.id = index
            placed.start = clock
            clock += segment.seconds
            return placed
        }
    }

    private static func ready(_ name: String, next: String) -> Segment {
        Segment(id: 0, kind: .ready, title: "Get ready", caption: name,
                spoken: "\(name). First, \(lowerFirst(next)).", start: 0, seconds: readySeconds)
    }

    private static func steps(_ exercise: ExerciseDef, seconds: TimeInterval) -> SessionScript {
        let texts = exercise.steps.isEmpty ? ["Move gently"] : exercise.steps
        var parts: [Segment] = []
        for (index, text) in texts.enumerated() {
            let step = StepText(text)
            let caption = "Step \(index + 1) of \(texts.count)"
            // "Switch sides" stands for everything before it, once more.
            let natural = step.isSwitch ? max(StepText.openSeconds, parts.reduce(0) { $0 + $1.seconds })
                : step.seconds
            parts.append(Segment(id: 0, kind: .step, title: step.title,
                                 caption: step.eachSide ? caption + " · first side" : caption,
                                 spoken: step.title + ".", start: 0, seconds: natural))
            if step.eachSide {
                parts.append(Segment(id: 0, kind: .step, title: step.title,
                                     caption: caption + " · other side",
                                     spoken: "Other side.", start: 0, seconds: natural))
            }
        }
        // More time than one pass needs becomes another round rather than
        // three minutes in one stretch. What is left over is shared out.
        let once = parts.reduce(0) { $0 + $1.seconds }
        let available = max(5 * TimeInterval(parts.count), seconds - readySeconds)
        let rounds = parts.count == 1 ? 1 : max(1, Int((available / once).rounded()))
        let scale = available / (once * TimeInterval(rounds))
        var all = [ready(exercise.name, next: parts[0].title)]
        for round in 1...rounds {
            for part in parts {
                var segment = part
                segment.seconds = part.seconds * scale
                if rounds > 1 { segment.caption = "Round \(round) of \(rounds) · " + part.caption }
                all.append(segment)
            }
        }
        return SessionScript(all)
    }

    private static func reps(_ exercise: ExerciseDef) -> SessionScript {
        let target = max(1, exercise.targetReps ?? 10)
        let sets = max(1, exercise.sets ?? 1)
        let rest = TimeInterval(max(0, exercise.restSeconds ?? 30))
        let hands = exercise.kind == .gripSets ? ["left hand", "right hand"] : [""]
        let pace = exercise.kind == .gripSets ? secondsPerGrip : secondsPerRep
        var all = [ready(exercise.name, next: hands[0].isEmpty ? "\(target) reps" : "\(target) with your \(hands[0])")]
        for set in 1...sets {
            for (index, hand) in hands.enumerated() {
                let setText = sets > 1 ? "Set \(set) of \(sets)" : "\(target) reps"
                all.append(Segment(id: 0, kind: .reps, title: exercise.name,
                                   caption: hand.isEmpty ? setText : "\(setText) · \(hand)",
                                   spoken: index > 0 ? "Other hand." : (sets > 1 ? "Set \(set). Go." : "Go."),
                                   start: 0, seconds: TimeInterval(target) * pace,
                                   reps: target, logsReps: index == hands.count - 1))
            }
            if set < sets, rest > 0 {
                all.append(Segment(id: 0, kind: .rest, title: "Rest",
                                   caption: "Set \(set + 1) of \(sets) is next",
                                   spoken: "Rest. \(Int(rest)) seconds.", start: 0, seconds: rest))
            }
        }
        return SessionScript(all)
    }

    /// The part that fits before a hard end, such as the end of a call.
    private func cut(to seconds: TimeInterval) -> SessionScript {
        guard total > seconds else { return self }
        var kept: [Segment] = []
        for var segment in segments where segment.start < seconds {
            if segment.end > seconds {
                let room = seconds - segment.start
                if segment.reps > 0 {
                    let fits = Int(room / segment.secondsPerRep)
                    guard fits > 0 else { break }
                    segment.seconds = segment.secondsPerRep * TimeInterval(fits)
                    segment.reps = fits
                } else {
                    segment.seconds = room
                }
            }
            kept.append(segment)
        }
        return SessionScript(kept)
    }

    static func lowerFirst(_ text: String) -> String {
        text.prefix(1).lowercased() + text.dropFirst()
    }
}

/// One written step, read for its timing: "Ear to shoulder, 20 s each side"
/// is twenty seconds, twice, and the title on screen is "Ear to shoulder".
public struct StepText: Equatable {
    /// For a step that names no time or count.
    static let openSeconds: TimeInterval = 15

    public var title: String
    public var seconds: TimeInterval
    public var eachSide: Bool
    public var isSwitch: Bool

    public init(_ text: String) {
        let lower = text.lowercased()
        eachSide = lower.contains("each side") || lower.contains("per side")
        isSwitch = lower.hasPrefix("switch side") || lower.hasPrefix("other side")
        title = text
        if let match = text.range(of: #"\d+ ?(s|sec|seconds)\b"#, options: .regularExpression) {
            seconds = Self.number(text[match])
            // The countdown shows the time, so the line does not repeat it.
            if let tail = text.range(of: #",? *\d+ ?(s|sec|seconds)\b( (each|per) side)?$"#,
                                     options: .regularExpression), tail.lowerBound > text.startIndex {
                title = String(text[..<tail.lowerBound])
            }
        } else if let match = text.range(of: #"\d+ ?min\b"#, options: .regularExpression) {
            seconds = Self.number(text[match]) * 60
        } else if let match = text.range(of: #"\d+ breaths"#, options: .regularExpression) {
            seconds = Self.number(text[match]) * 5
        } else if let match = text.range(of: #"\d+ (times|reps|each|per)"#, options: .regularExpression) {
            seconds = Self.number(text[match]) * SessionScript.secondsPerRep
        } else {
            seconds = Self.openSeconds
        }
        seconds = min(600, max(5, seconds))
    }

    private static func number(_ text: Substring) -> TimeInterval {
        TimeInterval(text.prefix { $0.isNumber }) ?? 0
    }
}

/// One thing to hear at one moment of a session.
public struct SessionCue: Equatable, Sendable {
    public var at: TimeInterval
    /// What the voice says. nil is only a tick.
    public var say: String?
    /// A soft tick, for when the voice is off.
    public var tick: Bool

    public init(at: TimeInterval, say: String?, tick: Bool = false) {
        self.at = at
        self.say = say
        self.tick = tick
    }

    /// Everything a session says, in order. `total` is its length now, so a
    /// session made longer moves its last-minute call with it.
    public static func cues(for exercise: ExerciseDef, script: SessionScript?,
                            total: TimeInterval) -> [SessionCue] {
        if let script { return cues(script) }
        switch exercise.guidance {
        case .breathingSquare:
            return breathing(exercise.breath ?? .box, total: total)
        case .intervalTimer:
            return intervals(exercise.interval ?? .balance, total: total)
        default:
            // Long enough that a minute's notice is news.
            return total >= 5 * 60 ? [SessionCue(at: total - 60, say: "One minute left.")] : []
        }
    }

    private static func cues(_ script: SessionScript) -> [SessionCue] {
        var cues: [SessionCue] = []
        for segment in script.segments {
            cues.append(SessionCue(at: segment.start, say: segment.spoken, tick: segment.kind != .ready))
            for rep in stride(from: 1, through: segment.reps, by: 1) {
                cues.append(SessionCue(at: segment.start + segment.secondsPerRep * TimeInterval(rep),
                                       say: "\(rep)", tick: true))
            }
            if segment.kind == .rest, segment.seconds >= 15 {
                cues.append(SessionCue(at: segment.end - 5, say: "Five seconds."))
            }
        }
        // The last rep of one set and the first word of the next land on the
        // same instant. The rep comes first.
        return cues.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }
            .map(\.element)
    }

    private static func breathing(_ pattern: BreathPattern, total: TimeInterval) -> [SessionCue] {
        let words = ["In", "Hold", "Out", "Hold"]
        var cues: [SessionCue] = []
        var clock: TimeInterval = 0
        while clock < total {
            for (index, phase) in pattern.phases.enumerated() where clock < total {
                cues.append(SessionCue(at: clock, say: words[index % words.count]))
                clock += TimeInterval(max(1, phase.seconds))
            }
        }
        return cues
    }

    private static func intervals(_ pattern: IntervalPattern, total: TimeInterval) -> [SessionCue] {
        var cues: [SessionCue] = []
        var clock: TimeInterval = 0
        for _ in 0..<pattern.rounds where clock < total {
            cues.append(SessionCue(at: clock, say: "Go.", tick: true))
            clock += TimeInterval(pattern.work)
            if clock < total { cues.append(SessionCue(at: clock, say: "Rest.", tick: true)) }
            clock += TimeInterval(pattern.rest)
        }
        return cues
    }

    /// What became due after `last` and up to `elapsed`. After a jump (a step
    /// skipped, a Mac that stalled) only the newest matters: hearing the
    /// three it missed in a row helps nobody.
    public static func due(_ cues: [SessionCue], after last: TimeInterval,
                           upTo elapsed: TimeInterval) -> [SessionCue] {
        let due = cues.filter { $0.at > last && $0.at <= elapsed }
        guard elapsed - last > 1.5, let newest = due.last else { return due }
        return due.filter { $0.at == newest.at }
    }
}
