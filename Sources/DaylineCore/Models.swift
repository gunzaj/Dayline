import Foundation

// MARK: - Break catalog

public enum BreakKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case boxBreathing
    case squats
    case standUpStretch
    case standingBlock
    case walkingPad
    case matMobility
    case balanceBoard
    case gripSets
    case lunch
    /// An activity on equipment the user added. Its name lives on the exercise.
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .boxBreathing: return "Box breathing"
        case .squats: return "Squats"
        case .standUpStretch: return "Stand-up stretch"
        case .standingBlock: return "Standing block"
        case .walkingPad: return "Walking-pad session"
        case .matMobility: return "Mat mobility"
        case .balanceBoard: return "Balance board"
        case .gripSets: return "Grip sets"
        case .lunch: return "Lunch away from desk"
        case .custom: return "Activity"
        }
    }

    public var shortTitle: String {
        switch self {
        case .boxBreathing: return "Breathe"
        case .squats: return "Squats"
        case .standUpStretch: return "Stretch"
        case .standingBlock: return "Stand"
        case .walkingPad: return "Walk"
        case .matMobility: return "Mat"
        case .balanceBoard: return "Balance"
        case .gripSets: return "Grips"
        case .lunch: return "Lunch"
        case .custom: return "Activity"
        }
    }

    public var equipment: EquipmentKind? {
        switch self {
        case .boxBreathing, .squats, .standUpStretch, .lunch, .custom: return nil
        case .standingBlock: return .standingDesk
        case .walkingPad: return .walkingPad
        case .matMobility: return .pranaMat
        case .balanceBoard: return .balanceBoard
        case .gripSets: return .handGrips
        }
    }

    public var defaultMinutes: Int {
        switch self {
        case .boxBreathing: return 3
        case .squats: return 2
        case .standUpStretch: return 2
        case .standingBlock: return 30
        case .walkingPad: return 15
        case .matMobility: return 7
        case .balanceBoard: return 5
        case .gripSets: return 2
        case .lunch: return 30
        case .custom: return 10
        }
    }

    public var symbol: String {
        switch self {
        case .boxBreathing: return "square.dashed"
        case .squats: return "figure.strengthtraining.functional"
        case .standUpStretch: return "figure.flexibility"
        case .standingBlock: return "figure.stand"
        case .walkingPad: return "figure.walk"
        case .matMobility: return "figure.yoga"
        case .balanceBoard: return "figure.surfing"
        case .gripSets: return "hand.raised.fill"
        case .lunch: return "fork.knife"
        case .custom: return "figure.mixed.cardio"
        }
    }

    public var isMovement: Bool {
        switch self {
        case .boxBreathing, .lunch: return false
        default: return true
        }
    }

    public var isStanding: Bool {
        switch self {
        case .standingBlock, .walkingPad, .lunch: return true
        default: return false
        }
    }

    public var countsAsBreak: Bool {
        switch self {
        case .lunch, .standingBlock: return false
        default: return true
        }
    }

    /// A session of this kind is a work mode — standing, walking, lunch or a
    /// custom desk activity — rather than a break from work. The UI uses this
    /// so a standing block never reads as "in a break". Metrics still use
    /// `countsAsBreak`, which is a separate question.
    public var isBreakSession: Bool {
        switch self {
        case .standingBlock, .walkingPad, .lunch, .custom: return false
        default: return true
        }
    }

    /// The state label while a session of this kind runs.
    public var sessionLabel: String {
        switch self {
        case .standingBlock: return "Standing"
        case .walkingPad: return "Walking"
        case .lunch: return "At lunch"
        case .custom: return "In an activity"
        default: return "In a break"
        }
    }

    /// One line under the state label, so a work mode says it is still work.
    public var sessionNote: String {
        switch self {
        case .standingBlock: return "Still working. Sit down when you're done."
        case .walkingPad: return "Still working at an easy pace."
        case .lunch: return "Away from the Mac. Come back when you're done."
        case .custom: return "Still working if you are. End it when you're done."
        default: return "Guided session in progress."
        }
    }
}

public enum EquipmentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case standingDesk
    case walkingPad
    case pranaMat
    case balanceBoard
    case handGrips

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standingDesk: return "Standing desk"
        case .walkingPad: return "Walking pad"
        case .pranaMat: return "Prana mat"
        case .balanceBoard: return "Balance board"
        case .handGrips: return "Hand grips"
        }
    }

    public var defaultNote: String {
        switch self {
        case .standingDesk: return "Standing blocks, 30 min with a sit-down cue"
        case .walkingPad: return "Walking sessions, 15–30 min"
        case .pranaMat: return "Mobility sequences, 5–10 min"
        case .balanceBoard: return "Interval sets, 5 min"
        case .handGrips: return "Sets with rest timer, 2–3 min"
        }
    }

    public var breakKind: BreakKind {
        switch self {
        case .standingDesk: return .standingBlock
        case .walkingPad: return .walkingPad
        case .pranaMat: return .matMobility
        case .balanceBoard: return .balanceBoard
        case .handGrips: return .gripSets
        }
    }
}

public struct Equipment: Codable, Identifiable, Hashable, Sendable {
    public var id: EquipmentKind
    public var enabled: Bool
    public var note: String

    public init(_ id: EquipmentKind, enabled: Bool = true, note: String? = nil) {
        self.id = id
        self.enabled = enabled
        self.note = note ?? id.defaultNote
    }

    public static var defaults: [Equipment] {
        EquipmentKind.allCases.map { Equipment($0, enabled: true) }
    }
}

/// Equipment the user added themselves. Each item brings one timed activity.
public struct CustomEquipment: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var enabled: Bool
    /// Length of a session on it.
    public var minutes: Int
    /// Whether a session counts in full toward the moved-minutes goal.
    public var countsAsStanding: Bool

    public init(id: String = IDGen.make("equipment"), name: String, enabled: Bool = true,
                minutes: Int = 10, countsAsStanding: Bool = false) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.minutes = max(1, minutes)
        self.countsAsStanding = countsAsStanding
    }

    /// The id of the activity this equipment contributes to the exercise list.
    public var exerciseID: String { "custom-" + id }

    public var exercise: ExerciseDef {
        ExerciseDef(id: exerciseID, kind: .custom, name: name,
                    minutesLow: minutes, minutesHigh: minutes, intensity: 2,
                    steps: [], guidance: .countdown)
    }
}

// MARK: - Guidance

public enum GuidanceType: String, Codable, Sendable {
    case breathingSquare
    case repCounter
    case stepCards
    case countdown
    case poseSequence
    case intervalTimer
    case setsReps
    case lunchTimer
}

/// The four-count rhythm of a breathing exercise. Seconds per phase.
public struct BreathPattern: Codable, Hashable, Sendable {
    public var inhale: Int
    public var hold: Int
    public var exhale: Int
    public var holdAfterExhale: Int

    public init(inhale: Int = 4, hold: Int = 4, exhale: Int = 4,
                holdAfterExhale: Int = 4) {
        self.inhale = max(1, inhale)
        self.hold = max(1, hold)
        self.exhale = max(1, exhale)
        self.holdAfterExhale = max(1, holdAfterExhale)
    }

    public static let box = BreathPattern()

