import Foundation
import DaylineCore

// A tiny check runner. XCTest ships with Xcode, which this Mac does not have,
// so the same assertions live in an executable (`swift run dayline-checks`).

var checks = 0
var failures: [String] = []

func check(_ condition: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    checks += 1
    if !condition {
        failures.append("\(name)\(detail().isEmpty ? "" : " — \(detail())")")
    }
}

func equal<T: Equatable>(_ a: T, _ b: T, _ name: String) {
    checks += 1
    if a != b { failures.append("\(name) — expected \(b), got \(a)") }
}

NSTimeZone.default = TimeZone(secondsFromGMT: 0)!
let cal = Calendar.current

func day(_ key: String) -> Date {
    DayKey.date(from: key, calendar: cal)!
}

func at(_ key: String, _ hour: Int, _ minute: Int = 0) -> Date {
    cal.date(bySettingHour: hour, minute: minute, second: 0, of: day(key))!
}

func baseSettings() -> AppSettings {
    var s = AppSettings()
    s.standingRules = [
        StandingRule(kind: .titleContains, textValue: "standup, 1:1, sync", target: .pad),
        StandingRule(kind: .attendeeCount, numberValue: 6, target: .desk),
        StandingRule(kind: .minimumLength, enabled: false, numberValue: 30, target: .either),
        StandingRule(kind: .recurring, enabled: false, target: .either),
        StandingRule(kind: .titleContains, isExclude: true, textValue: "workshop, design review", target: .either),
    ]
    return s
}

// MARK: - Primitives

check(TimeOfDay("09:30") == TimeOfDay(hour: 9, minute: 30), "TimeOfDay parses")
check(TimeOfDay("24:00") == nil, "TimeOfDay rejects 24:00")
check(TimeOfDay(typed: "0930") == TimeOfDay(hour: 9, minute: 30), "typed 0930")
check(TimeOfDay(typed: "930") == TimeOfDay(hour: 9, minute: 30), "typed 930")
check(TimeOfDay(typed: "9") == TimeOfDay(hour: 9), "typed hour only")
check(TimeOfDay(typed: "09:30") == TimeOfDay(hour: 9, minute: 30), "typed with colon")
check(TimeOfDay(typed: "2400") == nil, "typed rejects 24:00")
check(TimeOfDay(typed: "0960") == nil, "typed rejects minutes above 59")
check(TimeRange.minutesBetween(at("2026-11-27", 9), at("2026-11-27", 10, 30)) == 90, "minutesBetween")
check(DayKey.mondayIndex(at("2026-11-27", 9)) == 4, "Friday is monday index 4")

// MARK: - Planner

func sampleEvents() -> [CalendarEvent] {
    let d = "2026-11-27"
    return [
        CalendarEvent(id: "allday", title: "Holiday", start: at(d, 0), end: at(d, 23, 59), isAllDay: true),
        CalendarEvent(id: "declined", title: "Declined", start: at(d, 9), end: at(d, 9, 30), isDeclined: true),
        CalendarEvent(id: "free", title: "Optional", start: at(d, 9), end: at(d, 9, 30), isBusy: false),
        CalendarEvent(id: "m1", title: "Design review", start: at(d, 10), end: at(d, 11), attendeeCount: 12),
        CalendarEvent(id: "m2", title: "Product planning", start: at(d, 13), end: at(d, 14, 30), attendeeCount: 12),
        CalendarEvent(id: "m3", title: "Research sync", start: at(d, 14, 30), end: at(d, 15), attendeeCount: 5),
    ]
}

let settings = baseSettings()
let plan = Planner.plan(events: sampleEvents(), date: day("2026-11-27"), settings: settings, calendar: cal)!

equal(plan.meetingMinutes, 180, "meeting minutes count only busy events")
equal(plan.longestMeetingMinutes, 90, "longest single meeting")
equal(plan.longestBackToBackMinutes, 120, "longest back-to-back run")
equal(plan.freeGaps.count, 3, "free gaps")
equal(plan.freeGaps[0].minutes, 60, "first gap is 9:00–10:00")
equal(plan.freeGaps[1].minutes, 120, "second gap is 11:00–13:00")
equal(plan.lunchGap?.minutes, 90, "lunch gap inside 11:30–14:00")

let standup = CalendarEvent(id: "s", title: "1:1 with Martin", start: at("2026-11-27", 12),
                            end: at("2026-11-27", 12, 30), attendeeCount: 2)
let workshop = CalendarEvent(id: "w", title: "Design review workshop", start: at("2026-11-27", 12),
                             end: at("2026-11-27", 13), attendeeCount: 20)
let bigSync = CalendarEvent(id: "b", title: "All hands", start: at("2026-11-27", 12),
                            end: at("2026-11-27", 13), attendeeCount: 8)
equal(Planner.standingSuggestion(for: standup, rules: settings.standingRules)?.target, .pad,
      "title rule suggests the walking pad")
equal(Planner.standingSuggestion(for: bigSync, rules: settings.standingRules)?.target, .desk,
      "attendee rule suggests the standing desk")
check(Planner.standingSuggestion(for: workshop, rules: settings.standingRules) == nil,
      "exclude rule wins over attendee rule")
check(Planner.plan(events: sampleEvents(), date: day("2026-11-28"), settings: settings) == nil,
      "no plan on Saturday")

let repeatedPlan = Planner.plan(events: sampleEvents(), date: day("2026-11-27"),
                                settings: settings, calendar: cal)!
equal(plan.timeline.map(\.id), repeatedPlan.timeline.map(\.id),
      "plan item IDs are deterministic")
check(Set(plan.timeline.map(\.id)).count == plan.timeline.count,
      "plan item IDs are unique")
check(plan.timeline.allSatisfy { !$0.id.isEmpty }, "every plan item has an ID")
check(plan.standingSuggestions.allSatisfy { !$0.id.isEmpty },
      "every standing suggestion has an ID")

let checkInJSON = """
{"id":"c1","at":"2026-11-27T09:00:00Z","energy":9,"mood":-2,
 "word":"tired","note":"n","source":"morning","quadrant":"calm"}
""".data(using: .utf8)!
let checkInDecoder = JSONDecoder()
checkInDecoder.dateDecodingStrategy = .iso8601
let clampedCheckIn = try checkInDecoder.decode(CheckIn.self, from: checkInJSON)
equal(clampedCheckIn.energy, 4, "check-in energy clamped on decode")
equal(clampedCheckIn.mood, 1, "check-in mood clamped on decode")
equal(clampedCheckIn.quadrant, MoodQuadrant.quadrant(energy: 4, mood: 1),
      "check-in quadrant follows clamped values")

// A settings file missing a weekday still offers all seven for editing.
let partialHours = """
{"dayHours":[{"weekday":2,"enabled":true,"start":{"minutes":480},"end":{"minutes":960}}]}
""".data(using: .utf8)!
let partialSettings = try JSONDecoder().decode(AppSettings.self, from: partialHours)
equal(partialSettings.dayHours.count, 7, "settings always has seven workdays")
equal(partialSettings.dayHours.first { $0.weekday == 2 }?.start,
      TimeOfDay(hour: 8), "a stored workday survives the fill-in")

// The legacy weekend-off list folds into the day rows instead of overriding them.
let legacyOff = """
{"dayHours":[{"weekday":7,"enabled":true,"start":{"minutes":540},"end":{"minutes":1020}}],
 "offWeekdays":[7]}
""".data(using: .utf8)!
let legacyOffSettings = try JSONDecoder().decode(AppSettings.self, from: legacyOff)
equal(legacyOffSettings.dayHours.first { $0.weekday == 7 }?.enabled, false,
      "a stored weekend-off day stays off")
var saturdayOn = AppSettings()
saturdayOn.dayHours[6].enabled = true
check(saturdayOn.schedule(for: day("2026-11-28"), calendar: cal) != nil,
      "turning Saturday on makes it a workday")
