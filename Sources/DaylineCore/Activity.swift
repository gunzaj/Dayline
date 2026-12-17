import Foundation

// An activity is the one place that says what I want of something: what one
// session is, how often, and when it can happen. It replaces the activity
// targets, the per-exercise tweaks, the disabled list and the activity half
// of custom equipment. See docs/SPEC-ACTIVITIES.md.

public enum ActivityMeasure: String, Codable, CaseIterable, Identifiable, Sendable {
    case reps, minutes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .reps: return "Reps"
        case .minutes: return "Minutes"
        }
    }
}

/// A preference. It moves the score, it does not block.
public enum BestTime: String, Codable, CaseIterable, Identifiable, Sendable {
    case any, morning, afternoon

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .any: return "Any time"
        case .morning: return "Morning"
        case .afternoon: return "Afternoon"
        }
    }

    var sentence: String? {
        switch self {
        case .any: return nil
        case .morning: return "best in the morning"
        case .afternoon: return "best in the afternoon"
        }
    }
}

public enum ActivityPlace: String, Codable, CaseIterable, Identifiable, Sendable {
    case desk, floor, away

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .desk: return "Desk"
        case .floor: return "Floor"
        case .away: return "Away"
        }
    }

    public var sentence: String {
        switch self {
        case .desk: return "at the desk"
        case .floor: return "on the floor"
        case .away: return "away from the desk"
        }
    }
}

public enum CallFit: String, Codable, CaseIterable, Identifiable, Sendable {
    case no, cameraOff, anyCall

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .no: return "No"
        case .cameraOff: return "Camera off"
        case .anyCall: return "Any call"
        }
    }

    var sentence: String {
        switch self {
        case .no: return "not in calls"
        case .cameraOff: return "camera-off calls too"
        case .anyCall: return "any call too"
        }
    }
}

public enum Effort: Int, Codable, CaseIterable, Identifiable, Sendable {
    case light = 1, moderate = 2, hard = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .light: return "Light"
        case .moderate: return "Moderate"
        case .hard: return "Hard"
        }
    }

    public init(intensity: Int) {
        self = Effort(rawValue: max(1, min(3, intensity))) ?? .moderate
    }
}

/// What a session counts for toward the standing and walking goal.
public enum MovingCredit: String, Codable, CaseIterable, Identifiable, Sendable {
    case full, half

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .full: return "In full"
        case .half: return "By half"
        }
    }
}

/// What my body does in it. A call can be taken standing or walking, so
/// these are the options "Move during calls" offers.
public enum Posture: String, Codable, CaseIterable, Identifiable, Sendable {
    case other, standing, walking

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .other: return "Neither"
        case .standing: return "Standing"
        case .walking: return "Walking"
        }
    }
}

public struct Activity: Codable, Identifiable, Hashable, Sendable {
    /// The exercise id sessions are recorded under, so history carries over:
    /// a library id for a built-in, "custom-…" for one of my own.
    public var id: String
    public var name: String
    /// Decides the guidance: breathing square, rep counter, pose cards.
    public var kind: BreakKind
    public var measure: ActivityMeasure
    public var sets: Int
    public var reps: Int
    public var minutes: Int
    /// Sessions wanted per period. Kept while the activity is off, so
    /// switching it back on restores it.
    public var count: Int
    public var period: TargetPeriod
    /// Off keeps the activity, startable by hand, never suggested.
    public var isOn: Bool
    public var bestTime: BestTime
    public var place: ActivityPlace
    public var calls: CallFit
    public var effort: Effort
    /// An `EquipmentKind` raw value, or the id of equipment I added.
    public var equipment: String?
    public var steps: [String]
    /// Whether a session counts in full toward the moved-minutes goal. Only
    /// read for my own activities; built-in kinds have their own rule.
    public var countsAsStanding: Bool
    // Rhythm of the built-in guidance, carried over from the old tweaks.
    public var breath: BreathPattern?
    public var intervalWork: Int?
    public var intervalRest: Int?
    public var restSeconds: Int?
    /// The activity this is one way of doing. Standing at the desk and on
    /// the balance board are two options of one activity: they share how
    /// often, and either one counts toward it. Alone, it is its own id.
    public var group: String
    /// The activity's name when it has several options. `nil` uses my own.
    public var groupName: String?
    // What used to be decided by the kind. `nil` keeps what it came with.
    /// How a session is guided: countdown, step cards, breathing square.
    public var guidance: GuidanceType?
    /// What a session counts for toward the standing and walking goal.
    public var moving: MovingCredit?
    public var posture: Posture?