    public var cycle: Int { inhale + hold + exhale + holdAfterExhale }

    public var phases: [(name: String, seconds: Int)] {
        [("Breathe in", inhale), ("Hold", hold), ("Breathe out", exhale), ("Hold", holdAfterExhale)]
    }
}

/// Where one instant of a breathing cycle sits: which phase, how much of it is
/// left, and how far around the square the dot has travelled. Every phase owns
/// exactly one quarter of the path, so uneven rhythms still turn the corner
/// when the phase changes instead of switching halfway along a side.
public struct BreathMoment: Equatable, Sendable {
    public var phaseIndex: Int
    public var phaseName: String
    public var secondsLeft: Int
    /// 0 at the top-left corner, 1 back at the top-left after one full cycle.
    public var progress: Double

    public init(elapsed: TimeInterval, pattern: BreathPattern) {
        let phases = pattern.phases
        let cycleLength = Double(max(1, pattern.cycle))
        let position = max(0, elapsed).truncatingRemainder(dividingBy: cycleLength)

        var index = phases.count - 1
        var phaseStart = 0.0
        for (candidate, phase) in phases.enumerated() {
            let phaseEnd = phaseStart + Double(max(1, phase.seconds))
            if position < phaseEnd {
                index = candidate
                break
            }
            phaseStart = phaseEnd
        }
        let duration = Double(max(1, phases[index].seconds))
        let within = max(0, min(duration, position - phaseStart))

        self.phaseIndex = index
        self.phaseName = phases[index].name
        self.secondsLeft = max(1, Int(ceil(duration - within)))
        self.progress = (Double(index) + within / duration) / Double(phases.count)
    }
}

/// Work/rest rounds for an interval exercise.
public struct IntervalPattern: Codable, Hashable, Sendable {
    public var work: Int
    public var rest: Int
    public var rounds: Int

    public init(work: Int = 40, rest: Int = 20, rounds: Int = 5) {
        self.work = max(1, work)
        self.rest = max(1, rest)
        self.rounds = max(1, rounds)
    }

    public static let balance = IntervalPattern()

    public var cycle: Int { work + rest }
}

/// One exercise, with optional user adjustments still to be applied. A `nil`
/// field in a customization means "keep the library default".
public struct ExerciseCustomization: Codable, Equatable, Sendable {
    public var minutesLow: Int?
    public var minutesHigh: Int?
    public var targetReps: Int?
    public var inhaleSeconds: Int?
    public var holdSeconds: Int?
    public var exhaleSeconds: Int?
    public var holdAfterExhaleSeconds: Int?
    public var intervalWorkSeconds: Int?
    public var intervalRestSeconds: Int?
    public var intervalRounds: Int?
    public var sets: Int?
    public var restSeconds: Int?

    public init() {}

    public var isEmpty: Bool {
        [minutesLow, minutesHigh, targetReps, inhaleSeconds, holdSeconds, exhaleSeconds,
         holdAfterExhaleSeconds, intervalWorkSeconds, intervalRestSeconds, intervalRounds,
         sets, restSeconds].allSatisfy { $0 == nil }
    }
}

public struct ExerciseDef: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: BreakKind
    public var name: String
    public var equipment: EquipmentKind?
    public var minutesLow: Int
    public var minutesHigh: Int
    public var intensity: Int          // 1 = light, 2 = moderate, 3 = stronger
    public var steps: [String]
    public var guidance: GuidanceType
    /// Used by the rep counter and grip sessions.
    public var targetReps: Int?
    /// Used by the breathing square.
    public var breath: BreathPattern?
    /// Used by the interval timer.
    public var interval: IntervalPattern?
    /// Used by grip sets.
    public var sets: Int?
    public var restSeconds: Int?

    public init(id: String, kind: BreakKind, name: String, equipment: EquipmentKind? = nil,
                minutesLow: Int, minutesHigh: Int, intensity: Int, steps: [String],
                guidance: GuidanceType, targetReps: Int? = nil,
                breath: BreathPattern? = nil, interval: IntervalPattern? = nil,
                sets: Int? = nil, restSeconds: Int? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.equipment = equipment
        self.minutesLow = minutesLow
        self.minutesHigh = minutesHigh
        self.intensity = intensity
        self.steps = steps
        self.guidance = guidance
        self.targetReps = targetReps
        self.breath = breath
        self.interval = interval
        self.sets = sets
        self.restSeconds = restSeconds
    }

    public func minutes(for gapMinutes: Int) -> Int {
        min(minutesHigh, max(minutesLow, min(gapMinutes, minutesHigh)))
    }

    /// Standing, walking and lunch are blocks of time; everything else is a
    /// short break. The picker separates them so the meeting case comes first.
    public var isBlock: Bool {
        guidance == .countdown || guidance == .lunchTimer
    }

    /// Lengths offered when this activity is started by hand. Blocks step in
    /// quarter hours so a meeting-length block is one click away; shorter
    /// breaks offer their own range plus a little extra.
    public var durationPresets: [Int] {
        let low = max(1, minutesLow)
        let high = max(low, minutesHigh)
        if isBlock {
            return Array(Set([15, 30, 45, 60, 90, low, high])).sorted()
        }
        // Keep the menu short even if an override set a huge range; the
        // custom-minutes sheet covers anything unusual.
        let ceiling = max(low, min(max(high, low + 3), 10))
        return Array(Set([high] + Array(low...ceiling))).sorted()
    }

    /// The break's kind for built-in exercises, the user's own name for custom ones.
    public var displayTitle: String { kind == .custom ? name : kind.title }

    /// Returns a copy with the user's adjustments applied. Values are clamped
    /// so the session can never be zero-length or run backwards.
    public func customized(by customization: ExerciseCustomization?) -> ExerciseDef {
        guard let customization, !customization.isEmpty else { return self }
        var exercise = self
        if let low = customization.minutesLow { exercise.minutesLow = max(1, low) }
        if let high = customization.minutesHigh { exercise.minutesHigh = max(1, high) }
        if exercise.minutesHigh < exercise.minutesLow {
            swap(&exercise.minutesLow, &exercise.minutesHigh)
        }
        if let reps = customization.targetReps { exercise.targetReps = max(1, reps) }
        if let breath = exercise.breath {
            var tuned = breath
            if let seconds = customization.inhaleSeconds { tuned.inhale = max(1, seconds) }
            if let seconds = customization.holdSeconds { tuned.hold = max(1, seconds) }
            if let seconds = customization.exhaleSeconds { tuned.exhale = max(1, seconds) }
            if let seconds = customization.holdAfterExhaleSeconds {
                tuned.holdAfterExhale = max(1, seconds)
            }
            exercise.breath = tuned
        }
        if let interval = exercise.interval {
            var tuned = interval
            if let seconds = customization.intervalWorkSeconds { tuned.work = max(1, seconds) }
            if let seconds = customization.intervalRestSeconds { tuned.rest = max(1, seconds) }
            if let rounds = customization.intervalRounds { tuned.rounds = max(1, rounds) }
            exercise.interval = tuned
        }
        if let sets = customization.sets { exercise.sets = max(1, sets) }
        if let seconds = customization.restSeconds { exercise.restSeconds = max(0, seconds) }
        return exercise
    }
}