check(!saturdayOn.isConfiguredOffDay(day("2026-11-28"), calendar: cal),
      "an enabled Saturday is not an off day")

// MARK: - Confirmed session windows

let standingBlock = CalendarEvent(id: "standing-block", title: "Standing block",
                                  start: at("2026-11-27", 9, 15), end: at("2026-11-27", 10),
                                  attendeeCount: 8)
let standingSuggestion = StandingSuggestion(event: standingBlock, target: .desk,
                                            rule: settings.standingRules[1])
check(standingSuggestion.isActive(at: at("2026-11-27", 9, 30)),
      "a standing block is still suggested after it starts")
equal(standingSuggestion.minutesRemaining(at: at("2026-11-27", 9, 30)), 30,
      "a late start only has the remaining 30 min")
let cappedEnd = SessionTiming.end(start: at("2026-11-27", 9, 30), requestedMinutes: 45,
                                  hardEnd: standingBlock.end)
equal(cappedEnd, standingBlock.end, "a late standing start never runs past the block")
equal(SessionTiming.confirmedMinutes(startedAt: at("2026-11-27", 9, 30),
                                     endedAt: cappedEnd),
      30, "only the confirmed window is credited")
equal(SessionTiming.confirmedMinutes(startedAt: at("2026-11-27", 9, 30),
                                     endedAt: at("2026-11-27", 10),
                                     plannedMinutes: 45),
      30, "planned minutes do not inflate a late start")

// MARK: - Exercise tuning

var tunedSettings = baseSettings()
equal(AppSettings().resolved(ExerciseLibrary.find("breathing-box")!).minutes(for: 60), 4,
      "box breathing defaults to the top of its range")

var boxTuning = ExerciseCustomization()
boxTuning.minutesLow = 1
boxTuning.minutesHigh = 2
boxTuning.inhaleSeconds = 5
boxTuning.holdSeconds = 2
boxTuning.exhaleSeconds = 6
boxTuning.holdAfterExhaleSeconds = 4
tunedSettings.exerciseCustomizations["breathing-box"] = boxTuning

let tunedBox = ExerciseLibrary.available(settings: tunedSettings)
    .first { $0.id == "breathing-box" }!
equal(tunedBox.minutes(for: 60), 2, "custom length caps a long gap")
equal(tunedBox.minutes(for: 1), 1, "custom length fits a short gap")
equal(tunedBox.breath?.inhale, 5, "custom inhale is applied")
equal(tunedBox.breath?.holdAfterExhale, 4, "custom second hold is applied")
equal(tunedBox.breath?.cycle, 17, "custom breath cycle adds up")

var squatTuning = ExerciseCustomization()
squatTuning.targetReps = 6
tunedSettings.exerciseCustomizations["squats-10"] = squatTuning
equal(ExerciseLibrary.forKind(.squats, settings: tunedSettings).first?.targetReps, 6,
      "custom rep target is applied")

var gripTuning = ExerciseCustomization()
gripTuning.sets = 2
gripTuning.restSeconds = 20
tunedSettings.exerciseCustomizations["grips-sets"] = gripTuning
let tunedGrips = ExerciseLibrary.forKind(.gripSets, settings: tunedSettings).first!
equal(tunedGrips.sets, 2, "custom set count is applied")
equal(tunedGrips.restSeconds, 20, "custom rest is applied")

var balanceTuning = ExerciseCustomization()
balanceTuning.intervalWorkSeconds = 30
balanceTuning.intervalRestSeconds = 15
balanceTuning.intervalRounds = 4
tunedSettings.exerciseCustomizations["balance-intervals"] = balanceTuning
let tunedBalance = ExerciseLibrary.forKind(.balanceBoard, settings: tunedSettings).first!
equal(tunedBalance.interval?.work, 30, "custom work interval is applied")
equal(tunedBalance.interval?.cycle, 45, "custom interval cycle adds up")
equal(tunedBalance.interval?.rounds, 4, "custom round count is applied")

var clearTuning = ExerciseCustomization()
clearTuning.minutesLow = 6
clearTuning.minutesHigh = 2
let swapped = ExerciseLibrary.find("breathing-box")!.customized(by: clearTuning)
equal(swapped.minutesLow, 2, "inverted lengths are put in order")
equal(swapped.minutesHigh, 6, "inverted lengths are put in order")

var noTuning = ExerciseCustomization()
check(noTuning.isEmpty, "an empty customization changes nothing")
noTuning.minutesLow = 2
check(!noTuning.isEmpty, "any override makes a customization active")

var resetSettings = tunedSettings
resetSettings.customize("breathing-box") { customization in
    customization.minutesLow = nil
    customization.minutesHigh = nil
    customization.inhaleSeconds = nil
    customization.holdSeconds = nil
    customization.exhaleSeconds = nil
    customization.holdAfterExhaleSeconds = nil
}
check(resetSettings.exerciseCustomizations["breathing-box"] == nil,
      "clearing every override removes the entry")
equal(resetSettings.resolved(ExerciseLibrary.find("breathing-box")!).minutesHigh, 4,
      "resetting restores the library default")

// MARK: - Activity picker lengths

let standingPresets = ExerciseLibrary.find("standing-block")!.durationPresets
check(standingPresets.contains(60), "a standing block can be started for an hour")
check(standingPresets == [15, 30, 45, 60, 90],
      "blocks step in quarter hours", "got \(standingPresets)")
let breathingPresets = ExerciseLibrary.find("breathing-box")!.durationPresets
check(breathingPresets.contains(2) && breathingPresets.contains(3) && breathingPresets.contains(4),
      "short breaks offer their own range", "got \(breathingPresets)")
check(!breathingPresets.contains(0), "no zero-minute preset")
let squatPresets = ExerciseLibrary.find("squats-10")!.durationPresets
check(squatPresets.count >= 3, "a one-length exercise still offers a few lengths")
check(ExerciseLibrary.find("lunch-away")!.durationPresets.contains(60),
      "lunch can be logged for an hour")
var wildBox = ExerciseLibrary.find("breathing-box")!
wildBox.minutesHigh = 600
check(wildBox.durationPresets.count < 15, "a huge length override does not flood the menu")
check(wildBox.durationPresets.contains(600), "the configured length is still offered")
check(ExerciseLibrary.find("standing-block")!.isBlock && ExerciseLibrary.find("lunch-away")!.isBlock,
      "standing and lunch are timed blocks")
check(!ExerciseLibrary.find("breathing-box")!.isBlock && !ExerciseLibrary.find("grips-sets")!.isBlock,
      "a short break is not a block")
check(ExerciseLibrary.all.allSatisfy { $0.isBlock == !$0.kind.isBreakSession },
      "the picker grouping matches the session labels")

// MARK: - Box breathing geometry

let breatheStart = BreathMoment(elapsed: 0, pattern: .box)
equal(breatheStart.phaseIndex, 0, "breathing starts on the inhale")
equal(breatheStart.progress, 0, "the dot starts at the top-left corner")
equal(BreathMoment(elapsed: 3.9, pattern: .box).phaseIndex, 0, "the inhale owns the top side")
equal(BreathMoment(elapsed: 4, pattern: .box).phaseIndex, 1, "the hold begins on the corner")
check(abs(BreathMoment(elapsed: 4, pattern: .box).progress - 0.25) < 0.0001,
      "the inhale completes exactly one side")
check(abs(BreathMoment(elapsed: 8, pattern: .box).progress - 0.5) < 0.0001,
      "the hold completes exactly one side")
check(abs(BreathMoment(elapsed: 12, pattern: .box).progress - 0.75) < 0.0001,
      "the exhale completes exactly one side")
let unevenBreath = BreathPattern(inhale: 4, hold: 7, exhale: 8, holdAfterExhale: 3)
check(abs(BreathMoment(elapsed: 4, pattern: unevenBreath).progress - 0.25) < 0.0001,
      "an uneven rhythm still changes on the corner")
check(abs(BreathMoment(elapsed: 11, pattern: unevenBreath).progress - 0.5) < 0.0001,
      "a long hold still owns exactly one side")