    public init(id: String, name: String, kind: BreakKind = .custom,
                measure: ActivityMeasure = .minutes, sets: Int = 1, reps: Int = 10,
                minutes: Int = 5, count: Int = 1, period: TargetPeriod = .week, isOn: Bool = true,
                bestTime: BestTime = .any, place: ActivityPlace = .desk, calls: CallFit = .no,
                effort: Effort = .moderate, equipment: String? = nil, steps: [String] = [],
                countsAsStanding: Bool = false, breath: BreathPattern? = nil,
                intervalWork: Int? = nil, intervalRest: Int? = nil, restSeconds: Int? = nil,
                group: String? = nil, groupName: String? = nil, guidance: GuidanceType? = nil,
                moving: MovingCredit? = nil, posture: Posture? = nil) {
        self.guidance = guidance
        self.moving = moving
        self.posture = posture
        self.group = group ?? id
        self.groupName = groupName
        self.id = id
        self.name = name
        self.kind = kind
        self.measure = measure
        self.sets = sets
        self.reps = reps
        self.minutes = minutes
        self.count = count
        self.period = period
        self.isOn = isOn
        self.bestTime = bestTime
        self.place = place
        self.calls = calls
        self.effort = effort
        self.equipment = equipment
        self.steps = CustomEquipment.cleaned(steps)
        self.countsAsStanding = countsAsStanding
        self.breath = breath
        self.intervalWork = intervalWork
        self.intervalRest = intervalRest
        self.restSeconds = restSeconds
    }

    /// A new activity of my own.
    public static func custom(name: String, minutes: Int = 10) -> Activity {
        Activity(id: "custom-" + IDGen.make("activity"), name: name, kind: .custom,
                 minutes: max(1, minutes))
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, measure, sets, reps, minutes, count, period, isOn, bestTime, place
        case calls, effort, equipment, steps, countsAsStanding, breath, intervalWork
        case intervalRest, restSeconds, group, groupName, guidance, moving, posture
    }