/// The exercise library is data, not code: edit this list to add exercises.
public enum ExerciseLibrary {
    public static let all: [ExerciseDef] = [
        ExerciseDef(id: "breathing-box", kind: .boxBreathing, name: "Box breathing",
                    minutesLow: 2, minutesHigh: 4, intensity: 1,
                    steps: ["Inhale 4", "Hold 4", "Exhale 4", "Hold 4"],
                    guidance: .breathingSquare, breath: .box),
        ExerciseDef(id: "squats-10", kind: .squats, name: "Squats",
                    minutesLow: 2, minutesHigh: 2, intensity: 3,
                    steps: ["Feet shoulder-width", "Sit back, chest up", "Two seconds up", "Ten slow reps"],
                    guidance: .repCounter, targetReps: 10),
        ExerciseDef(id: "stretch-neck-shoulders", kind: .standUpStretch, name: "Neck and shoulder release",
                    minutesLow: 2, minutesHigh: 2, intensity: 1,
                    steps: ["Stand tall, shoulders down", "Ear to shoulder, 20 s each side", "Roll shoulders back, 10 times", "Open the chest, 20 s"],
                    guidance: .stepCards),
        ExerciseDef(id: "stretch-hip-flexor", kind: .standUpStretch, name: "Hip flexor stretch",
                    minutesLow: 2, minutesHigh: 3, intensity: 1,
                    steps: ["Step one foot forward", "Tuck the back hip", "Reach the arm up, 30 s", "Switch sides"],
                    guidance: .stepCards),
        ExerciseDef(id: "standing-block", kind: .standingBlock, name: "Standing block",
                    equipment: .standingDesk, minutesLow: 30, minutesHigh: 30, intensity: 1,
                    steps: ["Desk to standing height", "Sit down cue at the end", "Keep moving your weight"],
                    guidance: .countdown),
        ExerciseDef(id: "walking-pad", kind: .walkingPad, name: "Walking pad",
                    equipment: .walkingPad, minutesLow: 15, minutesHigh: 30, intensity: 2,
                    steps: ["Start slow, 2 km/h", "Build to an easy pace", "Confirm at the end"],
                    guidance: .countdown),
        ExerciseDef(id: "mat-mobility", kind: .matMobility, name: "Mat mobility",
                    equipment: .pranaMat, minutesLow: 5, minutesHigh: 10, intensity: 2,
                    steps: ["Cat–cow, 8 breaths", "Child's pose, 45 s", "Thread the needle, 30 s each side", "Figure four, 40 s each side", "Hamstring reach, 30 s each side"],
                    guidance: .poseSequence),
        ExerciseDef(id: "mat-hips", kind: .matMobility, name: "Hips and low back",
                    equipment: .pranaMat, minutesLow: 5, minutesHigh: 8, intensity: 2,
                    steps: ["90/90 hip switch, 8 each side", "Glute bridge, 10 reps", "Supine twist, 45 s each side", "Knees to chest, 45 s"],
                    guidance: .poseSequence),
        ExerciseDef(id: "balance-intervals", kind: .balanceBoard, name: "Balance board intervals",
                    equipment: .balanceBoard, minutesLow: 5, minutesHigh: 5, intensity: 2,
                    steps: ["40 s rock, 20 s rest", "Five rounds", "Keep knees soft"],
                    guidance: .intervalTimer, interval: .balance),
        ExerciseDef(id: "grips-sets", kind: .gripSets, name: "Grip sets",
                    equipment: .handGrips, minutesLow: 2, minutesHigh: 3, intensity: 3,
                    steps: ["10 reps per hand", "Rest 30 s", "Three sets"],
                    guidance: .setsReps, targetReps: 10, sets: 3, restSeconds: 30),
        ExerciseDef(id: "lunch-away", kind: .lunch, name: "Lunch away from desk",
                    minutesLow: 30, minutesHigh: 45, intensity: 1,
                    steps: ["Leave the Mac", "Eat away from the screen", "Come back after 30 min"],
                    guidance: .lunchTimer),
    ]

    public static func forKind(_ kind: BreakKind) -> [ExerciseDef] {
        all.filter { $0.kind == kind }
    }

    /// The same exercises with the user's per-exercise adjustments applied.
    public static func forKind(_ kind: BreakKind, settings: AppSettings) -> [ExerciseDef] {
        forKind(kind).map { settings.resolved($0) }
    }

    public static func find(_ id: String) -> ExerciseDef? {
        all.first { $0.id == id }
    }

    /// Built-in exercises plus one per piece of equipment the user added.
    public static func everything(settings: AppSettings) -> [ExerciseDef] {
        all + settings.customEquipment.map(\.exercise)
    }

    public static func find(_ id: String, settings: AppSettings) -> ExerciseDef? {
        everything(settings: settings).first { $0.id == id }
    }

    /// What the engine may suggest: nothing disabled, nothing that needs
    /// equipment the user does not have or has switched off.
    public static func available(settings: AppSettings) -> [ExerciseDef] {
        let enabled = Set(settings.equipment.filter(\.enabled).map(\.id))
        let disabledExercises = Set(settings.disabledExerciseIDs)
        let builtIn = all.filter { ex in
            if disabledExercises.contains(ex.id) { return false }
            if let eq = ex.equipment, !enabled.contains(eq) { return false }
            return true
        }
        let custom = settings.customEquipment
            .filter { $0.enabled && !disabledExercises.contains($0.exerciseID) }
            .map(\.exercise)
        return (builtIn + custom).map { settings.resolved($0) }
    }
}

// MARK: - Calendar

public struct CalendarEvent: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var isBusy: Bool
    public var isDeclined: Bool
    public var attendeeCount: Int?
    /// Attendees other than you. Optional so snapshots written before the
    /// meeting analysis still decode.
    public var otherAttendeeCount: Int?
    /// Your EventKit participant status, when the calendar exposes it.
    public var myResponse: MeetingResponse?
    public var isCancelled: Bool?
    public var isRecurring: Bool
    public var calendarID: String
    public var calendarTitle: String

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false,
                isBusy: Bool = true, isDeclined: Bool = false, attendeeCount: Int? = nil,
                otherAttendeeCount: Int? = nil, myResponse: MeetingResponse? = nil,
                isCancelled: Bool? = nil,
                isRecurring: Bool = false, calendarID: String = "", calendarTitle: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.isBusy = isBusy
        self.isDeclined = isDeclined
        self.attendeeCount = attendeeCount
        self.otherAttendeeCount = otherAttendeeCount
        self.myResponse = myResponse
        self.isCancelled = isCancelled
        self.isRecurring = isRecurring
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
    }

    /// Events that actually block a break.
    public var blocksTime: Bool { !isAllDay && isBusy && !isDeclined }

    public var minutes: Int { TimeRange.minutesBetween(start, end) }
    public var range: TimeRange { TimeRange(start: start, end: end) }

    public func isActive(at date: Date) -> Bool { blocksTime && date >= start && date < end }
}

// MARK: - Work day and break records

public enum DayEdgeSource: String, Codable, Sendable {
    case auto, manual
}

public struct DayTargets: Codable, Hashable, Sendable {
    public var standingMinutes: Int
    public var breaks: Int
    public var breathing: Int
    public var lunchMinutes: Int
    public var reflection: Int