equal(BreathMoment(elapsed: 22, pattern: unevenBreath).progress, 0,
      "the cycle wraps back to the start")

// MARK: - Engine

func makeDay(_ key: String = "2026-11-27", startHour: Int = 9) -> WorkDay {
    var d = WorkDay(dayKey: key, date: day(key), targets: settings.targets)
    d.start = at(key, startHour)
    d.startSource = .auto
    return d
}

func decide(_ now: Date, day: WorkDay?, events: [CalendarEvent] = [], health: HealthSnapshot = HealthSnapshot(),
            media: MediaState = .clear, activeBreak: Bool = false,
            activeKind: BreakKind? = nil) -> BreakDecision {
    let p = Planner.plan(events: events, date: now, settings: settings, calendar: cal)
    return BreakEngine.decide(now: now, day: day, settings: settings, plan: p, health: health,
                              media: media, activeBreak: activeBreak, activeKind: activeKind,
                              calendar: cal)
}

var engineDay = makeDay()
engineDay.nextBreakDue = at("2026-11-27", 10)
var decision = decide(at("2026-11-27", 9, 30), day: engineDay)
check(!decision.isDue, "break not due before its time")
equal(decision.menuLabel, "30m", "menu shows countdown")

decision = decide(at("2026-11-27", 10, 1), day: engineDay)
check(decision.isDue, "break due at 10:00")
equal(decision.step, .hint, "hint at due time")
equal(decision.exercise?.kind, .squats, "normal energy picks squats")

// MARK: - Active session wording

var activeStanding = decide(at("2026-11-27", 10), day: makeDay(),
                            activeBreak: true, activeKind: .standingBlock)
equal(activeStanding.phase, .inBreak, "a session keeps the in-session phase")
equal(activeStanding.kind, .standingBlock, "the active kind is carried on the decision")
equal(activeStanding.menuLabel, "Standing", "a standing block is not labelled a break")
check(activeStanding.why.contains("Still working"),
      "a standing block says the work continues", activeStanding.why)

var activeBreathing = decide(at("2026-11-27", 10), day: makeDay(),
                             activeBreak: true, activeKind: .boxBreathing)
equal(activeBreathing.menuLabel, "In a break", "box breathing is still a break")
check(activeBreathing.why.contains("Guided"), "a break keeps the guided copy")

var activeWalk = decide(at("2026-11-27", 10), day: makeDay(),
                        activeBreak: true, activeKind: .walkingPad)
equal(activeWalk.menuLabel, "Walking", "the walking pad is a work mode too")
check(!BreakKind.walkingPad.isBreakSession, "walking is not a break session")
check(BreakKind.boxBreathing.isBreakSession, "box breathing is a break session")
equal(BreakKind.lunch.sessionLabel, "At lunch", "lunch has its own label")
equal(BreakKind.custom.sessionNote, "Still working if you are. End it when you're done.",
      "custom gear is described as an activity")

var activeUnknown = decide(at("2026-11-27", 10), day: makeDay(), activeBreak: true)
equal(activeUnknown.menuLabel, "In break", "an unknown active session falls back to break copy")

var standingCallDay = makeDay(startHour: 9)
standingCallDay.nextBreakDue = at("2026-11-27", 17)
decision = decide(at("2026-11-27", 9, 30), day: standingCallDay, events: [standingBlock])
check(decision.suggestedStandingCall?.event.id == "standing-block",
      "the standing suggestion stays available during a late start")
equal(decision.suggestedStandingCall?.minutesRemaining(at: at("2026-11-27", 9, 30)), 30,
      "the suggestion offers only the remaining window")

decision = decide(at("2026-11-27", 10, 5), day: engineDay)
equal(decision.step, .notification, "notification 5 min after due")
decision = decide(at("2026-11-27", 10, 11), day: engineDay)
equal(decision.step, .overlay, "overlay 10 min after due")

var focusDay = engineDay
focusDay.focusUntil = at("2026-11-27", 11)
decision = decide(at("2026-11-27", 10, 12), day: focusDay)
equal(decision.step, .notification, "focus mode caps escalation at notification")

var meetingDay = makeDay()
meetingDay.nextBreakDue = at("2026-11-27", 9, 30)
let meetingEvents = [CalendarEvent(id: "m", title: "Design review", start: at("2026-11-27", 10),
                                   end: at("2026-11-27", 11), attendeeCount: 5)]
decision = decide(at("2026-11-27", 10, 20), day: meetingDay, events: meetingEvents)
check(!decision.isDue, "never due during a meeting")
check(decision.waitingForMeeting != nil, "reports the meeting it waits for")
equal(decision.step, .none, "no escalation during a meeting")

var mediaDay = makeDay()
mediaDay.nextBreakDue = at("2026-11-27", 9, 30)
decision = decide(at("2026-11-27", 10, 20), day: mediaDay,
                  media: MediaState(microphoneInUse: true))
check(!decision.isDue, "microphone pauses escalation")
check(decision.isPausedByMedia, "reports the media pause")
equal(decision.step, .hint, "media pause keeps only the hint")

decision = decide(at("2026-11-27", 10, 20), day: mediaDay,
                  media: MediaState(microphoneInUse: true, openMicrophoneMinutes: 120,
                                    microphoneIgnored: false))
equal(decision.step, .notification, "open mic with no meeting stops at notification")

var ignDay = makeDay()
ignDay.nextBreakDue = at("2026-11-27", 9, 30)
decision = decide(at("2026-11-27", 10, 20), day: ignDay,
                  media: MediaState(microphoneInUse: true, microphoneIgnored: true))
check(decision.isDue, "ignored microphone does not pause")

var snoozeDay = makeDay()
snoozeDay.nextBreakDue = at("2026-11-27", 10)
snoozeDay.snoozedUntil = at("2026-11-27", 10, 15)
snoozeDay.snoozeCount = 1
decision = decide(at("2026-11-27", 10, 5), day: snoozeDay)
check(!decision.isDue, "snoozed break is not due")
equal(decision.snoozesLeft, 1, "snooze limit is counted")

var stressDay = makeDay()
stressDay.nextBreakDue = at("2026-11-27", 9, 30)
decision = decide(at("2026-11-27", 10), day: stressDay,
                  health: HealthSnapshot(stress: 70, bodyBattery: 50))
equal(decision.exercise?.kind, .boxBreathing, "high stress picks box breathing")

var tunedEngineSettings = settings
tunedEngineSettings.exerciseCustomizations["breathing-box"] = boxTuning
let tunedStressDecision = BreakEngine.decide(
    now: at("2026-11-27", 10), day: stressDay, settings: tunedEngineSettings,
    plan: Planner.plan(events: [], date: day("2026-11-27"),
                       settings: tunedEngineSettings, calendar: cal),
    health: HealthSnapshot(stress: 70, bodyBattery: 50),
    media: .clear, activeBreak: false, calendar: cal)
equal(tunedStressDecision.exercise?.minutes(for: 60), 2,
      "the engine suggests the customized breathing length")

var lowDay = makeDay()
lowDay.nextBreakDue = at("2026-11-27", 9, 30)
lowDay.seatedMinutes = 100
let shortGapEvents = [CalendarEvent(id: "x", title: "Sync", start: at("2026-11-27", 10, 1),
                                    end: at("2026-11-27", 10, 20), attendeeCount: 5)]
decision = decide(at("2026-11-27", 9, 30), day: lowDay, events: shortGapEvents,
                  health: HealthSnapshot(stress: 20, bodyBattery: 18))
equal(decision.exercise?.kind, .walkingPad, "low Body Battery picks the walking pad")

var varietyDay = makeDay()
varietyDay.nextBreakDue = at("2026-11-27", 9, 30)
varietyDay.lastBreakKind = .squats
decision = decide(at("2026-11-27", 10), day: varietyDay,
                  health: HealthSnapshot(stress: 20, bodyBattery: 60))
check(decision.exercise?.kind != .squats, "the same exercise does not repeat twice in a row")

