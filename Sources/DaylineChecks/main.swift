import Foundation
import DaylineCore

// A tiny check runner. XCTest ships with Xcode, which this Mac does not have,
// so the same assertions live in an executable (`swift run dayline-checks`).

nonisolated(unsafe) var checks = 0
nonisolated(unsafe) var failures: [String] = []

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

// MARK: - Mood words and drivers

// A check-in from before several words were allowed keeps its one word.
equal(clampedCheckIn.words, ["Tired"], "an old single word becomes the word list, spelled like the built-in word")
equal(clampedCheckIn.word, "Tired", "and stays readable as the first word")
check(clampedCheckIn.drivers.isEmpty, "an old check-in has no drivers")

// The word is optional.
let wordless = CheckIn(at: at("2026-11-27", 9), energy: 3, mood: 4, source: .manual)
check(wordless.words.isEmpty && wordless.word.isEmpty, "a check-in saves without a word")
equal(wordless.label, "Energized", "a wordless check-in is shown as its quadrant")
equal(wordless.title, "Energized · focused", "and its title does not repeat the quadrant")

// Up to three words, no blanks or repeats.
let manyWords = CheckIn(at: at("2026-11-27", 9), energy: 3, mood: 4,
                        words: ["Focused", " focused ", "", "Weary", "side  quest", "Calm"],
                        drivers: [.workload, .sleep, .workload], source: .manual)
equal(manyWords.words, ["Focused", "Weary", "Side quest"], "words are cleaned, de-duplicated and capped at three")
equal(manyWords.word, "Focused", "the first word is the one older builds read")
equal(manyWords.label, "Focused, Weary, Side quest", "the label joins the words")
equal(manyWords.drivers, [.sleep, .workload], "drivers are de-duplicated into list order")
let wordEncoder = JSONEncoder()
wordEncoder.dateEncodingStrategy = .iso8601
let roundTrip = try checkInDecoder.decode(CheckIn.self, from: wordEncoder.encode(manyWords))
equal(roundTrip, manyWords, "words and drivers survive a save and load")
let futureDriverJSON = """
{"id":"c2","at":"2026-11-27T09:00:00Z","energy":2,"mood":2,"words":["Flat","Foggy"],
 "drivers":["sleep","moon-phase"],"source":"manual"}
""".data(using: .utf8)!
let futureDriver = try checkInDecoder.decode(CheckIn.self, from: futureDriverJSON)
equal(futureDriver.drivers, [.sleep], "an unknown driver is dropped, not the check-in")
equal(futureDriver.words, ["Flat", "Foggy"], "and the words are kept")

// Every tile has its own words.
for energy in 1...4 {
    for mood in 1...4 {
        check(MoodVocabulary.tileWords(energy: energy, mood: mood).count >= 4,
              "tile \(energy)/\(mood) offers at least four words")
    }
}
equal(Set(MoodVocabulary.allWords.map { $0.lowercased() }).count, MoodVocabulary.allWords.count,
      "no built-in word appears twice")
for quadrant in MoodQuadrant.allCases {
    check(quadrant.words.count >= 14, "\(quadrant.name) has at least 14 words")
}
let oldWords: [MoodQuadrant: [String]] = [
    .tenseWired: ["Tense", "Wired", "Anxious", "Irritated", "Frustrated", "Overwhelmed"],
    .energizedFocused: ["Focused", "Upbeat", "Sharp", "Motivated", "Driven", "Engaged"],
    .drainedFlat: ["Drained", "Flat", "Foggy", "Weary", "Sluggish", "Detached"],
    .calmContent: ["Calm", "Content", "Steady", "Settled", "Relaxed", "At ease"],
]
for (quadrant, words) in oldWords {
    check(words.allSatisfy(quadrant.words.contains), "\(quadrant.name) keeps every word it had before")
}
check(MoodVocabulary.tileWords(energy: 4, mood: 1) != MoodVocabulary.tileWords(energy: 3, mood: 2),
      "two tiles of one quadrant offer different words")

// What a tile offers: its own words, then the rest of the quadrant behind "More".
let plainOffer = MoodVocabulary.suggestions(energy: 3, mood: 3)
equal(plainOffer.primary, ["Focused", "Engaged", "Curious", "Productive"], "a tile leads with its own words")
equal(Set(plainOffer.primary + plainOffer.more), Set(MoodQuadrant.energizedFocused.words),
      "and the rest of the quadrant sits behind More")
check(Set(plainOffer.primary).isDisjoint(with: plainOffer.more), "no word is offered twice")
let usedHistory = [
    CheckIn(at: at("2026-11-24", 9), energy: 3, mood: 3, words: ["Curious", "In flow"], source: .manual),
    CheckIn(at: at("2026-11-25", 9), energy: 3, mood: 3, words: ["Curious", "in flow"], source: .manual),
    CheckIn(at: at("2026-11-26", 9), energy: 3, mood: 4, words: ["Tired"], source: .manual),
    CheckIn(at: at("2026-11-26", 15), energy: 1, mood: 1, words: ["Numb"], source: .manual),
]
let learnedOffer = MoodVocabulary.suggestions(energy: 3, mood: 3, history: usedHistory)
equal(learnedOffer.primary.first, "Curious", "the most-used word moves to the front")
check(learnedOffer.primary.contains("In flow"), "a word you typed is offered again in its quadrant")
check(learnedOffer.primary.contains("Tired"), "so is a built-in word borrowed from another quadrant")
check(!learnedOffer.primary.contains("Numb") && !learnedOffer.more.contains("Numb"),
      "a word typed in another quadrant stays there")
equal(learnedOffer.primary.filter { $0.lowercased() == "in flow" }.count, 1, "two spellings are one word")
let keptOffer = MoodVocabulary.suggestions(energy: 4, mood: 4, selected: ["Focused"])
check(keptOffer.primary.contains("Focused") && !keptOffer.more.contains("Focused"),
      "a picked word stays visible when the tile changes")

// Typed words.
equal(MoodVocabulary.clean("  focused "), "Focused", "a typed built-in word takes the built-in spelling")
equal(MoodVocabulary.clean("in   the zone"), "In the zone", "a typed word is single-spaced and capitalised")
equal(MoodVocabulary.clean("IN FLOW", known: ["In flow"]), "In flow", "a typed word takes its earlier spelling")
equal(MoodVocabulary.clean("   "), nil, "an empty word is no word")
equal(MoodVocabulary.clean(String(repeating: "a", count: 60))?.count, MoodVocabulary.maxWordLength,
      "a typed word is capped")
equal(MoodVocabulary.phrase(["Focused", "Weary", "Calm"]), "focused, weary and calm", "words read as a phrase")

// The day's summary.
var wordState = AppState(settings: settings)
wordState.checkIns = [
    CheckIn(at: at("2026-11-27", 9), energy: 2, mood: 2, words: ["Foggy"], drivers: [.sleep], source: .morning),
    CheckIn(at: at("2026-11-27", 15), energy: 3, mood: 4, drivers: [.exercise], source: .afterLunch),
]
let wordMetrics = Summarizer.metrics(dayKey: "2026-11-27", state: wordState)
equal(wordMetrics.moodWord, "Energized", "a day whose last check-in has no word shows its quadrant")
check(wordMetrics.moodWords.isEmpty, "and reports no picked words")
equal(wordMetrics.moodDrivers, [.sleep, .exercise], "the day carries every driver named in it")
equal(MoodQuadrant.energizedFocused.title(word: wordMetrics.moodWord), "Energized · focused",
      "a heat-map cell does not print the quadrant twice")
equal(MoodQuadrant.drainedFlat.title(word: "Foggy"), "Foggy · Drained · flat", "a real word leads the title")
let wordExport = JournalExport.markdown(dayKey: "2026-11-27", state: wordState)
check(wordExport.contains("· Foggy** (energy 2/4, mood 2/4, Drained · flat, driven by Sleep)"),
      "the journal export names the drivers", wordExport)
check(wordExport.contains("· Energized** (energy 3/4, mood 4/4"), "and a wordless check-in by its quadrant")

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
equal(SessionTiming.confirmedMinutes(startedAt: at("2026-11-27", 10),
                                     endedAt: at("2026-11-27", 10)),
      0, "a started-and-stopped session credits nothing")
equal(SessionTiming.confirmedMinutes(startedAt: at("2026-11-27", 10),
                                     endedAt: at("2026-11-27", 10, 1), pausedSeconds: 60),
      0, "a fully paused minute credits nothing")

// A cancelled event is not busy, so it neither blocks gaps nor counts as a
// meeting. The Meetings tab already ignored it; the planner must agree.
let cancelledEvent = CalendarEvent(id: "cancelled", title: "Cancelled",
                                   start: at("2026-11-27", 10), end: at("2026-11-27", 11),
                                   attendeeCount: 5, isCancelled: true)
check(!cancelledEvent.blocksTime, "cancelled events do not block time")
let focusOnly = CalendarEvent(id: "focus", title: "Focus block",
                              start: at("2026-11-27", 10), end: at("2026-11-27", 11),
                              attendeeCount: 0)
check(focusOnly.blocksTime, "a focus block still blocks time")
equal(Meetings.minutes([focusOnly]), 0, "a focus block is not a meeting")
equal(Meetings.minutes([cancelledEvent]), 0, "a cancelled call is not a meeting")
equal(Meetings.minutes([cancelledEvent, focusOnly, standup]), 30,
      "meeting minutes count only real meetings")