    public init(standingMinutes: Int = 120, breaks: Int = 6, breathing: Int = 2,
                lunchMinutes: Int = 30, reflection: Int = 1) {
        self.standingMinutes = standingMinutes
        self.breaks = breaks
        self.breathing = breathing
        self.lunchMinutes = lunchMinutes
        self.reflection = reflection
    }
}

public struct WorkDay: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var start: Date?
    public var end: Date?
    public var startSource: DayEdgeSource?
    public var endSource: DayEdgeSource?
    public var isOff: Bool
    public var targets: DayTargets

    // Live counters, updated by the app while the day runs.
    public var seatedMinutes: Int
    public var seatedSince: Date?
    public var longestSeatedMinutes: Int
    public var standingMinutes: Int
    public var walkingMinutes: Int
    /// Standing credit earned by being away from the Mac, kept separate so
    /// `BreakAccount.rebuild` does not discard it.
    public var idleStandingMinutes: Int?
    public var lunchMinutes: Int
    public var meetingMinutes: Int
    public var longestBackToBackMinutes: Int
    public var lunchSkipped: Bool

    // Break engine runtime, persisted so a restart does not reset the day.
    public var nextBreakDue: Date?
    public var escalationStep: Int
    public var snoozeCount: Int
    public var snoozedUntil: Date?
    public var suggestedExerciseID: String?
    public var lastBreakKind: BreakKind?
    public var lastBreakEnd: Date?
    public var longBlockHandledAt: Date?
    public var windDownPromptedAt: Date?
    public var wrapUpPromptedAt: Date?
    public var focusUntil: Date?
    /// The length chosen for the current focus block, so the picker can show
    /// which option is active instead of guessing from the clock.
    public var focusMinutes: Int?
    /// Set when the user chooses to keep working past the configured end.
    public var extendedUntil: Date?
    /// The exercise of the last finished break, so the next pick can differ.
    public var lastExerciseID: String?

    public init(dayKey: String, date: Date, targets: DayTargets = DayTargets()) {
        self.id = "day-" + dayKey
        self.dayKey = dayKey
        self.start = nil
        self.end = nil
        self.startSource = nil
        self.endSource = nil
        self.isOff = false
        self.targets = targets
        self.seatedMinutes = 0
        self.seatedSince = nil
        self.longestSeatedMinutes = 0
        self.standingMinutes = 0
        self.walkingMinutes = 0
        self.idleStandingMinutes = nil
        self.lunchMinutes = 0
        self.meetingMinutes = 0
        self.longestBackToBackMinutes = 0
        self.lunchSkipped = false
        self.nextBreakDue = nil
        self.escalationStep = 0
        self.snoozeCount = 0
        self.snoozedUntil = nil
        self.suggestedExerciseID = nil
        self.lastBreakKind = nil
        self.lastBreakEnd = nil
        self.longBlockHandledAt = nil
        self.windDownPromptedAt = nil
        self.wrapUpPromptedAt = nil
        self.focusUntil = nil
        self.focusMinutes = nil
        self.extendedUntil = nil
        self.lastExerciseID = nil
        _ = date
    }

    public var isRunning: Bool { start != nil && end == nil }
    public var isFinished: Bool { end != nil }

    /// True when the day carries anything beyond an untouched record with its
    /// targets. Deleting the last activity can leave such a record behind, and
    /// it must not make the day look worked.
    public var hasRecordedContent: Bool {
        var blank = WorkDay(dayKey: dayKey, date: Date(timeIntervalSince1970: 0))
        blank.targets = targets
        return self != blank
    }
}

public enum BreakOutcome: String, Codable, Sendable {
    case planned, done, skipped, snoozed
}

public enum SkipReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case busy = "Busy"
    case notFeelingIt = "Not feeling it"
    case alreadyMoved = "Already moved"
    case ateAtDesk = "Ate at desk"
    case unconfirmed = "Not confirmed"

    public var id: String { rawValue }

    /// Reasons offered in the skip menu. Lunch and expiry have their own paths.
    public static var offered: [SkipReason] {
        [.busy, .notFeelingIt, .alreadyMoved]
    }
}

public enum VerifiedBy: String, Codable, Sendable {
    case auto, confirm, honor
}

public struct BreakEvent: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var exerciseID: String
    public var kind: BreakKind
    public var plannedAt: Date
    public var escalationStep: Int
    public var startedAt: Date?
    public var endedAt: Date?
    public var outcome: BreakOutcome
    public var skipReason: SkipReason?
    public var verifiedBy: VerifiedBy?
    public var minutes: Int
    public var needsConfirmation: Bool
    /// The calendar event a standing or walking suggestion came from, if any.
    public var sourceEventID: String?
    /// Time spent paused inside the session. Never part of the credited window.
    public var pausedSeconds: TimeInterval?
    /// True when the user added this session by hand after the fact.
    public var isManual: Bool
    /// The activity's name when the kind alone does not say it (custom equipment).
    public var title: String?
    /// Set for custom activities: whether the minutes count in full as moved time.
    public var countsAsStanding: Bool?

    public init(id: String = IDGen.make("break"), dayKey: String, exerciseID: String,
                kind: BreakKind, plannedAt: Date, escalationStep: Int = 0,
                startedAt: Date? = nil, endedAt: Date? = nil, outcome: BreakOutcome = .planned,
                skipReason: SkipReason? = nil, verifiedBy: VerifiedBy? = nil,
                minutes: Int = 0, needsConfirmation: Bool = false,
                sourceEventID: String? = nil, pausedSeconds: TimeInterval? = nil,
                isManual: Bool = false, title: String? = nil,
                countsAsStanding: Bool? = nil) {
        self.title = title
        self.countsAsStanding = countsAsStanding
        self.id = id
        self.dayKey = dayKey
        self.exerciseID = exerciseID
        self.kind = kind
        self.plannedAt = plannedAt
        self.escalationStep = escalationStep
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.outcome = outcome
        self.skipReason = skipReason
        self.verifiedBy = verifiedBy
        self.minutes = minutes
        self.needsConfirmation = needsConfirmation
        self.sourceEventID = sourceEventID
        self.pausedSeconds = pausedSeconds
        self.isManual = isManual
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        dayKey = try c.decode(String.self, forKey: .dayKey)
        exerciseID = try c.decode(String.self, forKey: .exerciseID)
        plannedAt = try c.decode(Date.self, forKey: .plannedAt)
        // Fields added after the first release must not make an older activity
        // undecodable: losing the whole record would also lose its minutes.
        kind = (try? c.decode(BreakKind.self, forKey: .kind)) ?? .standUpStretch
        escalationStep = (try? c.decode(Int.self, forKey: .escalationStep)) ?? 0
        startedAt = try? c.decode(Date.self, forKey: .startedAt)
        endedAt = try? c.decode(Date.self, forKey: .endedAt)
        outcome = (try? c.decode(BreakOutcome.self, forKey: .outcome)) ?? .planned
        skipReason = try? c.decode(SkipReason.self, forKey: .skipReason)
        verifiedBy = try? c.decode(VerifiedBy.self, forKey: .verifiedBy)
        minutes = (try? c.decode(Int.self, forKey: .minutes)) ?? 0
        needsConfirmation = (try? c.decode(Bool.self, forKey: .needsConfirmation)) ?? false
        sourceEventID = try? c.decode(String.self, forKey: .sourceEventID)
        pausedSeconds = try? c.decode(TimeInterval.self, forKey: .pausedSeconds)
        isManual = (try? c.decode(Bool.self, forKey: .isManual)) ?? false
        title = try? c.decode(String.self, forKey: .title)
        countsAsStanding = try? c.decode(Bool.self, forKey: .countsAsStanding)
    }

    public var isDone: Bool { outcome == .done }

    /// What to call this activity in lists.
    public var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return kind.title
    }

    /// A session whose timer ran out still needs the user's end confirmation.
    public var awaitsConfirmation: Bool {
        outcome == .planned && needsConfirmation && startedAt != nil && endedAt != nil
    }

    public var confirmationMinutes: Int {
        guard let startedAt, let endedAt else { return minutes }
        return SessionTiming.confirmedMinutes(startedAt: startedAt, endedAt: endedAt,
                                              pausedSeconds: pausedSeconds ?? 0)
    }

    public func confirmationPrompt() -> String {
        guard let endedAt else { return "Did you finish this?" }
        return kind.confirmationPrompt(at: endedAt)
    }
}