let lunchDay = makeDay()
let lunchEvents = [CalendarEvent(id: "a", title: "Morning", start: at("2026-11-27", 9),
                                 end: at("2026-11-27", 11), attendeeCount: 3),
                   CalendarEvent(id: "b", title: "Afternoon", start: at("2026-11-27", 14),
                                 end: at("2026-11-27", 16), attendeeCount: 3)]
decision = decide(at("2026-11-27", 12), day: lunchDay, events: lunchEvents)
check(decision.isDue, "lunch is due in the midday window")
equal(decision.exercise?.kind, .lunch, "lunch wins inside the window")

var skippedLunch = lunchDay
skippedLunch.lunchSkipped = true
decision = decide(at("2026-11-27", 12), day: skippedLunch, events: lunchEvents)
check(decision.exercise?.kind != .lunch, "skipped lunch is not offered again")

var longDay = makeDay()
longDay.nextBreakDue = at("2026-11-27", 17)
let longEvents = [CalendarEvent(id: "long", title: "Design review", start: at("2026-11-27", 9, 30),
                                end: at("2026-11-27", 10, 30), attendeeCount: 5)]
decision = decide(at("2026-11-27", 10, 35), day: longDay, events: longEvents)
check(decision.isDue, "break right after a long block")
if case .afterLongBlock = decision.reason {
    check(true, "long-block reason")
} else {
    check(false, "long-block reason", "\(decision.reason)")
}

decision = decide(at("2026-11-27", 9), day: nil)
equal(decision.phase, .notStarted, "day has not started")
decision = decide(at("2026-11-27", 9), day: makeDay(startHour: 9))
equal(decision.phase, .active, "running day is active")

var offSettings = settings
offSettings.offDays = ["2026-11-27"]
var offDay = makeDay()
offDay.isOff = true
let offDecision = BreakEngine.decide(now: at("2026-11-27", 10), day: offDay, settings: offSettings,
                                     plan: nil, health: HealthSnapshot(), media: .clear,
                                     activeBreak: false, calendar: cal)
equal(offDecision.phase, .dayOff, "off day has no prompts")

// A weekend start is a deliberate choice, not an off day.
var saturdayWork = WorkDay(dayKey: "2026-11-28", date: day("2026-11-28"), targets: settings.targets)
saturdayWork.start = at("2026-11-28", 9)
let saturdayDecision = BreakEngine.decide(now: at("2026-11-28", 10), day: saturdayWork,
                                          settings: settings, plan: nil,
                                          health: HealthSnapshot(), media: .clear,
                                          activeBreak: false, calendar: cal)
equal(saturdayDecision.phase, .active, "a started weekend day keeps prompting")
let unstartedSaturday = BreakEngine.decide(now: at("2026-11-28", 10), day: nil,
                                           settings: settings, plan: nil,
                                           health: HealthSnapshot(), media: .clear,
                                           activeBreak: false, calendar: cal)
equal(unstartedSaturday.phase, .dayOff, "an unstarted weekend stays off")

// MARK: - Demo data, summaries, heat map

var demo = AppState(settings: settings)
DemoData.seed(into: &demo, endingAt: at("2026-11-27", 12), days: 365, calendar: cal)
check(demo.days.count > 200, "demo seeded a year of workdays", "\(demo.days.count) days")
check(!demo.breaks.isEmpty, "demo seeded breaks")

let todayMetrics = Summarizer.metrics(dayKey: "2026-11-27", state: demo)
check(todayMetrics.isWorkday, "today is a workday")
check(todayMetrics.goals.count == 5, "five goals")
check(todayMetrics.breaksTaken > 0, "breaks counted")

// An untouched day record left behind by an edit is not a worked day.
var blankDayState = AppState(settings: settings)
let blankDay = WorkDay(dayKey: "2026-11-27", date: day("2026-11-27"), targets: settings.targets)
blankDayState.days.append(blankDay)
check(!blankDay.hasRecordedContent, "a blank day record has no content")
check(!Summarizer.metrics(dayKey: "2026-11-27", state: blankDayState).hasData,
      "a blank day record is not data")
var startedOnlyState = AppState(settings: settings)
var startedOnly = blankDay
startedOnly.start = at("2026-11-27", 9)
startedOnlyState.days.append(startedOnly)
check(Summarizer.metrics(dayKey: "2026-11-27", state: startedOnlyState).hasData,
      "a started day counts even without activities")

let streak = Summarizer.streak(.reflection, state: demo, today: at("2026-11-27", 12), calendar: cal)
check(streak.current > 3, "reflection streak builds from demo data", "\(streak.current)")

let heatmap = Summarizer.heatmap(state: demo, endingAt: at("2026-11-27", 12), calendar: cal)
equal(heatmap.weeks.count, 52, "52 week columns")
check(heatmap.weeks.allSatisfy { $0.cells.count == 7 }, "seven day rows per week")
check(heatmap.allCells.filter { DayKey.isWeekend($0.date, calendar: cal) }.allSatisfy(\.isOff),
      "weekends are marked off on a Monday–Friday schedule")
check(!heatmap.months.isEmpty, "month labels present")
for metric in HeatmapMetric.allCases {
    equal(heatmap.stats(for: metric).count, 4, "four stats for \(metric.rawValue)")
    check(!heatmap.pattern(for: metric).isEmpty, "pattern for \(metric.rawValue)")
}
check(heatmap.allCells.contains { $0.dayKey == "2026-11-27" }, "today is in the heat map")

let week = Summarizer.week(containing: at("2026-11-27", 12), state: demo, calendar: cal)
equal(week.days.count, 5, "week has five days")
equal(week.days.first.map { DayKey.make($0.date) }, "2026-11-23", "week starts on Monday")

// A custom schedule keeps its weekend day in the week and the heat map.
var saturdaySettings = settings
if let index = saturdaySettings.dayHours.firstIndex(where: { $0.weekday == 7 }) {
    saturdaySettings.dayHours[index].enabled = true
    saturdaySettings.dayHours[index].start = TimeOfDay(hour: 9)
    saturdaySettings.dayHours[index].end = TimeOfDay(hour: 17)
}
var saturdayState = AppState(settings: saturdaySettings)
saturdayState.days.append(WorkDay(dayKey: "2026-11-28", date: day("2026-11-28"),
                                  targets: saturdaySettings.targets))
let saturdayWeek = Summarizer.week(containing: at("2026-11-27", 12),
                                   state: saturdayState, calendar: cal)
check(saturdayWeek.days.contains { DayKey.make($0.date) == "2026-11-28" },
      "a Saturday workday joins the week")
let saturdayHeatmap = Summarizer.heatmap(state: saturdayState, endingAt: at("2026-11-30", 12),
                                         calendar: cal)
let saturdayCell = saturdayHeatmap.allCells.first { $0.dayKey == "2026-11-28" }
check(saturdayCell?.isOff == false, "a Saturday workday is not marked off")
check(!saturdayHeatmap.stats(for: .breaks).isEmpty, "weekend days do not break the stats")
check(!saturdayHeatmap.pattern(for: .breaks).isEmpty, "weekend days do not break the pattern")

// A one-off weekend session is real work even on a Monday–Friday schedule.
var offSaturdayState = AppState(settings: settings)
offSaturdayState.days.append(WorkDay(dayKey: "2026-11-28", date: day("2026-11-28"),
                                     targets: settings.targets))
offSaturdayState.breaks.append(BreakEvent(id: "sat", dayKey: "2026-11-28",
                                          exerciseID: "walk-10", kind: .walkingPad,
                                          plannedAt: at("2026-11-28", 10),
                                          outcome: .done, minutes: 10))
let offSaturdayWeek = Summarizer.week(containing: at("2026-11-27", 12),
                                      state: offSaturdayState, calendar: cal)
check(offSaturdayWeek.workedDays.contains { $0.dayKey == "2026-11-28" },
      "a one-off weekend session counts toward the week")