    /// Lossy, like every other stored type: one unknown value costs that
    /// field, not the activity.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let d = Activity(id: id, name: "Activity")
        self.init(id: id,
                  name: (try? c.decode(String.self, forKey: .name)) ?? d.name,
                  kind: (try? c.decode(BreakKind.self, forKey: .kind)) ?? d.kind,
                  measure: (try? c.decode(ActivityMeasure.self, forKey: .measure)) ?? d.measure,
                  sets: (try? c.decode(Int.self, forKey: .sets)) ?? d.sets,
                  reps: (try? c.decode(Int.self, forKey: .reps)) ?? d.reps,
                  minutes: (try? c.decode(Int.self, forKey: .minutes)) ?? d.minutes,
                  count: (try? c.decode(Int.self, forKey: .count)) ?? d.count,
                  period: (try? c.decode(TargetPeriod.self, forKey: .period)) ?? d.period,
                  isOn: (try? c.decode(Bool.self, forKey: .isOn)) ?? d.isOn,
                  bestTime: (try? c.decode(BestTime.self, forKey: .bestTime)) ?? d.bestTime,
                  place: (try? c.decode(ActivityPlace.self, forKey: .place)) ?? d.place,
                  calls: (try? c.decode(CallFit.self, forKey: .calls)) ?? d.calls,
                  effort: (try? c.decode(Effort.self, forKey: .effort)) ?? d.effort,
                  equipment: try? c.decode(String.self, forKey: .equipment),
                  steps: (try? c.decode([String].self, forKey: .steps)) ?? d.steps,
                  countsAsStanding: (try? c.decode(Bool.self, forKey: .countsAsStanding)) ?? false,
                  breath: try? c.decode(BreathPattern.self, forKey: .breath),
                  intervalWork: try? c.decode(Int.self, forKey: .intervalWork),
                  intervalRest: try? c.decode(Int.self, forKey: .intervalRest),
                  restSeconds: try? c.decode(Int.self, forKey: .restSeconds))
        guidance = try? c.decode(GuidanceType.self, forKey: .guidance)
        moving = try? c.decode(MovingCredit.self, forKey: .moving)
        posture = try? c.decode(Posture.self, forKey: .posture)
        // A file from before options: what came with Dayline falls into its
        // usual activity, everything else stands alone.
        if let stored = try? c.decode(String.self, forKey: .group), !stored.isEmpty {
            group = stored
            groupName = try? c.decode(String.self, forKey: .groupName)
        } else if let usual = Self.usualGroup(for: id) {
            group = usual.id
            groupName = usual.name
        }
        self = clamped()
    }

    public static let maxCountPerDay = 20
    public static let maxCountPerWeek = 100

    public func clamped() -> Activity {
        var a = self
        a.sets = max(1, min(10, sets))
        a.reps = max(1, min(200, reps))
        a.minutes = max(1, min(180, minutes))
        a.count = max(1, min(period == .day ? Self.maxCountPerDay : Self.maxCountPerWeek, count))
        if let work = intervalWork { a.intervalWork = max(1, work) }
        if let rest = intervalRest { a.intervalRest = max(1, rest) }
        if let rest = restSeconds { a.restSeconds = max(0, rest) }
        return a
    }

    public var isBuiltIn: Bool { kind != .custom }

    /// Standing or walking, as set, or as the kind it started from implies.
    public var resolvedPosture: Posture {
        if let posture { return posture }
        switch kind {
        case .standingBlock, .balanceBoard: return .standing
        case .walkingPad: return .walking
        default: return .other
        }
    }

    /// Whether a session counts in full toward the standing and walking goal.
    public var resolvedMoving: MovingCredit {
        if let moving { return moving }
        switch kind {
        case .standingBlock, .walkingPad, .balanceBoard, .outdoorWalk: return .full
        case .custom: return countsAsStanding ? .full : .half
        default: return .half
        }
    }

    /// The guidance a minutes session can use.
    public static let minuteGuidance: [GuidanceType] = [.countdown, .stepCards, .breathingSquare]

    /// The activities that come with several ways of doing them.
    static func usualGroup(for id: String) -> (id: String, name: String)? {
        switch id {
        case "standing-block", "balance-intervals": return ("standing", "Standing")
        case "walking-pad", "walk-outside": return ("walking", "Walking")
        case "stretch-neck-shoulders", "stretch-hip-flexor": return ("stretching", "Stretching")
        case "mat-mobility", "mat-hips": return ("mobility", "Mobility")
        default: return nil
        }
    }

    /// The activity's name: the shared one, or my own when I am its only option.
    public var activityName: String {
        let shared = groupName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return shared.isEmpty ? name : shared
    }

    /// One option as a sentence: "30 min · at the desk · any call too".
    public var optionSentence: String {
        guard isOn else { return "\(dose) · switched off" }
        return ([dose, bestTime.sentence, place.sentence, calls.sentence].compactMap { $0 })
            .joined(separator: " · ")
    }

    public var symbol: String { kind.symbol }

    // MARK: One session

    /// The amount a full session is: reps in all, or minutes.
    public var fullAmount: Int {
        measure == .reps ? max(1, sets * reps) : max(1, minutes)
    }

    /// How long a session takes. Reps take about three seconds each, with a
    /// rest after every set.
    public var sessionMinutes: Int {
        switch measure {
        case .minutes: return max(1, minutes)
        case .reps:
            let seconds = Double(sets) * (Double(reps) * 3 + Double(restSeconds ?? 30))
            return max(2, Int((seconds / 60).rounded()))
        }
    }

    /// "3 × 10 reps", "10 reps", "10 min".
    public var dose: String {
        switch measure {
        case .reps: return sets > 1 ? "\(sets) × \(reps) reps" : "\(reps) reps"
        case .minutes: return "\(minutes) min"
        }
    }

    /// "30 reps", "8 min".
    public func amountText(_ amount: Int) -> String {
        measure == .reps ? "\(amount) reps" : "\(amount) min"
    }

    /// What a logged amount counts for: 20 of 30 reps is two thirds of a
    /// session, and one session never counts for more than one and a half.
    public func credit(for amount: Int) -> Double {
        min(Self.maxCredit, max(0, Double(amount) / Double(fullAmount)))
    }

    public static let maxCredit = 1.5

    /// "3 times a day", "once a week".
    public var timesText: String {
        let times = count == 1 ? "once" : (count == 2 ? "twice" : "\(count) times")
        return "\(times) \(period.title)"
    }

    /// The row as one sentence: "3 × 10 reps, 3 times a day · at the desk ·
    /// camera-off calls too".
    public var sentence: String {
        guard isOn else { return "\(dose) · switched off" }
        return (["\(dose), \(timesText)", bestTime.sentence, place.sentence, calls.sentence]
            .compactMap { $0 }).joined(separator: " · ")
    }

    /// The target a day keeps, so a past week is judged by what it was lived with.
    public var target: ActivityTarget? {
        isOn ? ActivityTarget(activity: group, amount: count, unit: .sessions, period: period) : nil
    }

    // MARK: Session guidance

    /// The exercise a session of this activity runs: the library's guidance
    /// for a built-in, a countdown or step cards for one of my own.
    public var exercise: ExerciseDef {
        var ex = derivedExercise
        // Guidance I picked wins over what the activity came with. Reps are
        // always counted, so it only applies to minutes.
        if measure == .minutes, let guidance, Self.minuteGuidance.contains(guidance) {
            ex.guidance = guidance
            ex.interval = nil
            if guidance == .breathingSquare { ex.breath = breath ?? ex.breath ?? .box }
        }
        return ex
    }

    private var derivedExercise: ExerciseDef {
        let length = sessionMinutes
        if let base = ExerciseLibrary.find(id) {
            var ex = base
            ex.name = name
            ex.intensity = effort.rawValue
            if !steps.isEmpty { ex.steps = steps }
            // The session amount is what I set. The range only widens what
            // can be picked by hand.
            ex.minutesLow = min(base.minutesLow, length)
            ex.minutesHigh = max(base.minutesHigh, length)
            let native: ActivityMeasure = base.guidance == .repCounter || base.guidance == .setsReps
                ? .reps : .minutes
            if measure != native {
                // Measured the other way, the built-in guidance no longer
                // fits: reps get the counter, minutes the steps or a countdown.
                ex.breath = nil
                ex.interval = nil
                switch measure {
                case .reps:
                    ex.guidance = sets > 1 ? .setsReps : .repCounter
                    ex.targetReps = sets > 1 ? reps : sets * reps
                    ex.sets = sets > 1 ? sets : nil
                    ex.restSeconds = sets > 1 ? (restSeconds ?? 30) : nil
                case .minutes:
                    ex.guidance = ex.steps.isEmpty || length >= CustomEquipment.blockMinutes
                        ? .countdown : .stepCards
                    ex.targetReps = nil
                    ex.sets = nil
                    ex.restSeconds = nil
                }
                return ex
            }
            if measure == .reps {
                ex.sets = base.sets == nil ? nil : sets
                ex.targetReps = base.guidance == .repCounter ? sets * reps : reps
                if base.restSeconds != nil || restSeconds != nil {
                    ex.restSeconds = restSeconds ?? base.restSeconds
                }
            }
            if let breath { ex.breath = breath }
            if var interval = base.interval {
                if let intervalWork { interval.work = intervalWork }
                if let intervalRest { interval.rest = intervalRest }
                interval.rounds = max(1, length * 60 / max(1, interval.cycle))
                ex.interval = interval
            }
            return ex
        }
        let guidance: GuidanceType
        switch measure {
        case .reps: guidance = sets > 1 ? .setsReps : .repCounter
        case .minutes:
            guidance = steps.isEmpty || minutes >= CustomEquipment.blockMinutes ? .countdown : .stepCards
        }
        return ExerciseDef(id: id, kind: .custom, name: name, minutesLow: length, minutesHigh: length,
                           intensity: effort.rawValue, steps: steps, guidance: guidance,
                           targetReps: measure == .reps ? (sets > 1 ? reps : sets * reps) : nil,
                           sets: measure == .reps && sets > 1 ? sets : nil,
                           restSeconds: measure == .reps && sets > 1 ? (restSeconds ?? 30) : nil)
    }

    // MARK: Built-in defaults

    /// A built-in exercise as an activity, before any of my settings.
    public static func builtIn(_ ex: ExerciseDef) -> Activity {
        var a = Activity(id: ex.id, name: ex.name, kind: ex.kind,
                         minutes: ex.minutesLow, effort: Effort(intensity: ex.intensity),
                         equipment: ex.equipment?.rawValue, steps: ex.steps, breath: ex.breath,
                         intervalWork: ex.interval?.work, intervalRest: ex.interval?.rest,
                         restSeconds: ex.restSeconds)
        if ex.guidance == .repCounter || ex.guidance == .setsReps {
            a.measure = .reps
            a.sets = ex.sets ?? 1
            a.reps = ex.targetReps ?? 10
        }
        if let usual = usualGroup(for: ex.id) {
            a.group = usual.id
            a.groupName = usual.name
        }
        switch ex.kind {
        case .boxBreathing: a.calls = .cameraOff
        case .squats: a.calls = .no
        case .standUpStretch: a.calls = .cameraOff
        case .standingBlock, .walkingPad: a.calls = .anyCall
        case .matMobility: a.place = .floor; a.bestTime = .afternoon
        case .balanceBoard, .gripSets: a.calls = .cameraOff
        case .outdoorWalk: a.place = .away; a.bestTime = .afternoon
        case .eyeRest, .water: a.place = .away
        case .lunch, .custom: break
        }
        return a
    }

    /// Every built-in activity. Lunch is not one: it keeps its own rule.
    public static var builtIns: [Activity] {
        ExerciseLibrary.all.filter { $0.kind != .lunch }.map(builtIn)
    }
}