extension BreakKind {
    /// Copy used by the end-confirmation card, notification and menu bar.
    public func confirmationPrompt(at date: Date) -> String {
        let time = Fmt.time.string(from: date)
        switch self {
        case .standingBlock: return "Were you standing until \(time)?"
        case .walkingPad: return "Were you walking until \(time)?"
        case .lunch: return "Were you away until \(time)?"
        default: return "Did you finish the \(shortTitle.lowercased())?"
        }
    }
}

/// Single place where confirmed minutes reach a day's counters.
public enum BreakAccount {
    /// Add the confirmed window to the day. Standing and walking share one
    /// moving bucket; walking is never added on top of it.
    public static func credit(minutes: Int, kind: BreakKind,
                              countsAsStanding: Bool? = nil,
                              to day: inout WorkDay) {
        guard minutes > 0 else { return }
        switch kind {
        case .standingBlock, .walkingPad, .balanceBoard:
            day.standingMinutes += minutes
        case .lunch:
            day.lunchMinutes += minutes
        case .custom:
            day.standingMinutes += countsAsStanding == true ? minutes : max(1, minutes / 2)
        case .boxBreathing, .squats, .standUpStretch, .matMobility, .gripSets:
            day.standingMinutes += max(1, minutes / 2)
        }
    }

    /// Remove a previously credited entry, e.g. when the user deletes a
    /// mistaken manual session. Counters never go below zero.
    public static func revert(minutes: Int, kind: BreakKind,
                              countsAsStanding: Bool? = nil,
                              from day: inout WorkDay) {
        guard minutes > 0 else { return }
        switch kind {
        case .standingBlock, .walkingPad, .balanceBoard:
            day.standingMinutes = max(0, day.standingMinutes - minutes)
        case .lunch:
            day.lunchMinutes = max(0, day.lunchMinutes - minutes)
        case .custom:
            let credited = countsAsStanding == true ? minutes : max(1, minutes / 2)
            day.standingMinutes = max(0, day.standingMinutes - credited)
        case .boxBreathing, .squats, .standUpStretch, .matMobility, .gripSets:
            day.standingMinutes = max(0, day.standingMinutes - max(1, minutes / 2))
        }
    }

    /// Re-derive a day's totals from its finished activities. Used after an
    /// activity is added, edited or removed so the counters always agree with
    /// the list, and so nothing can be credited twice.
    public static func rebuild(day: inout WorkDay, breaks: [BreakEvent]) {
        var standing = day.idleStandingMinutes ?? 0
        var lunch = 0
        for item in breaks where item.outcome == .done && item.minutes > 0 {
            let minutes = max(0, item.minutes)
            switch item.kind {
            case .standingBlock, .walkingPad, .balanceBoard:
                standing += minutes
            case .lunch:
                lunch += minutes
            case .custom:
                standing += item.countsAsStanding == true ? minutes : max(1, minutes / 2)
            case .boxBreathing, .squats, .standUpStretch, .matMobility, .gripSets:
                standing += max(1, minutes / 2)
            }
        }
        day.standingMinutes = standing
        // Walking is part of the same bucket; the legacy field stays at zero.
        day.walkingMinutes = 0
        day.lunchMinutes = lunch
        // "Ate at desk" is a skip, so it is derived from the list too.
        // Deleting or undoing that activity must bring the lunch prompt back.
        day.lunchSkipped = breaks.contains {
            $0.kind == .lunch && $0.outcome == .skipped && $0.skipReason == .ateAtDesk
        }
    }
}

// MARK: - Health

public struct HealthSample: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var at: Date
    public var stress: Int?
    public var bodyBattery: Int?
    public var steps: Int?
    public var heartRate: Int?

    public init(id: String = IDGen.make("hs"), at: Date, stress: Int? = nil,
                bodyBattery: Int? = nil, steps: Int? = nil, heartRate: Int? = nil) {
        self.id = id
        self.at = at
        self.stress = stress
        self.bodyBattery = bodyBattery
        self.steps = steps
        self.heartRate = heartRate
    }
}

public struct DailyHealth: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dayKey: String
    public var sleepScore: Int?
    public var sleepMinutes: Int?
    public var hrvStatus: String?
    public var bodyBatteryWake: Int?
    public var restingHeartRate: Int?
    public var stressAverage: Int?
    public var bodyBatteryEnd: Int?
    /// The day's total, not one interval's count.
    public var steps: Int?

    public init(id: String = IDGen.make("dh"), dayKey: String, sleepScore: Int? = nil,
                sleepMinutes: Int? = nil, hrvStatus: String? = nil,
                bodyBatteryWake: Int? = nil, restingHeartRate: Int? = nil,
                stressAverage: Int? = nil, bodyBatteryEnd: Int? = nil,
                steps: Int? = nil) {
        self.id = id
        self.dayKey = dayKey
        self.sleepScore = sleepScore
        self.sleepMinutes = sleepMinutes
        self.hrvStatus = hrvStatus
        self.bodyBatteryWake = bodyBatteryWake
        self.restingHeartRate = restingHeartRate
        self.stressAverage = stressAverage
        self.bodyBatteryEnd = bodyBatteryEnd
        self.steps = steps
    }
}

public struct HealthSnapshot: Codable, Equatable, Sendable {
    public var stress: Int?
    public var bodyBattery: Int?
    public var steps: Int?
    public var heartRate: Int?
    public var sleepScore: Int?
    public var sleepMinutes: Int?
    public var hrvStatus: String?
    public var bodyBatteryWake: Int?
    public var lastSyncedAt: Date?
    public var lastDeviceSync: String?
    public var warnings: [String]
    public var isOffline: Bool