let offSaturdayHeatmap = Summarizer.heatmap(state: offSaturdayState,
                                            endingAt: at("2026-11-30", 12), calendar: cal)
let offSaturdayCell = offSaturdayHeatmap.allCells.first { $0.dayKey == "2026-11-28" }
check(offSaturdayCell?.isOff == false, "a weekend session is not marked off")

// An explicit day off stays out of the week totals.
var holidayState = AppState(settings: settings)
var holiday = WorkDay(dayKey: "2026-11-26", date: day("2026-11-26"), targets: settings.targets)
holiday.isOff = true
holidayState.days.append(holiday)
holidayState.offDays = ["2026-11-26"]
let holidayWeek = Summarizer.week(containing: at("2026-11-27", 12),
                                  state: holidayState, calendar: cal)
check(!holidayWeek.workedDays.contains { $0.dayKey == "2026-11-26" },
      "an explicit day off is not a worked day")

// Streak must skip off days and weekends.
var streakState = AppState(settings: settings)
for key in ["2026-11-19", "2026-11-20", "2026-11-23", "2026-11-24", "2026-11-25", "2026-11-26"] {
    var d = WorkDay(dayKey: key, date: day(key), targets: settings.targets)
    d.start = at(key, 9)
    if key != "2026-11-26" {
        d.end = at(key, 17)
        streakState.days.append(d)
        streakState.journal.append(JournalEntry(at: at(key, 17), kind: .reflection, text: "x"))
    } else {
        d.isOff = true
        streakState.days.append(d)
    }
}
let skippedStreak = Summarizer.streak(.reflection, state: streakState, today: at("2026-11-27", 12), calendar: cal)
equal(skippedStreak.current, 5, "off day does not break a streak")

// A week in the past shows the streak as it stood then, not today's.
let pastWeek = Summarizer.week(containing: at("2026-11-11", 12), state: streakState, calendar: cal)
equal(pastWeek.streaks.first { $0.goal == .reflection }?.current, 0,
      "a past week keeps its own streak")

// MARK: - Store and export

let temp = FileManager.default.temporaryDirectory.appendingPathComponent("dayline-check-\(UUID().uuidString)")
let store = Store(directory: temp)
var saved = AppState()
saved.journal.append(JournalEntry(at: at("2026-11-27", 17), kind: .reflection, text: "A real thought"))
check(store.save(saved), "store saves")
let loaded = store.load()
equal(loaded.journal.count, 1, "store round-trips")
check(loaded.journal.first?.text == "A real thought", "journal text survives")
let exportFolder = temp.appendingPathComponent("exports")
equal(store.exportJournal(saved, to: exportFolder), 1, "one markdown file per day")
let markdown = JournalExport.markdown(dayKey: "2026-11-27", state: saved)
check(markdown.contains("A real thought"), "markdown export contains the entry")

// A restore only switches state when the backup actually reached the disk.
check(store.backupNow(saved), "backup writes")
saved.journal[0].text = "Changed after the backup"
check(store.save(saved), "newer state saves")
let restoredBackup = store.restoreBackup()
check(restoredBackup?.journal.first?.text == "A real thought",
      "backup restore returns the older snapshot")
equal(store.load().journal.first?.text, "A real thought",
      "restored backup is written to state.json")
if let restoredBackup { saved = restoredBackup }

// Sample data parks the real state instead of overwriting it.
check(store.saveDemoBackup(saved), "pre-demo backup saves")
check(store.loadDemoBackup()?.journal.first?.text == "A real thought",
      "pre-demo backup restores the real journal")
store.removeDemoBackup()
check(store.loadDemoBackup() == nil, "pre-demo backup is removable")

// A session that was running at quit is persisted and can be restored.
saved.liveSession = LiveSession(eventID: "break-1", exerciseID: "standUpStretch",
                                kind: .standUpStretch, startedAt: at("2026-11-27", 9),
                                endsAt: at("2026-11-27", 9, 5),
                                plannedAt: at("2026-11-27", 9), pausedSeconds: 12)
check(store.save(saved), "state with a live session saves")
let reloaded = store.load()
check(reloaded.liveSession?.eventID == "break-1", "live session survives a round-trip")

// One malformed element must not erase the rest of its collection.
let lossyJSON = """
{"version":4,"checkIns":[
 {"id":"ok","at":"2026-11-27T09:00:00Z","energy":2,"mood":2},
 {"id":"broken"}]}
""".data(using: .utf8)!
let lossyDecoder = JSONDecoder()
lossyDecoder.dateDecodingStrategy = .iso8601
let lossyState = try lossyDecoder.decode(AppState.self, from: lossyJSON)
equal(lossyState.checkIns.map(\.id), ["ok"], "a malformed element is dropped, not the array")

// An activity written before the pause, manual and custom fields existed
// still decodes, so its minutes are not lost with the record.
let legacyBreakJSON = """
{"id":"old","dayKey":"2026-11-27","exerciseID":"standUpStretch","kind":"standUpStretch",
 "plannedAt":"2026-11-27T09:00:00Z","escalationStep":1,"outcome":"done","minutes":5}
""".data(using: .utf8)!
let legacyBreak = try lossyDecoder.decode(BreakEvent.self, from: legacyBreakJSON)
equal(legacyBreak.minutes, 5, "an older activity keeps its minutes")
check(legacyBreak.pausedSeconds == nil && legacyBreak.isManual == false
      && legacyBreak.countsAsStanding == nil,
      "missing newer activity fields decode with defaults")

// A pre-onboarding state file belongs to someone who already set Dayline up.
let versionedEncoder = JSONEncoder()
versionedEncoder.dateEncodingStrategy = .iso8601
if var oldFile = try JSONSerialization.jsonObject(
    with: versionedEncoder.encode(saved)) as? [String: Any] {
    oldFile["version"] = 3
    if var oldSettings = oldFile["settings"] as? [String: Any] {
        oldSettings["hasCompletedOnboarding"] = false
        oldFile["settings"] = oldSettings
    }
    let oldData = try JSONSerialization.data(withJSONObject: oldFile)
    let migrated = try lossyDecoder.decode(AppState.self, from: oldData)
    check(migrated.settings.hasCompletedOnboarding,
          "an existing pre-1.2 state skips onboarding")
    // Someone who only changed settings in 1.1 still ran a build without
    // onboarding, so an otherwise empty old file skips it too.
    let settingsOnly = """
    {"version":3,"settings":{"hasCompletedOnboarding":false}}
    """.data(using: .utf8)!
    let migratedEmpty = try lossyDecoder.decode(AppState.self, from: settingsOnly)
    check(migratedEmpty.settings.hasCompletedOnboarding,
          "a settings-only pre-1.2 state skips onboarding")
} else {
    check(false, "pre-1.2 state fixture encodes")
}
try? FileManager.default.removeItem(at: temp)

// MARK: - AI request and privacy

var aiSettings = AISettings()
aiSettings.provider = .custom
aiSettings.baseURL = "http://127.0.0.1:8080/v1"
aiSettings.model = "local-model"
let endpoint = AIClient.endpoint(for: aiSettings)
equal(endpoint?.absoluteString, "http://127.0.0.1:8080/v1/chat/completions", "custom endpoint")

var remoteCleartext = aiSettings
remoteCleartext.baseURL = "http://beast.local:8080/v1"
check(AIClient.endpoint(for: remoteCleartext) == nil, "cleartext remote endpoint rejected")
var fileEndpoint = aiSettings
fileEndpoint.baseURL = "file://localhost/etc/passwd"
check(AIClient.endpoint(for: fileEndpoint) == nil, "non-HTTP custom endpoint rejected")

var anthropic = AISettings()
anthropic.provider = .anthropic
let request = try AIClient.buildRequest(settings: anthropic, apiKey: "secret",
                                        system: "sys", user: "hello")