// MARK: - Migration

/// Builds the activity list from the settings of a build before activities
/// existed. Runs once, when a settings file has no `activities` key. The old
/// keys stay in the file for one release, so a downgrade still opens.
public enum ActivityMigration {

    public static func activities(from settings: AppSettings) -> [Activity] {
        let disabled = Set(settings.disabledExerciseIDs)
        var targets = settings.activityTargets
        var result: [Activity] = []
        var targeted = Set<String>()

        func apply(_ target: ActivityTarget?, to activity: inout Activity) {
            guard let target else {
                // No target meant an equal turn in the rotation. Once a week
                // keeps it in the menu without calling a quiet day short.
                activity.count = 1
                activity.period = .week
                return
            }
            activity.period = target.period
            switch target.unit {
            case .sessions:
                activity.count = target.amount
            case .minutes:
                let session = max(1, activity.sessionMinutes)
                activity.count = Int((Double(target.amount) / Double(session)).rounded(.up))
            }
        }

        for ex in ExerciseLibrary.all where ex.kind != .lunch {
            let tuned = ex.customized(by: settings.exerciseCustomizations[ex.id])
            var activity = Activity.builtIn(tuned)
            activity.isOn = !disabled.contains(ex.id)
            // A target was set per kind. It goes to the first exercise of the
            // kind that is still on, so no target is lost to a disabled one.
            let kindKey = ex.kind.rawValue
            let siblings = ExerciseLibrary.forKind(ex.kind)
            let owner = siblings.first { !disabled.contains($0.id) } ?? siblings.first
            var target: ActivityTarget?
            if owner?.id == ex.id, let index = targets.firstIndex(where: { $0.activity == kindKey }) {
                target = targets.remove(at: index)
            }
            if ex.kind == .boxBreathing, target == nil, settings.breathingTarget > 0 {
                // The daily breathing goal moves onto box breathing.
                target = ActivityTarget(activity: kindKey, amount: settings.breathingTarget,
                                        unit: .sessions, period: .day)
            }
            apply(target, to: &activity)
            if target != nil { targeted.insert(activity.group) }
            result.append(activity.clamped())
        }
        // Within an activity, the option that carried the target says how often.
        result = result.map { activity in
            guard targeted.contains(activity.group),
                  let leader = result.first(where: { $0.group == activity.group && !($0.count == 1 && $0.period == .week) })
            else { return activity }
            var shared = activity
            shared.count = leader.count
            shared.period = leader.period
            return shared
        }

        for custom in settings.customEquipment {
            var activity = Self.activity(for: custom)
            activity.isOn = !disabled.contains(custom.exerciseID)
            let target = targets.firstIndex { $0.activity == custom.exerciseID }
                .map { targets.remove(at: $0) }
            apply(target, to: &activity)
            result.append(activity.clamped())
        }
        return shared(result)
    }