    public init(stress: Int? = nil, bodyBattery: Int? = nil, steps: Int? = nil,
                heartRate: Int? = nil, sleepScore: Int? = nil, sleepMinutes: Int? = nil,
                hrvStatus: String? = nil, bodyBatteryWake: Int? = nil,
                lastSyncedAt: Date? = nil, lastDeviceSync: String? = nil,
                warnings: [String] = [], isOffline: Bool = true) {
        self.stress = stress
        self.bodyBattery = bodyBattery
        self.steps = steps
        self.heartRate = heartRate
        self.sleepScore = sleepScore
        self.sleepMinutes = sleepMinutes
        self.hrvStatus = hrvStatus
        self.bodyBatteryWake = bodyBatteryWake
        self.lastSyncedAt = lastSyncedAt
        self.lastDeviceSync = lastDeviceSync
        self.warnings = warnings
        self.isOffline = isOffline
    }
}

// MARK: - Mood

public enum MoodQuadrant: String, Codable, CaseIterable, Identifiable, Sendable {
    case tenseWired = "tense"
    case energizedFocused = "energized"
    case drainedFlat = "drained"
    case calmContent = "calm"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .tenseWired: return "Tense · wired"
        case .energizedFocused: return "Energized · focused"
        case .drainedFlat: return "Drained · flat"
        case .calmContent: return "Calm · content"
        }
    }

    public var shortName: String {
        switch self {
        case .tenseWired: return "Tense"
        case .energizedFocused: return "Energized"
        case .drainedFlat: return "Drained"
        case .calmContent: return "Calm"
        }
    }

    public var words: [String] {
        switch self {
        case .tenseWired: return ["Tense", "Wired", "Anxious", "Irritated", "Frustrated", "Overwhelmed"]
        case .energizedFocused: return ["Focused", "Upbeat", "Sharp", "Motivated", "Driven", "Engaged"]
        case .drainedFlat: return ["Drained", "Flat", "Foggy", "Weary", "Sluggish", "Detached"]
        case .calmContent: return ["Calm", "Content", "Steady", "Settled", "Relaxed", "At ease"]
        }
    }

    public static func quadrant(energy: Int, mood: Int) -> MoodQuadrant {
        switch (energy >= 3, mood >= 3) {
        case (true, true): return .energizedFocused
        case (true, false): return .tenseWired
        case (false, true): return .calmContent
        case (false, false): return .drainedFlat
        }
    }

    /// Closeness to a corner of the grid, 1...2.5. Used to fade heat-map cells.
    public static func intensity(energy: Int, mood: Int) -> Double {
        abs(Double(energy) - 2.5) + abs(Double(mood) - 2.5)
    }
}

public enum CheckInSource: String, Codable, Sendable {
    case morning, afterLunch, reflection, manual
}

public struct CheckIn: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var at: Date
    public var energy: Int
    public var mood: Int
    public var quadrant: MoodQuadrant
    public var word: String
    public var note: String
    public var source: CheckInSource

    public init(id: String = IDGen.make("checkin"), at: Date, energy: Int, mood: Int,
                word: String, note: String = "", source: CheckInSource) {
        self.id = id
        self.at = at
        self.energy = max(1, min(4, energy))
        self.mood = max(1, min(4, mood))
        self.quadrant = MoodQuadrant.quadrant(energy: self.energy, mood: self.mood)
        self.word = word
        self.note = note
        self.source = source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        at = try c.decode(Date.self, forKey: .at)
        energy = max(1, min(4, try c.decode(Int.self, forKey: .energy)))
        mood = max(1, min(4, try c.decode(Int.self, forKey: .mood)))
        quadrant = MoodQuadrant.quadrant(energy: energy, mood: mood)
        word = (try? c.decode(String.self, forKey: .word)) ?? ""
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        source = (try? c.decode(CheckInSource.self, forKey: .source)) ?? .morning
    }
}

// MARK: - Journal

public enum JournalKind: String, Codable, Sendable {
    case free, reflection
}

public struct PromptAnswer: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var prompt: String
    public var answer: String

    public init(id: String = IDGen.make("answer"), prompt: String, answer: String) {
        self.id = id
        self.prompt = prompt
        self.answer = answer
    }
}

/// A snapshot of the day around a journal entry, captured at write time.
public struct EntryContext: Codable, Hashable, Sendable {
    public var stress: Int?
    public var bodyBattery: Int?
    public var breaksToday: Int
    public var standingMinutes: Int
    public var meetingHours: Double
    public var lastMeetingTitle: String?
    public var lastMeetingMinutes: Int?
    public var nextMeetingTitle: String?
    public var nextMeetingMinutes: Int?
    public var note: String?

    public init(stress: Int? = nil, bodyBattery: Int? = nil, breaksToday: Int = 0,
                standingMinutes: Int = 0, meetingHours: Double = 0,
                lastMeetingTitle: String? = nil, lastMeetingMinutes: Int? = nil,
                nextMeetingTitle: String? = nil, nextMeetingMinutes: Int? = nil,
                note: String? = nil) {
        self.stress = stress
        self.bodyBattery = bodyBattery
        self.breaksToday = breaksToday
        self.standingMinutes = standingMinutes
        self.meetingHours = meetingHours
        self.lastMeetingTitle = lastMeetingTitle
        self.lastMeetingMinutes = lastMeetingMinutes
        self.nextMeetingTitle = nextMeetingTitle
        self.nextMeetingMinutes = nextMeetingMinutes
        self.note = note
    }
}

public struct JournalEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var at: Date
    public var kind: JournalKind
    public var text: String
    public var promptAnswers: [PromptAnswer]
    public var checkInID: String?
    public var context: EntryContext
    public var tags: [String]

    public init(id: String = IDGen.make("entry"), at: Date, kind: JournalKind, text: String,
                promptAnswers: [PromptAnswer] = [], checkInID: String? = nil,
                context: EntryContext = EntryContext(), tags: [String] = []) {
        self.id = id
        self.at = at
        self.kind = kind
        self.text = text
        self.promptAnswers = promptAnswers
        self.checkInID = checkInID
        self.context = context
        self.tags = tags
    }
}

// MARK: - Insights

public struct Insight: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var periodStart: Date
    public var periodEnd: Date
    public var periodLabel: String
    public var provider: String
    public var model: String
    public var observations: [String]
    public var suggestions: [String]
    public var basedOnDays: [String]
    public var question: String?
    public var createdAt: Date

    public init(id: String = IDGen.make("insight"), periodStart: Date, periodEnd: Date,
                periodLabel: String, provider: String, model: String,
                observations: [String], suggestions: [String],
                basedOnDays: [String], question: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.periodLabel = periodLabel
        self.provider = provider
        self.model = model
        self.observations = observations
        self.suggestions = suggestions
        self.basedOnDays = basedOnDays
        self.question = question
        self.createdAt = createdAt
    }
}

// MARK: - Standing-call rules

public enum StandingRuleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case minimumLength
    case titleContains
    case attendeeCount
    case recurring

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .minimumLength: return "Minimum length"
        case .titleContains: return "Title contains"
        case .attendeeCount: return "Attendee count"
        case .recurring: return "Recurring events"
        }
    }
}

public enum StandingTarget: String, Codable, CaseIterable, Sendable {
    case desk, pad, either

    public var title: String {
        switch self {
        case .desk: return "Standing desk"
        case .pad: return "Walking pad"
        case .either: return "Either"
        }
    }
}