// Hand-edited values are clamped where they enter the model.
let wideTime = try JSONDecoder().decode(TimeOfDay.self, from: Data(#"{"minutes":3000}"#.utf8))
equal(wideTime, TimeOfDay(hour: 23, minute: 59), "TimeOfDay clamps on decode")

var outOfRange = AppSettings()
outOfRange.moveIntervalMin = -30
outOfRange.moveIntervalMax = 9999
outOfRange.snoozeMinutes = 0
let repaired = outOfRange.clamped()
check(repaired.moveIntervalMin >= 20, "a negative interval is repaired")
check(repaired.moveIntervalMax >= repaired.moveIntervalMin && repaired.moveIntervalMax <= 480,
      "an oversized interval is repaired")
equal(repaired.snoozeMinutes, 1, "a zero snooze is repaired")

// The old sentinel for "no calendars selected" is migrated and understood.
let noCalendars = try JSONDecoder().decode(AppSettings.self,
                                           from: Data(#"{"selectedCalendarIDs":[""]}"#.utf8))
check(noCalendars.hasNoCalendars, "an all-off calendar selection survives decoding")
let sentinelWithID = try JSONDecoder().decode(
    AppSettings.self,
    from: Data(#"{"selectedCalendarIDs":["", "work"]}"#.utf8))
equal(sentinelWithID.selectedCalendarIDs, ["work"],
      "the old empty sentinel is dropped next to a real calendar")
var sentinelWithRealID = AppSettings()
sentinelWithRealID.selectedCalendarIDs = [AppSettings.noCalendarsID, "work"]
equal(sentinelWithRealID.clamped().selectedCalendarIDs, [AppSettings.noCalendarsID],
      "an explicit none overrides a stale real calendar ID")

// A night shift ends on the following morning.
var night = AppSettings()
night.dayHours = (1...7).map {
    DayHoursSetting(weekday: $0, enabled: $0 == 3, start: TimeOfDay(hour: 22),
                    end: TimeOfDay(hour: 6))
}
let nightRange = night.workRange(for: day("2026-11-24"), calendar: cal)!
check(nightRange.end > nightRange.start, "an overnight shift does not invert")
equal(TimeRange.minutesBetween(nightRange.start, nightRange.end), 480,
      "an overnight shift is eight hours, not sixteen")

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

check(MeetingDetection.isIgnoredMicrophoneUser("anomaly.hex", userList: []),
      "a dictation app is ignored without being on the user's list")
check(MeetingDetection.isIgnoredMicrophoneUser("com.example.recorder", userList: ["com.example.recorder"]),
      "an app on the user's list is ignored")
check(!MeetingDetection.isIgnoredMicrophoneUser("us.zoom.xos", userList: []),
      "a call app is not ignored")
check(!MeetingDetection.isIgnoredMicrophoneUser(nil, userList: ["anomaly.hex"]),
      "an unidentified microphone user still counts")
equal(MediaState(microphoneInUse: true, microphoneBundleID: "com.example.recorder",
                 microphoneAppName: "Recorder").ignorableMicrophoneApp?.name, "Recorder",
      "a non-call app holding the microphone can be ignored from the popover")
check(MediaState(microphoneInUse: true, microphoneBundleID: "us.zoom.xos").ignorableMicrophoneApp == nil,
      "a call app is never offered for ignoring")
check(MediaState(cameraInUse: true, microphoneInUse: true,
                 microphoneBundleID: "com.example.recorder").ignorableMicrophoneApp == nil,
      "no ignore offer while the camera is also on")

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

// A lunch window whose end is earlier than its start wraps past midnight. The
// planner already handled it; the engine used to read it as an empty window.
var lateLunchSettings = settings
lateLunchSettings.lunchWindowStart = TimeOfDay(hour: 16)
lateLunchSettings.lunchWindowEnd = TimeOfDay(hour: 15)
lateLunchSettings.lunchTargetMinutes = 20
let lateLunchPlan = Planner.plan(events: [], date: day("2026-11-27"),
                                 settings: lateLunchSettings, calendar: cal)
let lateLunchDecision = BreakEngine.decide(
    now: at("2026-11-27", 16, 30), day: makeDay(), settings: lateLunchSettings,
    plan: lateLunchPlan, health: HealthSnapshot(), media: .clear,
    activeBreak: false, calendar: cal)
equal(lateLunchDecision.exercise?.kind, .lunch,
      "a lunch window that crosses midnight still prompts")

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
check(saturdayDecision.isDue, "a manually started weekend day reaches a due break")
check(saturdayDecision.exercise != nil, "a manually started weekend day offers an exercise")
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

// Backfilled calendar events are the record for days the app was not running.
// The stored WorkDay cache must not turn that history into zero meeting hours.
var historyState = AppState(settings: settings)
historyState.calendarSnapshots["2026-11-25"] = [
    CalendarEvent(id: "h1", title: "Planning", start: at("2026-11-25", 10),
                  end: at("2026-11-25", 11), attendeeCount: 4),
    CalendarEvent(id: "h2", title: "Focus", start: at("2026-11-25", 13),
                  end: at("2026-11-25", 15), attendeeCount: 0),
]
let historyMetrics = Summarizer.metrics(dayKey: "2026-11-25", state: historyState)
equal(historyMetrics.meetingMinutes, 60,
      "meeting minutes come from stored calendar snapshots")
equal(historyMetrics.longestBackToBackMinutes, 60,
      "back-to-back minutes come from stored calendar snapshots")

// Deselecting a calendar prunes its events to an empty snapshot. The stale
// WorkDay cache must not resurrect those meeting hours.
var clearedDay = WorkDay(dayKey: "2026-11-25", date: day("2026-11-25"), targets: settings.targets)
clearedDay.meetingMinutes = 120
var clearedState = AppState(settings: settings)
clearedState.calendarSnapshots["2026-11-25"] = []
clearedState.days.append(clearedDay)
equal(Summarizer.metrics(dayKey: "2026-11-25", state: clearedState).meetingMinutes, 0,
      "an empty snapshot wins over the cached meeting total")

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
equal(lossyState.loadDropCount, 1, "a dropped element is counted for the load note")

// A day written before targets or totals existed still opens with defaults
// instead of vanishing from the history.
let sparseDayJSON = """
{"version":4,"days":[{"dayKey":"2026-11-27","date":"2026-11-27T00:00:00Z"}]}
""".data(using: .utf8)!
let sparseDay = try lossyDecoder.decode(AppState.self, from: sparseDayJSON)
equal(sparseDay.days.count, 1, "a sparse day is kept")
equal(sparseDay.days.first?.standingMinutes, 0, "a missing total defaults to zero")
check(sparseDay.days.first?.targets.standingMinutes == AppSettings().targets.standingMinutes,
      "a missing target falls back to the default")

// A corrupt main file is parked, and the backup is restored rather than
// starting from an empty state.
let corruptDirectory = FileManager.default.temporaryDirectory
    .appendingPathComponent("dayline-corrupt-\(UUID().uuidString)", isDirectory: true)
let corruptStore = Store(directory: corruptDirectory)
var backupState = AppState()
backupState.journal = [JournalEntry(at: at("2026-11-27", 10), kind: .free, text: "kept")]
_ = corruptStore.backupNow(backupState)
try? "not json at all".data(using: .utf8)?
    .write(to: corruptDirectory.appendingPathComponent("state.json"))
let recovered = corruptStore.load()
equal(recovered.journal.first?.text, "kept", "a corrupt file loads the backup")
let quarantined = (try? FileManager.default.contentsOfDirectory(atPath: corruptDirectory.path))?
    .filter { $0.hasPrefix("state.corrupt-") } ?? []
check(!quarantined.isEmpty, "the corrupt file is parked, not deleted")
try? FileManager.default.removeItem(at: corruptDirectory)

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

// An error body is provider-controlled. Only its labelled message may reach
// the UI; keys, request echoes and internal URLs stay out.
let leakyBody = #"{"error":{"message":"rate limited"},"echo":"sk-proj-secret/auth"}"#
let leakyError = AIError.http(500, leakyBody).errorDescription ?? ""
check(leakyError.contains("rate limited"), "the provider message is shown")
check(!leakyError.contains("sk-proj-secret"), "the raw response body is not shown")
check(!leakyError.contains("auth"), "unrelated body fields are not shown")

let nullContent = Data(#"{"choices":[{"finish_reason":"stop","message":{"content":null}}]}"#.utf8)
do {
    _ = try AIClient.extractText(provider: .openai, data: nullContent)
    check(false, "null content should not read as text")
} catch {
    check(true, "null content reports a readable error")
}
let parts = Data(#"{"choices":[{"finish_reason":"stop","message":{"content":[{"type":"text","text":"Hello"},{"type":"text","text":"world"}]}}]}"#.utf8)
equal(try AIClient.extractText(provider: .openai, data: parts), "Hello\nworld",
      "content-part arrays are joined")
let filtered = Data(#"{"choices":[{"finish_reason":"content_filter","message":{"content":null}}]}"#.utf8)
do {
    _ = try AIClient.extractText(provider: .openai, data: filtered)
    check(false, "a filtered answer should throw")
} catch {
    check(error.localizedDescription.contains("filtered"), "the filter reason is reported")
}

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

// AI retries: a 429/5xx is attempted twice more before the provider's answer
// is shown. The transport mock also proves a long Retry-After is not waited
// on, so a provider cannot stall the app for minutes.
final class FlakyTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var storedCalls = 0
    private let failures: Int
    private let retryAfter: String?

    init(failures: Int, retryAfter: String? = "0") {
        self.failures = failures
        self.retryAfter = retryAfter
    }

    var calls: Int {
        lock.withLock { storedCalls }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let call = lock.withLock {
            storedCalls += 1
            return storedCalls
        }
        let code = call <= failures ? 500 : 200
        var headers: [String: String] = ["Content-Type": "application/json"]
        if let retryAfter { headers["Retry-After"] = retryAfter }
        let http = HTTPURLResponse(url: request.url!, statusCode: code,
                                   httpVersion: "HTTP/1.1", headerFields: headers)!
        if code == 500 { return (Data(), http) }
        return (Data(#"{"choices":[{"message":{"content":"OK"}}]}"#.utf8), http)
    }
}

var retrySettings = AISettings()
retrySettings.provider = .openai
let flaky = FlakyTransport(failures: 2)
nonisolated(unsafe) var retryText: String?
let retryDone = DispatchSemaphore(value: 0)
Task {
    do {
        retryText = try await AIClient(transport: flaky)
            .testConnection(settings: retrySettings, apiKey: "test-key")
    } catch {
        retryText = "error: \(error)"
    }
    retryDone.signal()
}
retryDone.wait()
equal(retryText, "OK", "a retried AI request returns the eventual answer")
equal(flaky.calls, 3, "a 5xx is retried twice")

let tooLong = HTTPURLResponse(url: URL(string: "https://example.com")!,
                              statusCode: 429, httpVersion: nil,
                              headerFields: ["Retry-After": "120"])!
check(AIClient.retryDelay(http: tooLong, attempt: 0) == nil,
      "a Retry-After longer than the cap is not waited on")

// Garmin helper warnings are shown in Settings and copied into diagnostics.
// An email or a signed request URL must not survive.
let rawWarnings = [
    "stats 2026-11-27: 401 for https://connect.garmin.com/user/abc?email=me@example.com",
    "two\nlines",
]
let cleanedWarnings = GarminClient.sanitize(warnings: rawWarnings)
check(!cleanedWarnings.joined().contains("me@example.com"),
      "a Garmin warning does not leak the account email")
check(!cleanedWarnings.joined().contains("https://"),
      "a Garmin warning does not leak a request URL")
equal(cleanedWarnings.count, 2, "warnings keep one entry per helper line")

// A helper that exits without JSON is a normal failure, not a crash or a hang.
let helperDirectory = FileManager.default.temporaryDirectory
    .appendingPathComponent("dayline-helper-\(UUID().uuidString)", isDirectory: true)
try? FileManager.default.createDirectory(at: helperDirectory, withIntermediateDirectories: true)
let inertHelper = helperDirectory.appendingPathComponent("garmin_helper.py")
try? "import sys\nsys.stdin.read()\nprint('not json')\n".write(to: inertHelper, atomically: true, encoding: .utf8)
let inertClient = GarminClient(helperURL: inertHelper,
                               pythonURL: URL(fileURLWithPath: "/usr/bin/python3"))
nonisolated(unsafe) var garminFailure: String?
let garminDone = DispatchSemaphore(value: 0)
Task {
    do {
        _ = try await inertClient.login(email: "a@example.com", password: "secret")
        garminFailure = ""
    } catch {
        garminFailure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
    garminDone.signal()
}
garminDone.wait()
check(garminFailure?.contains("no JSON") == true,
      "a helper without JSON reports a usable error")
try? FileManager.default.removeItem(at: helperDirectory)

// Week keys must not move when the Mac's region changes the first weekday.
var sundayFirst = Calendar(identifier: .gregorian)
sundayFirst.timeZone = TimeZone(identifier: "America/New_York")!
sundayFirst.firstWeekday = 1
var mondayFirst = sundayFirst
mondayFirst.firstWeekday = 2
equal(Meetings.weekKey(for: day("2026-11-23"), calendar: sundayFirst),
      Meetings.weekKey(for: day("2026-11-23"), calendar: mondayFirst),
      "the ISO week key ignores the region's first weekday")

// A DST transition must not skip or repeat a day key.
let springForward = sundayFirst.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
equal(DayKey.make(DayKey.adding(days: 1, to: springForward, calendar: sundayFirst),
                  calendar: sundayFirst),
      "2026-03-09", "the day after a spring-forward is still the next day")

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

// MARK: - Break planning

let bpDay = "2026-11-27"
let bpNow = at(bpDay, 8, 30)
let bpPlan = Planner.plan(events: sampleEvents(), date: day(bpDay), settings: settings, calendar: cal)!
let bpState = AppState(settings: settings)
let bpGapMorning = bpPlan.freeGaps[0]      // 09:00–10:00
let bpGapMidday = bpPlan.freeGaps[1]       // 11:00–13:00, overlaps the lunch window
let bpGapAfternoon = bpPlan.freeGaps[2]    // 15:00–17:00

func bpItem(_ exercise: String, gap: TimeRange, order: Int = 0, id: String = "item") -> BreakPlanItem {
    BreakPlanItem(id: id, gapStart: gap.start, gapEnd: gap.end, order: order,
                  exerciseID: exercise, why: "Reason for \(exercise).", confidence: 0.5)
}

func bpPlanWith(_ items: [BreakPlanItem], settings: AppSettings = settings) -> BreakPlan {
    BreakPlan(dayKey: bpDay, createdAt: at(bpDay, 8), provider: "test", model: "test",
              settingsFingerprint: BreakPlanBuilder.settingsFingerprint(settings), items: items)
}

// 1. A valid answer with three gaps keeps every item, matches the gaps and
// resolves the times.
let bpValidJSON = """
{"note": "Keep it light after a bad night.",
 "gaps": [
  {"start": "09:00", "items": [
    {"exerciseId": "stretch-neck-shoulders", "why": "Start gentle.", "confidence": 0.8}]},
  {"start": "11:00", "items": [
    {"exerciseId": "lunch-away", "why": "Midday window is free.", "confidence": 0.6}]},
  {"start": "15:00", "items": [
    {"exerciseId": "squats-10", "why": "Second wind.", "confidence": 0.5},
    {"exerciseId": "breathing-box", "why": "Then breathe.", "confidence": 0.4}]}
 ]}
"""
var validated = BreakPlanBuilder.validate(raw: bpValidJSON, plan: bpPlan, state: bpState, now: bpNow)
equal(validated.items.count, 4, "every valid planned item is kept")
equal(validated.rejectedCount, 0, "a valid answer rejects nothing")
equal(validated.note, "Keep it light after a bad night.", "the day note is kept")
equal(validated.items.filter { $0.gapStart == bpGapMorning.start }.map(\.order), [0],
      "the morning gap gets one item, order zero")
equal(validated.items.filter { $0.gapStart == bpGapAfternoon.start }.map(\.order), [0, 1],
      "the afternoon gap keeps the model's order")
equal(validated.items.first?.gapEnd, bpGapMorning.end, "the item belongs to the whole gap")
check(validated.items.allSatisfy { !$0.id.isEmpty }, "the app assigns every item an id")
equal(Set(validated.items.map(\.id)).count, 4, "assigned item ids are unique")

// 2. A window that crosses midnight resolves an earlier time to the next day.
let bpLateStart = at(bpDay, 22)
let bpLateEnd = at("2026-11-28", 6)
equal(BreakPlanBuilder.resolve(time: "00:30", workStart: bpLateStart, workEnd: bpLateEnd, calendar: cal),
      at("2026-11-28", 0, 30), "00:30 in an overnight window is the next calendar day")
equal(BreakPlanBuilder.resolve(time: "22:30", workStart: bpLateStart, workEnd: bpLateEnd, calendar: cal),
      at(bpDay, 22, 30), "a time after the window starts stays on the same day")
check(BreakPlanBuilder.resolve(time: "07:00", workStart: bpLateStart, workEnd: bpLateEnd, calendar: cal) == nil,
      "a time outside the window is rejected")

// 3. Unknown ids, disabled exercises and missing equipment each drop one item.
var bpRestricted = settings
bpRestricted.disabledExerciseIDs = ["stretch-hip-flexor"]
bpRestricted.equipment = bpRestricted.equipment.map {
    $0.id == .walkingPad ? Equipment(.walkingPad, enabled: false) : $0
}
let bpRestrictedState = AppState(settings: bpRestricted)
let bpRestrictedJSON = """
{"gaps": [
 {"start": "09:00", "items": [
   {"exerciseId": "not-a-real-exercise", "why": "x"},
   {"exerciseId": "stretch-hip-flexor", "why": "x"},
   {"exerciseId": "walking-pad", "why": "x"}]}
 ]}
"""
let bpDropped = BreakPlanBuilder.validate(raw: bpRestrictedJSON, plan: bpPlan,
                                          state: bpRestrictedState, now: bpNow)
equal(bpDropped.items.count, 0, "unknown, disabled and unavailable exercises are all dropped")
equal(bpDropped.rejectedCount, 3, "each dropped item is counted")

// 4. An exercise whose lowest length does not fit the gap is dropped.
let bpTightEvents = [
    CalendarEvent(id: "a", title: "Morning", start: at(bpDay, 9), end: at(bpDay, 10)),
    CalendarEvent(id: "b", title: "Rest of day", start: at(bpDay, 10, 5), end: at(bpDay, 17)),
]
let bpTightPlan = Planner.plan(events: bpTightEvents, date: day(bpDay), settings: settings, calendar: cal)!
check(bpTightPlan.freeGaps.contains { $0.minutes == 5 }, "the fixture leaves a five-minute gap")
let bpLongExerciseJSON = """
{"gaps": [{"start": "10:00", "items": [{"exerciseId": "walking-pad", "why": "x"}]}]}
"""
let bpTooLong = BreakPlanBuilder.validate(raw: bpLongExerciseJSON, plan: bpTightPlan,
                                          state: bpState, now: at(bpDay, 9, 30))
equal(bpTooLong.items.count, 0, "an exercise longer than its gap is dropped")
equal(bpTooLong.rejectedCount, 1, "the length drop is counted")

// 5. An item for a gap start that does not exist is dropped.
let bpUnknownGapJSON = """
{"gaps": [{"start": "14:00", "items": [{"exerciseId": "squats-10", "why": "x"}]}]}
"""
let bpUnknownGap = BreakPlanBuilder.validate(raw: bpUnknownGapJSON, plan: bpPlan,
                                             state: bpState, now: bpNow)
equal(bpUnknownGap.items.count, 0, "an unknown gap drops its items")
equal(bpUnknownGap.rejectedCount, 1, "the unknown gap item is counted")

// 6. Before lunch, a non-lunch item in the protected window is dropped.
let bpLunchGapJSON = """
{"gaps": [{"start": "11:00", "items": [
  {"exerciseId": "squats-10", "why": "x"},
  {"exerciseId": "lunch-away", "why": "Lunch."}]}]}
"""
let bpLunchGap = BreakPlanBuilder.validate(raw: bpLunchGapJSON, plan: bpPlan,
                                           state: bpState, now: bpNow)
equal(bpLunchGap.items.map(\.exerciseID), ["lunch-away"],
      "the lunch-window rule keeps only lunch")
equal(bpLunchGap.rejectedCount, 1, "the lunch-window drop is counted")

// 7. Truncated or prose-only answers store nothing, without crashing.
let bpTruncated = BreakPlanBuilder.validate(
    raw: "Sure: {\"gaps\":[{\"start\":\"09:00\",\"items\":[{\"exerciseId\":\"squats-10\"",
    plan: bpPlan, state: bpState, now: bpNow)
equal(bpTruncated.items.count, 0, "a truncated answer stores no items")
let bpProse = BreakPlanBuilder.validate(raw: "I could not plan today, sorry.",
                                        plan: bpPlan, state: bpState, now: bpNow)
equal(bpProse.items.count, 0, "prose without JSON stores no items")
var bpAttemptState = AppState(settings: settings)
BreakPlanScheduler.record(outcome: .empty, at: bpNow, in: &bpAttemptState)
equal(bpAttemptState.lastBreakPlanAttempt?.outcome, .empty, "an empty answer is recorded as .empty")

// 8. chooseExercise prefers a planned item and falls back to the ladder.
let bpMorningItem = bpItem("mat-mobility", gap: bpGapMorning, id: "bp-1")
let bpWithPreference = BreakEngine.chooseExercise(now: at(bpDay, 9, 30), day: makeDay(),
                                                  settings: settings, health: HealthSnapshot(),
                                                  gapMinutes: 60, lunchDue: false,
                                                  planPreference: bpMorningItem)
equal(bpWithPreference.exercise?.id, "mat-mobility", "a plan preference wins the ordinary pick")
equal(bpWithPreference.planItem?.id, "bp-1", "the choice names its plan item")
let bpNoPreference = BreakEngine.chooseExercise(now: at(bpDay, 9, 30), day: makeDay(),
                                                settings: settings, health: HealthSnapshot(),
                                                gapMinutes: 60, lunchDue: false)
equal(bpNoPreference.exercise?.kind, .squats, "without a plan the ladder picks squats")

// 9. Measurements still override a plan.
let bpWalkingPlan = bpItem("walking-pad", gap: bpGapMorning, id: "bp-walk")
let bpStressChoice = BreakEngine.chooseExercise(now: at(bpDay, 9, 30), day: makeDay(),
                                                settings: settings,
                                                health: HealthSnapshot(stress: 90, bodyBattery: 60),
                                                gapMinutes: 60, lunchDue: false,
                                                planPreference: bpWalkingPlan)
equal(bpStressChoice.exercise?.kind, .boxBreathing, "high stress overrides a planned walking pad")
let bpStandingPlan = bpItem("standing-block", gap: bpGapMorning, id: "bp-stand")
let bpLowChoice = BreakEngine.chooseExercise(now: at(bpDay, 9, 30), day: makeDay(),
                                             settings: settings,
                                             health: HealthSnapshot(stress: 10, bodyBattery: 15),
                                             gapMinutes: 60, lunchDue: false,
                                             planPreference: bpStandingPlan)
equal(bpLowChoice.exercise?.kind, .standingBlock, "low Body Battery keeps a gentle planned pick")
check(bpLowChoice.reason == .lowEnergy(15), "and still names the measurement")
let bpHardPlan = bpItem("squats-10", gap: bpGapMorning, id: "bp-hard")
let bpLowHard = BreakEngine.chooseExercise(now: at(bpDay, 9, 30), day: makeDay(),
                                           settings: settings,
                                           health: HealthSnapshot(stress: 10, bodyBattery: 15),
                                           gapMinutes: 60, lunchDue: false,
                                           planPreference: bpHardPlan)
equal(bpLowHard.exercise?.kind, .walkingPad, "low Body Battery overrides a planned hard set")
check(bpLowHard.planItem == nil, "an overridden plan item is not a planned pick")

// 10. Before the break is due the decision previews the planned exercise.
var bpEngineSettings = settings
bpEngineSettings.ai.applyBreakPlan = true
var bpEngineDay = makeDay()
bpEngineDay.nextBreakDue = at(bpDay, 9, 30)
let bpPreviewPlan = bpPlanWith([bpMorningItem], settings: bpEngineSettings)
let bpPreview = BreakEngine.decide(now: at(bpDay, 9, 20), day: bpEngineDay,
                                   settings: bpEngineSettings, plan: bpPlan,
                                   breakPlan: bpPreviewPlan, health: HealthSnapshot(),
                                   media: .clear, activeBreak: false, calendar: cal)
equal(bpPreview.exercise?.id, "mat-mobility", "the not-yet-due card names the planned exercise")
check(bpPreview.isPlanned, "the preview is marked as planned")
equal(bpPreview.planWhy, "Reason for mat-mobility.", "the preview carries the model's reason")
let bpNoPreview = BreakEngine.decide(now: at(bpDay, 9, 20), day: bpEngineDay,
                                     settings: bpEngineSettings, plan: bpPlan,
                                     breakPlan: nil, health: HealthSnapshot(),
                                     media: .clear, activeBreak: false, calendar: cal)
check(bpNoPreview.exercise == nil, "without a plan the card still shows only a time")
// Shadow mode stores but ignores the plan.
let bpShadow = BreakEngine.decide(now: at(bpDay, 9, 20), day: bpEngineDay,
                                  settings: settings, plan: bpPlan,
                                  breakPlan: bpPreviewPlan, health: HealthSnapshot(),
                                  media: .clear, activeBreak: false, calendar: cal)
check(bpShadow.exercise == nil, "a plan is ignored while applyBreakPlan is off")
// A health rule still replaces the plan at due time.
var bpDueDecision = BreakEngine.decide(now: at(bpDay, 9, 30), day: bpEngineDay,
                                       settings: bpEngineSettings, plan: bpPlan,
                                       breakPlan: bpPreviewPlan,
                                       health: HealthSnapshot(stress: 90, bodyBattery: 60),
                                       media: .clear, activeBreak: false, calendar: cal)
equal(bpDueDecision.exercise?.kind, .boxBreathing, "stress replaces the planned exercise when due")
check(!bpDueDecision.isPlanned, "an overridden break is not marked as planned")

// 11. Used items step through the gap, then the ladder takes over.
let bpSecondItem = bpItem("breathing-box", gap: bpGapMorning, order: 1, id: "bp-2")
var bpSteppingPlan = bpPlanWith([bpMorningItem, bpSecondItem])
let bpStepGaps = [bpGapMorning]
equal(BreakPlanBuilder.item(for: at(bpDay, 9, 30), plan: bpSteppingPlan, gaps: bpStepGaps,
                            settings: settings, now: at(bpDay, 9, 30))?.id,
      "bp-1", "the first unused item is chosen")
bpSteppingPlan.usedItemIDs = ["bp-1"]
equal(BreakPlanBuilder.item(for: at(bpDay, 9, 30), plan: bpSteppingPlan, gaps: bpStepGaps,
                            settings: settings, now: at(bpDay, 9, 30))?.id,
      "bp-2", "after the first is used the second is next")
bpSteppingPlan.usedItemIDs = ["bp-1", "bp-2"]
check(BreakPlanBuilder.item(for: at(bpDay, 9, 30), plan: bpSteppingPlan, gaps: bpStepGaps,
                            settings: settings, now: at(bpDay, 9, 30)) == nil,
      "after the last item the plan offers nothing")
let bpLateChoice = BreakEngine.chooseExercise(now: at(bpDay, 9, 30), day: makeDay(),
                                              settings: settings, health: HealthSnapshot(),
                                              gapMinutes: 60, lunchDue: false,
                                              planPreference: nil)
equal(bpLateChoice.exercise?.kind, .squats, "the ladder picks once the gap is out of items")

// 12. A calendar change drops one gap's items and leaves the others.
let bpOtherItem = bpItem("breathing-box", gap: bpGapAfternoon, id: "bp-3")
let bpTwoGapPlan = bpPlanWith([bpMorningItem, bpOtherItem])
let bpChangedEvents = sampleEvents() + [
    CalendarEvent(id: "late", title: "Late block", start: at(bpDay, 14), end: at(bpDay, 17)),
]
let bpChangedPlan = Planner.plan(events: bpChangedEvents, date: day(bpDay),
                                 settings: settings, calendar: cal)!
check(BreakPlanBuilder.item(for: at(bpDay, 9, 30), plan: bpTwoGapPlan,
                            gaps: bpChangedPlan.freeGaps, settings: settings,
                            now: at(bpDay, 9, 30)) != nil,
      "the morning item survives a meeting in another gap")
check(BreakPlanBuilder.item(for: at(bpDay, 15, 30), plan: bpTwoGapPlan,
                            gaps: bpChangedPlan.freeGaps, settings: settings,
                            now: at(bpDay, 15, 30)) == nil,
      "the item whose gap a meeting covered is no longer offered")

// 13. Health is not part of the fingerprint; equipment is.
let bpFingerprint = BreakPlanBuilder.settingsFingerprint(settings)
equal(BreakPlanBuilder.settingsFingerprint(settings), bpFingerprint,
      "the settings fingerprint is stable")
let bpFingerprintPlan = bpPlanWith([bpMorningItem], settings: settings)
check(BreakPlanBuilder.isCurrent(bpFingerprintPlan, settings: settings, now: at(bpDay, 10)),
      "a plan is current on its own day with the same settings")
var bpNoPad = settings
bpNoPad.equipment = bpNoPad.equipment.map {
    $0.id == .walkingPad ? Equipment(.walkingPad, enabled: false) : $0
}
check(BreakPlanBuilder.settingsFingerprint(bpNoPad) != bpFingerprint,
      "disabling equipment changes the fingerprint")
check(!BreakPlanBuilder.isCurrent(bpFingerprintPlan, settings: bpNoPad, now: at(bpDay, 10)),
      "a plan stops being used when its settings change")
check(!BreakPlanBuilder.isCurrent(bpFingerprintPlan, settings: settings, now: at("2026-11-28", 10)),
      "a plan is not used on the next day")

// 14. An older state file opens with empty plan fields and keeps the rest.
let bpOldStateJSON = """
{"version":4,
 "journal":[{"id":"j1","at":"2026-11-27T10:00:00Z","kind":"free","text":"kept"}],
 "days":[{"dayKey":"2026-11-27","date":"2026-11-27T00:00:00Z"}]}
""".data(using: .utf8)!
let bpOldState = try lossyDecoder.decode(AppState.self, from: bpOldStateJSON)
check(bpOldState.breakPlans.isEmpty, "an older state has no break plans")
check(bpOldState.lastBreakPlanAttempt == nil, "an older state has no plan attempt")
equal(bpOldState.journal.first?.text, "kept", "an older state keeps its other fields")
equal(bpOldState.days.count, 1, "an older state keeps its days")
let bpOldAISettingsJSON = #"{"ai":{"provider":"anthropic","weeklyInsights":false}}"#.data(using: .utf8)!
let bpOldAISettings = try JSONDecoder().decode(AppSettings.self, from: bpOldAISettingsJSON)
check(!bpOldAISettings.ai.breakPlanning, "break planning defaults off")
check(bpOldAISettings.ai.onDemandBreakAdvice, "on-demand advice defaults on")
check(!bpOldAISettings.ai.applyBreakPlan, "shadow mode defaults on")
equal(bpOldAISettings.ai.planningModel, "", "the planning model defaults to the main model")

// A plan and its attempt survive a save and reload with their dates intact.
var bpSavedState = AppState(settings: settings)
bpSavedState.breakPlans[bpDay] = bpPlanWith([bpMorningItem])
bpSavedState.lastBreakPlanAttempt = BreakPlanAttempt(dayKey: bpDay,
                                                     attemptedAt: at(bpDay, 9, 10),
                                                     count: 1, outcome: .failed("timeout"))
let bpStateEncoder = JSONEncoder()
bpStateEncoder.dateEncodingStrategy = .iso8601
let bpStateData = try bpStateEncoder.encode(bpSavedState)
let bpReloadedState = try lossyDecoder.decode(AppState.self, from: bpStateData)
equal(bpReloadedState.breakPlans[bpDay]?.items.first?.exerciseID, "mat-mobility",
      "a stored plan survives a save and reload")
equal(bpReloadedState.breakPlans[bpDay]?.items.first?.gapStart, bpGapMorning.start,
      "a stored plan keeps its gap dates")
equal(bpReloadedState.breakPlans[bpDay]?.items.first?.why, "Reason for mat-mobility.",
      "a stored plan keeps the model's reason")
equal(bpReloadedState.lastBreakPlanAttempt?.outcome, .failed("timeout"),
      "a stored attempt keeps its outcome")

// 15. Planning off, or demo data on, means no request.
var bpSchedulerState = AppState(settings: settings)
var bpSchedulerDay = WorkDay(dayKey: bpDay, date: day(bpDay), targets: settings.targets)
bpSchedulerDay.start = at(bpDay, 9)
bpSchedulerState.days = [bpSchedulerDay]
check(!BreakPlanScheduler.shouldAttempt(state: bpSchedulerState, now: at(bpDay, 9, 30),
                                        calendarReady: true, garminReady: true),
      "planning off never requests a plan")
bpSchedulerState.settings.ai.breakPlanning = true
bpSchedulerState.settings.showDemoData = true
check(!BreakPlanScheduler.shouldAttempt(state: bpSchedulerState, now: at(bpDay, 9, 30),
                                        calendarReady: true, garminReady: true),
      "demo data never requests a plan")
bpSchedulerState.settings.showDemoData = false
check(BreakPlanScheduler.shouldAttempt(state: bpSchedulerState, now: at(bpDay, 9, 30),
                                       calendarReady: true, garminReady: true),
      "planning on requests one plan")

// 16. Without Garmin, the trigger fires ten minutes after day start even if the
// calendar never reported a refresh.
var bpNoGarmin = AppState(settings: settings)
bpNoGarmin.days = [bpSchedulerDay]
bpNoGarmin.settings.garmin.connected = false
check(BreakPlanScheduler.garminReady(state: bpNoGarmin, dayStart: at(bpDay, 9)),
      "no Garmin account counts as ready")
check(!BreakPlanScheduler.isReady(dayStart: at(bpDay, 9), now: at(bpDay, 9, 9),
                                  calendarReady: false, garminReady: true),
      "the trigger waits inside the grace period")
check(BreakPlanScheduler.isReady(dayStart: at(bpDay, 9), now: at(bpDay, 9, 10),
                                 calendarReady: false, garminReady: true),
      "the trigger fires ten minutes after day start")

// 17. A failed plan is its own record and does not touch insights.
var bpFailureState = AppState(settings: settings)
for index in 0..<3 {
    bpFailureState.journal.append(
        JournalEntry(at: at(bpDay, 10 + index), kind: .free, text: "note \(index)"))
}
let bpWeekDue = InsightPeriod.due(state: bpFailureState, now: at(bpDay, 16))
check(bpWeekDue != nil, "the weekly insight is due in the fixture")
BreakPlanScheduler.record(outcome: .failed("timeout"), at: at(bpDay, 9, 10), in: &bpFailureState)
equal(bpFailureState.lastBreakPlanAttempt?.outcome, .failed("timeout"),
      "a failed plan is recorded as a plan failure")
equal(bpFailureState.insights.count, 0, "a failed plan writes no insight")
check(InsightPeriod.due(state: bpFailureState, now: at(bpDay, 16)) != nil,
      "a failed plan leaves the weekly insight due")
equal(bpFailureState.days.count, 0, "a failed plan does not start the day")

// 18. The retry rule survives a relaunch.
var bpRetry = AppState(settings: settings)
bpRetry.days = [bpSchedulerDay]
bpRetry.settings.ai.breakPlanning = true
bpRetry.lastBreakPlanAttempt = BreakPlanAttempt(dayKey: bpDay, attemptedAt: at(bpDay, 9, 10),
                                                count: 1, outcome: .failed("timeout"))
check(!BreakPlanScheduler.shouldAttempt(state: bpRetry, now: at(bpDay, 11),
                                        calendarReady: true, garminReady: true),
      "a failed plan is not retried within three hours")
check(BreakPlanScheduler.shouldAttempt(state: bpRetry, now: at(bpDay, 12, 11),
                                       calendarReady: true, garminReady: true),
      "a failed plan is retried after three hours")
bpRetry.lastBreakPlanAttempt = BreakPlanAttempt(dayKey: bpDay, attemptedAt: at(bpDay, 9, 10),
                                                count: 2, outcome: .failed("timeout"))
check(!BreakPlanScheduler.shouldAttempt(state: bpRetry, now: at(bpDay, 16),
                                        calendarReady: true, garminReady: true),
      "two failed attempts use up the day")
bpRetry.lastBreakPlanAttempt = BreakPlanAttempt(dayKey: bpDay, attemptedAt: at(bpDay, 9, 10),
                                                count: 1, outcome: .empty)
check(!BreakPlanScheduler.shouldAttempt(state: bpRetry, now: at(bpDay, 16),
                                        calendarReady: true, garminReady: true),
      "an empty plan is not retried that day")

// 19. The break dataset carries no notes, attendees, descriptions or journal
// text unless the user shares it.
var bpPrivacy = AppState(settings: settings)
bpPrivacy.checkIns.append(CheckIn(at: at(bpDay, 9), energy: 2, mood: 2,
                                  word: "tired", note: "SECRET CHECKIN NOTE", source: .morning))
bpPrivacy.journal.append(JournalEntry(at: at(bpDay, 12), kind: .free, text: "Private note"))
bpPrivacy.settings.ai.shareJournalText = false
bpPrivacy.settings.ai.shareCalendarTitles = false
let bpDataset = AIPrompt.breakDataset(state: bpPrivacy, now: at(bpDay, 9, 30),
                                      plan: bpPlan, health: HealthSnapshot(stress: 45))
check(!bpDataset.contains("SECRET CHECKIN NOTE"), "check-in notes are never sent")
check(!bpDataset.contains("Private note"), "journal text stays local by default")
check(!bpDataset.contains("Design review"), "calendar titles stay local by default")
check(!bpDataset.lowercased().contains("attendee"), "attendees are never sent")
// A word is stored in the built-in spelling, so "tired" is sent as "Tired".
check(bpDataset.contains("mood Tired"), "the mood word is part of the plan dataset")
check(bpDataset.contains("Available exercises"), "the catalog is sent so the model can choose")
check(bpDataset.contains("breathing-box"), "the catalog lists exercise ids")
check(bpDataset.contains("09:00-10:00"), "free gaps are sent in HH:mm")
bpPrivacy.settings.ai.shareJournalText = true
bpPrivacy.settings.ai.shareCalendarTitles = true
let bpSharedDataset = AIPrompt.breakDataset(state: bpPrivacy, now: at(bpDay, 9, 30),
                                            plan: bpPlan, health: HealthSnapshot(stress: 45))
check(bpSharedDataset.contains("Private note"), "journal text is shared when enabled")
check(bpSharedDataset.contains("Design review"), "calendar titles are shared when enabled")
check(!bpSharedDataset.contains("SECRET CHECKIN NOTE"),
      "sharing journal text still does not send check-in notes")

// 20. The client end to end: a scripted provider answer is validated, and the
// request carries the plan's token cap, timeout and model. A custom endpoint
// needs no key, and the stub key lookup keeps the checks out of the Keychain.
final class BreakPlanTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []
    private let answer: String

    init(answer: String) { self.answer = answer }

    var requests: [URLRequest] { lock.withLock { stored } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { stored.append(request) }
        let http = HTTPURLResponse(url: request.url!, statusCode: 200,
                                   httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "application/json"])!
        let root: [String: Any] = ["choices": [["message": ["content": answer]]]]
        return (try JSONSerialization.data(withJSONObject: root), http)
    }
}

var bpClientSettings = AppSettings()
bpClientSettings.ai.provider = .custom
bpClientSettings.ai.baseURL = "https://example.com/v1"
bpClientSettings.ai.customModel = "test-model"
bpClientSettings.ai.planningModel = "small-model"
let bpClientState = AppState(settings: bpClientSettings)
let bpPlanTransport = BreakPlanTransport(answer: bpValidJSON)
nonisolated(unsafe) var bpClientPlan: BreakPlan?
nonisolated(unsafe) var bpClientError = ""
let bpPlanDone = DispatchSemaphore(value: 0)
Task {
    do {
        bpClientPlan = try await AIClient(transport: bpPlanTransport, keyLookup: { _ in nil })
            .planBreaks(state: bpClientState, now: bpNow, plan: bpPlan,
                        health: HealthSnapshot())
    } catch {
        bpClientError = "\(error)"
    }
    bpPlanDone.signal()
}
bpPlanDone.wait()
check(bpClientError.isEmpty, "the scripted plan request succeeds", bpClientError)
equal(bpClientPlan?.items.count, 4, "the client parses and validates a plan end to end")
equal(bpPlanTransport.requests.count, 1, "a successful plan is one request")
equal(bpPlanTransport.requests.first?.timeoutInterval, 90, "the morning plan has a 90 s timeout")
var bpPlanRequest: [String: Any]?
if let body = bpPlanTransport.requests.first?.httpBody {
    bpPlanRequest = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
}
equal(bpPlanRequest?["max_tokens"] as? Int, 1400, "the morning plan caps output at 1400 tokens")
equal(bpPlanRequest?["model"] as? String, "small-model",
      "planningModel overrides the main model")
let bpPlanMessages = bpPlanRequest?["messages"] as? [[String: Any]]
check((bpPlanMessages?.last?["content"] as? String ?? "").contains("Available exercises"),
      "the request carries the exercise catalog")

let bpAdviceTransport = BreakPlanTransport(
    answer: #"{"exerciseId":"breathing-box","why":"Take it slow.","confidence":0.6}"#)
nonisolated(unsafe) var bpClientAdvice: BreakPlanItem?
nonisolated(unsafe) var bpAdviceError = ""
let bpAdviceDone = DispatchSemaphore(value: 0)
Task {
    do {
        bpClientAdvice = try await AIClient(transport: bpAdviceTransport, keyLookup: { _ in nil })
            .adviseBreak(state: bpClientState, now: at(bpDay, 9, 30), plan: bpPlan,
                         health: HealthSnapshot(), excluding: ["squats-10"])
    } catch {
        bpAdviceError = "\(error)"
    }
    bpAdviceDone.signal()
}
bpAdviceDone.wait()
check(bpAdviceError.isEmpty, "the scripted on-demand request succeeds", bpAdviceError)
equal(bpClientAdvice?.exerciseID, "breathing-box", "the on-demand answer is validated")
equal(bpClientAdvice?.why, "Take it slow.", "the on-demand reason is kept")
equal(bpAdviceTransport.requests.count, 1, "on-demand makes one request and never retries")
equal(bpAdviceTransport.requests.first?.timeoutInterval, 20,
      "the on-demand request has a 20 s timeout")
var bpAdviceRequest: [String: Any]?
if let body = bpAdviceTransport.requests.first?.httpBody {
    bpAdviceRequest = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
}
equal(bpAdviceRequest?["max_tokens"] as? Int, 600, "on-demand caps output at 600 tokens")

// 21. Lunch stays with the lunch rule. A planned lunch outside the protected
// window, or after lunch is taken, is dropped, and the engine never takes
// lunch from the plan.
let bpEarlyLunchJSON = """
{"gaps": [{"start": "09:00", "items": [{"exerciseId": "lunch-away", "why": "Early lunch."}]}]}
"""
let bpEarlyLunch = BreakPlanBuilder.validate(raw: bpEarlyLunchJSON, plan: bpPlan,
                                             state: bpState, now: bpNow)
equal(bpEarlyLunch.items.count, 0, "a lunch planned outside the lunch window is dropped")
equal(bpEarlyLunch.rejectedCount, 1, "the misplaced lunch is counted")
var bpLunchTakenState = AppState(settings: settings)
var bpLunchTakenDay = makeDay()
bpLunchTakenDay.lunchMinutes = settings.lunchTargetMinutes
bpLunchTakenState.days = [bpLunchTakenDay]
let bpAfterLunch = BreakPlanBuilder.validate(raw: bpLunchGapJSON, plan: bpPlan,
                                             state: bpLunchTakenState, now: bpNow)
equal(bpAfterLunch.items.map(\.exerciseID), ["squats-10"],
      "once lunch is taken a planned lunch is dropped and other items are kept")
let bpStoredLunch = bpPlanWith([bpItem("lunch-away", gap: bpGapMidday, id: "bp-lunch"),
                                bpItem("squats-10", gap: bpGapMidday, order: 1, id: "bp-after")])
equal(BreakPlanBuilder.item(for: at(bpDay, 11, 30), plan: bpStoredLunch, gaps: bpPlan.freeGaps,
                            settings: settings, now: at(bpDay, 11, 30))?.id,
      "bp-after", "a stored lunch item is never offered as the plan's pick")
let bpLunchPreference = BreakEngine.chooseExercise(
    now: at(bpDay, 9, 30), day: makeDay(), settings: settings, health: HealthSnapshot(),
    gapMinutes: 60, lunchDue: false,
    planPreference: bpItem("lunch-away", gap: bpGapMorning, id: "bp-bad-lunch"))
check(bpLunchPreference.exercise?.kind != .lunch, "the plan step never returns lunch")
check(bpLunchPreference.planItem == nil, "a refused lunch preference is not a planned pick")

// 22. Unreadable entries and repeats are counted as dropped.
let bpMessyJSON = """
{"gaps": [
 {"start": "09:00", "items": [
   {"why": "no id"}, "not an object",
   {"exerciseId": "squats-10", "why": "x"},
   {"exerciseId": "squats-10", "why": "again"}]},
 {"items": [{"exerciseId": "squats-10", "why": "no start"}]}
 ]}
"""
let bpMessy = BreakPlanBuilder.validate(raw: bpMessyJSON, plan: bpPlan, state: bpState, now: bpNow)
equal(bpMessy.items.map(\.exerciseID), ["squats-10"], "a repeated exercise in one gap is kept once")
equal(bpMessy.rejectedCount, 4, "unreadable entries, repeats and gaps without a start are counted")

// 23. A previewed exercise carries the user's own lengths.
var bpCustomSettings = bpEngineSettings
bpCustomSettings.customize("mat-mobility") { $0.minutesHigh = 99 }
let bpCustomPreview = BreakEngine.decide(
    now: at(bpDay, 9, 20), day: bpEngineDay, settings: bpCustomSettings, plan: bpPlan,
    breakPlan: bpPlanWith([bpMorningItem], settings: bpCustomSettings),
    health: HealthSnapshot(), media: .clear, activeBreak: false, calendar: cal)
equal(bpCustomPreview.exercise?.minutesHigh, 99, "the preview applies exercise customizations")

// 24. The preview also shows before the first deadline of the day exists.
var bpFreshDay = makeDay()
bpFreshDay.seatedMinutes = 30
let bpFirstPreview = BreakEngine.decide(
    now: at(bpDay, 9, 5), day: bpFreshDay, settings: bpEngineSettings, plan: bpPlan,
    breakPlan: bpPreviewPlan, health: HealthSnapshot(), media: .clear,
    activeBreak: false, calendar: cal)
check(bpFirstPreview.dueAt == nil, "the fixture has no deadline yet")
equal(bpFirstPreview.exercise?.id, "mat-mobility", "the plan is previewed before the first deadline")
check(bpFirstPreview.isPlanned, "the early preview is marked as planned")

// 25. A turned-down exercise is left out of the request, not just the answer.
let bpExcludedDataset = AIPrompt.breakDataset(state: bpState, now: at(bpDay, 9, 30), plan: bpPlan,
                                              health: HealthSnapshot(), focus: bpGapMorning,
                                              excluding: ["squats-10"])
check(!bpExcludedDataset.contains("- squats-10 |"), "an excluded exercise is not in the catalog")
check(bpExcludedDataset.contains("- breathing-box |"), "the rest of the catalog is still sent")
check(AIPrompt.breakUserMessage(state: bpState, now: at(bpDay, 9, 30), plan: bpPlan,
                                health: HealthSnapshot(), focus: bpGapMorning,
                                excluding: ["squats-10"]).contains("Do not suggest squats-10"),
      "the request says which exercise was turned down")
let bpAdviceBody = (bpAdviceRequest?["messages"] as? [[String: Any]])?.last?["content"] as? String ?? ""
check(!bpAdviceBody.contains("- squats-10 |"), "the on-demand request omits the excluded exercise")

// 26. A plan the settings have overtaken is asked for again, once.
var bpStale = AppState(settings: settings)
bpStale.days = [bpSchedulerDay]
bpStale.settings.ai.breakPlanning = true
bpStale.breakPlans[bpDay] = bpPlanWith([bpMorningItem], settings: bpStale.settings)
bpStale.lastBreakPlanAttempt = BreakPlanAttempt(dayKey: bpDay, attemptedAt: at(bpDay, 9, 10),
                                                count: 1, outcome: .stored)
check(!BreakPlanScheduler.shouldAttempt(state: bpStale, now: at(bpDay, 11),
                                        calendarReady: true, garminReady: true),
      "a current plan is never requested twice")
bpStale.settings.disabledExerciseIDs = ["stretch-hip-flexor"]
check(BreakPlanScheduler.shouldAttempt(state: bpStale, now: at(bpDay, 11),
                                       calendarReady: true, garminReady: true),
      "a plan made stale by a settings change is requested again")
bpStale.lastBreakPlanAttempt?.count = 2
check(!BreakPlanScheduler.shouldAttempt(state: bpStale, now: at(bpDay, 11),
                                        calendarReady: true, garminReady: true),
      "the second request uses up the day's budget")

// 27. Stale items are the ones the calendar or the catalog overtook.
equal(BreakPlanBuilder.staleItemCount(plan: bpTwoGapPlan, gaps: bpPlan.freeGaps, settings: settings),
      0, "nothing is stale while the gaps hold")
equal(BreakPlanBuilder.staleItemCount(plan: bpTwoGapPlan, gaps: bpChangedPlan.freeGaps,
                                      settings: settings),
      0, "an item that still fits what is left of its gap is not stale")
equal(BreakPlanBuilder.staleItemCount(plan: bpTwoGapPlan,
                                      gaps: bpChangedPlan.freeGaps.filter { $0.end <= bpGapAfternoon.start },
                                      settings: settings),
      1, "an item whose gap a meeting covered is stale")
var bpNoMat = settings
bpNoMat.disabledExerciseIDs = ["mat-mobility"]
equal(BreakPlanBuilder.staleItemCount(plan: bpTwoGapPlan, gaps: bpPlan.freeGaps, settings: bpNoMat),
      1, "an item whose exercise was disabled is stale")

// 28. The on-demand limits are part of the state, so a relaunch keeps them.
check(BreakAdviceUsage.allows(nil, now: at(bpDay, 9)), "the first on-demand request is allowed")
var bpUsage = BreakAdviceUsage.recording(nil, at: at(bpDay, 9))
check(!BreakAdviceUsage.allows(bpUsage, now: at(bpDay, 9, 4)), "a second request waits five minutes")
check(BreakAdviceUsage.allows(bpUsage, now: at(bpDay, 9, 5)), "after five minutes another is allowed")
bpUsage = BreakAdviceUsage.recording(bpUsage, at: at(bpDay, 9, 5))
equal(bpUsage.count, 2, "requests on one day add up")
bpUsage.count = BreakAdviceUsage.dailyLimit
check(!BreakAdviceUsage.allows(bpUsage, now: at(bpDay, 16)), "ten requests use up the day")
check(BreakAdviceUsage.allows(bpUsage, now: at("2026-11-28", 9)), "the limit resets the next day")
equal(BreakAdviceUsage.recording(bpUsage, at: at("2026-11-28", 9)).count, 1,
      "a new day starts the count again")
var bpUsageState = AppState(settings: settings)
bpUsageState.breakAdviceUsage = BreakAdviceUsage.recording(nil, at: at(bpDay, 9))
let bpUsageReloaded = try lossyDecoder.decode(AppState.self,
                                              from: try bpStateEncoder.encode(bpUsageState))
equal(bpUsageReloaded.breakAdviceUsage?.count, 1, "the on-demand count survives a save and reload")
check(bpOldState.breakAdviceUsage == nil, "an older state has no on-demand usage")

// 29. Measured reasons outrank advice asked for before the break was due.
check(BreakReason.stressHigh(80).outranksEarlierAdvice, "high stress outranks earlier advice")
check(BreakReason.lowEnergy(15).outranksEarlierAdvice, "low Body Battery outranks earlier advice")
check(BreakReason.lowSleep(50).outranksEarlierAdvice, "poor sleep outranks earlier advice")
check(BreakReason.lunchWindow.outranksEarlierAdvice, "the lunch window outranks earlier advice")
check(!BreakReason.seated(60).outranksEarlierAdvice, "the seated timer does not outrank advice")
check(!BreakReason.standingBehind.outranksEarlierAdvice, "a standing deficit does not outrank advice")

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
// A meeting that ends early is cut at the moment the user says so.
do {
    let call = CalendarEvent(id: "early", title: "Weekly sync",
                             start: at("2026-11-27", 10), end: at("2026-11-27", 11),
                             attendeeCount: 4, otherAttendeeCount: 3)
    var early = AppState(settings: baseSettings())
    early.calendarSnapshots["2026-11-27"] = [call]
    early.endMeeting("early", at: at("2026-11-27", 10, 35))
    let cut = early.events(on: "2026-11-27")
    equal(cut.first?.end, at("2026-11-27", 10, 35), "an ended meeting stops at the moment it was ended")
    equal(early.calendarSnapshots["2026-11-27"]?.first?.end, at("2026-11-27", 11),
          "the stored calendar keeps its own end")
    let cutPlan = Planner.plan(events: cut, date: at("2026-11-27", 10, 40), settings: baseSettings())
    check(cutPlan?.currentMeeting(at: at("2026-11-27", 10, 40)) == nil,
          "no meeting is running after it was ended early")
    check(cutPlan?.currentMeeting(at: at("2026-11-27", 10, 20)) != nil,
          "the meeting still covers the time before it ended")
    equal(MeetingEndings.apply([call], endings: ["early": at("2026-11-26", 10, 35)]).first?.end,
          call.end, "an ending from another day leaves a recurring occurrence alone")
    equal(MeetingEndings.apply([call], endings: ["early": at("2026-11-27", 11, 30)]).first?.end,
          call.end, "an ending after the meeting changes nothing")
    if let data = try? JSONEncoder().encode(early),
       let back = try? JSONDecoder().decode(AppState.self, from: data) {
        equal(back.endedMeetings["early"], at("2026-11-27", 10, 35), "early endings survive a round-trip")
    } else {
        check(false, "state with an early ending round-trips")
    }
}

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
var creditBreaks = [
    BreakEvent(id: "credit-walk", dayKey: "2026-11-27", exerciseID: "walkingPad",
               kind: .walkingPad, plannedAt: sessionStart, outcome: .done, minutes: 20),
    BreakEvent(id: "credit-stand", dayKey: "2026-11-27", exerciseID: "standingBlock",
               kind: .standingBlock, plannedAt: sessionStart, outcome: .done, minutes: 10),
]
BreakAccount.rebuild(day: &creditDay, breaks: creditBreaks)
equal(creditDay.standingMinutes, 30, "walking and standing share one moved bucket")
equal(creditDay.walkingMinutes, 0, "walking is never added twice")
creditBreaks.removeFirst()
BreakAccount.rebuild(day: &creditDay, breaks: creditBreaks)
equal(creditDay.standingMinutes, 10, "removing a credited activity leaves only the rest")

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
BreakAccount.rebuild(day: &customDay, breaks: [
    BreakEvent(id: "custom-full", dayKey: "2026-11-27", exerciseID: "rowing",
               kind: .custom, plannedAt: sessionStart, outcome: .done,
               minutes: 12, countsAsStanding: true),
])
equal(customDay.standingMinutes, 12, "a movement custom activity counts in full")
var halfDay = WorkDay(dayKey: "2026-11-27", date: sessionStart, targets: settings.targets)
BreakAccount.rebuild(day: &halfDay, breaks: [
    BreakEvent(id: "custom-half", dayKey: "2026-11-27", exerciseID: "rowing",
               kind: .custom, plannedAt: sessionStart, outcome: .done,
               minutes: 12, countsAsStanding: false),
])
equal(halfDay.standingMinutes, 6, "a non-movement custom activity counts half")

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
equal(lead.suggestAt, at("2026-11-27", 9, 50), "standing call surfaces by its configured lead time")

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
equal(meetingAnalysis.current.noResponseMeetings, 1, "unanswered meetings are counted separately")
equal(meetingAnalysis.current.meetingCount, 7, "scheduled meetings include accepted, tentative and unanswered")
equal(meetingAnalysis.current.occupiedMinutes, 390, "overlapping meetings count once in occupied hours")
equal(meetingAnalysis.current.conflictCount, 1, "one overlapping block is one conflict")
equal(meetingAnalysis.current.conflictMinutes, 30, "conflict minutes are measured on the overlap")
equal(meetingAnalysis.current.scheduledMinutes, 420, "scheduled minutes add every included meeting")
check(meetingAnalysis.current.exceptions.contains { $0.eventID == "solo" && $0.reason == .noOtherParticipants },
      "solo blocks are listed as exceptions")
check(meetingAnalysis.current.exceptions.contains { $0.eventID == "declined" && $0.reason == .declined },
      "declined events are listed as exceptions")
check(meetingAnalysis.current.exceptions.contains { $0.eventID == "free" && $0.reason == .free },
      "free events are listed as exceptions")
check(!meetingAnalysis.current.exceptions.contains { $0.eventID == "unanswered" },
      "unanswered events count instead of being listed as exceptions")
check(meetingAnalysis.current.days.contains {
          $0.dayKey == "2026-11-25" && $0.noResponseMeetings == 1 && $0.occupiedMinutes == 150
      },
      "unanswered meetings count on their day")
check(!meetingAnalysis.current.exceptions.contains { $0.eventID == "mon" },
      "accepted meetings are not exceptions")
equal(Int(meetingAnalysis.current.loadPercent.rounded()), 16, "load is occupied minutes over a fixed 40 h week")
equal(meetingAnalysis.comparison.currentMinutes, 330, "comparison stops before today")
equal(meetingAnalysis.comparison.previousMinutes, 120, "comparison uses the same completed weekdays last week")
equal(meetingAnalysis.comparison.deltaMinutes, 210, "comparison reports the increase")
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
    calendar: cal)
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
    settings: settings, calendar: cal)
equal(talkStats.occupiedMinutes, 80, "a call inside a scheduled block does not shrink the block")
equal(talkStats.actualTalkMinutes, 50, "detected talk time is recorded")
equal(talkStats.adHocMinutes, 20, "a call without a calendar match is ad-hoc")
equal(talkStats.scheduledMinutes, 60, "scheduled minutes stay available for comparison")

// A call that runs two minutes into the next meeting must not hide that
// meeting. The plan's example: 62 minutes counted instead of 120.
let spillStats = Meetings.weekStats(
    weekStart: day("2026-11-23"),
    events: [meetingEvent("first", "2026-11-24", 10, 11),
             meetingEvent("next", "2026-11-24", 11, 12)],
    talkSessions: [TalkSession(start: at("2026-11-24", 10), end: at("2026-11-24", 11, 2),
                               appName: "Zoom", usedCamera: true)],
    settings: settings, calendar: cal)
equal(spillStats.occupiedMinutes, 120, "a partial call overlap keeps the next meeting's block")
equal(spillStats.adHocMinutes, 0, "a call inside two blocks is not counted as ad-hoc")

var noCallSettings = settings
noCallSettings.meetingCountDetectedCalls = false
let noCallStats = Meetings.weekStats(
    weekStart: day("2026-11-23"),
    events: [meetingEvent("call", "2026-11-24", 10, 11)],
    talkSessions: [TalkSession(start: at("2026-11-24", 10, 5), end: at("2026-11-24", 10, 35),
                               appName: "Slack", usedMicrophone: true)],
    settings: noCallSettings, calendar: cal)
equal(noCallStats.occupiedMinutes, 60, "turning call detection off falls back to the calendar")
equal(noCallStats.adHocMinutes, 0, "turning call detection off drops ad-hoc calls")

let longCallStats = Meetings.weekStats(
    weekStart: day("2026-11-23"),
    events: [meetingEvent("call", "2026-11-24", 10, 11)],
    talkSessions: [TalkSession(start: at("2026-11-24", 10), end: at("2026-11-24", 11, 30),
                               appName: "Zoom", usedCamera: true)],
    settings: settings, calendar: cal)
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

// MARK: - Decoding and hardening

let isoEncoder: JSONEncoder = {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .iso8601
    return e
}()
let isoDecoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return d
}()

func jsonObject<T: Encodable>(_ value: T) -> [String: Any] {
    let data = try! isoEncoder.encode(value)
    return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
}

func decodeStateObject(_ object: [String: Any]) -> AppState? {
    let data = try! JSONSerialization.data(withJSONObject: object)
    return try? isoDecoder.decode(AppState.self, from: data)
}

var wrongShapeSource = AppState()
wrongShapeSource.journal = [JournalEntry(at: at("2026-11-27", 10), kind: .free, text: "keep me")]
var wrongDays = jsonObject(wrongShapeSource)
wrongDays["days"] = ["not": "an array"]
let wrongDaysState = decodeStateObject(wrongDays)
check(wrongDaysState != nil, "a wrong-shaped days value does not discard the whole state")
equal(wrongDaysState?.journal.first?.text, "keep me", "the rest of the state survives a bad collection")
var wrongSnapshots = jsonObject(wrongShapeSource)
wrongSnapshots["calendarSnapshots"] = ["wrong", "shape"]
let wrongSnapshotsState = decodeStateObject(wrongSnapshots)
equal(wrongSnapshotsState?.journal.first?.text, "keep me",
      "a wrong-shaped snapshot map does not discard the whole state")
var wrongWeeks = jsonObject(wrongShapeSource)
wrongWeeks["meetingWeeks"] = 42
check(decodeStateObject(wrongWeeks) != nil, "a wrong-shaped meeting week map does not discard the state")

var forwardState = AppState()
forwardState.days = [WorkDay(dayKey: "2026-11-27", date: at("2026-11-27", 9))]
var forwardJSON = jsonObject(forwardState)
var forwardDays = forwardJSON["days"] as! [[String: Any]]
forwardDays[0].removeValue(forKey: "focusMinutes")
forwardDays[0].removeValue(forKey: "targets")
forwardJSON["days"] = forwardDays
let decodedForward = decodeStateObject(forwardJSON)
check(decodedForward?.days.first?.dayKey == "2026-11-27",
      "a persisted record missing a newer field still decodes")

var duplicateState = AppState()
var firstCopy = WorkDay(dayKey: "2026-11-27", date: at("2026-11-27", 9))
firstCopy.standingMinutes = 5
var lastCopy = WorkDay(dayKey: "2026-11-27", date: at("2026-11-27", 9))
lastCopy.standingMinutes = 9
duplicateState.days = [firstCopy, lastCopy]
let decodedDuplicates = decodeStateObject(jsonObject(duplicateState))
check(decodedDuplicates?.days.count == 1,
      "a duplicated day key is collapsed on load")
equal(decodedDuplicates?.days.first?.standingMinutes, 9,
      "the last record wins when a day key is duplicated")

var prunedState = AppState()
for offset in 0..<470 {
    let key = DayKey.make(DayKey.adding(days: offset, to: at("2026-01-01", 0), calendar: cal),
                          calendar: cal)
    prunedState.setPlanEvents([], for: key)
}
equal(prunedState.calendarSnapshots.count, 460, "stored calendar snapshots stay bounded")
check(prunedState.calendarSnapshots[DayKey.make(DayKey.adding(days: 469, to: at("2026-01-01", 0), calendar: cal), calendar: cal)] != nil,
      "snapshot pruning keeps the newest days")

let unconfirmed = BreakEvent(dayKey: "2026-11-27", exerciseID: "standUpStretch",
                             kind: .standUpStretch, plannedAt: at("2026-11-27", 10),
                             startedAt: at("2026-11-27", 10), endedAt: at("2026-11-27", 10, 15),
                             outcome: .planned, minutes: 15, needsConfirmation: true)
var unconfirmedJSON = jsonObject(unconfirmed)
unconfirmedJSON.removeValue(forKey: "outcome")
let unconfirmedData = try! JSONSerialization.data(withJSONObject: unconfirmedJSON)
let decodedUnconfirmed = try! isoDecoder.decode(BreakEvent.self, from: unconfirmedData)
check(decodedUnconfirmed.awaitsConfirmation,
      "an unconfirmed session with no stored outcome stays in the queue")
check(decodedUnconfirmed.outcome == .planned,
      "an unconfirmed session is not credited on load")

var lossySettings = AppSettings()
if let index = lossySettings.dayHours.firstIndex(where: { $0.weekday == 2 }) {
    lossySettings.dayHours[index].enabled = false
}
if let index = lossySettings.equipment.firstIndex(where: { $0.id == .standingDesk }) {
    lossySettings.equipment[index].enabled = false
}
var lossySettingsJSON = jsonObject(lossySettings)
var hoursJSON = lossySettingsJSON["dayHours"] as! [[String: Any]]
hoursJSON.append(["weekday": 3, "enabled": "sometimes", "start": "09:00", "end": "17:00"])
lossySettingsJSON["dayHours"] = hoursJSON
var equipmentJSON = lossySettingsJSON["equipment"] as! [[String: Any]]
equipmentJSON.append(["id": "unknown-device", "enabled": true, "note": ""])
lossySettingsJSON["equipment"] = equipmentJSON
let lossySettingsData = try! JSONSerialization.data(withJSONObject: lossySettingsJSON)
let decodedLossySettings = try! isoDecoder.decode(AppSettings.self, from: lossySettingsData)
check(decodedLossySettings.dayHours.first { $0.weekday == 2 }?.enabled == false,
      "one malformed weekday row does not re-enable the day")
check(decodedLossySettings.isEquipmentEnabled(.standingDesk) == false,
      "one unknown equipment row does not reset the user's hardware")

var clampedSettings = AppSettings()
clampedSettings.equipment.append(clampedSettings.equipment[0])
clampedSettings.focusLengths = []
clampedSettings.lunchTargetMinutes = 0
clampedSettings.selectedCalendarIDs = ["cal-a", "cal-a", AppSettings.noCalendarsID]
let cleanSettings = clampedSettings.clamped()
equal(cleanSettings.equipment.filter { $0.id == .standingDesk }.count, 1,
      "duplicate equipment rows are collapsed")
equal(cleanSettings.focusLengths, [60, 120], "an empty focus list falls back to the defaults")
equal(cleanSettings.lunchTargetMinutes, 1, "a zero lunch target cannot book a phantom lunch")
equal(cleanSettings.selectedCalendarIDs, [AppSettings.noCalendarsID],
      "the no-calendars sentinel cannot sit beside real ids")

check(DayKey.date(from: "2026-13-45") == nil, "a key with an impossible month is rejected")
check(DayKey.date(from: "2026-02-30") == nil, "a key with an impossible day is rejected")
check(DayKey.date(from: "-2026-11-27") == nil, "a key with an empty part is rejected")
check(DayKey.date(from: "26-11-27") == nil, "a key without a four-digit year is rejected")
check(DayKey.date(from: "2026-11-27") != nil, "a valid key still parses")
var japanese = Calendar(identifier: .japanese)
japanese.timeZone = TimeZone(secondsFromGMT: 0)!
equal(DayKey.make(at("2026-11-27", 9), calendar: japanese), "2026-11-27",
      "day keys stay Gregorian under a non-Gregorian system calendar")

var calendarOnly = AppState(settings: settings)
calendarOnly.calendarSnapshots["2026-11-24"] = [meetingEvent("only", "2026-11-24", 10, 11)]
let calendarOnlyHeat = Summarizer.heatmap(state: calendarOnly, endingAt: day("2026-11-27"),
                                          weeks: 4, calendar: cal)
let meetingStats = calendarOnlyHeat.stats(for: .meetings)
check(!(meetingStats.count == 1 && meetingStats[0].value == "—"),
      "the meeting heat map includes days known only from the calendar")

var weekendCalendar = AppState(settings: settings)
weekendCalendar.calendarSnapshots["2026-11-28"] = [meetingEvent("weekend", "2026-11-28", 10, 11)]
let weekendHeat = Summarizer.heatmap(state: weekendCalendar, endingAt: day("2026-11-29"),
                                     weeks: 4, calendar: cal)
let weekendCell = weekendHeat.allCells.first { $0.dayKey == "2026-11-28" }
equal(weekendCell?.meetingMinutes, 60, "a weekend meeting keeps its minutes on a disabled workday")
check(weekendCell?.isOff == false, "a weekend meeting is not shown as a day off")

var demoState = AppState(settings: settings)
DemoData.seed(into: &demoState, endingAt: at("2026-11-24", 15), days: 30, calendar: cal)
let lateBreaks = demoState.breaks.filter { event in
    guard let end = event.endedAt else { return false }
    return end > at(DayKey.make(end, calendar: cal), 17, 30)
}
check(lateBreaks.isEmpty, "sample breaks never run past the end of the working day")
let futureTodayBreaks = demoState.breaks.filter {
    $0.dayKey == "2026-11-24" && ($0.startedAt ?? $0.plannedAt) > at("2026-11-24", 15)
}
check(futureTodayBreaks.isEmpty, "sample breaks stop at the sample 'now'")
let firstDemoBreakCount = demoState.breaks.count
let firstDemoDayCount = demoState.days.count
DemoData.seed(into: &demoState, endingAt: at("2026-11-24", 15), days: 30, calendar: cal)
equal(demoState.breaks.count, firstDemoBreakCount, "re-seeding replaces breaks instead of stacking them")
equal(demoState.days.count, firstDemoDayCount, "re-seeding replaces days instead of stacking them")

// A year of samples is the largest state the UI renders. Both the heat map and
// the AI dataset used to scan every sample once per day (1.2 s and 1.1 s).
var perfState = AppState(settings: settings)
DemoData.seed(into: &perfState, endingAt: at("2026-11-24", 15), days: 365, calendar: cal)
let heatStart = Date()
let yearHeat = Summarizer.heatmap(state: perfState, endingAt: at("2026-11-24", 15), calendar: cal)
let heatSeconds = Date().timeIntervalSince(heatStart)
check(!yearHeat.allCells.isEmpty, "a year of samples renders a heat map")
check(heatSeconds < 5, "the year heat map stays inside its time budget",
      String(format: "%.2f s", heatSeconds))
let datasetStart = Date()
let yearDataset = AIPrompt.dataset(
    state: perfState,
    period: InsightPeriod(start: at("2025-11-24", 0), end: at("2026-11-24", 0), label: "Year"))
let datasetSeconds = Date().timeIntervalSince(datasetStart)
check(!yearDataset.isEmpty, "the AI dataset builds for a year")
check(datasetSeconds < 5, "the AI dataset stays inside its time budget",
      String(format: "%.2f s", datasetSeconds))

let restoreDirectory = FileManager.default.temporaryDirectory
    .appendingPathComponent("dayline-restore-\(UUID().uuidString)", isDirectory: true)
let restoreStore = Store(directory: restoreDirectory)
var beforeRestore = AppState()
beforeRestore.journal = [JournalEntry(at: at("2026-11-27", 10), kind: .free, text: "backup")]
_ = restoreStore.save(beforeRestore)
_ = restoreStore.backupNow(beforeRestore)
var afterBackup = beforeRestore
afterBackup.journal = [JournalEntry(at: at("2026-11-27", 11), kind: .free, text: "current")]
_ = restoreStore.save(afterBackup)
let restored = restoreStore.restoreBackup()
equal(restored?.journal.first?.text, "backup", "restore brings the backup back")
let parked = (try? FileManager.default.contentsOfDirectory(atPath: restoreDirectory.path))?
    .filter { $0.hasPrefix("state.pre-restore-") } ?? []
check(!parked.isEmpty, "a restore keeps the file it replaced")
try? FileManager.default.removeItem(at: restoreDirectory)

// MARK: - Learning: habits

func habitSkip(_ kind: BreakKind, _ key: String, _ hour: Int, _ reason: SkipReason) -> BreakEvent {
    BreakEvent(dayKey: key, exerciseID: kind.rawValue, kind: kind, plannedAt: at(key, hour, 5),
               endedAt: at(key, hour, 6), outcome: .skipped, skipReason: reason)
}

func habitDone(_ kind: BreakKind, _ key: String, _ hour: Int, minutes: Int = 2,
               manual: Bool = false) -> BreakEvent {
    BreakEvent(dayKey: key, exerciseID: kind.rawValue, kind: kind, plannedAt: at(key, hour),
               startedAt: at(key, hour), endedAt: at(key, hour, minutes), outcome: .done,
               minutes: minutes, isManual: manual)
}

let habitNow = at("2026-11-27", 9, 30)
let habitDays = ["2026-11-16", "2026-11-17", "2026-11-18", "2026-11-19", "2026-11-20", "2026-11-23"]
var habitBreaks = habitDays.map { habitSkip(.squats, $0, 10, .notFeelingIt) }
habitBreaks.append(habitDone(.squats, "2026-11-24", 10))
habitBreaks += habitDays.prefix(5).map { habitSkip(.gripSets, $0, 14, .busy) }
habitBreaks.append(habitDone(.gripSets, "2026-11-24", 14))
let habits = BreakHabits.learn(breaks: habitBreaks, now: habitNow, calendar: cal)

check(habits.isAvoided(.squats), "an exercise turned down six times in seven is avoided")
check(!habits.isAvoided(.gripSets), "a busy skip is not a verdict on the exercise")
check(habits.isBusyHour(14), "an hour skipped as busy five times in six is a busy hour")
check(!habits.isBusyHour(10), "declined breaks do not make an hour busy")
equal(habits.ordered([.squats, .gripSets, .standUpStretch]), [.gripSets, .standUpStretch, .squats],
      "avoided exercises move to the back and nothing is dropped")
equal(habits.notes().count, 2, "one sentence per adaptation")

let habitChoice = BreakEngine.chooseExercise(now: habitNow, day: makeDay(), settings: settings,
                                             health: HealthSnapshot(), gapMinutes: 30,
                                             lunchDue: false, habits: habits)
equal(habitChoice.exercise?.kind, .gripSets, "the engine offers the next exercise instead of the avoided one")
var habitsOff = settings
habitsOff.adaptToHabits = false
equal(BreakEngine.chooseExercise(now: habitNow, day: makeDay(), settings: habitsOff,
                                 health: HealthSnapshot(), gapMinutes: 30, lunchDue: false,
                                 habits: habits).exercise?.kind,
      .squats, "with adaptation off the ladder is unchanged")
equal(BreakEngine.chooseExercise(now: habitNow, day: makeDay(), settings: settings,
                                 health: HealthSnapshot(stress: 90), gapMinutes: 30, lunchDue: false,
                                 habits: BreakHabits(kinds: [.boxBreathing: .init(taken: 0, declined: 9)])).exercise?.kind,
      .boxBreathing, "high stress still picks breathing, however often it was declined")
var onlySquats = settings
onlySquats.disabledExerciseIDs = ExerciseLibrary.all.map(\.id).filter { $0 != "squats-10" }
equal(BreakEngine.chooseExercise(now: habitNow, day: makeDay(), settings: onlySquats,
                                 health: HealthSnapshot(), gapMinutes: 30, lunchDue: false,
                                 habits: habits).exercise?.kind,
      .squats, "an avoided exercise is still offered when it is the only one")

let calmHealth = HealthSnapshot(stress: 20, bodyBattery: 50)
equal(BreakEngine.interval(settings, health: calmHealth, habits: habits, at: at("2026-11-27", 14, 20), calendar: cal),
      settings.moveIntervalMax, "a busy hour stretches the interval to its upper end")
equal(BreakEngine.interval(settings, health: calmHealth, habits: habits, at: at("2026-11-27", 10, 20), calendar: cal),
      (settings.moveIntervalMin + settings.moveIntervalMax) / 2, "other hours keep the usual interval")
equal(BreakEngine.interval(settings, health: HealthSnapshot(stress: 95), habits: habits,
                           at: at("2026-11-27", 14, 20), calendar: cal),
      settings.moveIntervalMin, "very high stress outranks a busy hour")
equal(BreakEngine.interval(habitsOff, health: calmHealth, habits: habits, at: at("2026-11-27", 14, 20), calendar: cal),
      (settings.moveIntervalMin + settings.moveIntervalMax) / 2, "adaptation off ignores busy hours")

equal(habits.retryMinutes(after: .busy, now: at("2026-11-27", 14, 10), calendar: cal), 45,
      "a busy skip in a busy hour waits, capped at 45 minutes")
equal(habits.retryMinutes(after: .busy, now: at("2026-11-27", 14, 50), calendar: cal), 20,
      "late in a busy hour the wait is never under 20 minutes")
equal(habits.retryMinutes(after: .busy, now: at("2026-11-27", 10, 10), calendar: cal), 20,
      "a busy skip elsewhere retries in 20 minutes")
equal(habits.retryMinutes(after: .notFeelingIt, now: at("2026-11-27", 14, 10), calendar: cal), 15,
      "a declined break retries in 15 minutes")

let staleHabits = BreakHabits.learn(
    breaks: (1...8).map { habitSkip(.squats, "2026-09-0\($0)", 10, .notFeelingIt) },
    now: habitNow, calendar: cal)
check(staleHabits.isEmpty, "skips older than four weeks are forgotten")
let ignoredHabits = BreakHabits.learn(
    breaks: habitDays.map { habitDone(.squats, $0, 10, manual: true) }
        + habitDays.map { habitSkip(.lunch, $0, 12, .ateAtDesk) },
    now: habitNow, calendar: cal)
check(ignoredHabits.isEmpty, "manual sessions and lunch at the desk teach nothing")

var habitDue = makeDay()
habitDue.nextBreakDue = at("2026-11-27", 10)
let habitPlan = Planner.plan(events: [], date: at("2026-11-27", 10, 1), settings: settings, calendar: cal)
equal(BreakEngine.decide(now: at("2026-11-27", 10, 1), day: habitDue, settings: settings,
                         plan: habitPlan, habits: habits, health: HealthSnapshot(), media: .clear,
                         activeBreak: false, calendar: cal).exercise?.kind,
      .gripSets, "decide passes habits through to the choice")

// MARK: - Learning: break effects

func stressSample(_ key: String, _ hour: Int, _ minute: Int, _ stress: Int, battery: Int? = nil) -> HealthSample {
    HealthSample(at: at(key, hour, minute), stress: stress, bodyBattery: battery)
}

var effectBreaks: [BreakEvent] = []
var effectSamples: [HealthSample] = []
for key in ["2026-11-23", "2026-11-24", "2026-11-25"] {
    // Breathing at 10:00: 60 before, 40 after.
    effectBreaks.append(habitDone(.boxBreathing, key, 10, minutes: 3))
    effectSamples += [stressSample(key, 9, 45, 62, battery: 50), stressSample(key, 9, 55, 58, battery: 50),
                      stressSample(key, 10, 15, 40, battery: 52), stressSample(key, 10, 30, 40, battery: 52)]
    // Squats at 13:00: 50 before, 55 after.
    effectBreaks.append(habitDone(.squats, key, 13))
    effectSamples += [stressSample(key, 12, 50, 50), stressSample(key, 13, 20, 55)]
    // A skipped break at 15:05: 60 before, 57 after.
    effectBreaks.append(habitSkip(.standUpStretch, key, 15, .busy))
    effectSamples += [stressSample(key, 14, 55, 60), stressSample(key, 15, 25, 57)]
}
// Two sessions only, and one with an unmeasured reading.
effectBreaks.append(habitDone(.gripSets, "2026-11-23", 16))
effectBreaks.append(habitDone(.gripSets, "2026-11-24", 16))
effectSamples += [stressSample("2026-11-23", 15, 50, 30), stressSample("2026-11-23", 16, 20, 10),
                  stressSample("2026-11-24", 15, 50, -1), stressSample("2026-11-24", 16, 20, 10)]

let effectReport = BreakEffects.report(breaks: effectBreaks, samples: effectSamples,
                                       now: at("2026-11-27", 9), calendar: cal)
equal(effectReport.effects.map(\.id), ["boxBreathing", "squats"],
      "effects need three sessions and list the largest stress drop first")
equal(effectReport.effects.first.map { Int($0.stressDelta.rounded()) }, -20, "breathing drops stress by 20")
equal(effectReport.effects.first?.batteryDelta, 2, "Body Battery change is averaged when both sides have it")
check(effectReport.effects.last?.batteryDelta == nil, "no Body Battery change without readings")
equal(effectReport.skipped.map { Int($0.stressDelta.rounded()) }, -3, "skipped breaks give the baseline")
check(effectReport.headline?.contains("by 20 points") == true, "the headline names the drop")
check(effectReport.headline?.contains("skipped break it moves by -3") == true, "the headline carries the baseline")
check(BreakEffects.report(breaks: effectBreaks, samples: [], now: at("2026-11-27", 9), calendar: cal).isEmpty,
      "no Garmin samples, no effects")
check(BreakEffects.report(breaks: effectBreaks, samples: effectSamples,
                          now: at("2027-06-01", 9), calendar: cal).isEmpty,
      "sessions older than the window are left out")
equal(BreakEffects.signed(4.6), "+5", "positive changes carry a plus sign")

// MARK: - Learning: correlations

var patternState = AppState(settings: settings)
let patternKeys = ["2026-11-09", "2026-11-10", "2026-11-11", "2026-11-12", "2026-11-13", "2026-11-16",
                   "2026-11-17", "2026-11-18", "2026-11-19", "2026-11-20", "2026-11-23", "2026-11-24"]
for (offset, key) in patternKeys.enumerated() {
    let heavy = offset % 2 == 0
    var workDay = makeDay(key)
    workDay.end = at(key, 17, 30)
    patternState.days.append(workDay)
    patternState.calendarSnapshots[key] = heavy
        ? [meetingEvent("am-\(key)", key, 9, 12), meetingEvent("pm-\(key)", key, 14, 16)]
        : []
    patternState.checkIns.append(CheckIn(at: at(key, 17), energy: heavy ? 2 : 3, mood: heavy ? 1 : 4,
                                         word: heavy ? "Drained" : "Calm", source: .reflection))
    patternState.healthDaily.append(DailyHealth(dayKey: key, sleepScore: 80))
}
let patternFindings = Correlations.findings(state: patternState, now: at("2026-11-27", 9), calendar: cal)
let meetingMood = patternFindings.first { $0.id == "meetings-mood" }
check(meetingMood != nil, "six heavy and six light days give a meeting and mood pattern")
equal(patternFindings.first?.id, "meetings-mood", "the widest gap is listed first")
equal(meetingMood?.daysA, 6, "heavy days are counted")
check(meetingMood?.text.contains("1.0 of 4, against 4.0") == true, "the sentence carries both averages")
check(patternFindings.contains { $0.id == "meetings-energy" }, "energy follows the same split")
check(!patternFindings.contains { $0.id == "sleep-mood" }, "one-sided splits are not reported")
check(Correlations.findings(state: patternState, now: at("2026-11-12", 9), calendar: cal).isEmpty,
      "fewer than five days a side says nothing")
var flatState = patternState
flatState.checkIns = patternKeys.map { CheckIn(at: at($0, 17), energy: 3, mood: 3, word: "Calm", source: .reflection) }
check(Correlations.findings(state: flatState, now: at("2026-11-27", 9), calendar: cal).isEmpty,
      "no gap, no pattern")

// Drivers: compared only among days that name one.
var driverState = AppState(settings: settings)
for (offset, key) in patternKeys.enumerated() {
    var workDay = makeDay(key)
    workDay.end = at(key, 17, 30)
    driverState.days.append(workDay)
    // Ten tagged days, five a side, and two days that name nothing.
    let drivers: [MoodDriver] = offset >= 10 ? [] : (offset % 2 == 0 ? [.sleep] : [.exercise])
    driverState.checkIns.append(CheckIn(at: at(key, 17), energy: 3, mood: offset >= 10 ? 1 : (offset % 2 == 0 ? 2 : 4),
                                        drivers: drivers, source: .reflection))
}
let driverFindings = Correlations.findings(state: driverState, now: at("2026-11-27", 9), calendar: cal)
let sleepMood = driverFindings.first { $0.id == "driver-sleep-mood" }
check(sleepMood != nil, "five days naming sleep and five naming something else give a pattern")
equal(sleepMood?.daysA, 5, "days naming the driver are counted")
equal(sleepMood?.daysB, 5, "days that name no driver are left out, not counted against it")
check(sleepMood?.text.contains("name sleep as a driver your mood averages 2.0 of 4, against 4.0") == true,
      "the sentence carries both averages", sleepMood?.text ?? "")
check(!driverFindings.contains { $0.id == "driver-sleep-energy" }, "no gap in energy, no energy sentence")
check(!patternFindings.contains { $0.id.hasPrefix("driver-") }, "days without drivers say nothing about drivers")
let driverDataset = AIPrompt.breakDataset(state: driverState, now: at("2026-11-20", 18),
                                          plan: Planner.plan(events: [], date: day("2026-11-20"),
                                                             settings: settings, calendar: cal)!,
                                          health: HealthSnapshot())
check(driverDataset.contains("mood drivers exercise"), "the break request carries the day's drivers", driverDataset)
var typedState = AppState(settings: settings)
typedState.checkIns = [CheckIn(at: at("2026-11-20", 9), energy: 2, mood: 2,
                               words: ["Foggy", "Row with Sam"], source: .morning)]
let typedDataset = AIPrompt.breakDataset(state: typedState, now: at("2026-11-20", 10),
                                         plan: Planner.plan(events: [], date: day("2026-11-20"),
                                                            settings: settings, calendar: cal)!,
                                         health: HealthSnapshot())
check(typedDataset.contains("mood Foggy"), "a built-in word is sent")
check(!typedDataset.contains("Row with Sam"), "a word you typed yourself is never sent", typedDataset)
equal(MoodVocabulary.shareable(["foggy", "Row with Sam", "At ease"]), ["foggy", "At ease"],
      "only built-in words may leave the Mac")

// MARK: - Break plan rollout

var shadowA = BreakPlan(dayKey: "2026-11-24", createdAt: at("2026-11-24", 9), provider: "p", model: "m",
                        settingsFingerprint: "")
shadowA.shadowPicks = 4
shadowA.shadowMatches = 3
var shadowB = shadowA
shadowB.dayKey = "2026-11-25"
shadowB.shadowPicks = 4
shadowB.shadowMatches = 1
let shadowIdle = BreakPlan(dayKey: "2026-11-26", createdAt: at("2026-11-26", 9), provider: "p",
                           model: "m", settingsFingerprint: "")
let agreement = ShadowAgreement(plans: [shadowA, shadowB, shadowIdle])
equal(agreement.picks, 8, "shadow picks add up across days")
equal(agreement.matches, 4, "shadow matches add up across days")
equal(agreement.days, 2, "a day without a comparison is not counted")
equal(agreement.percent, 50, "agreement is a percentage of compared breaks")
check(agreement.summary.contains("4 of 8 breaks over 2 days (50%)"), "the summary states the evidence")
check(ShadowAgreement(plans: [shadowIdle]).percent == nil, "no comparison, no percentage")
check(!AISettings().applyBreakPlan, "the plan stays in shadow mode until switched on")

// MARK: - Reflection paragraph

equal(AIPrompt.cleanParagraph("\"You had four hours of calls.\nThe afternoon was quieter.\"\n"),
      "You had four hours of calls. The afternoon was quieter.",
      "a paragraph loses its quotes and line breaks")
equal(AIPrompt.cleanParagraph("## Reflection\n**You** stood for `90` minutes today."),
      "You stood for 90 minutes today.", "headings and markdown markers are stripped")
check(AIPrompt.cleanParagraph("  \n ") == nil, "an empty answer is no paragraph")
check(AIPrompt.cleanParagraph("OK.") == nil, "a fragment is no paragraph")
let longParagraph = String(repeating: "This sentence is exactly forty chars ok. ", count: 40)
let clippedParagraph = AIPrompt.cleanParagraph(longParagraph, limit: 200) ?? ""
check(clippedParagraph.count <= 200 && clippedParagraph.hasSuffix("."),
      "a long answer stops at the last full sentence inside the limit")

var paragraphState = AppState(settings: settings)
var paragraphDay = makeDay("2026-11-26")
paragraphDay.end = at("2026-11-26", 17, 30)
paragraphState.days = [paragraphDay]
paragraphState.journal = [
    JournalEntry(at: at("2026-11-26", 17), kind: .reflection, text: "SECRET-WORDS"),
    JournalEntry(at: at("2026-11-25", 17), kind: .reflection, text: "OTHER-DAY"),
]
paragraphState.calendarSnapshots["2026-11-26"] = [meetingEvent("p", "2026-11-26", 10, 11, title: "SECRET-TITLE")]
let quietMessage = AIPrompt.reflectionUserMessage(state: paragraphState, dayKey: "2026-11-26")
check(quietMessage.contains("2026-11-26"), "the reflection request covers the reflected day")
check(!quietMessage.contains("2026-11-25"), "and no other day")
check(!quietMessage.contains("SECRET-WORDS") && !quietMessage.contains("SECRET-TITLE"),
      "journal text and titles stay home unless their toggles are on")
paragraphState.settings.ai.shareJournalText = true
check(AIPrompt.reflectionUserMessage(state: paragraphState, dayKey: "2026-11-26").contains("SECRET-WORDS"),
      "journal text is included once allowed")
check(!AIPrompt.reflectionUserMessage(state: paragraphState, dayKey: "2026-11-26").contains("OTHER-DAY"),
      "another day's journal is never included")

var paragraphEntry = JournalEntry(at: at("2026-11-26", 17), kind: .reflection, text: "mine",
                                  aiParagraph: "MODEL-PARAGRAPH")
let paragraphRoundTrip = try? JSONDecoder().decode(JournalEntry.self,
                                                   from: JSONEncoder().encode(paragraphEntry))
equal(paragraphRoundTrip?.aiParagraph, "MODEL-PARAGRAPH", "the paragraph survives a save")
paragraphState.journal = [paragraphEntry]
check(!AIPrompt.reflectionUserMessage(state: paragraphState, dayKey: "2026-11-26").contains("MODEL-PARAGRAPH"),
      "the model's own paragraph is never sent back")
paragraphEntry.aiParagraph = nil
check(jsonObject(paragraphEntry)["aiParagraph"] == nil, "an entry without a paragraph stores no key")

// MARK: - Current models and request shapes

func requestBody(_ ai: AISettings, maxTokens: Int = 400, quick: Bool = false) -> [String: Any] {
    guard let request = try? AIClient.buildRequest(settings: ai, apiKey: "k", system: "s", user: "u",
                                                   maxTokens: maxTokens, quick: quick),
          let body = request.httpBody,
          let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return [:] }
    return object
}

equal(AISettings().effectiveModel, "claude-opus-5-5", "the default Claude model is current")
let claudeBody = requestBody(AISettings())
check(claudeBody["temperature"] == nil, "no sampling parameter goes to a current Claude model")
equal(claudeBody["max_tokens"] as? Int, 400 + AIClient.thinkingHeadroom,
      "a thinking model gets headroom above the visible answer")
check(claudeBody["output_config"] == nil, "an insight runs at the model's default effort")
equal((requestBody(AISettings(), quick: true)["output_config"] as? [String: String])?["effort"], "low",
      "a quick request asks for low effort")
var legacyAI = AISettings()
legacyAI.model = "claude-haiku-4-5"
equal(requestBody(legacyAI, quick: true)["max_tokens"] as? Int, 400, "an older Claude model keeps the plain cap")
check(requestBody(legacyAI, quick: true)["output_config"] == nil, "and is never sent an effort it would reject")
check(AIProvider.isLegacyAnthropicModel("claude-3-5-sonnet-latest")
      && !AIProvider.isLegacyAnthropicModel("claude-sonnet-5-5")
      && !AIProvider.isLegacyAnthropicModel("claude-opus-4-8"), "legacy detection follows the model family")

var openAI = AISettings()
openAI.provider = .openai
openAI.model = AIProvider.openai.defaultModel
let openAIBody = requestBody(openAI)
check(openAIBody["max_tokens"] == nil && openAIBody["temperature"] == nil,
      "OpenAI gets neither max_tokens nor a temperature")
equal(openAIBody["max_completion_tokens"] as? Int, 400 + AIClient.thinkingHeadroom,
      "OpenAI gets max_completion_tokens with reasoning headroom")
var customAI = AISettings()
customAI.provider = .custom
customAI.baseURL = "http://localhost:11434/v1"
customAI.customModel = "llama"
let customBody = requestBody(customAI)
equal(customBody["max_tokens"] as? Int, 400, "a custom endpoint keeps the classic shape")
equal(customBody["temperature"] as? Double, 0.4, "a custom endpoint keeps its temperature")

func decodeAI(_ json: String) -> AISettings? {
    try? JSONDecoder().decode(AISettings.self, from: Data(json.utf8))
}
equal(decodeAI(#"{"provider":"anthropic","model":"claude-sonnet-4-5"}"#)?.model, "claude-opus-5-5",
      "a stored retired default follows the default forward")
equal(decodeAI(#"{"provider":"openai","model":"gpt-4o-mini"}"#)?.model, AIProvider.openai.defaultModel,
      "the retired OpenAI default moves too")
equal(decodeAI(#"{"provider":"anthropic","model":"claude-haiku-5-5"}"#)?.model, "claude-haiku-5-5",
      "a model the user chose is left alone")

// MARK: - Meeting trim

func trimEvent(_ id: String, _ key: String, _ fromHour: Int, _ fromMinute: Int, minutes: Int,
               attendees: Int = 4, response: MeetingResponse = .accepted,
               recurring: Bool = false, title: String? = nil) -> CalendarEvent {
    let start = at(key, fromHour, fromMinute)
    return CalendarEvent(id: id, title: title ?? id, start: start, end: start.adding(minutes: minutes),
                         attendeeCount: attendees, otherAttendeeCount: attendees - 1,
                         myResponse: response, isRecurring: recurring)
}

var trimSettings = settings
trimSettings.meetingWarningHours = 10
trimSettings.meetingWarningLoadPercent = 100
equal(Meetings.limitMinutes(settings: trimSettings), 600, "the stricter limit sets the target")
let trimMonday = day("2026-11-30")
// Five accepted 2 h blocks, small and one-off: 10 h, exactly on the limit.
var trimEvents = ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04"].map {
    trimEvent("core-\($0)", $0, 9, 0, minutes: 30, title: "Core")
}
trimEvents += (0..<5).map { index in
    trimEvent("block-\(index)", ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04"][index],
              13, 0, minutes: 90)
}
check(Meetings.trimPlan(weekStart: trimMonday, events: trimEvents, settings: trimSettings, calendar: cal) == nil,
      "a week inside the limit gets no trim plan")
trimEvents += [
    trimEvent("unanswered", "2026-12-01", 10, 0, minutes: 45, response: .needsAction),
    trimEvent("allhands", "2026-12-02", 10, 0, minutes: 45, attendees: 30, recurring: true),
    trimEvent("small", "2026-12-03", 10, 0, minutes: 30),
    trimEvent("declined", "2026-12-03", 15, 0, minutes: 120, response: .declined),
    trimEvent("other-week", "2026-12-08", 10, 0, minutes: 120, response: .needsAction),
]
let trim = Meetings.trimPlan(weekStart: trimMonday, events: trimEvents, settings: trimSettings, calendar: cal)
equal(trim?.overMinutes, 120, "the plan knows how far over the week is")
equal(trim?.candidates.first?.id, "unanswered", "an unanswered invitation comes first")
equal(trim?.candidates.first?.action, .answer, "and is one to answer")
equal(trim?.candidates.dropFirst().first?.id, "allhands", "then the large recurring meeting")
check(trim?.candidates.contains { $0.id == "small" || $0.id == "declined" || $0.id == "other-week" } == false,
      "small accepted, declined and other weeks' meetings are never suggested")
check(trim?.candidates.contains { $0.action == .shorten && $0.savedMinutes == 45 } == true,
      "a long accepted meeting is one to halve, saving half its length")
check(trim?.coversTheGap == true, "the suggestions cover the gap")
check((trim?.savedMinutes ?? 0) < 120 + 90, "and stop once it is covered")
check(trim?.summary.contains("brings it under") == true, "the summary says the gap is covered")
check(trim?.text().contains("- Answer: unanswered (Tue") == true, "the copied list names action, meeting and day")

let overlapTrim = Meetings.trimPlan(
    weekStart: trimMonday,
    events: trimEvents + [trimEvent("clash", "2026-11-30", 13, 0, minutes: 90)],
    settings: trimSettings, calendar: cal)
check(overlapTrim?.candidates.contains { $0.reasons.contains("it overlaps another meeting") } == false,
      "dropping one side of a full overlap frees no time, so it is not suggested")

let trimFocus = Meetings.focusBlocks(weekStart: trimMonday, events: trimEvents, settings: trimSettings,
                                     calendar: cal)
equal(trimFocus.count, 3, "at most three focus blocks are proposed")
check(trimFocus.allSatisfy { $0.minutes >= 90 && $0.minutes <= 120 }, "each is 90 to 120 minutes")
check(trimFocus == trimFocus.sorted { $0.start < $1.start }, "and they are listed in date order")
check(trimFocus.allSatisfy { block in !trimEvents.contains { $0.blocksTime && $0.range.overlaps(block) } },
      "no focus block sits on a meeting")

// MARK: - Lunch hold

let holdDay = "2026-11-30"
let holdNow = at("2026-11-27", 16)
let holdSlot = LunchHold.slot(events: [], date: day(holdDay), settings: settings, calendar: cal)
equal(holdSlot?.start, at(holdDay, 12, 30), "an empty day holds lunch in the middle of the window")
equal(holdSlot?.minutes, settings.lunchTargetMinutes, "the hold is the lunch target long")
let holdAround = LunchHold.slot(
    events: [meetingEvent("noon", holdDay, 12, 14)], date: day(holdDay), settings: settings, calendar: cal)
equal(holdAround?.start, at(holdDay, 11, 30), "a meeting over the middle pushes the hold into the free part")
check(LunchHold.slot(events: [meetingEvent("all", holdDay, 11, 14)], date: day(holdDay),
                     settings: settings, calendar: cal) == nil,
      "no free slot in the window, no hold")
check(LunchHold.slot(events: [], date: day("2026-11-28"), settings: settings, calendar: cal) == nil,
      "no hold on a day that is not worked")
check(LunchHold.isHold(url: LunchHold.marker, notes: nil)
      && LunchHold.isHold(url: nil, notes: LunchHold.note)
      && !LunchHold.isHold(url: "https://example.com", notes: "Lunch with Ana"),
      "a hold is recognised by its marker in the URL or the notes, and nothing else is")

func holdChanges(_ existing: [LunchHold.Existing] = [], events: [String: [CalendarEvent]] = [:],
                 offDays: Set<String> = [], now: Date = holdNow, enabled: Bool = true,
                 through: Date? = nil) -> [LunchHold.Change] {
    LunchHold.changes(eventsByDay: events, existing: existing, settings: settings, offDays: offDays,
                      now: now, enabled: enabled, knownThrough: through, calendar: cal)
}

let firstHolds = holdChanges()
equal(firstHolds.count, 9, "the nine workdays left in the next two weeks get one hold each")
check(firstHolds.allSatisfy { if case .create = $0 { return true } else { return false } },
      "with nothing in the calendar every change is a create")
check(!firstHolds.contains(.create(TimeRange(start: at("2026-11-27", 12, 30), end: at("2026-11-27", 13)))),
      "today's lunch window is over, so today gets no hold")
let appliedHolds: [LunchHold.Existing] = firstHolds.enumerated().compactMap { index, change in
    if case .create(let range) = change { return LunchHold.Existing(id: "h\(index)", range: range) }
    return nil
}
check(holdChanges(appliedHolds).isEmpty, "once applied, a second pass changes nothing")
equal(holdChanges(through: day("2026-12-02")).count, 2,
      "days whose meetings have not been read get no hold")

let mondayHold = LunchHold.Existing(id: "mon", range: TimeRange(start: at(holdDay, 12, 30), end: at(holdDay, 13)))
equal(holdChanges([mondayHold], events: [holdDay: [meetingEvent("noon", holdDay, 12, 14)]],
                  through: day("2026-12-01")),
      [.move(id: "mon", to: TimeRange(start: at(holdDay, 11, 30), end: at(holdDay, 12)))],
      "a meeting booked over the hold moves it to the free part of the window")
equal(holdChanges([mondayHold], events: [holdDay: [meetingEvent("all", holdDay, 11, 14)]],
                  through: day("2026-12-01")),
      [.remove(id: "mon")], "a window with no room left removes the hold")
let draggedHold = LunchHold.Existing(id: "mon", range: TimeRange(start: at(holdDay, 13), end: at(holdDay, 13, 45)))
check(holdChanges([draggedHold], through: day("2026-12-01")).isEmpty,
      "a hold the user dragged to another free slot stays where they put it")
equal(holdChanges([mondayHold], offDays: [holdDay], through: day("2026-12-01")), [.remove(id: "mon")],
      "a day marked off loses its hold")
let duplicateHold = LunchHold.Existing(id: "dup", range: TimeRange(start: at(holdDay, 13, 15), end: at(holdDay, 13, 45)))
equal(holdChanges([mondayHold, duplicateHold], through: day("2026-12-01")), [.remove(id: "dup")],
      "a second hold on one day is removed")
let startedHold = LunchHold.Existing(id: "now", range: TimeRange(start: at("2026-11-27", 12, 30), end: at("2026-11-27", 13)))
check(holdChanges([startedHold], events: ["2026-11-27": [meetingEvent("late", "2026-11-27", 12, 14)]],
                  now: at("2026-11-27", 12, 40), through: day("2026-11-28")).isEmpty,
      "a hold that has started is never moved or removed")
let pastHold = LunchHold.Existing(id: "past", range: TimeRange(start: at("2026-11-26", 12, 30), end: at("2026-11-26", 13)))
equal(holdChanges([pastHold, mondayHold], enabled: false), [.remove(id: "mon")],
      "switching off removes the holds ahead and leaves past days alone")
check(!AppSettings().lunchHoldEnabled && AppSettings().lunchHoldCalendarID.isEmpty,
      "the hold is off and has no calendar until the user chooses")

// MARK: - Automation links

func command(_ string: String) -> DaylineCommand? {
    URL(string: string).flatMap { DaylineCommand(url: $0) }
}

equal(command("dayline://break"), .startBreak(kind: nil, minutes: nil), "a bare break link starts what is ready")
equal(command("dayline://break/breathe?minutes=3"), .startBreak(kind: .boxBreathing, minutes: 3),
      "a named break with a length")
equal(command("dayline://break?kind=walking-pad"), .startBreak(kind: .walkingPad, minutes: nil),
      "the kind can be a query item, with or without a dash")
equal(command("DAYLINE://Break/Squats"), .startBreak(kind: .squats, minutes: nil), "links are case-insensitive")
check(command("dayline://break/juggling") == nil, "an unknown break is rejected, not replaced")
check(command("dayline://break/lunch") == nil, "lunch is not a break kind; it has its own link")
equal(command("dayline://break/stand?minutes=9999"), .startBreak(kind: .standingBlock, minutes: 240),
      "a length is capped")
equal(command("dayline://break/stand?minutes=-5"), .startBreak(kind: .standingBlock, minutes: nil),
      "a nonsense length is ignored")
equal(command("dayline://snooze"), .snooze, "snooze")
equal(command("dayline://skip"), .skip(.busy), "skip defaults to busy")
equal(command("dayline://skip/alreadyMoved"), .skip(.alreadyMoved), "skip with a reason")
check(command("dayline://skip/unconfirmed") == nil && command("dayline://skip/ateAtDesk") == nil,
      "only the reasons a person can choose are accepted")
equal(command("dayline://lunch"), .startLunch, "lunch")
equal(command("dayline://focus"), .focus(minutes: 60), "focus defaults to an hour")
equal(command("dayline://focus?minutes=25"), .focus(minutes: 25), "focus with a length")
equal(command("dayline://focus/off"), .endFocus, "focus off")
equal(command("dayline://start-day"), .startDay, "start day")
equal(command("dayline://end-day"), .endDay, "end day")
equal(command("dayline://journal"), .journal(text: nil), "journal opens")
equal(command("dayline://journal?text=Shipped%20it"), .journal(text: "Shipped it"), "journal text is decoded")
equal(command("dayline://journal?text=%20%20"), .journal(text: nil), "blank text is just the journal")
if case .journal(let longText)? = command("dayline://journal?text=" + String(repeating: "a", count: 9000)) {
    equal(longText?.count, DaylineCommand.journalTextLimit, "journal text from a link is capped")
} else {
    check(false, "a long journal link still parses")
}
equal(command("dayline://checkin"), .checkIn, "check-in")
equal(command("dayline://reflect"), .reflect, "reflect")
equal(command("dayline://open/patterns"), .open(.patterns), "open a screen")
check(command("dayline://open/nowhere") == nil && command("dayline://open") == nil, "open needs a known screen")
equal(command(LunchHold.marker), .open(.calendarSettings), "a lunch hold's link leads to its setting")
check(command("https://example.com/break") == nil, "another scheme is not a command")
check(command("dayline://delete-everything") == nil && command("dayline://") == nil,
      "unknown and empty links do nothing")
check(DaylineCommand.examples.allSatisfy { command($0.url) != nil }, "every documented link parses")

// MARK: - Appearance

check(AppSettings().appearance == .system, "appearance follows macOS until changed")
equal((try? JSONDecoder().decode(AppSettings.self, from: Data(#"{"appearance":"dark"}"#.utf8)))?.appearance,
      .dark, "a chosen appearance is restored")
equal((try? JSONDecoder().decode(AppSettings.self, from: Data(#"{"appearance":"sepia"}"#.utf8)))?.appearance,
      .system, "an unknown appearance falls back to the system")

// MARK: - Travel and time zones

var tokyo = Calendar(identifier: .gregorian)
tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
var honolulu = Calendar(identifier: .gregorian)
honolulu.timeZone = TimeZone(identifier: "Pacific/Honolulu")!

// An evening entry written at home keeps its day after flying east.
let eveningEntry = JournalEntry(at: at("2026-11-26", 20), kind: .reflection, text: "home")
let eveningCheckIn = CheckIn(at: at("2026-11-26", 20), energy: 3, mood: 3, word: "Calm", source: .reflection)
equal(eveningEntry.dayKey, "2026-11-26", "a journal entry records the day it was written on")
equal(DayKey.make(eveningEntry.at, calendar: tokyo), "2026-11-27",
      "the same instant is already tomorrow in Tokyo")
var travelState = AppState(settings: settings)
travelState.journal = [eveningEntry]
travelState.checkIns = [eveningCheckIn]
equal(travelState.journal(on: "2026-11-26").count, 1, "the entry is found on the day it was lived")
equal(Summarizer.Index(state: travelState).checkIns["2026-11-26"]?.count, 1,
      "summaries group by the recorded day, not by the current zone")
let travelRoundTrip = try? JSONDecoder().decode(JournalEntry.self, from: JSONEncoder().encode(eveningEntry))
equal(travelRoundTrip?.dayKey, "2026-11-26", "the recorded day survives a save")
var legacyEntry = jsonObject(eveningEntry)
legacyEntry.removeValue(forKey: "dayKey")
let legacyDecoded = (try? JSONSerialization.data(withJSONObject: legacyEntry))
    .flatMap { try? isoDecoder.decode(JournalEntry.self, from: $0) }
equal(legacyDecoded?.dayKey, "2026-11-26", "an older record takes its day from its time once, on load")
equal(JournalEntry(at: at("2026-11-27", 9), kind: .reflection, text: "about yesterday",
                   dayKey: "2026-11-26").dayKey,
      "2026-11-26", "a reflection can name the day it is about")

var zoneState = AppState(settings: settings)
equal(Travel.reconcile(state: &zoneState, zoneID: "Europe/Prague", now: at("2026-11-27", 9), calendar: cal),
      .firstSeen, "the first zone seen is only recorded")
equal(Travel.reconcile(state: &zoneState, zoneID: "Europe/Prague", now: at("2026-11-27", 10), calendar: cal),
      .unchanged, "the same zone again changes nothing")

// East: the running day's date is now in the past. Nothing to repair.
var eastState = AppState(settings: settings)
eastState.lastTimeZoneID = "Europe/Prague"
eastState.days = [makeDay("2026-11-27")]
equal(Travel.reconcile(state: &eastState, zoneID: "Asia/Tokyo", now: at("2026-11-27", 18), calendar: tokyo),
      .changed(from: "Europe/Prague", to: "Asia/Tokyo", movedDay: nil),
      "flying east leaves the day where it was lived")
equal(eastState.days.map(\.dayKey), ["2026-11-27"], "and its record keeps its date")
equal(eastState.lastTimeZoneID, "Asia/Tokyo", "the new zone is remembered")

// West across the date line: today's work is filed under a date that has not come yet.
var westState = AppState(settings: settings)
westState.lastTimeZoneID = "Asia/Tokyo"
var westDay = makeDay("2026-11-27", startHour: 0)   // 09:00 Tokyo is 00:00 UTC
westDay.seatedMinutes = 40
westState.days = [westDay]
westState.breaks = [habitDone(.standingBlock, "2026-11-27", 1, minutes: 30)]
westState.checkIns = [CheckIn(at: at("2026-11-27", 0, 5), energy: 3, mood: 3, word: "Calm",
                              source: .morning, dayKey: "2026-11-27")]
let westNow = at("2026-11-27", 3)                    // 17:00 on the 26th in Honolulu
equal(DayKey.make(westNow, calendar: honolulu), "2026-11-26", "in Honolulu it is still yesterday")
equal(Travel.reconcile(state: &westState, zoneID: "Pacific/Honolulu", now: westNow, calendar: honolulu),
      .changed(from: "Asia/Tokyo", to: "Pacific/Honolulu", movedDay: "2026-11-27"),
      "a day ahead of the clock is carried to the local date")
equal(westState.days.map(\.dayKey), ["2026-11-26"], "the workday now sits on the local date")
check(westState.days.first?.isRunning == true, "and it is still running")
equal(westState.days.first?.seatedMinutes, 40, "with its seated clock")
equal(westState.days.first?.standingMinutes, 30, "and its standing minutes")
equal(westState.breaks.first?.dayKey, "2026-11-26", "its activities move with it")
equal(westState.checkIns.first?.dayKey, "2026-11-26", "and so do its check-ins")

// The same move when the local date already has a finished record: one day, joined.
var joinState = AppState(settings: settings)
joinState.lastTimeZoneID = "Asia/Tokyo"
var earlier = WorkDay(dayKey: "2026-11-26", date: day("2026-11-26"), targets: settings.targets)
earlier.start = at("2026-11-26", 20)
earlier.end = at("2026-11-26", 22)
earlier.longestSeatedMinutes = 90
joinState.days = [earlier, westDay]
joinState.breaks = [habitDone(.standingBlock, "2026-11-26", 21, minutes: 20),
                    habitDone(.standingBlock, "2026-11-27", 1, minutes: 30)]
_ = Travel.reconcile(state: &joinState, zoneID: "Pacific/Honolulu", now: westNow, calendar: honolulu)
equal(joinState.days.count, 1, "two records for one local date become one")
equal(joinState.days.first?.start, at("2026-11-26", 20), "the earlier start wins")
check(joinState.days.first?.isRunning == true, "the joined day is open again")
equal(joinState.days.first?.standingMinutes, 50, "and its totals are rebuilt from both sets of activities")
equal(joinState.days.first?.longestSeatedMinutes, 90, "the longest seated stretch is the longer of the two")

let travelMessage = Travel.message(.changed(from: "Europe/Prague", to: "America/New_York", movedDay: nil),
                                   settings: settings, now: at("2026-11-27", 12), calendar: cal)
check(travelMessage?.hasPrefix("Time zone changed to New York. Work hours now run") == true,
      "the toast names the place and the local hours")
check(Travel.message(.unchanged, settings: settings, now: at("2026-11-27", 12), calendar: cal) == nil,
      "no message without a change")

// MARK: - Exercise rotation

let rotKey = "2026-11-27"
let rotNow = at(rotKey, 14)
let rotBand = CustomEquipment(id: "band", name: "Resistance band", minutes: 3, countsAsStanding: true)
let rotBoard = CustomEquipment(id: "board", name: "Balance board", minutes: 20, countsAsStanding: true)
let rotSettings: AppSettings = {
    var s = baseSettings()
    s.customEquipment = [rotBoard, rotBand]
    return s
}()

func rotDone(_ id: String, _ kind: BreakKind, _ key: String = rotKey, _ hour: Int = 10,
             minutes: Int = 3, manual: Bool = false) -> BreakEvent {
    BreakEvent(dayKey: key, exerciseID: id, kind: kind, plannedAt: at(key, hour),
               startedAt: at(key, hour), endedAt: at(key, hour, minutes), outcome: .done,
               minutes: minutes, isManual: manual)
}
func rotSkip(_ id: String, _ kind: BreakKind, _ reason: SkipReason, _ key: String = rotKey,
             _ hour: Int = 13) -> BreakEvent {
    BreakEvent(dayKey: key, exerciseID: id, kind: kind, plannedAt: at(key, hour),
               endedAt: at(key, hour, 5), outcome: .skipped, skipReason: reason)
}
func rotChoice(_ events: [BreakEvent], day: WorkDay? = nil, settings: AppSettings? = nil,
               health: HealthSnapshot = HealthSnapshot(), gap: Int = 60,
               plan: BreakPlanItem? = nil) -> BreakEngine.Choice {
    BreakEngine.chooseExercise(now: rotNow, day: day ?? makeDay(rotKey),
                               settings: settings ?? rotSettings,
                               health: health, gapMinutes: gap, lunchDue: false,
                               planPreference: plan,
                               history: ExerciseHistory(events: events, todayKey: rotKey))
}

// Every short exercise gets a turn before any comes back.
var rotEvents: [BreakEvent] = []
var rotSeen: [String] = []
var rotDay = makeDay(rotKey)
for _ in 0..<8 {
    guard let ex = rotChoice(rotEvents, day: rotDay, gap: 10).exercise else { break }
    rotSeen.append(ex.id)
    rotEvents.append(rotDone(ex.id, ex.kind))
    rotDay.lastExerciseID = ex.id
    rotDay.lastBreakKind = ex.kind
}
equal(rotSeen.first, "squats-10", "with no record the rotation starts where the ladder did")
equal(Set(rotSeen).count, 8, "eight breaks in a row are eight different exercises")
check(rotSeen.contains(rotBand.exerciseID), "custom equipment gets its turn")
check(!rotSeen.contains(rotBoard.exerciseID), "an exercise that does not fit the gap is not offered")

// What was done on earlier days counts: the one never done comes first.
let rotOlder = [rotDone("squats-10", .squats, "2026-11-25"), rotDone("grips-sets", .gripSets, "2026-11-26")]
equal(rotChoice(rotOlder, gap: 10).exercise?.id, "balance-intervals",
      "an exercise that was never done comes before the ones done this week")
equal(rotChoice(rotOlder + [rotDone("balance-intervals", .balanceBoard, "2026-11-26", 12)],
                gap: 10).exercise?.id,
      rotBand.exerciseID, "and custom equipment is next in line, not left behind squats and grips")
equal(rotChoice(rotOlder + [rotDone(rotBand.exerciseID, .custom, "2026-11-26", 15),
                            rotDone("stretch-neck-shoulders", .standUpStretch, "2026-11-26", 16),
                            rotDone("stretch-hip-flexor", .standUpStretch, "2026-11-26", 17),
                            rotDone("breathing-box", .boxBreathing, "2026-11-26", 18),
                            rotDone("mat-mobility", .matMobility, "2026-11-26", 19),
                            rotDone("mat-hips", .matMobility, "2026-11-26", 20),
                            rotDone("balance-intervals", .balanceBoard, "2026-11-26", 21)],
                gap: 10).exercise?.id,
      "squats-10", "once everything has been done, the one done longest ago is next")

// The day this came from: a short night, a low Body Battery, and the moved
// goal already met by walking.
let rotLow = HealthSnapshot(stress: 30, bodyBattery: 16, sleepScore: 63)
equal(rotChoice([], health: rotLow).exercise?.id, "walking-pad",
      "a low-energy day with nothing moved starts with a walk")
var rotMovedDay = makeDay(rotKey)
rotMovedDay.standingMinutes = rotMovedDay.targets.standingMinutes + 18
let rotWalked = [rotDone("walking-pad", .walkingPad, rotKey, 9, minutes: 20),
                 rotDone("walking-pad", .walkingPad, rotKey, 12, minutes: 48, manual: true)]
let rotAfterGoal = rotChoice(rotWalked, day: rotMovedDay, health: rotLow)
check(rotAfterGoal.exercise?.kind != .walkingPad, "no walking pad once the moved goal is met")
check(rotAfterGoal.exercise?.id != rotBoard.exerciseID,
      "nor a long custom session that counts as moved time")
check((rotAfterGoal.exercise?.intensity ?? 3) < 3, "a low-energy day still gets a gentle pick")
check(rotAfterGoal.reason == .lowEnergy(16), "and the reason is still the measurement")

let rotSaidMoved = [rotDone("walking-pad", .walkingPad, rotKey, 9, minutes: 20),
                    rotSkip("walkingPad", .walkingPad, .alreadyMoved)]
check(rotChoice(rotSaidMoved, health: rotLow).exercise?.kind != .walkingPad,
      "\"Already moved\" on the walking pad ends walking suggestions for the day, goal met or not")
check(rotChoice([rotSkip("walkingPad", .walkingPad, .busy)], health: rotLow).exercise?.kind == .walkingPad,
      "a busy skip is about the moment, not the exercise")
check(rotChoice([rotSkip("walkingPad", .walkingPad, .alreadyMoved, "2026-11-26")],
                health: rotLow).exercise?.kind == .walkingPad,
      "yesterday's skip does not hold anything back today")

let rotDeclined = [rotSkip("squats-10", .squats, .notFeelingIt)]
equal(rotChoice(rotDeclined, gap: 10).exercise?.id, "grips-sets",
      "an exercise turned down today is not offered again today")
var rotOnlySquats = rotSettings
rotOnlySquats.customEquipment = []
rotOnlySquats.disabledExerciseIDs = ExerciseLibrary.all.map(\.id).filter { $0 != "squats-10" }
equal(rotChoice(rotDeclined, settings: rotOnlySquats, gap: 10).exercise?.id, "squats-10",
      "held back is not removed: the only exercise is still offered")

// The plan steps past what is held back instead of stopping at it.
let rotPlan = Planner.plan(events: [], date: day(rotKey), settings: rotSettings, calendar: cal)!
let rotGap = rotPlan.freeGaps[0]
func rotItem(_ exerciseID: String, _ order: Int) -> BreakPlanItem {
    BreakPlanItem(id: "rot-\(order)", gapStart: rotGap.start, gapEnd: rotGap.end, order: order,
                  exerciseID: exerciseID, why: "", confidence: 0.7)
}
var rotBreakPlan = BreakPlan(dayKey: rotKey, createdAt: at(rotKey, 9), provider: "Custom", model: "m",
                             settingsFingerprint: BreakPlanBuilder.settingsFingerprint(rotSettings))
rotBreakPlan.items = [rotItem("walking-pad", 0), rotItem("stretch-hip-flexor", 1)]
let rotHeld = BreakEngine.heldBack(day: rotMovedDay, settings: rotSettings, health: rotLow,
                                   history: ExerciseHistory(events: rotWalked, todayKey: rotKey))
check(rotHeld.contains("walking-pad") && rotHeld.contains("standing-block")
        && rotHeld.contains(rotBoard.exerciseID) && rotHeld.contains("squats-10"),
      "moved blocks and hard sets are held back on that day")
check(!rotHeld.contains(rotBand.exerciseID), "a short custom exercise is not")
equal(BreakPlanBuilder.item(for: rotNow, plan: rotBreakPlan, gaps: rotPlan.freeGaps,
                            settings: rotSettings, now: rotNow, excluding: rotHeld)?.exerciseID,
      "stretch-hip-flexor", "the plan offers its next item when the first is held back")
check(rotChoice(rotWalked, day: rotMovedDay, health: rotLow, plan: rotItem("walking-pad", 0)).planItem == nil,
      "a planned walk is not used once the goal is met")

var rotApplied = rotSettings
rotApplied.ai.applyBreakPlan = true
rotBreakPlan.settingsFingerprint = BreakPlanBuilder.settingsFingerprint(rotApplied)
var rotDueDay = rotMovedDay
rotDueDay.nextBreakDue = rotNow
let rotDecision = BreakEngine.decide(now: rotNow, day: rotDueDay, settings: rotApplied,
                                     plan: Planner.plan(events: [], date: day(rotKey),
                                                        settings: rotApplied, calendar: cal),
                                     breakPlan: rotBreakPlan,
                                     history: ExerciseHistory(events: rotWalked, todayKey: rotKey),
                                     health: rotLow, media: .clear, activeBreak: false, calendar: cal)
equal(rotDecision.exercise?.id, "stretch-hip-flexor", "the engine passes the record on to the plan")
check(rotDecision.isPlanned, "and the pick still counts as planned")

// The model is told the same things.
var rotState = AppState()
rotState.settings = rotSettings
rotState.days = [rotMovedDay]
rotState.breaks = rotWalked + [rotSkip("mat-mobility", .matMobility, .notFeelingIt)]
let rotDataset = AIPrompt.breakDataset(state: rotState, now: rotNow, plan: rotPlan, health: rotLow)
check(rotDataset.contains("Done today: walking-pad 2x 68 min."), "the request lists what was done today")
check(rotDataset.contains("Do not suggest today") && rotDataset.contains("mat-mobility, squats-10, standing-block, walking-pad"),
      "and what is held back", rotDataset)
check(rotDataset.contains("| today 2x") && rotDataset.contains("| not in 14 days"),
      "and when each exercise was last done")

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