equal(request.value(forHTTPHeaderField: "x-api-key"), "secret", "Anthropic uses x-api-key")
equal(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01", "Anthropic version header")

let parsed = try AIClient.parseInsight("""
Sure. {"observations": ["Wednesdays cost you."], "suggestions": ["Block 30 min."], "days": ["2026-11-25"]}
""", period: InsightPeriod.lastDays(7, endingAt: at("2026-11-27", 12)), settings: anthropic)
equal(parsed.observations.count, 1, "AI JSON parsed")
equal(parsed.suggestions.first, "Block 30 min.", "AI suggestions parsed")

var privacyState = AppState(settings: settings)
privacyState.journal.append(JournalEntry(at: at("2026-11-27", 12), kind: .free, text: "Private note"))
privacyState.calendarSnapshots["2026-11-27"] = [
    CalendarEvent(id: "1", title: "Secret Acquisition Sync", start: at("2026-11-27", 10),
                  end: at("2026-11-27", 11), attendeeCount: 8)
]
privacyState.settings.ai.shareCalendarTitles = false
let weekPeriod = InsightPeriod.week(containing: at("2026-11-25", 12))
equal(DayKey.make(weekPeriod.end), "2026-11-29", "a weekly insight covers the weekend")
let weeklyState = AppState(settings: settings)
check(InsightPeriod.due(state: weeklyState, now: at("2026-11-26", 16)) == nil,
      "no weekly insight before the last workday")
equal(InsightPeriod.due(state: weeklyState, now: at("2026-11-27", 16)).map { DayKey.make($0.start) },
      "2026-11-23", "the weekly insight waits for Friday afternoon")
equal(InsightPeriod.due(state: weeklyState, now: at("2026-11-28", 9)).map { DayKey.make($0.start) },
      "2026-11-23", "the weekend keeps the same week's insight")
var saturdayInsightSettings = settings
if let index = saturdayInsightSettings.dayHours.firstIndex(where: { $0.weekday == 7 }) {
    saturdayInsightSettings.dayHours[index].enabled = true
}
let saturdayInsightState = AppState(settings: saturdayInsightSettings)
check(InsightPeriod.due(state: saturdayInsightState, now: at("2026-11-27", 16)) == nil,
      "a Saturday workday delays the weekly insight")
equal(InsightPeriod.due(state: saturdayInsightState, now: at("2026-11-28", 16)).map { DayKey.make($0.start) },
      "2026-11-23", "the weekly insight waits for Saturday")
let privateDataset = AIPrompt.dataset(state: privacyState,
                                      period: InsightPeriod.lastDays(7, endingAt: at("2026-11-27", 12)))
check(!privateDataset.contains("Secret Acquisition"), "calendar titles stay local by default")
check(!privateDataset.contains("Private note"), "journal text stays local by default")
privacyState.settings.ai.shareJournalText = true
let journalDataset = AIPrompt.dataset(state: privacyState,
                                      period: InsightPeriod.lastDays(7, endingAt: at("2026-11-27", 12)))
check(journalDataset.contains("Private note"), "journal text is shared when enabled")
privacyState.settings.ai.shareCalendarTitles = true
let sharedDataset = AIPrompt.dataset(state: privacyState,
                                     period: InsightPeriod.lastDays(7, endingAt: at("2026-11-27", 12)))
check(sharedDataset.contains("Secret Acquisition"), "calendar titles shared when enabled")
privacyState.settings.ai.shareJournalText = false
let noJournal = AIPrompt.dataset(state: privacyState,
                                 period: InsightPeriod.lastDays(7, endingAt: at("2026-11-27", 12)))
check(!noJournal.contains("Private note"), "journal text can be withheld")

// MARK: - Sessions and credit

let sessionStart = at("2026-11-27", 9)
let sessionEnd = at("2026-11-27", 9, 10)
var sessionSnapshot = SessionSnapshot(running: true, startedAt: sessionStart,
                                      endsAt: sessionEnd, pausedSeconds: 0, pausedAt: nil)
equal(sessionSnapshot.secondsRemaining(at: at("2026-11-27", 9, 5)), 300, "five minutes left mid-session")
sessionSnapshot.pausedAt = at("2026-11-27", 9, 2)
equal(sessionSnapshot.secondsRemaining(at: at("2026-11-27", 9, 7)), 480, "pause stops the clock")
sessionSnapshot.pausedAt = nil
sessionSnapshot.pausedSeconds = 300
let reduced = SessionReducer.reduce(sessionSnapshot, .extend(minutes: 5), now: at("2026-11-27", 9, 7))
equal(reduced.snapshot.endsAt, at("2026-11-27", 9, 15), "+5 min moves the end")
let timeUp = SessionReducer.reduce(reduced.snapshot, .tick, now: at("2026-11-27", 9, 21))
equal(timeUp.outcome, .timeUp, "tick reports time up")
let pausedFinish = SessionTiming.confirmedMinutes(startedAt: sessionStart, endedAt: at("2026-11-27", 9, 7),
                                                  pausedSeconds: 300)
equal(pausedFinish, 2, "paused minutes are never credited")
equal(SessionReducer.minuted(sessionStart, at("2026-11-27", 9, 12), planned: 10), 10, "late end is capped at the plan")
var pausedAtFinish = SessionSnapshot(running: true, startedAt: sessionStart,
                                     endsAt: sessionEnd, pausedAt: at("2026-11-27", 9, 4))
let pausedDone = SessionReducer.reduce(pausedAtFinish, .finish, now: at("2026-11-27", 9, 9))
equal(pausedDone.creditedMinutes, 4, "ending while paused excludes the running pause")

var creditDay = WorkDay(dayKey: "2026-11-27", date: sessionStart, targets: settings.targets)
BreakAccount.credit(minutes: 20, kind: .walkingPad, to: &creditDay)
equal(creditDay.standingMinutes, 20, "walking lands in the moved bucket once")
equal(creditDay.walkingMinutes, 0, "walking is never added twice")
BreakAccount.credit(minutes: 10, kind: .standingBlock, to: &creditDay)
equal(creditDay.standingMinutes, 30, "standing and walking share one bucket")
BreakAccount.revert(minutes: 20, kind: .walkingPad, from: &creditDay)
equal(creditDay.standingMinutes, 10, "revert removes exactly the credited minutes")

// MARK: Custom equipment and edited activities

var customSettings = AppSettings()
let addedEquipment = CustomEquipment(name: "Rowing machine", minutes: 12, countsAsStanding: true)
customSettings.customEquipment.append(addedEquipment)
let customExercise = ExerciseLibrary.find(addedEquipment.exerciseID, settings: customSettings)
check(customExercise?.kind == .custom, "custom equipment contributes its own exercise")
equal(customExercise?.minutesLow, 12, "the custom exercise keeps the equipment length")
check(ExerciseLibrary.everything(settings: customSettings).count == ExerciseLibrary.all.count + 1,
      "everything lists built-ins plus the custom exercise")
check(ExerciseLibrary.find("not-a-real-exercise", settings: customSettings) == nil,
      "an unknown exercise is not found")
check(customExercise?.displayTitle == "Rowing machine" && BreakKind.custom.title == "Activity",
      "a custom activity shows its own name")

var customDay = WorkDay(dayKey: "2026-11-27", date: sessionStart, targets: settings.targets)
BreakAccount.credit(minutes: 12, kind: .custom, countsAsStanding: true, to: &customDay)
equal(customDay.standingMinutes, 12, "a movement custom activity counts in full")
var halfDay = WorkDay(dayKey: "2026-11-27", date: sessionStart, targets: settings.targets)
BreakAccount.credit(minutes: 12, kind: .custom, countsAsStanding: false, to: &halfDay)
equal(halfDay.standingMinutes, 6, "a non-movement custom activity counts half")
BreakAccount.revert(minutes: 12, kind: .custom, countsAsStanding: true, from: &customDay)
equal(customDay.standingMinutes, 0, "reverting a custom activity removes the credited minutes")

var editDay = WorkDay(dayKey: "2026-11-27", date: sessionStart, targets: settings.targets)
var editBreaks = [
    BreakEvent(id: "a", dayKey: "2026-11-27", exerciseID: "walk-10", kind: .walkingPad,
               plannedAt: sessionStart, outcome: .done, minutes: 10),
    BreakEvent(id: "b", dayKey: "2026-11-27", exerciseID: "stand", kind: .standingBlock,
               plannedAt: sessionStart, outcome: .done, minutes: 15),
    BreakEvent(id: "c", dayKey: "2026-11-27", exerciseID: "squats-10", kind: .squats,
               plannedAt: sessionStart, outcome: .skipped, minutes: 0),
]
BreakAccount.rebuild(day: &editDay, breaks: editBreaks)
equal(editDay.standingMinutes, 25, "rebuild sums the finished activities")
editBreaks[1].minutes = 5
BreakAccount.rebuild(day: &editDay, breaks: editBreaks)
equal(editDay.standingMinutes, 15, "editing one activity re-derives the day once")
editBreaks.removeAll { $0.id == "a" }
BreakAccount.rebuild(day: &editDay, breaks: editBreaks)
equal(editDay.standingMinutes, 5, "deleting an activity removes only its minutes")
var editEvent = BreakEvent(id: "d", dayKey: "2026-11-27", exerciseID: addedEquipment.exerciseID,
                           kind: .custom, plannedAt: sessionStart, title: "Rowing machine",
                           countsAsStanding: true)
equal(editEvent.displayTitle, "Rowing machine", "a logged custom activity keeps its title")
editEvent.title = nil
equal(editEvent.displayTitle, "Activity", "a logged activity falls back to its kind")

// "Ate at desk" is derived from the activities, so removing the skip brings
// the lunch prompt back instead of hiding it for the rest of the day.
var lunchSkipDay = WorkDay(dayKey: "2026-11-27", date: sessionStart, targets: settings.targets)
var lunchBreaks = [
    BreakEvent(id: "lunch-skip", dayKey: "2026-11-27", exerciseID: "lunch-30",
               kind: .lunch, plannedAt: sessionStart, outcome: .skipped,
               skipReason: .ateAtDesk, minutes: 0),
]
BreakAccount.rebuild(day: &lunchSkipDay, breaks: lunchBreaks)
check(lunchSkipDay.lunchSkipped, "an ate-at-desk skip marks lunch skipped")
lunchBreaks.removeAll()
BreakAccount.rebuild(day: &lunchSkipDay, breaks: lunchBreaks)
check(!lunchSkipDay.lunchSkipped, "deleting the skip brings the lunch prompt back")

var confirmState = AppState(settings: settings)
var waiting = BreakEvent(dayKey: "2026-11-26", exerciseID: "stand", kind: .standingBlock,
                         plannedAt: at("2026-11-26", 15), startedAt: at("2026-11-26", 15),
                         endedAt: at("2026-11-26", 15, 15), outcome: .planned,
                         minutes: 15, needsConfirmation: true)
confirmState.breaks.append(waiting)
check(confirmState.unresolvedConfirmations().count == 1, "yesterday's ending stays in the queue")
waiting.outcome = .done
waiting.needsConfirmation = false
confirmState.breaks = [waiting]
check(confirmState.unresolvedConfirmations().isEmpty, "resolved endings leave the queue")

let lead = StandingSuggestion(event: CalendarEvent(id: "call", title: "Review",
                                                   start: at("2026-11-27", 10),
                                                   end: at("2026-11-27", 11)),
                              target: .desk, rule: StandingRule(kind: .minimumLength), leadMinutes: 10)
equal(lead.suggestAt, at("2026-11-27", 9, 58), "standing call surfaces two minutes ahead")

// MARK: - Meetings

func meetingEvent(_ id: String, _ key: String, _ from: Int, _ to: Int,
                  attendees: Int = 4, response: MeetingResponse? = nil,
                  title: String = "Sync") -> CalendarEvent {
    CalendarEvent(id: id, title: title, start: at(key, from), end: at(key, to),
                  attendeeCount: attendees, otherAttendeeCount: max(0, attendees - 1),
                  myResponse: response)
}

var meetingState = AppState(settings: settings)
meetingState.calendarSnapshots = [
    "2026-11-23": [
        meetingEvent("mon", "2026-11-23", 10, 11, response: .accepted),
        CalendarEvent(id: "solo", title: "Focus block", start: at("2026-11-23", 12),
                      end: at("2026-11-23", 13), attendeeCount: 1, otherAttendeeCount: 0),
    ],
    "2026-11-24": [
        meetingEvent("tue", "2026-11-24", 10, 11, response: .tentative),
        CalendarEvent(id: "free", title: "Optional", start: at("2026-11-24", 14),
                      end: at("2026-11-24", 15), isBusy: false, attendeeCount: 3),
        CalendarEvent(id: "declined", title: "Declined", start: at("2026-11-24", 15),
                      end: at("2026-11-24", 16), isDeclined: true, attendeeCount: 3),
    ],
    "2026-11-25": [
        meetingEvent("wed1", "2026-11-25", 9, 10, response: .accepted),
        CalendarEvent(id: "wed2", title: "Sync", start: at("2026-11-25", 9, 30),
                      end: at("2026-11-25", 10, 30), attendeeCount: 4,
                      otherAttendeeCount: 3, myResponse: .accepted),
        meetingEvent("unanswered", "2026-11-25", 16, 17, response: .needsAction),
    ],
    "2026-11-26": [
        meetingEvent("thu", "2026-11-26", 13, 14, response: .accepted),
    ],
    "2026-11-27": [
        meetingEvent("fri", "2026-11-27", 9, 10, response: .accepted),
    ],
    "2026-11-16": [
        meetingEvent("lastmon", "2026-11-16", 10, 11, response: .accepted),
    ],
    "2026-11-17": [
        meetingEvent("lasttue", "2026-11-17", 10, 11, response: .accepted),
    ],
    "2026-11-30": [
        meetingEvent("nextmon", "2026-11-30", 9, 17, response: .accepted),
    ],
    "2026-12-01": [
        meetingEvent("nexttue", "2026-12-01", 9, 15, response: .accepted),
    ],
    "2026-12-02": [
        meetingEvent("nextwed", "2026-12-02", 9, 11, response: .accepted),
    ],
]

let meetingNow = at("2026-11-27", 15)
let meetingAnalysis = Meetings.analyze(state: meetingState, now: meetingNow, calendar: cal)
equal(meetingAnalysis.current.acceptedMeetings, 5, "accepted meetings exclude tentative and unanswered")
equal(meetingAnalysis.current.tentativeMeetings, 1, "tentative meetings are counted separately")
equal(meetingAnalysis.current.occupiedMinutes, 330, "overlapping meetings count once in occupied hours")
equal(meetingAnalysis.current.conflictCount, 1, "one overlapping block is one conflict")
equal(meetingAnalysis.current.conflictMinutes, 30, "conflict minutes are measured on the overlap")
equal(meetingAnalysis.current.scheduledMinutes, 360, "scheduled minutes add every included meeting")
check(meetingAnalysis.current.exceptions.contains { $0.eventID == "solo" && $0.reason == .noOtherParticipants },
      "solo blocks are listed as exceptions")
check(meetingAnalysis.current.exceptions.contains { $0.eventID == "declined" && $0.reason == .declined },
      "declined events are listed as exceptions")
check(meetingAnalysis.current.exceptions.contains { $0.eventID == "free" && $0.reason == .free },
      "free events are listed as exceptions")
check(meetingAnalysis.current.exceptions.contains { $0.eventID == "unanswered" && $0.reason == .noResponse },
      "unanswered events are listed as exceptions")
check(!meetingAnalysis.current.exceptions.contains { $0.eventID == "mon" },
      "accepted meetings are not exceptions")
equal(Int(meetingAnalysis.current.loadPercent.rounded()), 14, "load is occupied minutes over a fixed 40 h week")
equal(meetingAnalysis.comparison.currentMinutes, 270, "comparison stops before today")
equal(meetingAnalysis.comparison.previousMinutes, 120, "comparison uses the same completed weekdays last week")
equal(meetingAnalysis.comparison.deltaMinutes, 150, "comparison reports the increase")
equal(meetingAnalysis.next.occupiedMinutes, 960, "next week is a full forecast")
equal(meetingAnalysis.warning?.occupiedMinutes, 960, "next week crossing the limit warns")
check(meetingAnalysis.warning?.weekKey == Meetings.weekKey(for: day("2026-11-30"), calendar: cal),
      "warning points at next week")
check(meetingAnalysis.history.contains { $0.weekKey == Meetings.weekKey(for: day("2026-11-16"), calendar: cal) },
      "history includes last week")

let noWarning = Meetings.warning(for: meetingAnalysis.last, settings: settings)
check(noWarning == nil, "a light week does not warn")

let mondayAnalysis = Meetings.analyze(state: meetingState, now: at("2026-11-30", 10), calendar: cal)
equal(mondayAnalysis.comparison.completedWeekdays, 0, "Monday has no completed weekdays to compare")
check(!mondayAnalysis.comparison.hasComparison, "Monday does not claim a week-over-week comparison")
equal(mondayAnalysis.comparison.summary, "No completed workdays yet this week.",
      "Monday explains why there is no comparison")
check(!mondayAnalysis.history.contains { $0.weekKey == mondayAnalysis.current.weekKey },
      "Monday history holds finished weeks only")

let weekendAnalysis = Meetings.analyze(state: meetingState, now: at("2026-11-28", 10), calendar: cal)
check(weekendAnalysis.history.contains { $0.weekKey == weekendAnalysis.current.weekKey },
      "the week joins history once the weekend starts")

// A Saturday workday keeps Saturday in the week and stays open through it.
var saturdayMeetingSettings = settings
if let index = saturdayMeetingSettings.dayHours.firstIndex(where: { $0.weekday == 7 }) {
    saturdayMeetingSettings.dayHours[index].enabled = true
}
let saturdayMeeting = Meetings.weekStats(
    weekStart: day("2026-11-23"),
    events: [meetingEvent("satcall", "2026-11-28", 10, 11)],
    settings: saturdayMeetingSettings,
    now: at("2026-11-28", 15), calendar: cal)
check(saturdayMeeting.days.contains { $0.dayKey == "2026-11-28" },
      "a Saturday workday appears in the meeting week")
equal(saturdayMeeting.occupiedMinutes, 60, "Saturday meetings count")
check(!Meetings.isWeekComplete(now: at("2026-11-28", 15),
                               settings: saturdayMeetingSettings, calendar: cal),
      "a Saturday workday keeps the week open")
check(Meetings.isWeekComplete(now: at("2026-11-29", 15),
                              settings: saturdayMeetingSettings, calendar: cal),
      "the week completes after its last workday")
var saturdayFreezeState = AppState(settings: saturdayMeetingSettings)
saturdayFreezeState.calendarSnapshots["2026-11-28"] = [meetingEvent("satcall", "2026-11-28", 10, 11)]
_ = Meetings.freezeCompletedWeeks(in: &saturdayFreezeState, now: at("2026-11-28", 15), calendar: cal)
check(saturdayFreezeState.meetingWeeks[Meetings.weekKey(for: day("2026-11-23"), calendar: cal)] == nil,
      "Saturday work is not frozen before the day ends")

var talkStats = Meetings.weekStats(
    weekStart: day("2026-11-23"),
    events: [meetingEvent("call", "2026-11-24", 10, 11)],
    talkSessions: [
        TalkSession(start: at("2026-11-24", 10, 5), end: at("2026-11-24", 10, 35),
                    appName: "Slack", usedMicrophone: true),
        TalkSession(start: at("2026-11-26", 15), end: at("2026-11-26", 15, 20),
                    appName: "Google Chrome", usedCamera: true),
    ],
    settings: settings, now: meetingNow, calendar: cal)
equal(talkStats.occupiedMinutes, 50, "detected calls replace scheduled time and add ad-hoc time once")
equal(talkStats.actualTalkMinutes, 50, "detected talk time is recorded")
equal(talkStats.adHocMinutes, 20, "a call without a calendar match is ad-hoc")
equal(talkStats.scheduledMinutes, 60, "scheduled minutes stay available for comparison")

var noCallSettings = settings
noCallSettings.meetingCountDetectedCalls = false
let noCallStats = Meetings.weekStats(
    weekStart: day("2026-11-23"),
    events: [meetingEvent("call", "2026-11-24", 10, 11)],
    talkSessions: [TalkSession(start: at("2026-11-24", 10, 5), end: at("2026-11-24", 10, 35),
                               appName: "Slack", usedMicrophone: true)],
    settings: noCallSettings, now: meetingNow, calendar: cal)
equal(noCallStats.occupiedMinutes, 60, "turning call detection off falls back to the calendar")
equal(noCallStats.adHocMinutes, 0, "turning call detection off drops ad-hoc calls")

let longCallStats = Meetings.weekStats(
    weekStart: day("2026-11-23"),
    events: [meetingEvent("call", "2026-11-24", 10, 11)],
    talkSessions: [TalkSession(start: at("2026-11-24", 10), end: at("2026-11-24", 11, 30),
                               appName: "Zoom", usedCamera: true)],
    settings: settings, now: meetingNow, calendar: cal)
equal(longCallStats.occupiedMinutes, 90, "a call longer than its calendar block keeps the extra time")
equal(longCallStats.adHocMinutes, 30, "only the tail outside the meeting is ad-hoc")

var freezeState = AppState(settings: settings)
freezeState.calendarSnapshots["2026-11-16"] = [meetingEvent("frozen", "2026-11-16", 10, 11)]
_ = Meetings.freezeCompletedWeeks(in: &freezeState, now: meetingNow, calendar: cal)
let frozenKey = Meetings.weekKey(for: day("2026-11-16"), calendar: cal)
check(freezeState.meetingWeeks[frozenKey]?.frozen == true, "completed weeks are frozen")
equal(freezeState.meetingWeeks[frozenKey]?.occupiedMinutes, 60, "the frozen snapshot keeps its numbers")
freezeState.calendarSnapshots["2026-11-16"] = []
_ = Meetings.freezeCompletedWeeks(in: &freezeState, now: meetingNow, calendar: cal)
equal(freezeState.meetingWeeks[frozenKey]?.occupiedMinutes, 60, "later calendar edits do not rewrite a frozen week")

check(MeetingDetection.shouldCount(camera: false, microphone: true, microphoneIgnored: false,
                                   bundleID: "com.tinyspeck.slackmacgap", appIsFrontmost: false),
      "Slack microphone activity counts in the background")
check(!MeetingDetection.shouldCount(camera: false, microphone: true, microphoneIgnored: true,
                                    bundleID: "com.tinyspeck.slackmacgap", appIsFrontmost: false),
      "an ignored microphone user does not count")
check(!MeetingDetection.shouldCount(camera: false, microphone: true, microphoneIgnored: false,
                                    bundleID: "com.apple.Safari", appIsFrontmost: false),
      "a background browser with only the microphone does not count")
check(MeetingDetection.shouldCount(camera: false, microphone: true, microphoneIgnored: false,
                                   bundleID: "com.apple.Safari", appIsFrontmost: true),
      "a frontmost browser call counts")
check(MeetingDetection.shouldCount(camera: true, microphone: false, microphoneIgnored: false,
                                   bundleID: "com.apple.Safari", appIsFrontmost: false),
      "a browser using the camera counts")
check(!MeetingDetection.shouldCount(camera: true, microphone: false, microphoneIgnored: false,
                                    bundleID: "com.apple.Notes", appIsFrontmost: true),
      "an unrelated app never counts")

// MARK: - Result

print("Ran \(checks) checks.")
if failures.isEmpty {
    print("All checks passed.")
    exit(0)
} else {
    print("\(failures.count) failed:")
    for f in failures { print("  ✗ \(f)") }
    exit(1)
}