public struct StandingRule: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: StandingRuleKind
    public var isExclude: Bool
    public var enabled: Bool
    public var textValue: String
    public var numberValue: Int
    public var target: StandingTarget

    public init(id: String = IDGen.make("rule"), kind: StandingRuleKind, isExclude: Bool = false,
                enabled: Bool = true, textValue: String = "", numberValue: Int = 0,
                target: StandingTarget = .either) {
        self.id = id
        self.kind = kind
        self.isExclude = isExclude
        self.enabled = enabled
        self.textValue = textValue
        self.numberValue = numberValue
        self.target = target
    }

    public var summary: String {
        switch kind {
        case .minimumLength: return "\(numberValue) min or longer"
        case .titleContains: return textValue
        case .attendeeCount: return "\(numberValue) or more people"
        case .recurring: return "Only recurring meetings"
        }
    }

    public func matches(_ event: CalendarEvent) -> Bool {
        guard enabled else { return false }
        switch kind {
        case .minimumLength:
            return event.minutes >= numberValue
        case .titleContains:
            let needles = textValue.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces).lowercased()
            }.filter { !$0.isEmpty }
            let hay = event.title.lowercased()
            return needles.contains { hay.contains($0) }
        case .attendeeCount:
            return (event.attendeeCount ?? 0) >= numberValue
        case .recurring:
            return event.isRecurring
        }
    }

    public static var defaults: [StandingRule] {
        [
            StandingRule(kind: .titleContains, textValue: "standup, 1:1, sync", target: .pad),
            StandingRule(kind: .attendeeCount, numberValue: 6, target: .desk),
            StandingRule(kind: .minimumLength, enabled: false, numberValue: 30, target: .either),
            StandingRule(kind: .recurring, enabled: false, target: .either),
            StandingRule(kind: .titleContains, isExclude: true, textValue: "workshop, design review", target: .either),
        ]
    }
}

// MARK: - Plans

public enum PlanItemKind: String, Codable, Sendable {
    case meeting, breakOpportunity, lunch, standingSuggestion, windDown
}

public struct PlanItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: PlanItemKind
    public var start: Date
    public var end: Date
    public var title: String
    public var detail: String
    public var chip: String
    public var chipStyle: String  // "plain", "warn", "calm", "accent"

    public init(id: String = IDGen.make("plan"), kind: PlanItemKind, start: Date, end: Date,
                title: String, detail: String = "", chip: String = "", chipStyle: String = "plain") {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.title = title
        self.detail = detail
        self.chip = chip
        self.chipStyle = chipStyle
    }
}

public struct StandingSuggestion: Identifiable, Hashable, Sendable {
    public var id: String
    public var event: CalendarEvent
    public var target: StandingTarget
    public var rule: StandingRule
    /// How early the call is surfaced before it starts.
    public var leadMinutes: Int

    public init(id: String = IDGen.make("suggest"), event: CalendarEvent, target: StandingTarget,
                rule: StandingRule, leadMinutes: Int = 10) {
        self.id = id
        self.event = event
        self.target = target
        self.rule = rule
        self.leadMinutes = leadMinutes
    }

    public var minutesBefore: Int { min(2, leadMinutes) }
    public var suggestAt: Date { event.start.adding(minutes: -minutesBefore) }

    public func isActive(at date: Date) -> Bool {
        date >= event.start && date < event.end
    }

    /// Minutes left in the event, rounded up, so "30 min left" at 08:15:30.
    public func minutesRemaining(at date: Date) -> Int {
        guard date < event.end else { return 0 }
        let from = max(date, event.start)
        let rounded = Int((event.end.timeIntervalSince(from) / 60).rounded(.up))
        return max(0, min(event.minutes, rounded))
    }
}

public struct DayPlan: Sendable {
    public var events: [CalendarEvent]
    public var workStart: Date
    public var workEnd: Date
    public var meetingMinutes: Int
    public var longestMeetingMinutes: Int
    public var longestBackToBackMinutes: Int
    public var freeGaps: [TimeRange]
    public var lunchWindow: TimeRange?
    public var lunchGap: TimeRange?
    public var standingSuggestions: [StandingSuggestion]
    public var timeline: [PlanItem]

    public var meetingHours: Double { Double(meetingMinutes) / 60.0 }

    public func gap(at date: Date) -> TimeRange? {
        freeGaps.first { $0.contains(date) }
    }

    public func nextGap(after date: Date) -> TimeRange? {
        freeGaps.filter { $0.start > date }.min { $0.start < $1.start }
    }

    public func currentMeeting(at date: Date) -> CalendarEvent? {
        events.first { $0.isActive(at: date) }
    }

    public func nextMeeting(after date: Date) -> CalendarEvent? {
        events.filter { $0.start > date }.min { $0.start < $1.start }
    }
}

// MARK: - App state

/// The session that was running when the process last saved. Persisted so a
/// quit or crash mid-break is recoverable instead of leaving an invisible
/// `.planned` activity behind.
public struct LiveSession: Codable, Equatable, Sendable {
    public var eventID: String
    public var exerciseID: String
    public var kind: BreakKind
    public var startedAt: Date
    public var endsAt: Date
    public var plannedAt: Date
    public var meetingTitle: String?
    public var isLunch: Bool
    public var pausedAt: Date?
    public var pausedSeconds: TimeInterval

    public init(eventID: String, exerciseID: String, kind: BreakKind,
                startedAt: Date, endsAt: Date, plannedAt: Date,
                meetingTitle: String? = nil, isLunch: Bool = false,
                pausedAt: Date? = nil, pausedSeconds: TimeInterval = 0) {
        self.eventID = eventID
        self.exerciseID = exerciseID
        self.kind = kind
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.plannedAt = plannedAt
        self.meetingTitle = meetingTitle
        self.isLunch = isLunch
        self.pausedAt = pausedAt
        self.pausedSeconds = pausedSeconds
    }
}

/// Decodes one element, returning `nil` instead of failing the whole array.
/// Used so a single unknown enum value or malformed date cannot erase a year
/// of records.
private struct LossyDecoded<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

public struct AppState: Codable, Sendable {
    public var version: Int
    public var settings: AppSettings
    public var days: [WorkDay]
    public var breaks: [BreakEvent]
    public var checkIns: [CheckIn]
    public var journal: [JournalEntry]
    public var insights: [Insight]
    public var healthDaily: [DailyHealth]
    public var healthSamples: [HealthSample]
    public var calendarSnapshots: [String: [CalendarEvent]]
    public var offDays: [String]
    /// Standing calls the user explicitly dismissed with "Not this one".
    public var dismissedStandingEventIDs: [String]
    /// Detected camera/mic calls, plus the one currently running.
    public var talkSessions: [TalkSession]
    public var activeTalkSession: TalkSession?
    /// A break that was still running when the app last saved.
    public var liveSession: LiveSession?
    /// Completed meeting weeks are frozen so later calendar edits cannot
    /// rewrite history.
    public var meetingWeeks: [String: MeetingWeekStats]
    public var meetingWarningNotifiedWeek: String?
    public var meetingHistoryBackfilledAt: Date?
    public var lastGarminSync: Date?
    public var lastDeviceSync: String?
    public var lastGarminWarnings: [String]
    public var lastWeeklyInsightAt: Date?
    public var lastWeeklyInsightWeek: String?
    public var lastBackupAt: Date?