    /// The activity a piece of my own equipment brings with it.
    public static func activity(for custom: CustomEquipment) -> Activity {
        Activity(id: custom.exerciseID, name: custom.name, kind: .custom, minutes: custom.minutes,
                 effort: Effort(intensity: custom.intensity), equipment: custom.id,
                 steps: custom.steps, countsAsStanding: custom.countsAsStanding)
    }

    /// A list read from a file: one row per id. Nothing is added: the list
    /// is mine, and what Dayline came with is only a starter set.
    public static func completed(_ stored: [Activity]) -> [Activity] {
        var seen = Set<String>()
        let result = stored.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }.map { $0.clamped() }
        return shared(result)
    }

    /// The options of one activity share how often and its name. The first
    /// option that is on says what they are.
    public static func shared(_ activities: [Activity]) -> [Activity] {
        var leaders: [String: Activity] = [:]
        for activity in activities where leaders[activity.group] == nil || (activity.isOn && leaders[activity.group]?.isOn == false) {
            leaders[activity.group] = activity
        }
        var sizes: [String: Int] = [:]
        for activity in activities { sizes[activity.group, default: 0] += 1 }
        return activities.map { activity in
            guard let leader = leaders[activity.group] else { return activity }
            var result = activity
            result.count = leader.count
            result.period = leader.period
            // An option on its own is named by itself.
            result.groupName = (sizes[activity.group] ?? 1) > 1 ? (leader.groupName ?? leader.name) : leader.groupName
            return result
        }
    }
}