    public init(settings: AppSettings = AppSettings()) {
        // 4: meeting analysis, detected calls and frozen weekly history.
        self.version = 4
        self.settings = settings
        self.days = []
        self.breaks = []
        self.checkIns = []
        self.journal = []
        self.insights = []
        self.healthDaily = []
        self.healthSamples = []
        self.calendarSnapshots = [:]
        self.offDays = []
        self.dismissedStandingEventIDs = []
        self.talkSessions = []
        self.activeTalkSession = nil
        self.liveSession = nil
        self.meetingWeeks = [:]
        self.meetingWarningNotifiedWeek = nil
        self.meetingHistoryBackfilledAt = nil
        self.lastGarminSync = nil
        self.lastDeviceSync = nil
        self.lastGarminWarnings = []
        self.lastWeeklyInsightAt = nil
        self.lastWeeklyInsightWeek = nil
        self.lastBackupAt = nil
    }

    private enum CodingKeys: String, CodingKey {
        case version, settings, days, breaks, checkIns, journal, insights
        case healthDaily, healthSamples, calendarSnapshots, offDays, dismissedStandingEventIDs
        case talkSessions, activeTalkSession, liveSession, meetingWeeks, meetingWarningNotifiedWeek
        case meetingHistoryBackfilledAt
        case lastGarminSync, lastDeviceSync, lastGarminWarnings
        case lastWeeklyInsightAt, lastWeeklyInsightWeek, lastBackupAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppState()
        version = (try? c.decode(Int.self, forKey: .version)) ?? d.version
        settings = (try? c.decode(AppSettings.self, forKey: .settings)) ?? d.settings

        func lossyArray<T: Decodable>(_ type: T.Type, _ key: CodingKeys) throws -> [T] {
            guard c.contains(key) else { return [] }
            return try c.decode([LossyDecoded<T>].self, forKey: key).compactMap(\.value)
        }

        days = try lossyArray(WorkDay.self, .days)
        breaks = try lossyArray(BreakEvent.self, .breaks)
        checkIns = try lossyArray(CheckIn.self, .checkIns)
        journal = try lossyArray(JournalEntry.self, .journal)
        insights = try lossyArray(Insight.self, .insights)
        healthDaily = try lossyArray(DailyHealth.self, .healthDaily)
        healthSamples = try lossyArray(HealthSample.self, .healthSamples)
        offDays = try lossyArray(String.self, .offDays)
        dismissedStandingEventIDs = try lossyArray(String.self, .dismissedStandingEventIDs)
        talkSessions = try lossyArray(TalkSession.self, .talkSessions)
        lastGarminWarnings = try lossyArray(String.self, .lastGarminWarnings)

        if c.contains(.calendarSnapshots) {
            let raw = try c.decode([String: [LossyDecoded<CalendarEvent>]].self, forKey: .calendarSnapshots)
            calendarSnapshots = raw.mapValues { $0.compactMap(\.value) }
        } else {
            calendarSnapshots = [:]
        }
        if c.contains(.meetingWeeks) {
            let raw = try c.decode([String: LossyDecoded<MeetingWeekStats>].self, forKey: .meetingWeeks)
            meetingWeeks = raw.compactMapValues(\.value)
        } else {
            meetingWeeks = [:]
        }

        activeTalkSession = try? c.decode(TalkSession.self, forKey: .activeTalkSession)
        liveSession = try? c.decode(LiveSession.self, forKey: .liveSession)
        meetingWarningNotifiedWeek = try? c.decode(String.self, forKey: .meetingWarningNotifiedWeek)
        meetingHistoryBackfilledAt = try? c.decode(Date.self, forKey: .meetingHistoryBackfilledAt)
        lastGarminSync = try? c.decode(Date.self, forKey: .lastGarminSync)
        lastDeviceSync = try? c.decode(String.self, forKey: .lastDeviceSync)
        lastWeeklyInsightAt = try? c.decode(Date.self, forKey: .lastWeeklyInsightAt)
        lastWeeklyInsightWeek = try? c.decode(String.self, forKey: .lastWeeklyInsightWeek)
        lastBackupAt = try? c.decode(Date.self, forKey: .lastBackupAt)
        // Schema 4 introduced onboarding. Any older state file was written by
        // a release that had no onboarding, so its owner is already set up —
        // even if they only changed settings and never started a day.
        if version < 4 {
            settings.hasCompletedOnboarding = true
        }
        if version < 2 { version = 2 }
        if version < 3 { version = 3 }
        if version < 4 { version = 4 }
    }

    // MARK: Lookups

    public func day(_ dayKey: String) -> WorkDay? {
        days.first { $0.dayKey == dayKey }
    }

    public func isStandingEventDismissed(_ eventID: String) -> Bool {
        dismissedStandingEventIDs.contains(eventID)
    }

    /// Unresolved time-up confirmations, oldest first. These survive relaunches
    /// and midnight rollover; they are never counted until the user answers.
    public func unresolvedConfirmations(dayKeys: [String]? = nil, before: Date? = nil) -> [BreakEvent] {
        breaks.filter { event in
            guard event.awaitsConfirmation else { return false }
            if let dayKeys, !dayKeys.contains(event.dayKey) { return false }
            if let before, let endedAt = event.endedAt, endedAt >= before { return false }
            return true
        }
        .sorted { ($0.endedAt ?? .distantPast) < ($1.endedAt ?? .distantPast) }
    }

    public func breaks(on dayKey: String) -> [BreakEvent] {
        breaks.filter { $0.dayKey == dayKey }
    }

    public func checkIns(on dayKey: String) -> [CheckIn] {
        checkIns.filter { DayKey.make($0.at) == dayKey }.sorted { $0.at < $1.at }
    }

    public func journal(on dayKey: String) -> [JournalEntry] {
        journal.filter { DayKey.make($0.at) == dayKey }.sorted { $0.at < $1.at }
    }

    public func healthSample(at date: Date) -> HealthSample? {
        let candidates = healthSamples.filter { abs($0.at.timeIntervalSince(date)) < 20 * 60 }
        return candidates.min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }
    }

    public func latestHealthSample() -> HealthSample? {
        healthSamples.max { $0.at < $1.at }
    }

    public func dailyHealth(_ dayKey: String) -> DailyHealth? {
        healthDaily.first { $0.dayKey == dayKey }
    }

    public func planEvents(for dayKey: String) -> [CalendarEvent]? {
        calendarSnapshots[dayKey]
    }

    public mutating func setPlanEvents(_ events: [CalendarEvent], for dayKey: String) {
        if calendarSnapshots[dayKey] == events { return }
        calendarSnapshots[dayKey] = events
        // Keep roughly 15 months of calendar snapshots.
        if calendarSnapshots.count > 460 {
            let cutoff = DayKey.make(Date().adding(days: -450))
            calendarSnapshots = calendarSnapshots.filter { $0.key >= cutoff }
        }
    }

    public func isOffDay(_ dayKey: String) -> Bool {
        offDays.contains(dayKey) || (day(dayKey)?.isOff ?? false)
    }
}