// MARK: - Settings

extension AppSettings {
    public func activity(_ id: String) -> Activity? {
        activities.first { $0.id == id }
    }

    public mutating func setActivity(_ id: String, _ mutate: (inout Activity) -> Void) {
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return }
        var changed = activities[index]
        let before = changed
        mutate(&changed)
        // Count × 3 as a starting point when a daily target becomes weekly,
        // and back again.
        if before.period != changed.period, before.count == changed.count {
            changed.count = changed.period == .week ? before.count * 3
                : Int((Double(before.count) / 3).rounded(.up))
        }
        changed = changed.clamped()
        if changed.group != before.group {
            // Moved: it takes on how often its new activity is wanted, or
            // stands alone under its own name.
            if let sibling = activities.first(where: { $0.group == changed.group && $0.id != id }) {
                changed.count = sibling.count
                changed.period = sibling.period
                changed.groupName = sibling.groupName ?? sibling.name
            } else {
                changed.groupName = nil
            }
        }
        activities[index] = changed
        // How often and the name are the activity's, so every option follows.
        for other in activities.indices where activities[other].group == changed.group {
            activities[other].count = changed.count
            activities[other].period = changed.period
            activities[other].groupName = changed.groupName
        }
        activities = ActivityMigration.shared(activities)
    }

    /// The options of one activity, in list order.
    public func options(of group: String) -> [Activity] {
        activities.filter { $0.group == group }
    }

    /// Every activity once, by its first option, in list order.
    public var activityGroups: [(id: String, name: String, options: [Activity])] {
        var order: [String] = []
        var members: [String: [Activity]] = [:]
        for activity in activities {
            if members[activity.group] == nil { order.append(activity.group) }
            members[activity.group, default: []].append(activity)
        }
        return order.map { ($0, members[$0]?.first?.activityName ?? "Activity", members[$0] ?? []) }
    }

    /// Makes `id` one more way of doing the activity `group`, or with its own
    /// id an activity of its own again.
    public mutating func moveActivity(_ id: String, toGroup group: String) {
        setActivity(id) { $0.group = group }
    }

    public mutating func addActivity(_ activity: Activity) {
        guard !activities.contains(where: { $0.id == activity.id }) else { return }
        activities.append(activity.clamped())
    }

    /// Any activity can be removed. Sessions already logged stay in the record.
    public mutating func removeActivity(_ id: String) {
        activities.removeAll { $0.id == id }
    }

    /// The starter set's activities that are not in my list, to add back.
    public var starterActivities: [Activity] {
        Activity.builtIns.filter { activity($0.id) == nil }
    }

    /// Adds one activity of the starter set, as it comes.
    public mutating func addStarterActivity(_ id: String) {
        guard activity(id) == nil, let fresh = Activity.builtIns.first(where: { $0.id == id }) else { return }
        activities.append(fresh)
        activities = ActivityMigration.shared(activities)
    }

    /// Adds equipment of my own, with one activity linked to it.
    public mutating func addCustomEquipment(_ equipment: CustomEquipment) {
        guard !customEquipment.contains(where: { $0.id == equipment.id }) else { return }
        customEquipment.append(equipment)
        addActivity(ActivityMigration.activity(for: equipment))
    }

    /// Equipment I added under the name of something Dayline already knows
    /// ("Balance board") is that thing: one piece of equipment, with my
    /// activity for it in place of the one it came with. Without this there
    /// are two balance boards, one of them switched off.
    public mutating func mergeDuplicateEquipment() {
        for custom in customEquipment {
            let name = custom.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let kind = EquipmentKind.allCases.first(where: {
                $0.title.caseInsensitiveCompare(name) == .orderedSame
            }) else { continue }
            let mine = activities.filter { $0.equipment == custom.id }.map(\.id)
            let theirs = activities.filter { $0.equipment == kind.rawValue }
            addEquipment(kind)
            setEquipment(kind, enabled: custom.enabled)
            customEquipment.removeAll { $0.id == custom.id }
            guard !mine.isEmpty else { continue }
            // Mine replaces the option it came with, in the same activity.
            let group = theirs.first?.group
            for option in theirs where ExerciseLibrary.find(option.id) != nil { removeActivity(option.id) }
            for id in mine {
                guard let index = activities.firstIndex(where: { $0.id == id }) else { continue }
                activities[index].equipment = kind.rawValue
                if let group, let sibling = activities.first(where: { $0.group == group && !mine.contains($0.id) }) {
                    activities[index].group = group
                    activities[index].count = sibling.count
                    activities[index].period = sibling.period
                    activities[index].groupName = sibling.groupName ?? sibling.name
                }
            }
            activities = ActivityMigration.shared(activities)
        }
    }

    /// Takes equipment of my own away, with the activities linked to it.
    /// Their history stays in the record.
    public mutating func removeCustomEquipment(_ id: String) {
        customEquipment.removeAll { $0.id == id }
        activities.removeAll { $0.equipment == id && !$0.isBuiltIn }
    }

    /// Switches the listed activities off, or with `except` every other one.
    public mutating func switchOff(_ ids: [String] = [], except keep: [String]? = nil) {
        for index in activities.indices {
            if let keep {
                if !keep.contains(activities[index].id) { activities[index].isOn = false }
            } else if ids.contains(activities[index].id) {
                activities[index].isOn = false
            }
        }
    }

    /// The option a call is taken with: the first one I can do standing, or
    /// walking, that is allowed in calls and whose equipment is on.
    public func callOption(_ posture: Posture) -> Activity? {
        availableActivities.first { $0.resolvedPosture == posture && $0.calls != .no }
    }

    /// Equipment I switch off hides its activities and keeps their history.
    public func isAvailable(_ activity: Activity) -> Bool {
        guard let equipment = activity.equipment else { return true }
        if let kind = EquipmentKind(rawValue: equipment) { return isEquipmentEnabled(kind) }
        // Equipment that was removed no longer holds its activity back.
        return customEquipment.first { $0.id == equipment }?.enabled ?? true
    }

    /// Everything that can be started by hand.
    public var availableActivities: [Activity] { activities.filter(isAvailable) }

    /// Everything the menu and the forecast may suggest.
    public var suggestableActivities: [Activity] { availableActivities.filter(\.isOn) }

    /// The name of the equipment an activity is linked to.
    public func equipmentName(for activity: Activity) -> String? {
        guard let equipment = activity.equipment else { return nil }
        if let kind = EquipmentKind(rawValue: equipment) { return equipmentName(kind) }
        return customEquipment.first { $0.id == equipment }?.name
    }
}
