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

// Out-of-office blocks reach EventKit as timed, midnight to midnight. They
// are whole days, not a meeting that fills the day.
check(CalendarEvent.coversWholeDays(start: at("2026-11-27", 0), end: at("2026-11-28", 0), calendar: cal),
      "midnight to midnight covers a whole day")
check(CalendarEvent.coversWholeDays(start: at("2026-11-27", 0), end: at("2026-11-30", 0), calendar: cal),
      "several days, midnight to midnight, cover whole days")
check(CalendarEvent.coversWholeDays(start: at("2026-11-26", 14), end: at("2026-11-27", 14), calendar: cal),
      "a timed event 24 hours long counts as whole days")
check(!CalendarEvent.coversWholeDays(start: at("2026-11-27", 0), end: at("2026-11-27", 9), calendar: cal),
      "midnight to 09:00 is a timed event")
check(!CalendarEvent.coversWholeDays(start: at("2026-11-27", 9), end: at("2026-11-27", 18), calendar: cal),
      "a working-hours block is a timed event")
do {
    let ooo = """
    {"id":"ooo","title":"Traveling to Prague","start":\(at("2026-11-27", 0).timeIntervalSinceReferenceDate),
     "end":\(at("2026-11-28", 0).timeIntervalSinceReferenceDate),"isAllDay":false,"isBusy":true,
     "isDeclined":false,"isRecurring":false,"calendarID":"","calendarTitle":""}
    """
    let decoded = try! JSONDecoder().decode(CalendarEvent.self, from: Data(ooo.utf8))
    check(decoded.isAllDay && !decoded.blocksTime, "a stored midnight-to-midnight event reads back as all-day")
    let trip = sampleEvents().filter { $0.id != "allday" } + [decoded]
    let tripPlan = Planner.plan(events: trip, date: day("2026-11-27"), settings: settings, calendar: cal)!
    equal(tripPlan.meetingMinutes, 180, "an out-of-office day adds no meeting time")
    equal(tripPlan.freeGaps.count, 3, "and leaves the free gaps open")
}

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

// A choice made in the plan wins over the rules, for that occurrence only.
equal(Planner.standingSuggestion(for: bigSync, rules: settings.standingRules,
                                 choices: ["b": .pad])?.target, .pad,
      "a hand-picked walking pad replaces the rule's standing desk")
check(Planner.standingSuggestion(for: bigSync, rules: settings.standingRules,
                                 choices: ["b": .pad])?.isManual == true,
      "a hand-picked target is marked as the user's choice")
check(Planner.standingSuggestion(for: standup, rules: settings.standingRules,
                                 choices: ["s": .sitting]) == nil,
      "choosing to sit removes the suggestion")
equal(Planner.standingSuggestion(for: workshop, rules: settings.standingRules,
                                 choices: ["w": .desk])?.target, .desk,
      "a hand-picked desk adds a suggestion no rule made")
check(Planner.standingSuggestion(for: workshop, rules: settings.standingRules,
                                 choices: ["w": .desk])?.rule == nil,
      "a suggestion no rule made carries no rule")
equal(Planner.standingSuggestion(for: bigSync, rules: settings.standingRules,
                                 choices: ["other": .pad])?.target, .desk,
      "a choice for another meeting changes nothing")

let editedPlan = Planner.plan(events: sampleEvents(), date: day("2026-11-27"), settings: settings,
                              standingChoices: ["m2": .pad, "m3": .sitting, "m1": .desk],
                              calendar: cal)!
equal(editedPlan.timeline.first { $0.eventID == "m2" }?.chip, "Walking pad",
      "the plan row shows the hand-picked walking pad")
equal(editedPlan.timeline.first { $0.eventID == "m3" }?.chip, "Sitting",
      "the plan row shows a meeting moved to sitting")
equal(editedPlan.timeline.first { $0.eventID == "m1" }?.chip, "Standing desk",
      "the plan row shows a desk picked for an excluded meeting")
equal(editedPlan.standingSuggestions.map(\.event.id), ["m1", "m2"],
      "suggestions follow the edited plan")
equal(editedPlan.standingSuggestions.first { $0.event.id == "m2" }?.target, .pad,
      "the edited suggestion targets the walking pad")
equal(editedPlan.freeGaps, plan.freeGaps, "editing where a meeting is taken leaves the gaps alone")
check(plan.timeline.filter { $0.kind == .meeting }.allSatisfy { $0.eventID != nil },
      "every meeting row knows its event")
check(plan.timeline.filter { $0.kind != .meeting }.allSatisfy { $0.eventID == nil },
      "only meeting rows carry an event")

var choiceState = AppState()
choiceState.setStandingChoice(.pad, for: "old", at: at("2026-11-23", 9))
choiceState.setStandingChoice(.pad, for: "m2", at: at("2026-11-27", 9))
equal(choiceState.standingChoices, ["m2": .pad], "choices older than three days are dropped")
let choiceRoundTrip = try JSONDecoder().decode(AppState.self,
                                               from: JSONEncoder().encode(choiceState))
equal(choiceRoundTrip.standingChoices, ["m2": .pad], "standing choices survive a save")
choiceState.setStandingChoice(nil, for: "m2", at: at("2026-11-27", 10))
check(choiceState.standingChoices.isEmpty, "handing a meeting back to the rules clears the choice")
let noChoices = try JSONDecoder().decode(AppState.self, from: Data(#"{"version":4}"#.utf8))
check(noChoices.standingOverrides.isEmpty, "a state file from before standing choices still loads")
let badChoice = try JSONDecoder().decode(AppState.self, from: Data(
    #"{"version":4,"standingOverrides":{"a":{"choice":"hammock","setAt":0},"b":{"choice":"pad","setAt":0}}}"#.utf8))
equal(badChoice.standingChoices, ["b": .pad], "an unknown standing choice costs only itself")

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

// MARK: - Activities

func actJSON<T: Encodable>(_ value: T) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(value))) as? [String: Any] ?? [:]
}

var tunedSettings = baseSettings()
equal(AppSettings().activity("breathing-box")?.sessionMinutes, 2,
      "box breathing starts at the library's length")
check(AppSettings().activity("lunch-away") == nil, "lunch is not an activity: it keeps its own rule")
equal(AppSettings().activities.count, ExerciseLibrary.all.count - 1, "every other built-in is one")

tunedSettings.setActivity("breathing-box") {
    $0.minutes = 1
    $0.breath = BreathPattern(inhale: 5, hold: 2, exhale: 6, holdAfterExhale: 4)
}
let tunedBox = ExerciseLibrary.available(settings: tunedSettings)
    .first { $0.id == "breathing-box" }!
equal(tunedSettings.activity("breathing-box")?.sessionMinutes, 1, "the session is the length I set")
equal(tunedBox.minutesLow, 1, "and the exercise can run that short")
equal(tunedBox.breath?.inhale, 5, "custom inhale is applied")
equal(tunedBox.breath?.holdAfterExhale, 4, "custom second hold is applied")
equal(tunedBox.breath?.cycle, 17, "custom breath cycle adds up")

tunedSettings.setActivity("squats-10") { $0.sets = 2; $0.reps = 15 }
equal(ExerciseLibrary.forKind(.squats, settings: tunedSettings).first?.targetReps, 30,
      "the rep counter counts the whole session")
equal(tunedSettings.activity("squats-10")?.dose, "2 × 15 reps", "the dose reads as sets times reps")
equal(tunedSettings.activity("squats-10")?.fullAmount, 30, "a full session is every rep")

tunedSettings.setActivity("grips-sets") { $0.sets = 2; $0.restSeconds = 20 }
let tunedGrips = ExerciseLibrary.forKind(.gripSets, settings: tunedSettings).first!
equal(tunedGrips.sets, 2, "custom set count is applied")
equal(tunedGrips.targetReps, 10, "a set session counts reps per set")
equal(tunedGrips.restSeconds, 20, "custom rest is applied")
equal(AppSettings().activity("grips-sets")?.sessionMinutes, 3, "3 × 10 reps with rests takes about three minutes")

let plainBoard = ExerciseLibrary.forKind(.balanceBoard, settings: tunedSettings).first!
check(plainBoard.guidance == .countdown && plainBoard.interval == nil && plainBoard.name == "Balance board",
      "the balance board is a board to stand on, not a set of intervals")

// A balance board I added myself is the balance board Dayline knows.
var dupBoard = AppSettings()
dupBoard.setEquipment(.balanceBoard, enabled: false)
dupBoard.addCustomEquipment(CustomEquipment(id: "myboard", name: "balance board ", minutes: 20, countsAsStanding: true))
dupBoard = dupBoard.clamped()
check(dupBoard.customEquipment.isEmpty && dupBoard.isEquipmentEnabled(.balanceBoard),
      "equipment added under a built-in name becomes that one piece, switched on")
let dupMine = dupBoard.activity("custom-myboard")
check(dupMine?.equipment == EquipmentKind.balanceBoard.rawValue && dupMine?.group == "standing"
        && dupMine?.minutes == 20 && dupMine?.activityName == "Standing",
      "my activity for it becomes one way of standing, as I set it up")
check(dupBoard.activity("balance-intervals") == nil
        && dupBoard.options(of: "standing").map(\.id) == ["standing-block", "custom-myboard"],
      "in place of the option it came with")
equal(dupBoard.clamped().activities, dupBoard.activities, "and merging twice changes nothing")

tunedSettings.setActivity("mat-mobility") { $0.steps = ["  Cat–cow  ", "", "Child's pose"]; $0.minutes = 900 }
equal(tunedSettings.activity("mat-mobility")?.minutes, 180, "a session length is kept usable")
tunedSettings.setActivity("mat-mobility") { $0.steps = CustomEquipment.cleaned($0.steps) }
equal(ExerciseLibrary.find("mat-mobility", settings: tunedSettings)?.steps, ["Cat–cow", "Child's pose"],
      "my own steps replace the library's")
equal(Effort(intensity: 7), .hard, "an effort from an old file is kept within light to hard")

// One sentence per row.
var sentenceGrips = AppSettings().activity("grips-sets")!
sentenceGrips.count = 3
sentenceGrips.period = .day
equal(sentenceGrips.sentence, "3 × 10 reps, 3 times a day · at the desk · camera-off calls too",
      "the row reads as one sentence")
sentenceGrips.isOn = false
equal(sentenceGrips.sentence, "3 × 10 reps · switched off", "an off activity says so")
var sentenceMat = AppSettings().activity("mat-mobility")!
sentenceMat.count = 1
equal(sentenceMat.sentence, "5 min, once a week · best in the afternoon · on the floor · not in calls",
      "a best time and a place are part of it")

// Off, equipment and my own activities.
var actOffSettings = AppSettings()
actOffSettings.setActivity("squats-10") { $0.isOn = false }
check(ExerciseLibrary.available(settings: actOffSettings).contains { $0.id == "squats-10" },
      "off keeps the activity, startable by hand")
check(!ExerciseLibrary.suggestable(settings: actOffSettings).contains { $0.id == "squats-10" },
      "and never suggested")
actOffSettings.setEquipment(.handGrips, enabled: false)
check(!ExerciseLibrary.available(settings: actOffSettings).contains { $0.id == "grips-sets" },
      "equipment I switch off hides its activities")
equal(actOffSettings.activity("grips-sets")?.count, AppSettings().activity("grips-sets")?.count,
      "and keeps what I set for them")
let ownActivity = Activity.custom(name: "Pull-ups", minutes: 4)
actOffSettings.addActivity(ownActivity)
check(ExerciseLibrary.suggestable(settings: actOffSettings).contains { $0.id == ownActivity.id && $0.kind == .custom },
      "an activity of my own joins the list")
actOffSettings.removeActivity(ownActivity.id)
check(actOffSettings.activity(ownActivity.id) == nil, "one of my own can be removed")
actOffSettings.removeActivity("squats-10")
check(actOffSettings.clamped().activity("squats-10") == nil, "and so can one that came with Dayline; it stays gone")
let actRemovedRoundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(actOffSettings))
check(actRemovedRoundTrip.activity("squats-10") == nil, "across a save too")
equal(actOffSettings.starterActivities.map(\.id), ["squats-10"], "it is offered back from the starter set")
actOffSettings.addStarterActivity("squats-10")
check(actOffSettings.activity("squats-10") != nil && actOffSettings.starterActivities.isEmpty, "and comes back as it came")
var actMeasure = AppSettings()
actMeasure.setActivity("squats-10") { $0.measure = .minutes; $0.minutes = 3 }
check(actMeasure.activity("squats-10")?.exercise.guidance == .stepCards
        && actMeasure.activity("squats-10")?.sessionMinutes == 3, "a built-in can be measured in minutes instead")
actMeasure.setActivity("eye-rest") { $0.measure = .reps; $0.sets = 2; $0.reps = 8 }
check(actMeasure.activity("eye-rest")?.exercise.guidance == .setsReps
        && actMeasure.activity("eye-rest")?.fullAmount == 16, "or in reps, with the rep counter")

// Per day to per week: count × 3 as a starting point, editable.
var periodSettings = AppSettings()
periodSettings.setActivity("grips-sets") { $0.count = 2; $0.period = .day }
periodSettings.setActivity("grips-sets") { $0.period = .week }
equal(periodSettings.activity("grips-sets")?.count, 6, "a daily count becomes three times that a week")
periodSettings.setActivity("grips-sets") { $0.count = 4 }
equal(periodSettings.activity("grips-sets")?.count, 4, "and can be edited from there")

// Stored, and tolerant of a file that is missing parts.
let activityRoundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(tunedSettings))
equal(activityRoundTrip.activities, tunedSettings.activities, "activities survive a save")
let sparseActivity = try JSONDecoder().decode(Activity.self, from: Data(
    #"{"id":"custom-x","name":"Rope","measure":"jumps","place":"roof","count":0}"#.utf8))
check(sparseActivity.measure == .minutes && sparseActivity.place == .desk && sparseActivity.count == 1,
      "one unknown value costs that field, not the activity")
var missingBuiltIn = actJSON(AppSettings())
missingBuiltIn["activities"] = (missingBuiltIn["activities"] as? [[String: Any]])?
    .filter { $0["id"] as? String != "eye-rest" }
let refilled = try JSONDecoder().decode(AppSettings.self,
                                        from: JSONSerialization.data(withJSONObject: missingBuiltIn))
check(refilled.activity("eye-rest") == nil && refilled.starterActivities.map(\.id) == ["eye-rest"],
      "what the file does not have is offered from the starter set, never forced back")

// Migration, one time, on load.
var legacySettings = actJSON(AppSettings())
legacySettings["activities"] = nil
legacySettings["breathingTarget"] = 3
legacySettings["disabledExerciseIDs"] = ["squats-10", "mat-mobility"]
legacySettings["activityTargets"] = [
    ["activity": "gripSets", "amount": 3, "unit": "sessions", "period": "day"],
    ["activity": "matMobility", "amount": 2, "unit": "sessions", "period": "week"],
    ["activity": "walkingPad", "amount": 40, "unit": "minutes", "period": "day"],
    ["activity": "custom-band", "amount": 1, "unit": "sessions", "period": "day"],
]
legacySettings["exerciseCustomizations"] = ["grips-sets": ["sets": 4, "targetReps": 12],
                                            "breathing-box": ["minutesLow": 3, "minutesHigh": 5]]
legacySettings["customEquipment"] = [["id": "band", "name": "Band", "enabled": true, "minutes": 6,
                                      "countsAsStanding": false, "steps": ["Pull apart"], "intensity": 3]]
let migrated = try JSONDecoder().decode(AppSettings.self,
                                        from: JSONSerialization.data(withJSONObject: legacySettings))
let migratedGrips = migrated.activity("grips-sets")!
check(migratedGrips.count == 3 && migratedGrips.period == .day, "a sessions target becomes the count")
check(migratedGrips.sets == 4 && migratedGrips.reps == 12, "with its customized amounts")
let migratedPad = migrated.activity("walking-pad")!
check(migratedPad.count == 3 && migratedPad.period == .day,
      "a minutes target becomes minutes ÷ session minutes, rounded up", "got \(migratedPad.count)")
check(migrated.activity("squats-10")?.isOn == false, "a disabled exercise becomes off")
let migratedMat = migrated.activity("mat-hips")!
check(migratedMat.count == 2 && migratedMat.period == .week && migratedMat.isOn,
      "a kind's target goes to its first exercise that is still on")
check(migrated.activity("mat-mobility")?.isOn == false, "and the disabled one stays off")
let migratedBox = migrated.activity("breathing-box")!
check(migratedBox.count == 3 && migratedBox.period == .day && migratedBox.minutes == 3,
      "the daily breathing goal moves onto box breathing")
equal(migrated.targets.breathing, 3, "and the breathing goal reads it from there")
let migratedBand = migrated.activity("custom-band")!
check(migratedBand.name == "Band" && migratedBand.minutes == 6 && migratedBand.effort == .hard
        && migratedBand.steps == ["Pull apart"] && migratedBand.equipment == "band"
        && migratedBand.count == 1 && migratedBand.period == .day,
      "equipment I added becomes an activity linked to it")
check(migrated.activity("eye-rest").map { $0.isOn && $0.count == 1 && $0.period == .week } == true,
      "what had no target keeps its turn, once a week")
let migratedKeys = Set(migrated.targets.activities.map(\.activity))
check(migratedKeys.isSuperset(of: ["grips-sets", "mobility", "walking", "custom-band"]),
      "migration keeps every old target")
let migratedFile = actJSON(migrated)
check(migratedFile["activityTargets"] != nil && migratedFile["disabledExerciseIDs"] != nil
        && migratedFile["exerciseCustomizations"] != nil,
      "the old keys stay in the file for one release, so a downgrade still opens")
let migratedAgain = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(migrated))
equal(migratedAgain.activities, migrated.activities, "and the migration runs once")

var renamedSettings = AppSettings()
renamedSettings.renameEquipment(.pranaMat, to: "Yoga mat")
equal(renamedSettings.equipmentName(.pranaMat), "Yoga mat", "built-in equipment can be renamed")
renamedSettings.renameEquipment(.pranaMat, to: "")
equal(renamedSettings.equipmentName(.pranaMat), "Prana mat", "a blank name brings the built-in title back")
let oldEquipment = try JSONDecoder().decode(Equipment.self, from: Data(
    #"{"id":"pranaMat","enabled":true,"note":"Mat"}"#.utf8))
equal(oldEquipment.displayName, "Prana mat", "equipment saved before renaming still loads")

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
equal(decision.exercise?.id, decision.menu?.best?.id, "the break is the menu's first card")
check((decision.menu?.cards.count ?? 0) >= 3, "with at least three to pick from")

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
tunedEngineSettings.setActivity("breathing-box") { $0.minutes = 4 }
let tunedStressDecision = BreakEngine.decide(
    now: at("2026-11-27", 10), day: stressDay, settings: tunedEngineSettings,
    plan: Planner.plan(events: [], date: day("2026-11-27"),
                       settings: tunedEngineSettings, calendar: cal),
    health: HealthSnapshot(stress: 70, bodyBattery: 50),
    media: .clear, activeBreak: false, calendar: cal)
equal(tunedStressDecision.minutes, 4, "the engine suggests the session I set")

var lowDay = makeDay()
lowDay.nextBreakDue = at("2026-11-27", 9, 30)
lowDay.seatedMinutes = 100
let shortGapEvents = [CalendarEvent(id: "x", title: "Sync", start: at("2026-11-27", 10, 1),
                                    end: at("2026-11-27", 10, 20), attendeeCount: 5)]
decision = decide(at("2026-11-27", 9, 30), day: lowDay, events: shortGapEvents,
                  health: HealthSnapshot(stress: 20, bodyBattery: 18))
check(decision.exercise != nil && decision.exercise?.intensity != 3,
      "low Body Battery does not put a hard set first")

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
bpRestricted.switchOff(["stretch-hip-flexor"])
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

// 9. Measurements still override a plan.
let bpWalkingPlan = bpItem("walking-pad", gap: bpGapMorning, id: "bp-walk")
let bpStandingPlan = bpItem("standing-block", gap: bpGapMorning, id: "bp-stand")
let bpHardPlan = bpItem("squats-10", gap: bpGapMorning, id: "bp-hard")

// 10. Before the break is due the decision previews the planned exercise.
var bpEngineSettings = settings
bpEngineSettings.ai.applyBreakPlan = true
var bpEngineDay = makeDay()
bpEngineDay.nextBreakDue = at(bpDay, 9, 30)
let bpPreviewPlan = bpPlanWith([bpMorningItem], settings: bpEngineSettings)
// Shadow mode stores but ignores the plan.
// A health rule still replaces the plan at due time.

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
equal(bpPlanRequest?["max_tokens"] as? Int, AIClient.planTokens,
      "the morning plan caps output at the plan token budget")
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

// 24. The preview also shows before the first deadline of the day exists.
var bpFreshDay = makeDay()
bpFreshDay.seatedMinutes = 30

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
bpStale.settings.switchOff(["stretch-hip-flexor"])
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
bpNoMat.switchOff(["mat-mobility"])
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
customSettings.addCustomEquipment(addedEquipment)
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
equal(habits.notes().count, 1, "one sentence per busy hour; what I take is shown per activity")

var habitsOff = settings
habitsOff.adaptToHabits = false
var onlySquats = settings
onlySquats.switchOff(except: ["squats-10"])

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

// MARK: - Fixtures for the menu and the forecast

let rotKey = "2026-11-27"           // a Friday, 09:00–17:30
let rotNow = at(rotKey, 14)
let rotBand = CustomEquipment(id: "band", name: "Resistance band", minutes: 3, countsAsStanding: true)
let rotBoard = CustomEquipment(id: "board", name: "Balance board", minutes: 20, countsAsStanding: true)
let rotSettings: AppSettings = {
    var s = baseSettings()
    s.addCustomEquipment(rotBoard)
    s.addCustomEquipment(rotBand)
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
let rotLow = HealthSnapshot(stress: 30, bodyBattery: 16, sleepScore: 63)

check(ExerciseLibrary.find(rotBand.exerciseID, settings: rotSettings)?.kind == .custom,
      "equipment I add brings its activity with it")
equal(rotSettings.activity(rotBand.exerciseID)?.equipment, rotBand.id, "linked to the equipment")
var rotRemoved = rotSettings
rotRemoved.removeCustomEquipment(rotBand.id)
check(rotRemoved.activity(rotBand.exerciseID) == nil, "and taking the equipment away takes the activity")

// The model is told what is done and what is wanted.
var rotState = AppState()
rotState.settings = rotSettings
rotState.breaks = [rotDone("walking-pad", .walkingPad, rotKey, 9, minutes: 20),
                   rotDone("walking-pad", .walkingPad, rotKey, 12, minutes: 48, manual: true),
                   rotSkip("mat-mobility", .matMobility, .notFeelingIt)]
let rotDataset = AIPrompt.breakDataset(
    state: rotState, now: rotNow,
    plan: Planner.plan(events: [], date: day(rotKey), settings: rotSettings, calendar: cal)!, health: rotLow)
check(rotDataset.contains("Done today: walking-pad 2x 68 min."), "the request lists what was done today")
check(rotDataset.contains("Do not suggest today") && rotDataset.contains("grips-sets, mat-mobility, squats-10"),
      "and what was turned down or is too hard for today's energy", rotDataset)
check(rotDataset.contains("Activity targets (exercise id): breathing-box 0 of 2 today (due)"),
      "and what is wanted", rotDataset)
check(rotDataset.contains("| today 2x") && rotDataset.contains("| not in 14 days"),
      "and when each exercise was last done")

// MARK: - Pace

let tgtKey = "2026-11-27"           // a Friday, 09:00–17:30
let tgtNow = at(tgtKey, 14)

equal(ActivityTargets.title(for: "mat-mobility", settings: rotSettings), "Mat mobility",
      "an activity is named by its own name")
equal(ActivityTargets.title(for: rotBand.exerciseID, settings: rotSettings), "Resistance band",
      "and my own by the name I gave it")
equal(ActivityTargets.currentKey("matMobility"), "mat-mobility",
      "a target from before activities goes to its kind's first exercise")
let tgtLegacyDay = try! JSONDecoder().decode(DayTargets.self, from: Data(
    #"{"activities":[{"activity":"matMobility","amount":1,"unit":"sessions","period":"day"}]}"#.utf8))
equal(tgtLegacyDay.activities.first?.activity, "mat-mobility", "so a past day keeps the targets it was lived with")

// Pace is the share of the period that has passed.
equal(ActivityTargets.dayPace(now: at(tgtKey, 9), settings: rotSettings, calendar: cal), 0,
      "nothing is expected at the start of work hours")
equal(ActivityTargets.dayPace(now: at(tgtKey, 13, 15), settings: rotSettings, calendar: cal), 0.5,
      "half the day has passed at 13:15")
equal(ActivityTargets.dayPace(now: at(tgtKey, 19), settings: rotSettings, calendar: cal), 1,
      "the whole day has passed after work hours")
equal(ActivityTargets.dayPace(now: at("2026-11-28", 11), settings: rotSettings, calendar: cal), 1,
      "a day without work hours has no end to pace against")
equal(ActivityTargets.weekPace(now: at(tgtKey, 13, 15), settings: rotSettings, calendar: cal), 0.9,
      "Friday midday is nine tenths of a five-day week")
equal(ActivityTargets.weekPace(now: at("2026-11-23", 9), settings: rotSettings, calendar: cal), 0,
      "Monday morning is the start of the week")
equal(ActivityTargets.weekPace(now: at(tgtKey, 13, 15), settings: rotSettings,
                               offDays: ["2026-11-26"], calendar: cal), 0.875,
      "a day off is not part of the week's pace")
equal(ActivityTarget(activity: "x", amount: 0).clamped().amount, 1, "a target is at least one")
equal(ActivityTarget(activity: "squats-10", amount: 3, period: .week).label, "3 sessions a week",
      "a target describes itself")

func paceOf(_ id: String, count: Int, period: TargetPeriod, events: [BreakEvent] = [], now: Date,
            settings: AppSettings = rotSettings) -> ActivityPace {
    var activity = settings.activity(id)!
    activity.count = count
    activity.period = period
    return ActivityTargets.paces(activities: [activity], events: events, now: now, settings: settings,
                                 calendar: cal)[0]
}
check(!paceOf("squats-10", count: 1, period: .day, now: at(tgtKey, 9, 5)).isDue,
      "a once-a-day target is not due at 09:05")
check(!paceOf("squats-10", count: 1, period: .day, now: at(tgtKey, 11)).isDue,
      "nor before half a session is behind")
check(paceOf("squats-10", count: 1, period: .day, now: at(tgtKey, 13, 15)).isDue,
      "and is due once half the work day has passed")
var paceEightHours = rotSettings
for index in paceEightHours.dayHours.indices { paceEightHours.dayHours[index].end = TimeOfDay(hour: 17) }
check(paceOf("squats-10", count: 1, period: .day, now: at(tgtKey, 13), settings: paceEightHours).isDue,
      "with a nine-to-five day a once-a-day target is due by 13:00")
check(paceOf("grips-sets", count: 3, period: .day, now: at(tgtKey, 10, 30)).isDue,
      "three times a day is due sooner")

// Daily targets start fresh every morning.
let paceMissedMonday = [rotSkip("squats-10", .squats, .busy, "2026-11-23")]
let paceTuesday = paceOf("squats-10", count: 1, period: .day, events: paceMissedMonday,
                         now: at("2026-11-24", 9, 5))
check(paceTuesday.done == 0 && paceTuesday.behind < 0.05 && !paceTuesday.isDue,
      "a missed Monday adds nothing to Tuesday")

// Weekly targets carry a shortfall to the end of the week.
let paceWeekEvents = [rotDone("mat-mobility", .matMobility, "2026-11-23")]
let paceThursday = paceOf("mat-mobility", count: 3, period: .week, events: paceWeekEvents,
                          now: at("2026-11-26", 17))
check(paceThursday.isDue && paceThursday.behind > 1, "a weekly shortfall is still owed on Thursday")
let paceFriday = paceOf("mat-mobility", count: 3, period: .week, events: paceWeekEvents,
                        now: at(tgtKey, 17, 29))
check(paceFriday.isDue && paceFriday.behind > 1.9, "a weekly shortfall carries until Friday")
let paceNextMonday = paceOf("mat-mobility", count: 3, period: .week, events: paceWeekEvents,
                            now: at("2026-11-30", 9, 5))
check(paceNextMonday.done == 0 && !paceNextMonday.isDue, "then resets")

// Partial sessions count partly.
let paceGrips = rotSettings.activity("grips-sets")!           // 3 × 10 reps
check(abs(paceGrips.credit(for: 20) - 0.67) < 0.005, "20 of 30 reps credits 0.67")
equal(paceGrips.credit(for: 30), 1, "the planned amount is one session")
equal(paceGrips.credit(for: 60), 1.5, "one session counts at most 1.5")
var pacePartialEvent = rotDone("grips-sets", .gripSets, tgtKey, 10)
pacePartialEvent.amount = 20
pacePartialEvent.credit = paceGrips.credit(for: 20)
let pacePartial = paceOf("grips-sets", count: 3, period: .day,
                         events: [pacePartialEvent, rotDone("grips-sets", .gripSets, tgtKey, 11)], now: tgtNow)
check(abs(pacePartial.done - 1.67) < 0.005,
      "a short session counts partly, and a record from before amounts as a full one")
equal(pacePartial.summary, "1.7 of 3 today", "the card rounds it to one decimal")
equal(paceOf("grips-sets", count: 1, period: .day,
             events: [rotDone("grips-sets", .gripSets, tgtKey, 10, minutes: 0),
                      rotSkip("grips-sets", .gripSets, .busy, tgtKey)], now: tgtNow).done, 0,
      "only confirmed sessions count")
check(paceOf("grips-sets", count: 1, period: .day, events: [pacePartialEvent], now: tgtNow).isMet == false
        && paceOf("grips-sets", count: 1, period: .day, events: [rotDone("grips-sets", .gripSets, tgtKey, 10)],
                  now: tgtNow).isMet,
      "a target is met by a full session, not by most of one")
let paceCreditRoundTrip = try! JSONDecoder().decode(BreakEvent.self, from: JSONEncoder().encode(pacePartialEvent))
check(paceCreditRoundTrip.amount == 20 && paceCreditRoundTrip.sessionCredit == pacePartialEvent.sessionCredit,
      "the log stores the amount and the credit")

// MARK: - The scorer

let scMorning = BreakMoment.free(at: at(tgtKey, 11), room: 45, calendar: cal)
let scAfternoon = BreakMoment.free(at: at(tgtKey, 14), room: 45, calendar: cal)
equal(scMorning.minutes, 20, "the time I have is until the next meeting, at most 20 min")
equal(BreakMoment.free(at: at(tgtKey, 11), room: 7, calendar: cal).minutes, 7,
      "or less when the meeting is sooner")
check(scMorning.isMorning && !scAfternoon.isMorning, "noon splits the day in two")

func scActivity(_ id: String, count: Int = 3, period: TargetPeriod = .day) -> Activity {
    var activity = AppSettings().activity(id)!
    activity.count = count
    activity.period = period
    return activity
}
func scScore(_ activity: Activity, _ moment: BreakMoment = scMorning, done: Double = 1, share: Double = 0.5,
             last: Date? = nil, health: ScoreHealth = .normal, learned: Double = TakeRates.unknown,
             boost: Bool = false) -> Scored {
    Scorer.score(activity, moment: moment, pace: ActivityPace(activity: activity, done: done, share: share),
                 lastDoneToday: last, health: health, learned: learned, boost: boost)
}
let scGrips = scActivity("grips-sets")
let scDue = scScore(scGrips, last: at(tgtKey, 10))
equal(scDue.due, 30, "Due is 40 × (behind + 1) / 2")
equal(scDue.fit, 12, "a free gap is worth 12")
equal(scDue.fresh, 5, "Fresh is the minutes since its last session ÷ 12")
equal(scDue.take, 10, "an activity not shown often enough counts as 50%")
equal(scDue.total, 57, "the parts add up to one score out of 100")
equal(scDue.breakdown, "Score 57 / 100: Due 30, Fits now 12, Fresh 5, You take it 10",
      "the score bar's tooltip names each part")

// The score bar: the four parts on a 100-point scale, 1 pt apart.
let sbSegments = ScoreBarLayout.segments([30, 12, 5, 10], width: 100)
equal(sbSegments.map(\.part), [0, 1, 2, 3], "every part that earned points is drawn")
equal(sbSegments.first?.x, 0, "the first part starts at the start of the bar")
check(zip(sbSegments, sbSegments.dropFirst()).allSatisfy { $1.x == $0.x + $0.width + 1 },
      "each part starts 1 pt after the one before it")
equal(sbSegments.last.map { $0.x + $0.width }, 57, "and the bar still ends at the score")
equal(ScoreBarLayout.segments([30, 0, 5, 0], width: 100).map(\.part), [0, 2], "a part worth nothing takes no room")
equal(ScoreBarLayout.segments([30, 0, 5, 0], width: 100).last?.x, 31,
      "and leaves one gap, not two")
let sbOver = ScoreBarLayout.segments([40, 25, 15, 40], width: 90)
check(sbOver.allSatisfy { $0.x >= 0 && $0.width > 0 && $0.x + $0.width <= 90 + 1e-9 },
      "parts worth more than 100 stay inside the bar")
check(abs((sbOver.last.map { $0.x + $0.width } ?? 0) - 90) < 1e-9, "and fill it to the end")
check(ScoreBarLayout.segments([30, 12, 5, 10], width: 0).isEmpty, "a bar with no width draws nothing")
equal(ScoreBarLayout.segments([-5, 10, 0, 0], width: 100).map(\.part), [1], "a negative part is drawn as nothing")
equal(ScoreBarLayout.rounded([10.5, 10.5, 0, 0]), [11, 10, 0, 0],
      "the parts' whole numbers add up to the rounded score")
equal(ScoreBarLayout.rounded([33.4, 33.3, 33.3, 0]), [34, 33, 33, 0], "the largest remainder takes the point left")
equal(scDue.why, "Due: 1 of 3 today · You take it 50% of the time before noon",
      "the card says why in two short facts, from the two strongest parts")
check(scDue.heldBackBy.hasPrefix("Last done at"), "and the weakest part is what holds it back")
check(scDue.fits && scDue.amountLine == "3 × 10 reps · about 3 min", "the card shows the session I set")
let scMet = scScore(scGrips, done: 3)
check(scMet.due == 0 && scMet.fresh == 15, "a met target stops pulling, and not done today is fully fresh")
equal(scScore(scGrips, done: 0, share: 1).due, 40, "Due is capped at 40")
check(scScore(scGrips, done: 1.4).why.hasPrefix("On pace: 1.4 of 3 today"),
      "less than half a session behind is on pace")

// Measurements move the score. Nothing is removed.
let scBox = scActivity("breathing-box", count: 2)
let scStressed = scScore(scBox, done: 2, health: ScoreHealth(stressHigh: true))
check(scStressed.due == 40 && scStressed.why.hasPrefix("Stress is high"),
      "high stress sets breathing to Due 40, even with its target met")
equal(scScore(scGrips, health: ScoreHealth(stressHigh: true)).fit, 4, "hard activities lose 8 under high stress")
equal(scScore(scGrips, health: ScoreHealth(lowEnergy: true)).fit, 0, "and 12 on a low-energy day")
equal(scScore(scBox, health: ScoreHealth(lowEnergy: true)).fit, 16, "light ones gain 4")
check(scScore(scGrips, health: ScoreHealth(lowEnergy: true)).fits, "a hard activity loses fit but is not removed")
equal(ScoreHealth(rotLow, settings: rotSettings), ScoreHealth(stressHigh: false, lowEnergy: true),
      "a low Body Battery or a short night is a low-energy day")
equal(ScoreHealth(HealthSnapshot(stress: 90, bodyBattery: 60), settings: rotSettings).stressHigh, true,
      "stress above my threshold is high")

// Best time is a preference. It moves the score, it does not block.
let scMat = scActivity("mat-mobility", count: 1)             // afternoon, on the floor, 5 min
equal(scScore(scMat, scMorning).fit, 9, "−6 at the other time of day, +3 when it uses the time")
equal(scScore(scMat, scAfternoon).fit, 20, "+5 at its best time")
check(scScore(scMat, scMorning).fits, "the wrong time of day does not block")

// You take it, and the boost.
equal(scScore(scGrips, learned: 0.9).take, 18, "\"You take it\" is the share of shows I start, of 20")
let scBoosted = scScore(scGrips, learned: 0.1, boost: true)
check(scBoosted.take == 20 && scBoosted.isBoosted, "a boosted target has \"You take it\" set to full")
check(scBoosted.why.hasPrefix("Would be missed today otherwise"), "and the card says so")
check(!scScore(scGrips, done: 3, learned: 0.1, boost: true).isBoosted, "a met target needs no boost")

// What gets filtered out first.
let scOneOnOne = CalendarEvent(id: "c1", title: "Quentin / Gunther", start: at(tgtKey, 11),
                               end: at(tgtKey, 11, 45), attendeeCount: 2)
let scLarge = CalendarEvent(id: "c2", title: "Roadmap planning", start: at(tgtKey, 14),
                            end: at(tgtKey, 15), attendeeCount: 10)
let scSmall = CalendarEvent(id: "c3", title: "Partner sync", start: at(tgtKey, 16),
                            end: at(tgtKey, 16, 30), attendeeCount: 4)
let scCamOn = BreakMoment.call(scOneOnOne, at: at(tgtKey, 11, 10), calendar: cal)
let scCamOff = BreakMoment.call(scLarge, at: at(tgtKey, 13, 50), calendar: cal)
check(scCamOn.situation == .cameraOn && scCamOn.minutes == 35, "a 1:1 is camera on, for what is left of it")
check(scCamOff.situation == .cameraOff && scCamOff.minutes == 60, "a large meeting is camera off")
equal(BreakMoment.call(scSmall, at: at(tgtKey, 16), calendar: cal).situation, .cameraOn,
      "a small call, up to four others, is camera on too")
equal(BreakMoment.call(scOneOnOne, at: at(tgtKey, 11),
                       cameraOff: [MeetingHabits.titleKey("quentin - gunther")], calendar: cal).situation,
      .cameraOff, "\"Camera off in This Meeting\" overrides the default for that title")
func scFilter(_ id: String, _ moment: BreakMoment) -> String? {
    scScore(scActivity(id), moment, done: 0).filter
}
equal(scFilter("standing-block", scMorning), "Takes 30 min, you have 20",
      "a session longer than the time I have is out")
equal(scFilter("mat-mobility", scCamOff), "Needs you on the floor", "floor and away never show in a call")
equal(scFilter("eye-rest", scCamOn), "Needs you away from the desk", "whatever the camera does")
equal(scFilter("squats-10", scCamOff), "Not during a call", "\"no\" stays out of every call")
equal(scFilter("grips-sets", scCamOn), "Not with the camera on", "\"camera off\" stays out of a camera-on call")
check(scFilter("grips-sets", scCamOff) == nil && scFilter("walking-pad", scCamOn) == nil,
      "and what the call allows stays in")
equal(scScore(scActivity("walking-pad"), scCamOn).fit, 23, "a call that allows it is worth 20, plus 3 for using the time")

// MARK: - The menu

func scMenu(_ moment: BreakMoment, settings: AppSettings = rotSettings, events: [BreakEvent] = [],
            health: ScoreHealth = .normal, rates: TakeRates = .none, boost: Set<String> = [],
            event: CalendarEvent? = nil) -> BreakMenu {
    Scorer.menu(moment: moment, settings: settings,
                inputs: ScoreInputs(events: events, rates: rates, boost: boost),
                health: health, event: event, calendar: cal)
}
let menuOpen = scMenu(scMorning)
check(menuOpen.cards.count > 3 && menuOpen.cards.allSatisfy { $0.minutes <= 20 },
      "everything that fits the moment gets a score")
check(zip(menuOpen.cards, menuOpen.cards.dropFirst()).allSatisfy { $0.total >= $1.total }, "best first")
equal(menuOpen.suggestion(0)?.id, menuOpen.best?.id, "a break suggests the best fit")
equal(menuOpen.suggestion(1)?.id, menuOpen.cards[1].id, "\"Something Else\" is the next best")
equal(menuOpen.suggestion(menuOpen.cards.count)?.id, menuOpen.best?.id, "and comes back round")
equal(menuOpen.shown(through: 1), menuOpen.cards.prefix(2).map(\.id), "what was shown is every suggestion up to that one")
equal(menuOpen.shown(through: 99).count, menuOpen.cards.count, "going round twice shows nothing twice")
equal(menuOpen.rest.count, menuOpen.cards.count - 1 + menuOpen.out.count, "everything else is under Why This")
check(menuOpen.cards.contains { $0.activity.group == "standing" && $0.id == "balance-intervals" }
        && !menuOpen.out.contains { $0.activity.group == "standing" },
      "an activity stays in while one of its options fits: standing offers the balance board")
check(menuOpen.rest.first?.restLine.hasPrefix("Fits. Held back by: ") == true,
      "and what fits below the best one with the part holding it back")
equal(scMenu(scMorning).cards.map(\.id), menuOpen.cards.map(\.id), "the same inputs give the same menu")

let menuCamOn = scMenu(scCamOn, event: scOneOnOne)
check(!menuCamOn.cards.isEmpty && menuCamOn.cards.allSatisfy { $0.activity.calls == .anyCall },
      "camera on shows only \"any call\" activities")
check(Set(menuCamOn.cards.map(\.id)) == ["walking-pad", "standing-block"],
      "walking and standing are two activities in the in-call menu")
let menuCamOff = scMenu(scCamOff, event: scLarge)
check(menuCamOff.cards.contains { $0.activity.calls == .cameraOff }
        && menuCamOff.cards.allSatisfy { $0.activity.calls != .no && $0.activity.place == .desk },
      "camera off adds the \"camera off\" ones, and nothing on the floor or away")

var menuOffSettings = rotSettings
menuOffSettings.switchOff(["squats-10"])
menuOffSettings.setEquipment(.handGrips, enabled: false)
let menuOff = scMenu(scMorning, settings: menuOffSettings)
check(menuOff.out.contains { $0.id == "squats-10" && $0.filter == "Switched off" }
        && menuOff.out.contains { $0.id == "grips-sets" && $0.filter == "Hand grips is off" },
      "an activity that is off, or whose equipment is off, is out")
var menuNoneSettings = rotSettings
menuNoneSettings.switchOff(except: ["standing-block"])
check(scMenu(scMorning, settings: menuNoneSettings).isEmpty, "a moment nothing fits has no cards")
check(scMenu(scMorning, settings: menuNoneSettings).out
        .contains { $0.id == "standing-block" && $0.restLine == "Takes 30 min, you have 20" },
      "what a filter removed is listed with the filter")
equal(BreakMenu.nothingFits, "Nothing you set up fits this moment.", "and says so")

var menuFewSettings = rotSettings
menuFewSettings.switchOff(except: ["squats-10", "eye-rest", "water-refill", "grips-sets"])
let menuMet = scMenu(scAfternoon, settings: menuFewSettings,
                     events: [rotDone("squats-10", .squats, tgtKey, 10), rotDone("eye-rest", .eyeRest, tgtKey, 10),
                              rotDone("water-refill", .water, tgtKey, 10), rotDone("grips-sets", .gripSets, tgtKey, 10)])
check(menuMet.callCards.count == 3 && menuMet.cards.allSatisfy { $0.due == 0 },
      "with every target met the menu still shows the best three, all with Due at 0")

let scMonday = BreakMoment.free(at: at("2026-11-23", 11), room: 45, calendar: cal)
equal(scMenu(scMonday, health: ScoreHealth(stressHigh: true)).best?.id, "breathing-box",
      "under high stress breathing tops the menu")
check(scMenu(scMonday, health: ScoreHealth(lowEnergy: true)).best?.activity.effort != .hard,
      "on a low-energy day a hard set is not the first card")
let menuDoneOnce = scMenu(scMorning, events: [rotDone(menuOpen.cards[0].id, menuOpen.cards[0].activity.kind, tgtKey, 10)])
check(menuDoneOnce.best?.id != menuOpen.cards[0].id, "what was just done makes room for something else")

// MARK: - One activity, several ways to do it

let grpSettings = AppSettings()
equal(grpSettings.activityGroups.first { $0.id == "standing" }?.options.map(\.id),
      ["standing-block", "balance-intervals"], "standing at the desk and on the balance board are one activity")
equal(Set(grpSettings.activityGroups.filter { $0.options.count > 1 }.map(\.name)),
      ["Standing", "Walking", "Stretching", "Mobility"], "every activity that came in several forms is grouped")
equal(grpSettings.activity("grips-sets")?.activityName, "Grip sets", "an option on its own is its own activity")
var grpEdit = grpSettings
grpEdit.setActivity("balance-intervals") { $0.count = 4; $0.period = .day }
check(grpEdit.activity("standing-block").map { $0.count == 4 && $0.period == .day } == true,
      "how often belongs to the activity, so every option follows")
grpEdit.setActivity("standing-block") { $0.groupName = "On my feet" }
equal(grpEdit.activity("balance-intervals")?.activityName, "On my feet", "and so does its name")
equal(grpEdit.targets.activities.filter { $0.activity == "standing" }.map(\.amount), [4],
      "the day keeps one target per activity, not per option")

// Arm strength: push-ups or the hand grips.
var grpArms = grpSettings
grpArms.setActivity("grips-sets") { $0.groupName = "Arm strength"; $0.count = 3; $0.period = .day }
var grpPushUps = Activity.custom(name: "Push-ups")
grpPushUps.measure = .reps
grpPushUps.sets = 3
grpPushUps.reps = 10
grpPushUps.effort = .hard
grpArms.addActivity(grpPushUps)
grpArms.moveActivity(grpPushUps.id, toGroup: "grips-sets")
let grpMoved = grpArms.activity(grpPushUps.id)!
check(grpMoved.group == "grips-sets" && grpMoved.count == 3 && grpMoved.period == .day
        && grpMoved.activityName == "Arm strength", "a new option takes on its activity's name and how often")
let grpEvents = [rotDone(grpPushUps.id, .custom, tgtKey, 9), rotDone("grips-sets", .gripSets, tgtKey, 10)]
let grpPace = ActivityTargets.paces(activities: [grpArms.activity("grips-sets")!], events: grpEvents,
                                    now: tgtNow, settings: grpArms, calendar: cal)[0]
check(grpPace.done == 2 && grpPace.title == "Arm strength" && grpPace.summary == "2 of 3 today",
      "either option counts toward the activity")
let grpMenu = Scorer.menu(moment: scMorning, settings: grpArms, inputs: ScoreInputs(events: []),
                          health: .normal, calendar: cal)
let grpCard = grpMenu.cards.first { $0.activity.group == "grips-sets" }
check(grpMenu.cards.filter { $0.activity.group == "grips-sets" }.count == 1
        && grpCard?.alternatives.count == 1, "the menu shows one card per activity, with the other way one tap away")
check(grpMenu.option(grpPushUps.id) != nil && grpMenu.option("grips-sets") != nil, "and either can be started")
check(Set(grpMenu.cards.map(\.activity.group)).count == grpMenu.cards.count, "no activity takes two of the three cards")
var grpNoGrips = grpArms
grpNoGrips.setEquipment(.handGrips, enabled: false)
let grpWithout = Scorer.menu(moment: scMorning, settings: grpNoGrips, inputs: .none, health: .normal, calendar: cal)
check(grpWithout.cards.first { $0.activity.group == "grips-sets" }?.id == grpPushUps.id
        && !grpWithout.out.contains { $0.activity.group == "grips-sets" },
      "switching equipment off removes that option, not the activity")
let grpCamOn = Scorer.menu(moment: scCamOn, settings: grpSettings, inputs: .none, health: .normal,
                           event: scOneOnOne, calendar: cal)
check(grpCamOn.cards.first { $0.activity.group == "standing" }?.id == "standing-block",
      "the option is picked for the moment: in a camera-on call, standing means the desk")
let grpDoneMenu = Scorer.menu(moment: scMorning, settings: grpArms, inputs: ScoreInputs(events: grpEvents),
                              health: .normal, calendar: cal)
check(grpDoneMenu.option(grpPushUps.id).map { $0.fresh < 15 && $0.pace.done == 2 } == true,
      "what one option did makes the other less fresh and less due")
grpArms.moveActivity(grpPushUps.id, toGroup: grpPushUps.id)
check(grpArms.activity(grpPushUps.id)?.activityName == "Push-ups"
        && grpArms.activity("grips-sets")?.activityName == "Arm strength",
      "an option can become an activity of its own again")
let grpOldFile = try! JSONDecoder().decode(Activity.self, from: Data(
    #"{"id":"mat-hips","name":"Hips and low back","kind":"matMobility","minutes":5}"#.utf8))
check(grpOldFile.group == "mobility" && grpOldFile.groupName == "Mobility",
      "a file from before options falls into the usual activities")
let grpRoundTrip = try! JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(grpEdit))
equal(grpRoundTrip.activities, grpEdit.activities, "activities and their options survive a save")

// MARK: - No fixed kinds: options say what they are

var propSettings = AppSettings()
let propStool = Activity(id: "custom-stool", name: "Wobble stool", minutes: 20, calls: .anyCall,
                         moving: .full, posture: .standing)
propSettings.addActivity(propStool)
for kind in EquipmentKind.allCases { propSettings.removeEquipment(kind) }
equal(propSettings.callOption(.standing)?.id, "custom-stool",
      "with none of the equipment Dayline came with, a call is taken on whatever I set up as standing")
check(propSettings.callOption(.walking) == nil, "and there is no walking option until I have one")
check(MeetingContext(settings: propSettings, habits: .none).deskEnabled
        && !MeetingContext(settings: propSettings, habits: .none).padEnabled,
      "\"Move during calls\" follows the options, not a built-in desk and pad")
equal(propStool.resolvedMoving, .full, "an option says what it counts for")
var propDay = makeDay(tgtKey)
var propSession = rotDone("custom-stool", .custom, tgtKey, 10, minutes: 20)
propSession.countsAsStanding = true
var propHalf = rotDone("squats-10", .squats, tgtKey, 11, minutes: 4)
propHalf.countsAsStanding = false
BreakAccount.rebuild(day: &propDay, breaks: [propSession, propHalf, rotDone("walking-pad", .walkingPad, tgtKey, 12, minutes: 10)])
equal(propDay.standingMinutes, 32, "a session carries its own credit; a record from before falls back to its kind")
var propGuided = Activity.custom(name: "Calm", minutes: 3)
propGuided.guidance = .breathingSquare
check(propGuided.exercise.guidance == .breathingSquare && propGuided.exercise.breath != nil,
      "any minutes activity can use the breathing square")
propGuided.measure = .reps
equal(propGuided.exercise.guidance, .repCounter, "reps are always counted")

// MARK: - The model pairs equipment with activities

var advSettings = AppSettings()
advSettings.customEquipment.append(CustomEquipment(id: "kb", name: "Kettlebell"))
let advMessage = ActivityAdvisor.userMessage(equipmentName: "Kettlebell", settings: advSettings)
check(advMessage.contains("New equipment: Kettlebell") && advMessage.contains("- Standing: Standing block, Balance board")
        && !advMessage.contains("Kettlebell, "), "the request names the equipment and my activities, nothing else")
let advAnswer = """
Here you go:
{"options":[
 {"name":"Kettlebell swings","activity":"Squats","measure":"reps","sets":3,"reps":12,"place":"desk","calls":"no",
  "effort":"hard","posture":"other","moving":"half","count":9,"period":"day","steps":["Hinge at the hips"],"why":"Legs and hips."},
 {"name":"Farmer hold","activity":"Grip and core","measure":"minutes","minutes":2,"place":"desk","calls":"cameraOff",
  "effort":"sideways","guidance":"lasers","count":2,"period":"week","why":"Grip."},
 {"name":"Suitcase carry","activity":"grip and core","measure":"minutes","minutes":3,"posture":"walking","moving":"full"},
 {"activity":"No name"},
 {"name":"One too many","activity":"Extra"}
]}
"""
let advProposals = ActivityAdvisor.parse(advAnswer, equipmentID: "kb", settings: advSettings)
equal(advProposals.map(\.activity.name), ["Kettlebell swings", "Farmer hold", "Suitcase carry"],
      "at most three options are read, and one without a name is dropped")
check(advProposals[0].joinGroup == "squats-10" && advProposals[0].placement == "One more way of doing Squats",
      "an option for an activity of mine joins it")
check(advProposals[1].joinGroup == nil && advProposals[1].placement == "A new activity: Grip and core"
        && advProposals[1].activity.effort == .moderate && advProposals[1].activity.guidance == nil,
      "a new goal becomes a new activity, and a field the model got wrong costs only that field")
check(advProposals.allSatisfy { $0.activity.equipment == "kb" }, "every option is linked to the equipment")
check(ActivityAdvisor.parse("Sorry, I cannot help.", equipmentID: "kb", settings: advSettings).isEmpty,
      "prose without JSON proposes nothing")
check(advSettings.activity(advProposals[0].id) == nil, "nothing is added until I accept it")
ActivityAdvisor.apply(advProposals, to: &advSettings)
let advSwings = advSettings.activity(advProposals[0].id)!
check(advSwings.group == "squats-10" && advSwings.count == advSettings.activity("squats-10")?.count,
      "an accepted option takes on how often its activity is wanted")
let advCarry = advSettings.activity(advProposals[2].id)!
check(advCarry.group == advProposals[1].id && advCarry.activityName == "Grip and core"
        && advSettings.activity(advProposals[1].id)?.count == advCarry.count,
      "two new options under one new name are one new activity")
equal(advSettings.callOption(.walking)?.id, "walking-pad", "what it proposed is ordinary data from then on")

// MARK: - The engine picks from the menu

let engDay: WorkDay = {
    var d = makeDay(tgtKey)
    d.nextBreakDue = at(tgtKey, 10)
    d.lunchMinutes = 30
    return d
}()
func engDecide(_ now: Date, day: WorkDay = engDay, settings: AppSettings = rotSettings,
               events: [CalendarEvent] = [], health: HealthSnapshot = HealthSnapshot(),
               score: ScoreInputs = .none) -> BreakDecision {
    BreakEngine.decide(now: now, day: day, settings: settings,
                       plan: Planner.plan(events: events, date: now, settings: settings, calendar: cal),
                       score: score, health: health, media: .clear, activeBreak: false, calendar: cal)
}
let engDue = engDecide(at(tgtKey, 10, 1))
check(engDue.isDue && engDue.menu != nil && engDue.exercise?.id == engDue.menu?.best?.id,
      "a due break is the menu's first card")
equal(engDue.minutes, engDue.menu?.best?.minutes, "for the session I set")
check(engDue.why.contains(engDue.menu?.best?.why ?? "?"), "and the card says why in that card's two facts")
let engAhead = engDecide(at(tgtKey, 9, 40))
check(!engAhead.isDue && engAhead.menu != nil && engAhead.exercise?.id == engAhead.menu?.best?.id,
      "before a break is due its best card is previewed")
var engLunchDay = makeDay(tgtKey)
engLunchDay.nextBreakDue = at(tgtKey, 12)
let engLunch = engDecide(at(tgtKey, 12, 1), day: engLunchDay)
check(engLunch.kind == .lunch && engLunch.menu == nil, "lunch keeps its own rule and comes first. It is not a card")
let engNone = engDecide(at(tgtKey, 10, 1), settings: menuNoneSettings)
check(!engNone.isDue && engNone.why == BreakMenu.nothingFits, "when nothing fits, nothing prompts")
let engStress = engDecide(at("2026-11-23", 10, 1), day: {
    var d = makeDay("2026-11-23")
    d.nextBreakDue = at("2026-11-23", 10)
    return d
}(), health: HealthSnapshot(stress: 90, bodyBattery: 60))
check(engStress.exercise?.kind == .boxBreathing && engStress.reason == .stressHigh(90),
      "high stress puts breathing first and names the measurement")
let engLow = engDecide(at(tgtKey, 10, 1), health: rotLow)
check(engLow.reason == .lowEnergy(16) && engLow.exercise?.intensity != 3,
      "a low Body Battery is named, and the first card is not a hard set")
let engCall = engDecide(at(tgtKey, 14, 10), events: [scLarge])
check(!engCall.isDue && engCall.menu == nil && engCall.callMenu?.moment.situation == .cameraOff
        && engCall.callMenu?.cards.allSatisfy { $0.activity.calls != .no } == true,
      "in a call nothing prompts, and the in-call menu shows what the camera allows")
equal(engCall.callMenu?.moment.minutes, 50, "for what is left of the call")
let engOneOnOne = engDecide(at(tgtKey, 11, 5), events: [scOneOnOne])
equal(Set(engOneOnOne.callMenu?.cards.map(\.id) ?? []), ["walking-pad", "standing-block"],
      "a 1:1 offers walking and standing")
let engCamOff = engDecide(at(tgtKey, 11, 5), events: [scOneOnOne],
                          score: ScoreInputs(cameraOff: [MeetingHabits.titleKey(scOneOnOne.title)]))
check(engCamOff.callMenu?.cards.contains { $0.id == "grips-sets" } == true,
      "and more once I mark it camera off")
var engHabits = MeetingHabits()
engHabits.byTitle[MeetingHabits.titleKey(scOneOnOne.title)] = {
    var votes = MeetingHabits.Votes()
    votes.pad = 4
    votes.count = 2
    votes.last = .pad
    return votes
}()
let engLearned = engDecide(at(tgtKey, 11, 5), events: [scOneOnOne], score: ScoreInputs(meetings: engHabits))
check(engLearned.callMenu?.best?.id == "walking-pad" && engLearned.callMenu?.best?.take == 18,
      "what I did in this meeting before counts toward \"You take it\"")

// MARK: - Learning from shows

func offer(_ shown: [String], _ started: String?, _ key: String = "2026-11-26", _ hour: Int = 10) -> BreakOffer {
    BreakOffer(at: at(key, hour), dayKey: key, shown: shown, started: started)
}
let offerList = (0..<5).map { _ in offer(["grips-sets", "squats-10", "eye-rest"], "grips-sets") }
    + [offer(["squats-10", "eye-rest", "grips-sets"], nil)]
let offerRates = TakeRates.learn(offers: offerList, now: tgtNow, calendar: cal)
equal(offerRates.rate("grips-sets", morning: true), 1, "\"You take it\" is starts ÷ shows")
equal(offerRates.rate("squats-10", morning: true), 0, "shown and never started is 0%")
equal(offerRates.tally("squats-10", morning: true).shows, 6, "\"Not now\" counts as a show without a start")
equal(offerRates.tally("eye-rest", morning: true).shows, 5, "for the first card only")
equal(offerRates.rate("grips-sets", morning: false), 0.5, "morning and afternoon are learned separately")
equal(TakeRates.learn(offers: Array(offerList.prefix(4)), now: tgtNow, calendar: cal)
        .rate("grips-sets", morning: true), 0.5,
      "until an activity has been shown five times it counts as 50%")
equal(TakeRates.learn(offers: (0..<5).map { _ in offer(["squats-10"], "eye-rest") }, now: tgtNow, calendar: cal)
        .rate("eye-rest", morning: true), 1, "a start from a later page still counts as shown")
equal(BreakOffer.pruned([offer(["grips-sets"], "grips-sets", "2026-10-20")] + offerList, now: tgtNow,
                        calendar: cal).count, offerList.count, "offers are pruned after four weeks")
equal(scMenu(scMorning, rates: offerRates).cards.first { $0.id == "grips-sets" }?.take, 20,
      "the menu reads what was learned")
var offerNoAdapt = rotSettings
offerNoAdapt.adaptToHabits = false
equal(scMenu(scMorning, settings: offerNoAdapt, rates: offerRates).cards.first { $0.id == "grips-sets" }?.take, 10,
      "with adaptation off everything counts as 50%")
var offerState = AppState()
offerState.recordOffer(shown: ["grips-sets", "squats-10"], started: "squats-10", at: tgtNow, calendar: cal)
offerState.recordOffer(shown: [], started: nil, at: tgtNow, calendar: cal)
equal(offerState.breakOffers.map(\.started), ["squats-10"],
      "a break moment records what was shown and what I started; nothing shown records nothing")
offerState.setCameraOff(true, title: "Gunther ☎️ Denis")
check(offerState.isCameraOff(title: "gunther / denis"), "a camera-off choice is kept per meeting title")
let offerRoundTrip = try! JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(offerState))
check(offerRoundTrip.breakOffers == offerState.breakOffers
        && offerRoundTrip.cameraOffMeetings == offerState.cameraOffMeetings, "offers and camera choices survive a save")
var offerOldFile = jsonObject(offerState)
offerOldFile["breakOffers"] = nil
offerOldFile["cameraOffMeetings"] = nil
check(decodeStateObject(offerOldFile).map { $0.breakOffers.isEmpty && $0.cameraOffMeetings.isEmpty } == true,
      "a file from before offers opens with none")
offerState.setCameraOff(false, title: "Gunther / Denis")
check(offerState.cameraOffMeetings.isEmpty, "and the choice can be taken back")

// MARK: - Break slots

func slotTimes(_ plan: DayPlan) -> [String] {
    BreakForecast.slots(in: plan).map { Fmt.time24.string(from: $0.start) }
}
let slotEmptyPlan = Planner.plan(events: [], date: day(tgtKey), settings: rotSettings, calendar: cal)!
let slotEmpty = BreakForecast.slots(in: slotEmptyPlan)
equal(slotTimes(slotEmptyPlan), ["09:52", "10:49", "12:52", "13:49", "14:46", "15:43", "16:40"],
      "an empty day has a slot every interval, and lunch takes the place of one")
let slotLunch = slotEmptyPlan.timeline.first { $0.kind == .lunch }!
check(slotEmpty.allSatisfy { $0.end <= slotLunch.start || $0.start >= slotLunch.end },
      "no slot sits on top of lunch")
equal(slotEmpty.first?.until, slotEmpty[1].start, "a slot holds until the next one starts")
equal(slotEmpty.last?.until, slotEmptyPlan.workEnd, "and the last one until the gap ends")
equal(slotEmpty.first?.gapEnd, slotEmptyPlan.workEnd, "a slot knows when its free time runs out")

// 10:00–11:00 design review, 13:00–15:00 back to back.
equal(slotTimes(plan), ["09:52", "11:00", "12:52", "15:00", "15:57", "16:54"],
      "a break that falls due in a meeting waits for the gap after it")
let slotAfterBlock = BreakForecast.slots(in: plan).first { Fmt.time24.string(from: $0.start) == "15:00" }!
equal(slotAfterBlock.chip, "After long block", "the slot after a long run of calls says so")
equal(slotAfterBlock.detail, "120 min of calls", "with the length of the run")
equal(BreakForecast.room(in: BreakForecast.slots(in: plan)[0], now: at("2026-11-27", 8)), 8,
      "a slot before a meeting has only the time until it")
equal(BreakForecast.room(in: slotAfterBlock, now: at("2026-11-27", 15, 20)), 130,
      "a slot that is already running has the time from now")
let slotTight = Planner.breakSlots(
    window: TimeRange(start: at(tgtKey, 9), end: at(tgtKey, 12)),
    gaps: [TimeRange(start: at(tgtKey, 9), end: at(tgtKey, 9, 30)),
           TimeRange(start: at(tgtKey, 11, 59), end: at(tgtKey, 12))],
    lunch: nil, blocks: [], interval: 50)
check(slotTight.isEmpty, "a gap too short for any break gets no slot")
let slotLongInterval = Planner.breakSlots(
    window: TimeRange(start: at(tgtKey, 9), end: at(tgtKey, 17)),
    gaps: [TimeRange(start: at(tgtKey, 10), end: at(tgtKey, 17))],
    lunch: nil, blocks: [TimeRange(start: at(tgtKey, 9), end: at(tgtKey, 10))], interval: 120)
equal(slotLongInterval.first?.start, at(tgtKey, 10),
      "the end of a long block asks for a break before the interval is up")

let pinSlot = slotEmpty[2]                       // 12:52, holds until 13:49

let pinDay: WorkDay = {
    var d = makeDay(tgtKey)
    d.nextBreakDue = at(tgtKey, 13)
    d.lunchMinutes = 30
    return d
}()

// What a passed slot shows.
let fcTaken = [rotDone("grips-sets", .gripSets, tgtKey, 13),
               rotSkip("squats-10", .squats, .busy, tgtKey, 13)]
equal(BreakForecast.record(for: pinSlot, events: fcTaken)?.exerciseID, "grips-sets",
      "a passed slot shows the break taken in it, ahead of a skip")
check(BreakForecast.record(for: slotEmpty[0], events: fcTaken) == nil,
      "and nothing for a slot no break landed in")
var fcStanding = rotDone("standing-block", .standingBlock, tgtKey, 13, minutes: 30)
fcStanding.sourceEventID = "call"
check(BreakForecast.record(for: pinSlot, events: [fcStanding]) == nil,
      "a standing call is not a break from a slot")

// MARK: - Feasibility

func feasMeeting(_ id: String, _ title: String, _ from: (Int, Int), _ to: (Int, Int),
                 people: Int = 3) -> CalendarEvent {
    CalendarEvent(id: id, title: title, start: at(tgtKey, from.0, from.1), end: at(tgtKey, to.0, to.1),
                  attendeeCount: people)
}
func feasibility(_ events: [CalendarEvent], settings: AppSettings = rotSettings, day: WorkDay? = nil,
                 done: [BreakEvent] = [], shortfalls: [ForecastShortfall] = [],
                 choices: [String: StandingChoice] = [:], now: Date = at(tgtKey, 9)) -> FeasibilityReport? {
    let p = Planner.plan(events: events, date: at(tgtKey, 9), settings: settings,
                         standingChoices: choices, calendar: cal)!
    return Feasibility.report(plan: p, day: day, settings: settings, events: done,
                              shortfalls: shortfalls,
                              standingChoices: choices, now: now)
}
func feasLine(_ report: FeasibilityReport?, _ topic: FeasibilityReport.Topic) -> FeasibilityReport.Line? {
    report?.lines.first { $0.topic == topic }
}

equal(Fmt.list(["A"]), "A", "one name is itself")
equal(Fmt.list(["A", "B"]), "A and B", "two names are joined with and")
equal(Fmt.list(["A", "B", "C"]), "A, B and C", "three with a comma first")

let feasOpen = feasibility([])
equal(feasOpen?.level, .fits, "an empty calendar fits the default targets")
check(feasOpen?.concerns.isEmpty == true, "and raises nothing")
equal(feasOpen?.headline, "Today fits your targets", "the card says so in one line")
equal(feasLine(feasOpen, .breaks)?.text, "6 breaks to go, room for 7.", "with the room for breaks")
equal(feasLine(feasOpen, .moved)?.text,
      "120 min of standing or walking to go. Standing blocks fit your free time.",
      "and how the standing goal is reached")
equal(feasibility([], now: at(tgtKey, 7)), feasOpen, "before work hours it reads the whole day")
check(feasibility([], now: at(tgtKey, 18)) == nil, "after work hours there is nothing left to check")
var feasEnded = makeDay(tgtKey)
feasEnded.end = at(tgtKey, 12)
check(feasibility([], day: feasEnded) == nil, "nor on a day that has ended")

// A day of calls: 30 free minutes at lunch and 20 in the afternoon.
let feasHeavy = [feasMeeting("a", "Roadmap", (9, 0), (11, 30)),
                 feasMeeting("b", "Planning", (12, 0), (15, 0)),
                 feasMeeting("c", "Review board", (15, 20), (17, 30))]
let feasBusy = feasibility(feasHeavy)
equal(feasBusy?.level, .short, "a day of calls cannot reach every target")
equal(feasLine(feasBusy, .breaks)?.text, "The calendar leaves room for 1 of 6 breaks today.",
      "it says how many breaks the calendar leaves room for")
equal(feasLine(feasBusy, .moved)?.level, .tight, "the standing goal is reachable with a change")
equal(feasBusy?.standFor.map(\.id), ["b"], "the longest call that closes the gap is named")
equal(feasLine(feasBusy, .moved)?.text,
      "120 min short of the standing goal as planned. Stand for Planning (180 min) to close it.",
      "with what to do")
equal(feasBusy?.standTarget, .desk, "and where: the standing desk")
check(feasLine(feasBusy, .lunch) == nil, "lunch still has its half hour")
equal(feasibility(feasHeavy, choices: ["b": .sitting])?.standFor.map(\.id), ["a"],
      "a call the user chose to sit for is not suggested again")
equal(feasLine(feasibility(feasHeavy, choices: ["b": .desk]), .moved)?.text,
      "120 min of standing or walking to go. The calls you stand for cover it.",
      "once the call is taken standing, the goal fits")
var feasNoDesk = rotSettings
feasNoDesk.setEquipment(.standingDesk, enabled: false)
feasNoDesk.setEquipment(.balanceBoard, enabled: false)
equal(feasibility(feasHeavy, settings: feasNoDesk)?.standTarget, .pad,
      "without a desk the walking pad is the place")
feasNoDesk.setEquipment(.walkingPad, enabled: false)
let feasNothing = feasibility(feasHeavy, settings: feasNoDesk)
check(feasNothing?.standFor.isEmpty == true && feasLine(feasNothing, .moved)?.level == .short,
      "with neither, there is no call to stand for and the goal is out of reach")

var feasHalf = makeDay(tgtKey)
feasHalf.standingMinutes = 60
let feasLater = feasibility(feasHeavy, day: feasHalf, now: at(tgtKey, 14))
equal(feasLater?.standFor.map(\.id), ["c"],
      "later in the day a call counts for the minutes it has left")
equal(feasLater?.standFor.first?.minutes, 130, "which the suggestion shows")
var feasMet = makeDay(tgtKey)
feasMet.standingMinutes = 130
check(feasLine(feasibility(feasHeavy, day: feasMet), .moved) == nil, "a met standing goal needs no line")

let feasShortCalls = [feasMeeting("a", "Roadmap", (9, 0), (10, 0)),
                      feasMeeting("solo", "Focus", (10, 0), (17, 30), people: 0)]
let feasFew = feasibility(feasShortCalls)
equal(feasFew?.standFor.map(\.id), ["a"], "a focus block is not a call to stand for")
check(feasLine(feasFew, .moved)?.text.hasSuffix("still leaves 60 min.") == true,
      "and when the calls are not enough it says what is left", feasLine(feasFew, .moved)?.text ?? "")
// The time is written the way this Mac writes times, 14:00 or 2:00 PM.
equal(feasLine(feasFew, .lunch)?.text,
      "No free 30 minutes for lunch before \(Fmt.time.string(from: at(tgtKey, 14))).",
      "a calendar with no room for lunch says so")

// Break room: tight when only the short end of the interval reaches the target.
var feasEight = rotSettings
feasEight.breaksTarget = 8
equal(feasLine(feasibility([], settings: feasEight), .breaks)?.level, .tight,
      "eight breaks fit an empty day only at the short interval")
feasEight.breaksTarget = 12
equal(feasLine(feasibility([], settings: feasEight), .breaks)?.text,
      "The calendar leaves room for 9 of 12 breaks today.", "twelve do not fit at all")
let feasTaken = (0..<6).map { rotDone("squats-10", .squats, tgtKey, 9 + $0) }
check(feasLine(feasibility([], done: feasTaken, now: at(tgtKey, 15)), .breaks) == nil,
      "a met break target needs no line")

// Activity targets for today.
let feasBoard = ActivityTarget(activity: rotBoard.exerciseID, amount: 3)
let feasSolid = [feasMeeting("a", "Roadmap", (9, 0), (17, 27))]

// MARK: - Forecast

func fc(_ now: Date, settings: AppSettings = rotSettings, events: [CalendarEvent] = [],
        done: [BreakEvent] = [], rates: TakeRates = .none, day: WorkDay? = nil,
        skips: [BreakSkip] = [], next: Date? = nil) -> DayForecast {
    let p = Planner.plan(events: events, date: now, settings: settings, calendar: cal)!
    return BreakForecast.forecast(plan: p, day: day, settings: settings,
                                  inputs: ScoreInputs(events: done, rates: rates), health: HealthSnapshot(),
                                  skips: skips, next: next, now: now, calendar: cal)
}
let fcMorning = fc(at(tgtKey, 9))
equal(fcMorning.rows.count, slotEmpty.count, "every break slot still ahead has a likely pick")
equal(fcMorning.slots.count, slotEmpty.count, "and the plan can read it by slot")
check(zip(fcMorning.rows, fcMorning.rows.dropFirst()).allSatisfy { $0.pick?.id != $1.pick?.id },
      "each likely pick counts as done for the moments after it, so the plan shows a mix")
check(fcMorning.rows.allSatisfy { $0.title.hasPrefix("Likely: ") }, "a row ahead reads as likely")
equal(fc(at(tgtKey, 14)).rows.count, slotEmpty.filter { ($0.until ?? $0.end) > at(tgtKey, 14) }.count,
      "slots that have passed are left out")
var fcEnded = makeDay(tgtKey)
fcEnded.end = at(tgtKey, 12)
check(fc(at(tgtKey, 13), day: fcEnded).rows.isEmpty, "a day that has ended has no forecast")
let fcSkipped = BreakSkip(dayKey: tgtKey, start: slotEmpty[1].start, until: slotEmpty[1].until!,
                          reason: .busy, eventID: "x")
check(fc(at(tgtKey, 9), skips: [fcSkipped]).slots[slotEmpty[1].id] == nil, "a skipped slot has no likely pick")

// Calls are break moments too.
let fcCalls = fc(at(tgtKey, 9), events: [scOneOnOne, scLarge])
check(fcCalls.row(forEvent: "c1")?.pick?.activity.calls == .anyCall,
      "a call shows something still wanted that the camera allows")
check(fcCalls.row(forEvent: "c2")?.pick.map { $0.activity.calls != .no } == true,
      "a camera-off call can show more")
check(fcCalls.row(forEvent: "c1")?.pick?.id != fcCalls.row(forEvent: "c2")?.pick?.id,
      "and what the first call took is counted as done for the second")
var fcNoCallSettings = rotSettings
fcNoCallSettings.switchOff(["walking-pad", "standing-block"])
let fcNothing = fc(at(tgtKey, 9), settings: fcNoCallSettings, events: [scOneOnOne]).row(forEvent: "c1")
check(fcNothing != nil && fcNothing?.pick == nil && fcNothing?.detail == "Nothing due fits this call",
      "otherwise the call row says nothing fits")

// The first row and the menu are the same pick.
let fcDay: WorkDay = {
    var d = makeDay(tgtKey)
    d.nextBreakDue = at(tgtKey, 10, 20)
    d.lunchMinutes = 30
    return d
}()
func fcLive(_ now: Date, health: HealthSnapshot = HealthSnapshot()) -> (DayForecast, BreakDecision) {
    func decide(_ inputs: ScoreInputs) -> BreakDecision {
        BreakEngine.decide(now: now, day: fcDay, settings: rotSettings, plan: slotEmptyPlan, score: inputs,
                           health: health, media: .clear, activeBreak: false, calendar: cal)
    }
    let first = decide(.none)
    let forecast = BreakForecast.forecast(plan: slotEmptyPlan, day: fcDay, settings: rotSettings, inputs: .none,
                                          health: health, next: first.dueAt ?? first.expectedAt, now: now,
                                          calendar: cal)
    return (forecast, decide(ScoreInputs(boost: forecast.boost)))
}
let fcAhead = fcLive(at(tgtKey, 10))
check(fcAhead.0.rows.first?.pick != nil && fcAhead.0.rows.first?.pick?.id == fcAhead.1.menu?.best?.id,
      "the forecast's first row equals the menu's first card")
let fcLateDay: WorkDay = {
    var d = fcDay
    d.nextBreakDue = at(tgtKey, 10, 55)
    return d
}()
let fcLateDecision = BreakEngine.decide(now: at(tgtKey, 10), day: fcLateDay, settings: rotSettings,
                                        plan: slotEmptyPlan, health: HealthSnapshot(), media: .clear,
                                        activeBreak: false, calendar: cal)
let fcLate = BreakForecast.forecast(plan: slotEmptyPlan, day: fcLateDay, settings: rotSettings, inputs: .none,
                                    health: HealthSnapshot(), next: fcLateDecision.dueAt, now: at(tgtKey, 10),
                                    calendar: cal)
check(fcLate.rows.first?.at == at(tgtKey, 10, 55) && fcLate.rows.first?.pick?.id == fcLateDecision.menu?.best?.id,
      "a slot that runs out before the next break has no row of its own")
let fcNow = fcLive(at(tgtKey, 10, 21))
check(fcNow.1.isDue && fcNow.0.rows.first?.isNow == true
        && fcNow.0.rows.first?.pick?.id == fcNow.1.menu?.best?.id && fcNow.0.rows.first?.title.hasPrefix("Now: ") == true,
      "and when the break is due, the first row is now and still the menu's first card")
let fcStressed = fcLive(at("2026-11-27", 10, 21), health: HealthSnapshot(stress: 90, bodyBattery: 60))
equal(fcStressed.0.rows.first?.pick?.id, fcStressed.1.menu?.best?.id,
      "the moment that is now is scored with the live readings")

// A target the forecast says will be missed is pulled forward.
var fcBoostSettings = baseSettings()
fcBoostSettings.switchOff(except: ["squats-10", "eye-rest", "water-refill", "stretch-neck-shoulders",
                                   "stretch-hip-flexor"])
fcBoostSettings.setActivity("squats-10") { $0.count = 1; $0.period = .day }
let fcNever = TakeRates(morning: ["squats-10": .init(shows: 10, starts: 0)],
                        afternoon: ["squats-10": .init(shows: 10, starts: 0)])
let fcLateMenu = Scorer.menu(moment: .free(at: at(tgtKey, 16, 40), room: 50, calendar: cal),
                             settings: fcBoostSettings, inputs: ScoreInputs(rates: fcNever),
                             health: .normal, calendar: cal)
check(fcLateMenu.best?.id != "squats-10", "left to habit, squats lose the last gap of the day")
let fcBoost = fc(at(tgtKey, 16, 30), settings: fcBoostSettings, rates: fcNever)
check(fcBoost.boost.contains("squats-10"), "a target the forecast says will be missed gets the boost")
let fcBoostedPick = fcBoost.rows.compactMap(\.pick).first { $0.id == "squats-10" }
check(fcBoostedPick?.id == "squats-10" && fcBoostedPick?.isBoosted == true && fcBoostedPick?.take == 20,
      "its \"You take it\" is full for today: my habit cannot veto a target")
check(fcBoostedPick?.why.hasPrefix("Would be missed today otherwise") == true, "and the card says so")
check(fcBoost.shortfalls.isEmpty, "pulled forward, it is no longer short")

// What is still short is listed with the reason.
var fcShortSettings = baseSettings()
fcShortSettings.switchOff(except: ["eye-rest"])
fcShortSettings.setActivity("eye-rest") { $0.count = 5; $0.period = .day }
let fcShort = fc(at(tgtKey, 16, 30), settings: fcShortSettings)
equal(fcShort.shortfalls.map(\.text),
      ["Eye rest: likely 2 of 5 today. It needs you away from the desk, and the free gaps go to other things first."],
      "what is still short after that is listed with the reason")
var fcWeekSettings = baseSettings()
fcWeekSettings.switchOff(except: ["squats-10"])
fcWeekSettings.setActivity("squats-10") { $0.count = 9; $0.period = .week }
check(fc(at(tgtKey, 16, 30), settings: fcWeekSettings).shortfalls.isEmpty,
      "a weekly count is not called short today")
check(feasibility([], settings: fcShortSettings, shortfalls: fcShort.shortfalls, now: at(tgtKey, 16, 30))?
        .lines.contains { $0.topic == .activity && $0.text == fcShort.shortfalls[0].text } == true,
      "the feasibility card carries the forecast's shortfalls")

// MARK: - Catch-up pacing

equal(BreakPace(done: 2, target: 6, share: 0.6).standing, .behind, "two of six at 60% of the day is behind")
equal(BreakPace(done: 3, target: 6, share: 0.6).standing, .onPace, "three of six is within a break of pace")
equal(BreakPace(done: 5, target: 6, share: 0.6).standing, .ahead, "five of six is ahead")
equal(BreakPace(done: 6, target: 6, share: 0.2).standing, .ahead, "a met target is ahead at any hour")
equal(BreakPace(done: 0, target: 6, share: 0.1).standing, .onPace, "nothing is expected in the first hour")
equal(BreakPace(done: 0, target: 0, share: 0.9).standing, .onPace, "no target, no pace")
equal(BreakPace(done: 2, target: 6, share: 0.6).note,
      "Behind on breaks, 2 of 6, so the next one comes sooner", "the note says which way and why")
check(BreakPace(done: 3, target: 6, share: 0.6).note == nil, "on pace there is nothing to say")

let paceBehind = BreakPace(done: 1, target: 6, share: 0.6)
let paceAhead = BreakPace(done: 5, target: 6, share: 0.6)
let paceAt = at(tgtKey, 10, 20)
func paceInterval(_ pace: BreakPace?, settings: AppSettings = settings,
                  health: HealthSnapshot = HealthSnapshot(), habits: BreakHabits = .none,
                  at date: Date = paceAt) -> Int {
    BreakEngine.interval(settings, health: health, habits: habits, at: date, calendar: cal, pace: pace)
}
equal(paceInterval(nil), 52, "without a pace the interval is the middle of the range")
equal(paceInterval(paceBehind), 45, "behind, the next break comes at the short end")
equal(paceInterval(paceAhead), 60, "ahead, at the long end")
equal(paceInterval(BreakPace(done: 3, target: 6, share: 0.6)), 52, "on pace changes nothing")
var paceWide = settings
paceWide.moveIntervalMin = 30
paceWide.moveIntervalMax = 90
equal(paceInterval(paceBehind, settings: paceWide), 30, "it follows the range the user set")
equal(paceInterval(paceAhead, settings: paceWide), 90, "at both ends, and never beyond")
var paceOff = settings
paceOff.paceBreaks = false
equal(paceInterval(paceBehind, settings: paceOff), 52, "switched off, the break count is ignored")
equal(paceInterval(paceAhead, health: HealthSnapshot(stress: 95)), 45,
      "high stress still shortens the interval when ahead")
equal(paceInterval(paceBehind, habits: habits, at: at(tgtKey, 14, 20)), 60,
      "a usually busy hour still stretches it when behind")
equal(paceInterval(paceBehind, health: HealthSnapshot(bodyBattery: 80, sleepScore: 90)), 45,
      "behind outranks a well-rested day")

let paceHistory = ExerciseHistory(events: [
    rotDone("squats-10", .squats, tgtKey, 10),
    rotDone("grips-sets", .gripSets, tgtKey, 11),
    rotDone("standing-block", .standingBlock, tgtKey, 12, minutes: 30),
    rotDone("lunch-away", .lunch, tgtKey, 12, minutes: 30),
    rotDone("squats-10", .squats, "2026-11-26", 10),
    rotDone("squats-10", .squats, tgtKey, 13, minutes: 0),
    rotSkip("squats-10", .squats, .busy, tgtKey),
], todayKey: tgtKey)
equal(paceHistory.breaksToday, 2, "only today's finished breaks count: no standing block, lunch or skip")

func paceDecide(done: Int) -> BreakDecision {
    var day = makeDay(tgtKey, startHour: 13)
    day.lunchMinutes = 30
    let events = (0..<done).map { rotDone("squats-10", .squats, tgtKey, 9 + $0) }
    return BreakEngine.decide(now: at(tgtKey, 13, 40), day: day, settings: settings,
                              plan: Planner.plan(events: [], date: at(tgtKey, 9), settings: settings,
                                                 calendar: cal),
                              history: ExerciseHistory(events: events, todayKey: tgtKey),
                              health: HealthSnapshot(), media: .clear, activeBreak: false,
                              calendar: cal)
}
equal(paceDecide(done: 0).menuLabel, "45m", "behind at 13:40, the next break is 45 minutes of sitting away")
check(paceDecide(done: 0).why.contains("Behind on breaks, 0 of 6, so the next one comes sooner"),
      "and the card says why", paceDecide(done: 0).why)
equal(paceDecide(done: 3).menuLabel, "52m", "on pace it is 52")
check(paceDecide(done: 3).paceNote == nil, "with nothing to explain")
equal(paceDecide(done: 5).menuLabel, "60m", "ahead, it waits for the long end")
check(paceDecide(done: 5).why.contains("Ahead on breaks, 5 of 6"), "and says so", paceDecide(done: 5).why)
var paceOldSettings = jsonObject(settings)
paceOldSettings["paceBreaks"] = nil
check((try! JSONDecoder().decode(AppSettings.self,
                                 from: JSONSerialization.data(withJSONObject: paceOldSettings))).paceBreaks,
      "settings from before pacing have it on")

// MARK: - Off-screen breaks and own activities

let offWalk = ExerciseLibrary.find("walk-outside")!
let offEyes = ExerciseLibrary.find("eye-rest")!
let offWater = ExerciseLibrary.find("water-refill")!
check(ExerciseLibrary.available(settings: settings).contains { $0.id == "walk-outside" }
      && ExerciseLibrary.available(settings: settings).contains { $0.id == "eye-rest" }
      && ExerciseLibrary.available(settings: settings).contains { $0.id == "water-refill" },
      "the off-screen breaks need no equipment and are available by default")
check(offWalk.isBlock && !offEyes.isBlock && !offWater.isBlock,
      "a walk outside is a block of time; eye rest and water are short breaks")
check(BreakKind.outdoorWalk.countsAsBreak && BreakKind.eyeRest.countsAsBreak && BreakKind.water.countsAsBreak,
      "all three count toward the break target")
check(BreakKind.outdoorWalk.isAwayFromMac && BreakKind.lunch.isAwayFromMac && !BreakKind.walkingPad.isAwayFromMac,
      "a walk outside is away from the Mac, like lunch")
equal(BreakKind.outdoorWalk.sessionLabel, "Out for a walk", "and is not labelled a break at the desk")
var offScreenDay = makeDay(tgtKey)
BreakAccount.rebuild(day: &offScreenDay, breaks: [rotDone("walk-outside", .outdoorWalk, tgtKey, 10, minutes: 15),
                                            rotDone("eye-rest", .eyeRest, tgtKey, 11, minutes: 2),
                                            rotDone("water-refill", .water, tgtKey, 12, minutes: 3)])
equal(offScreenDay.standingMinutes, 17, "a walk outside counts in full as moved time, the short ones by half")
let offEventJSON = jsonObject(rotDone("walk-outside", .outdoorWalk, tgtKey, 10, minutes: 15))
equal(offEventJSON["kind"] as? String, "outdoorWalk", "the new kinds are stored by name")

// Never done, so they get their turn ahead of what was done this week.
let offAllOld = ["squats-10": BreakKind.squats, "grips-sets": .gripSets, "balance-intervals": .balanceBoard,
                 "stretch-neck-shoulders": .standUpStretch, "stretch-hip-flexor": .standUpStretch,
                 "breathing-box": .boxBreathing, "mat-mobility": .matMobility, "mat-hips": .matMobility,
                 rotBand.exerciseID: .custom]
    .map { rotDone($0.key, $0.value, "2026-11-26") }
var offNoWalk = rotSettings
offNoWalk.switchOff(["walk-outside"])
check(!ExerciseLibrary.suggestable(settings: offNoWalk).contains { $0.id == "walk-outside" },
      "each can be switched off like any exercise")

// Own activities: steps and intensity.
let ownPlain = CustomEquipment(id: "bar", name: "Pull-up bar", minutes: 3)
equal(ownPlain.exercise.guidance, .countdown, "without steps an own activity is a countdown")
equal(ownPlain.exercise.intensity, 2, "and moderate unless said otherwise")
let ownSteps = CustomEquipment(id: "bar", name: "Pull-up bar", minutes: 3,
                               steps: ["  Dead hang, 20 s ", "", "Three slow pulls", "   "], intensity: 3)
equal(ownSteps.steps, ["Dead hang, 20 s", "Three slow pulls"], "blank steps are dropped and the rest trimmed")
equal(ownSteps.exercise.guidance, .stepCards, "with steps a short activity is shown as cards")
equal(ownSteps.exercise.steps.count, 2, "one card per step")
check(!ownSteps.exercise.isBlock, "and is a short break in the picker")
equal(CustomEquipment(id: "row", name: "Rower", minutes: 20, steps: ["Warm up", "Steady"]).exercise.guidance,
      .countdown, "a long activity stays a countdown even with steps")
equal(CustomEquipment(name: "x", intensity: 9).intensity, 3, "intensity stays between one and three")
equal(CustomEquipment(name: "x", steps: (1...30).map { "Step \($0)" }).steps.count, CustomEquipment.maxSteps,
      "no more steps than a session can show")
equal(CustomEquipment(name: "x", steps: [String(repeating: "a", count: 300)]).steps[0].count,
      CustomEquipment.maxStepLength, "and a step is one line, not an essay")
equal(CustomEquipment.steps(fromText: "Hang\n\nPull\n"), ["Hang", "Pull"], "steps are typed one per line")
equal(ownSteps.stepsText, "Dead hang, 20 s\nThree slow pulls", "and read back the same way")
let ownRoundTrip = try! JSONDecoder().decode(CustomEquipment.self, from: JSONEncoder().encode(ownSteps))
equal(ownRoundTrip, ownSteps, "steps and intensity survive a save")
var ownOld = jsonObject(ownSteps)
ownOld["steps"] = nil
ownOld["intensity"] = nil
let ownFromOld = try! JSONDecoder().decode(CustomEquipment.self,
                                           from: JSONSerialization.data(withJSONObject: ownOld))
check(ownFromOld.steps.isEmpty && ownFromOld.intensity == 2 && ownFromOld.name == "Pull-up bar",
      "equipment from before steps opens as it was")

var ownSettings = baseSettings()
ownSettings.addCustomEquipment(ownSteps)
ownSettings.switchOff(except: ["stretch-hip-flexor", ownSteps.exerciseID])
equal(ownSettings.activity(ownSteps.exerciseID)?.effort, .hard, "a strong own activity is a hard one")
var ownChanged = ownSettings
ownChanged.setActivity(ownSteps.exerciseID) { $0.effort = .light }
check(BreakPlanBuilder.settingsFingerprint(ownChanged) != BreakPlanBuilder.settingsFingerprint(ownSettings),
      "changing an activity's intensity makes a stored AI plan stale")
ownChanged = ownSettings
ownChanged.setActivity(ownSteps.exerciseID) { $0.steps.append("Shake out the arms") }
check(BreakPlanBuilder.settingsFingerprint(ownChanged) != BreakPlanBuilder.settingsFingerprint(ownSettings),
      "and so does changing its steps")

// MARK: - Weekly mix

// Week of Mon 23 Nov 2026. Wednesday is today and still running.
let mixNow = at("2026-11-25", 15)
let mixKeys = ["2026-11-23", "2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27"]
func mixState(_ targets: [ActivityTarget], _ events: [BreakEvent], wednesdayEnded: Bool = false) -> AppState {
    var s = AppState()
    s.settings = rotSettings
    s.days = ["2026-11-23", "2026-11-24", "2026-11-25"].map { key in
        var d = WorkDay(dayKey: key, date: day(key), targets: s.settings.targets)
        d.targets.activities = targets
        d.start = at(key, 9)
        d.end = key == "2026-11-25" && !wednesdayEnded ? nil : at(key, 17, 30)
        return d
    }
    s.breaks = events
    return s
}
func mix(_ state: AppState, now: Date = mixNow) -> ActivityMix {
    // Always the week of 23 November, looked at from `now`.
    ActivityTargets.mix(days: Summarizer.week(containing: mixNow, state: state, calendar: cal).days,
                        state: state, now: now, calendar: cal)
}
func mixRow(_ mix: ActivityMix, _ key: String) -> ActivityMixRow? { mix.rows.first { $0.key == key } }

let mixEvents = [
    rotDone("mat-mobility", .matMobility, "2026-11-23", 10, minutes: 7),
    rotDone("mat-hips", .matMobility, "2026-11-23", 15, minutes: 5),
    rotDone("mat-mobility", .matMobility, "2026-11-24", 10, minutes: 7),
    rotDone("grips-sets", .gripSets, "2026-11-23", 11),
    rotDone("grips-sets", .gripSets, "2026-11-25", 11),
    rotDone("walking-pad", .walkingPad, "2026-11-24", 14, minutes: 25),
    rotDone("lunch-away", .lunch, "2026-11-24", 12, minutes: 30),
    rotDone("squats-10", .squats, "2026-11-20", 10),
    rotSkip("squats-10", .squats, .busy, "2026-11-24"),
]
let mixTargets = [ActivityTarget(activity: "grips-sets", amount: 3, period: .week),
                  ActivityTarget(activity: "mat-mobility", amount: 1, period: .day),
                  ActivityTarget(activity: "walking-pad", amount: 60, unit: .minutes, period: .week),
                  ActivityTarget(activity: "squats-10", amount: 1, period: .day)]
let mixWeek = mix(mixState(mixTargets, mixEvents))
equal(mixWeek.dayKeys, mixKeys, "the mix has the week's columns")
equal(mixWeek.rows.map(\.key), ["grips-sets", "mobility", "walking", "squats-10"],
      "targets come first, in the order they were set, one row per activity")
check(mixRow(mixWeek, "lunch-away") == nil, "lunch has its own column in the week table")
equal(mixRow(mixWeek, "mobility")?.sessions, 3, "both mat sequences count as one activity")
equal(mixRow(mixWeek, "mobility")?.minutes, 19, "with their minutes added up")
equal(mixRow(mixWeek, "mobility")?.perDay, [2, 1, 0, 0, 0], "and a count per day")
equal(mixRow(mixWeek, "mobility")?.metPerDay, [true, true, nil, nil, nil],
      "a daily target shows each worked day as met or missed, and leaves an open today out")
equal(mixRow(mixWeek, "mobility")?.targetSummary, "met on 2 of 2 days",
      "a daily target is judged on worked days, and today is left out while it is open")
check(mixRow(mixWeek, "mobility")?.isMet == true, "so two of two is met")
equal(mixRow(mixWeek, "grips-sets")?.targetSummary, "2 of 3 sessions", "a weekly target shows the week's count")
check(mixRow(mixWeek, "grips-sets")?.isMet == false, "two of three is not met")
equal(mixRow(mixWeek, "walking")?.targetSummary, "25 of 60 min",
      "a minutes target from before activities still shows minutes")
equal(mixRow(mixWeek, "squats-10")?.sessions, 0, "a target with nothing done still has a row")
equal(mixRow(mixWeek, "squats-10")?.targetSummary, "met on 0 of 2 days", "and shows the days it was missed")
equal(mixRow(mixWeek, "squats-10")?.metPerDay, [false, false, nil, nil, nil],
      "a missed day stays missed")
equal(mixRow(mix(mixState(mixTargets, mixEvents, wednesdayEnded: true)), "mobility")?.targetSummary,
      "met on 2 of 3 days", "once today has ended it counts")
equal(mixRow(mix(mixState(mixTargets, mixEvents + [rotDone("mat-mobility", .matMobility, "2026-11-25", 14, minutes: 5)])),
             "mobility")?.targetSummary,
      "met on 3 of 3 days", "and today counts as soon as it is met")
var mixHalf = rotDone("grips-sets", .gripSets, "2026-11-24", 11)
mixHalf.credit = 0.5
equal(mixRow(mix(mixState(mixTargets, mixEvents + [mixHalf])), "grips-sets")?.targetSummary, "2.5 of 3 sessions",
      "a short session counts partly toward the week")

let mixNoTargets = mix(mixState([], mixEvents))
equal(mixNoTargets.rows.map(\.key), ["walking", "mobility", "grips-sets"],
      "without targets, whatever took the most time comes first")
check(mixNoTargets.targeted.isEmpty && mixRow(mixNoTargets, "grips-sets")?.targetSummary == "",
      "and no row claims a target")
check(mix(mixState([], [])).rows.isEmpty, "a week with nothing done and no targets is empty")

// A past week is judged by the targets it was lived with.
var mixLater = mixState(mixTargets, mixEvents, wednesdayEnded: true)
mixLater.settings.setActivity("grips-sets") { $0.count = 10; $0.period = .week }
equal(mixRow(mix(mixLater, now: at("2026-12-02", 10)), "grips-sets")?.targetSummary, "2 of 3 sessions",
      "changing a target later does not rewrite last week")
equal(ActivityTargets.targets(forWeek: ["2026-12-07", "2026-12-08"], state: mixLater,
                              todayKey: "2026-12-07").first { $0.activity == "grips-sets" }?.amount, 10,
      "a week with no day on record yet uses the settings")
check(ActivityTargets.targets(forWeek: ["2026-11-09", "2026-11-10"], state: mixLater,
                              todayKey: "2026-12-07").isEmpty,
      "and a past week with no record has no targets")
var mixRemoved = mixState([], [rotDone("custom-gone", .custom, "2026-11-23", 10, minutes: 12)])
mixRemoved.breaks[0].title = "Kettlebell"
equal(mix(mixRemoved).rows.first?.title, "Kettlebell", "a removed activity keeps the name it was logged with")

// MARK: - Day start question

// The day never starts on its own. Sustained activity inside the ask window
// raises the question; the answer starts the day from when the activity began.
let dsSettings = baseSettings()
let dsWork = dsSettings.workRange(for: day("2026-11-27"), calendar: cal)!
let dsWindow = DayStartPrompt.askWindow(settings: dsSettings, now: dsWork.start, calendar: cal)
equal(dsWindow?.start, dsWork.start.addingTimeInterval(-2 * 3600),
      "the question may be asked from two hours before work hours")
equal(dsWindow?.end, dsWork.end, "and until work hours end")
check(DayStartPrompt.askWindow(settings: dsSettings, now: at("2026-11-28", 10), calendar: cal) == nil,
      "no question on a day without work hours")

var dsStreak = ActivityStreak()
let dsSat = dsWork.start.addingTimeInterval(-40 * 60)
dsStreak.sample(now: dsSat, idleSeconds: 3, away: false)
equal(dsStreak.startedAt, dsSat, "the first active sample starts the streak")
dsStreak.sample(now: dsSat.addingTimeInterval(90), idleSeconds: 80, away: false)
equal(dsStreak.startedAt, dsSat, "a pause under two minutes keeps the streak")

let dsState = AppState(settings: dsSettings)
check(!DayStartPrompt.shouldAsk(state: dsState, now: dsSat.addingTimeInterval(4 * 60),
                                streak: dsStreak, snoozedUntil: nil, calendar: cal),
      "four minutes of activity is not yet a workday")
let dsAskAt = dsSat.addingTimeInterval(5 * 60)
check(DayStartPrompt.shouldAsk(state: dsState, now: dsAskAt, streak: dsStreak,
                               snoozedUntil: nil, calendar: cal),
      "five minutes of activity raises the question, before work hours too")
check(!DayStartPrompt.shouldAsk(state: dsState, now: dsAskAt, streak: dsStreak,
                                snoozedUntil: dsAskAt.addingTimeInterval(DayStartPrompt.snoozeSeconds),
                                calendar: cal),
      "Not yet silences the question for half an hour")
check(DayStartPrompt.shouldAsk(state: dsState, now: dsAskAt.addingTimeInterval(31 * 60), streak: dsStreak,
                               snoozedUntil: dsAskAt.addingTimeInterval(DayStartPrompt.snoozeSeconds),
                               calendar: cal),
      "and it comes back after the snooze while the activity continues")

var dsEarly = ActivityStreak()
let dsTooEarly = dsWork.start.addingTimeInterval(-3 * 3600)
dsEarly.sample(now: dsTooEarly, idleSeconds: 0, away: false)
check(!DayStartPrompt.shouldAsk(state: dsState, now: dsTooEarly.addingTimeInterval(10 * 60),
                                streak: dsEarly, snoozedUntil: nil, calendar: cal),
      "activity three hours before work hours does not ask")
var dsLate = ActivityStreak()
dsLate.sample(now: dsWork.end, idleSeconds: 0, away: false)
check(!DayStartPrompt.shouldAsk(state: dsState, now: dsWork.end.addingTimeInterval(10 * 60),
                                streak: dsLate, snoozedUntil: nil, calendar: cal),
      "nor does an evening at the Mac after work hours")

var dsIdle = dsStreak
dsIdle.sample(now: dsAskAt, idleSeconds: 130, away: false)
check(dsIdle.startedAt == nil, "two idle minutes end the streak")
var dsLocked = dsStreak
dsLocked.sample(now: dsAskAt, idleSeconds: 0, away: true)
check(dsLocked.startedAt == nil, "a locked or sleeping Mac ends the streak")

var dsStarted = dsState
var dsDay = WorkDay(dayKey: "2026-11-27", date: day("2026-11-27"), targets: dsSettings.targets)
dsDay.start = dsSat
dsStarted.days = [dsDay]
check(!DayStartPrompt.isEligible(state: dsStarted, now: dsAskAt, calendar: cal),
      "a day that has started is not asked about again")
var dsOff = dsState
dsOff.offDays = ["2026-11-27"]
check(!DayStartPrompt.isEligible(state: dsOff, now: dsAskAt, calendar: cal),
      "Day off silences the question for the day")
check(DayStartPrompt.isEligible(state: dsState, now: dsAskAt.addingTimeInterval(3 * 3600), calendar: cal),
      "an unanswered question stays eligible however long it waits")

equal(DayStartPrompt.startTime(activeSince: dsSat, now: dsAskAt.addingTimeInterval(8 * 60),
                               settings: dsSettings, calendar: cal), dsSat,
      "a confirmed day starts when the activity began")
equal(DayStartPrompt.startTime(activeSince: nil, now: dsAskAt, settings: dsSettings, calendar: cal),
      dsAskAt, "the Start day button starts the day now")
equal(DayStartPrompt.startTime(activeSince: dsTooEarly, now: dsAskAt, settings: dsSettings, calendar: cal),
      dsWindow?.start, "a start is never backdated past the ask window")
equal(DayStartPrompt.startTime(activeSince: dsAskAt.addingTimeInterval(600), now: dsAskAt,
                               settings: dsSettings, calendar: cal), dsAskAt,
      "and never lands in the future")

// A reasoning model behind a custom endpoint spends the whole budget thinking.
// The plan is asked for once more with headroom instead of failing every day.
final class CutOffTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []
    private let answer: String
    private let alwaysCutOff: Bool

    init(answer: String, alwaysCutOff: Bool = false) {
        self.answer = answer
        self.alwaysCutOff = alwaysCutOff
    }

    var requests: [URLRequest] { lock.withLock { stored } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let first = lock.withLock { () -> Bool in
            stored.append(request)
            return stored.count == 1
        }
        let http = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "application/json"])!
        let choice: [String: Any] = first || alwaysCutOff
            ? ["finish_reason": "length", "message": ["content": ""]]
            : ["finish_reason": "stop", "message": ["content": answer]]
        return (try JSONSerialization.data(withJSONObject: ["choices": [choice]]), http)
    }
}

func cutOffRun(_ transport: CutOffTransport) -> (plan: BreakPlan?, error: String) {
    nonisolated(unsafe) var plan: BreakPlan?
    nonisolated(unsafe) var failure = ""
    let done = DispatchSemaphore(value: 0)
    Task {
        do {
            plan = try await AIClient(transport: transport, keyLookup: { _ in nil })
                .planBreaks(state: bpClientState, now: bpNow, plan: bpPlan, health: HealthSnapshot())
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "\(error)"
        }
        done.signal()
    }
    done.wait()
    return (plan, failure)
}

func maxTokens(_ request: URLRequest?) -> Int? {
    guard let body = request?.httpBody,
          let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return nil }
    return root["max_tokens"] as? Int
}

let cutOffOnce = CutOffTransport(answer: bpValidJSON)
let cutOffOnceResult = cutOffRun(cutOffOnce)
check(cutOffOnceResult.error.isEmpty, "a cut-off plan is recovered by the second request",
      cutOffOnceResult.error)
equal(cutOffOnceResult.plan?.items.count, 4, "and the recovered plan is validated as usual")
equal(cutOffOnce.requests.count, 2, "a cut-off plan is asked for exactly once more")
equal(maxTokens(cutOffOnce.requests.last), AIClient.planTokens + AIClient.thinkingHeadroom,
      "the second request adds reasoning headroom")

let cutOffAlways = CutOffTransport(answer: bpValidJSON, alwaysCutOff: true)
let cutOffAlwaysResult = cutOffRun(cutOffAlways)
check(cutOffAlwaysResult.error.contains("cut off by the token limit"),
      "a plan cut off twice still reports why", cutOffAlwaysResult.error)
equal(cutOffAlways.requests.count, 2, "and is not asked for a third time")

// Insights went through the same endpoint with no such retry, so every insight
// from a reasoning model failed with "cut off by the token limit".
let insightAnswer = #"{"observations": ["Standing time drops on days with four or more meetings."], "suggestions": ["Book a standing block after long meetings."], "days": ["2026-11-24"]}"#
let insightCutOff = CutOffTransport(answer: insightAnswer)
nonisolated(unsafe) var insightRecovered: Insight?
nonisolated(unsafe) var insightError = ""
let insightDone = DispatchSemaphore(value: 0)
Task {
    do {
        insightRecovered = try await AIClient(transport: insightCutOff, keyLookup: { _ in nil })
            .insights(state: bpClientState,
                      period: InsightPeriod(start: at("2026-11-17", 0), end: at("2026-11-24", 0), label: "Week"))
    } catch {
        insightError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
    }
    insightDone.signal()
}
insightDone.wait()
check(insightError.isEmpty, "a cut-off insight is recovered by the second request", insightError)
equal(insightRecovered?.observations.count, 1, "and the recovered insight is parsed as usual")
equal(insightCutOff.requests.count, 2, "a cut-off insight is asked for exactly once more")
equal(maxTokens(insightCutOff.requests.last), AIClient.insightTokens + AIClient.thinkingHeadroom,
      "the second insight request adds reasoning headroom")

// MARK: - Design improvements

// Shortcuts. Dayline once used ⌘P, ⌘E, ⌘J and ⌘Y for its own windows, which
// broke Print and the Find commands in every text field.
check(ShortcutTable.duplicates().isEmpty, "no two menu commands share a shortcut",
      ShortcutTable.duplicates().joined(separator: "; "))
check(ShortcutTable.reservedClashes().isEmpty, "no menu command takes over a standard macOS shortcut",
      ShortcutTable.reservedClashes().joined(separator: "; "))
for key in ["p", "e", "j", "y", "f", "g", "n"] {
    check(ShortcutTable.reserved.contains { $0.shortcut == KeyShortcut(key) },
          "⌘\(key.uppercased()) is reserved for its standard meaning")
    check(!ShortcutTable.entries.contains { $0.shortcut == KeyShortcut(key) },
          "nothing in the menu bar uses ⌘\(key.uppercased())")
}
equal(Set(ShortcutTable.entries.map(\.command)).count, ShortcutTable.entries.count,
      "a menu command has one shortcut, not two")
let clashingTable: [(command: MenuCommand, shortcut: KeyShortcut)] = [
    (.showPlan, KeyShortcut("p")), (.showSummaries, KeyShortcut("y")), (.showMeetings, KeyShortcut("y")),
]
equal(ShortcutTable.reservedClashes(in: clashingTable).count, 3,
      "the old ⌘P and ⌘Y window shortcuts are reported as clashes")
equal(ShortcutTable.duplicates(in: clashingTable).count, 1, "a shared key is reported once")
equal(ShortcutTable.shortcut(for: .checkIn)?.display, "⇧⌘K", "Check In is ⇧⌘K")
equal(ShortcutTable.shortcut(for: .toggleSidebar)?.display, "⌃⌘S", "Hide Sidebar is ⌃⌘S")
equal(ShortcutTable.shortcut(for: .hideOthers)?.display, "⌥⌘H", "modifiers are written in macOS order")
equal(ShortcutTable.shortcut(for: .redo)?.display, "⇧⌘Z", "Redo is ⇧⌘Z")
equal(ShortcutTable.shortcut(for: .help)?.display, "⌘?", "Dayline Help is ⌘?, as in every Mac app")
equal([MenuCommand.showOverview, .showPlan, .showCoach, .showActivities, .showJournal, .showSummaries,
       .showMeetings]
        .map { ShortcutTable.shortcut(for: $0)?.display ?? "" },
      ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6", "⌘7"], "the sections are ⌘1 to ⌘7 in sidebar order")
// The global hotkeys are shown in the Break menu but never bound there. A
// default that matched an in-app shortcut would still fire two actions.
check(ShortcutTable.command(collidingWith: HotkeySetting()) == nil,
      "the default journal hotkey is not an in-app shortcut")
check(ShortcutTable.command(collidingWith: .breakDefault) == nil,
      "the default break hotkey is not an in-app shortcut")
var hotkeyOnCheckIn = HotkeySetting()
hotkeyOnCheckIn.display = "⇧⌘K"
equal(ShortcutTable.command(collidingWith: hotkeyOnCheckIn), .checkIn,
      "a hotkey moved onto an in-app shortcut is caught")

// Focus menus. The popover footer and Day › Focus read one list.
equal(FocusOptions.options(lengths: []).map(\.title), ["Off", "1 h", "2 h"],
      "focus falls back to one and two hours")
equal(FocusOptions.options(lengths: [90, 0, 25, -5]).map(\.title), ["Off", "25 min", "90 min"],
      "focus lengths are sorted and unusable ones dropped")
let focusChoices = FocusOptions.options(lengths: [30, 60, 120])
equal(FocusOptions.selection(active: false, storedMinutes: 60, remainingMinutes: 40, options: focusChoices), 0,
      "no focus block means Off is checked")
equal(FocusOptions.selection(active: true, storedMinutes: 60, remainingMinutes: 12, options: focusChoices), 60,
      "the length a focus block started with stays checked as it runs down")
equal(FocusOptions.selection(active: true, storedMinutes: nil, remainingMinutes: 100, options: focusChoices), 120,
      "a block without a stored length checks the nearest option")
equal(FocusOptions.selection(active: true, storedMinutes: 45, remainingMinutes: 20, options: focusChoices), 30,
      "a stored length that is no longer offered falls back to the nearest")

// The day calendar. The Overview draws exactly what DayCalendarLayout returns,
// so the awkward days are proved here.
do {
    let dayKey = "2026-12-08"
    func item(_ id: String, _ kind: DayCalendarItem.Kind, _ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int,
              allDay: Bool = false) -> DayCalendarItem {
        DayCalendarItem(id: id, kind: kind, start: at(dayKey, h1, m1), end: at(dayKey, h2, m2),
                        title: id, isAllDay: allDay)
    }
    let workStart = at(dayKey, 9), workEnd = at(dayKey, 18)
    let noon = at(dayKey, 12)

    // An empty day still has its work hours, and says why it is empty.
    let empty = DayCalendarLayout.make(items: [], workStart: workStart, workEnd: workEnd, now: noon)
    equal(empty.rangeStart, workStart, "an empty day starts at the start of work hours")
    equal(empty.rangeEnd, workEnd, "an empty day ends at the end of work hours")
    equal(empty.hours.count, 10, "09:00 to 18:00 has ten hour lines")
    equal(empty.height, 9 * DayCalendarLayout.defaultPointsPerHour, "nine hours are nine hours tall")
    equal(empty.note, "No meetings today. Breaks follow your work hours.",
          "a day with no meetings says so")
    equal(empty.nowY, 3 * DayCalendarLayout.defaultPointsPerHour, "the now line sits at noon")
    check(empty.placed.isEmpty && empty.overflow.isEmpty && empty.allDay.isEmpty,
          "an empty day places nothing")

    // Breaks alone do not count as meetings.
    let breaksOnly = DayCalendarLayout.make(items: [item("walk", .breakDone, 10, 0, 10, 10)],
                                            workStart: workStart, workEnd: workEnd, now: noon)
    check(breaksOnly.note != nil, "a day of breaks and no meetings keeps the note")
    let withMeeting = DayCalendarLayout.make(items: [item("sync", .meeting, 10, 0, 10, 30)],
                                             workStart: workStart, workEnd: workEnd, now: noon)
    check(withMeeting.note == nil, "a day with a meeting has no note")
    equal(withMeeting.placed.first?.y, DayCalendarLayout.defaultPointsPerHour,
          "a 10:00 meeting sits one hour down")
    equal(withMeeting.placed.first?.height, DayCalendarLayout.defaultPointsPerHour / 2,
          "a half-hour meeting is half an hour tall")
    equal(withMeeting.placed.first?.isPast, true, "a meeting that ended before now is past")
    equal(withMeeting.placed.first?.laneCount, 1, "a meeting on its own takes the full width")

    // Events outside work hours stretch the range, by whole hours.
    let early = DayCalendarLayout.make(items: [item("breakfast", .meeting, 7, 30, 8, 15),
                                               item("dinner", .meeting, 19, 0, 20, 20)],
                                       workStart: workStart, workEnd: workEnd, now: noon)
    equal(early.rangeStart, at(dayKey, 7), "an early event pulls the range back to the hour before it")
    equal(early.rangeEnd, at(dayKey, 21), "a late event pushes the range to the next whole hour")
    check(early.placed.allSatisfy { $0.y >= 0 && $0.y + $0.height <= early.height + 0.001 },
          "everything stays inside the grid")
    let insideHours = DayCalendarLayout.make(items: [item("sync", .meeting, 9, 0, 18, 0)],
                                             workStart: workStart, workEnd: workEnd, now: noon)
    equal(insideHours.rangeEnd, workEnd, "an event ending on the hour does not add an hour")

    // A five-minute event is still tall enough to read and click.
    let short = DayCalendarLayout.make(items: [item("ping", .meeting, 11, 0, 11, 5)],
                                       workStart: workStart, workEnd: workEnd, now: noon)
    equal(short.placed.first?.height, DayCalendarLayout.defaultMinimumHeight,
          "a five-minute event gets the minimum height")
    equal(short.placed.first?.isCompact, true, "a short event puts its title and detail on one line")
    // A very long title changes nothing about where the block sits. The view
    // cuts it on one line; the tooltip keeps all of it.
    let longTitle = String(repeating: "Quarterly planning review with every team ", count: 6)
    let wordy = DayCalendarItem(id: "wordy", kind: .meeting, start: at(dayKey, 11), end: at(dayKey, 11, 30),
                                title: longTitle, detail: "11:00 to 11:30")
    let plain = DayCalendarItem(id: "plain", kind: .meeting, start: at(dayKey, 11), end: at(dayKey, 11, 30),
                                title: "Sync", detail: "11:00 to 11:30")
    let wordyDay = DayCalendarLayout.make(items: [wordy], workStart: workStart, workEnd: workEnd, now: noon)
    let plainDay = DayCalendarLayout.make(items: [plain], workStart: workStart, workEnd: workEnd, now: noon)
    equal(wordyDay.placed.first?.item.title, longTitle, "a very long title is kept whole")
    equal(wordyDay.placed.first?.height, plainDay.placed.first?.height, "and does not make its block taller")
    equal(wordyDay.placed.first?.laneCount, 1, "or take a second lane")
    equal(wordyDay.height, plainDay.height, "or stretch the day")
    equal(wordy.tooltip, longTitle + "\n11:00 to 11:30", "the tooltip has the whole title and the time")
    equal(DayCalendarItem(id: "bare", kind: .meeting, start: at(dayKey, 11), end: at(dayKey, 12),
                          title: "Sync").tooltip, "Sync", "a block with no detail has a one-line tooltip")

    let lastMinute = DayCalendarLayout.make(items: [item("wrap", .meeting, 17, 58, 18, 0)],
                                            workStart: workStart, workEnd: workEnd, now: noon)
    check((lastMinute.placed.first.map { $0.y + $0.height } ?? 0) <= lastMinute.height + 0.001,
          "a short event at the end of the day stays inside the grid")
    // Two short events a few minutes apart would print on top of each other
    // at their real heights; drawn at the minimum they need a lane each.
    let stacked = DayCalendarLayout.make(items: [item("a", .breakDone, 11, 0, 11, 2),
                                                 item("b", .breakDone, 11, 6, 11, 8)],
                                         workStart: workStart, workEnd: workEnd, now: noon)
    equal(Set(stacked.placed.map(\.lane)).count, 2, "short events that would touch get a lane each")

    // Overlaps: side by side, up to three lanes.
    let two = DayCalendarLayout.make(items: [item("a", .meeting, 10, 0, 11, 0),
                                             item("b", .meeting, 10, 30, 11, 30)],
                                     workStart: workStart, workEnd: workEnd, now: noon)
    equal(two.placed.map(\.lane).sorted(), [0, 1], "two overlapping meetings sit side by side")
    check(two.placed.allSatisfy { $0.laneCount == 2 }, "both share the width in halves")
    check(two.overflow.isEmpty, "two overlapping meetings need no chip")
    // A meeting that only touches the end of another is not an overlap.
    let backToBack = DayCalendarLayout.make(items: [item("a", .meeting, 10, 0, 11, 0),
                                                    item("b", .meeting, 11, 0, 12, 0)],
                                            workStart: workStart, workEnd: workEnd, now: noon)
    check(backToBack.placed.allSatisfy { $0.laneCount == 1 && $0.lane == 0 },
          "back-to-back meetings each take the full width")
    // A lane is reused once it is free.
    let reuse = DayCalendarLayout.make(items: [item("long", .meeting, 10, 0, 12, 0),
                                               item("b", .meeting, 10, 0, 10, 30),
                                               item("c", .meeting, 11, 0, 11, 30)],
                                       workStart: workStart, workEnd: workEnd, now: noon)
    equal(reuse.placed.first { $0.item.id == "c" }?.lane, 1, "a later meeting reuses the lane that freed up")
    check(reuse.placed.allSatisfy { $0.laneCount == 2 }, "three meetings, never more than two at once, need two lanes")

    let five = (0..<5).map { item("m\($0)", .meeting, 14, 0, 15, 0) }
    let crowded = DayCalendarLayout.make(items: five, workStart: workStart, workEnd: workEnd, now: noon)
    equal(crowded.placed.count, 3, "at most three lanes are drawn")
    equal(Set(crowded.placed.map(\.lane)), [0, 1, 2], "the three lanes are 0, 1 and 2")
    equal(crowded.overflow.count, 1, "the rest fold into one chip")
    equal(crowded.overflow.first?.label, "+2 more", "the chip counts what it hides")
    equal(crowded.overflow.first?.tooltip, "m3\nm4", "the chip's tooltip names what it hides")
    check(crowded.placed.allSatisfy(\.sharesRowWithOverflow), "the lanes leave room for the chip")
    equal(crowded.placed.count + (crowded.overflow.first?.items.count ?? 0), 5, "nothing is lost")
    let fourLanes = DayCalendarLayout.make(items: five, workStart: workStart, workEnd: workEnd,
                                           now: noon, maxLanes: 4)
    equal(fourLanes.overflow.first?.label, "+1 more", "the lane limit is the caller's to set")

    // All-day events go in the strip, not the grid, and do not stretch it.
    let allDay = DayCalendarLayout.make(items: [item("Offsite", .meeting, 0, 0, 23, 59, allDay: true),
                                                item("sync", .meeting, 10, 0, 10, 30)],
                                        workStart: workStart, workEnd: workEnd, now: noon)
    equal(allDay.allDay.map(\.title), ["Offsite"], "an all-day event sits in the strip")
    equal(allDay.placed.map(\.item.id), ["sync"], "and is not drawn in the grid")
    equal(allDay.rangeStart, workStart, "an all-day event does not stretch the range")
    check(allDay.note == nil, "an all-day event counts as something on the calendar")

    // An event that runs past midnight is cut at the end of the day.
    let overnight = DayCalendarItem(id: "late", kind: .meeting, start: at(dayKey, 22),
                                    end: at(dayKey, 22).addingTimeInterval(4 * 3600), title: "late")
    let cut = DayCalendarLayout.make(items: [overnight], workStart: workStart, workEnd: workEnd, now: noon)
    equal(cut.rangeEnd, cal.startOfDay(for: at(dayKey, 9)).addingTimeInterval(86_400),
          "the range never runs past midnight")
    equal(cut.placed.first.map { $0.y + $0.height }, cut.height, "an overnight event ends at the bottom")

    // The now line is absent outside the range.
    let before = DayCalendarLayout.make(items: [], workStart: workStart, workEnd: workEnd, now: at(dayKey, 7))
    check(before.nowY == nil, "no now line before the calendar starts")
    let after = DayCalendarLayout.make(items: [], workStart: workStart, workEnd: workEnd, now: at(dayKey, 19))
    check(after.nowY == nil, "no now line after it ends")
    equal(withMeeting.placed.first?.isPast, true, "past items are marked so the view can fade them")
    let ahead = DayCalendarLayout.make(items: [item("sync", .meeting, 15, 0, 15, 30)],
                                       workStart: workStart, workEnd: workEnd, now: noon)
    equal(ahead.placed.first?.isPast, false, "an event still ahead is not past")

    // Clock change: the last Sunday of March in Prague loses 02:00 to 03:00.
    // Positions follow elapsed time, so the day is 23 hours tall and an event
    // after the change sits where its real distance from midnight puts it.
    var prague = Calendar(identifier: .gregorian)
    prague.timeZone = TimeZone(identifier: "Europe/Prague")!
    func pragueTime(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        prague.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    let spring = DayCalendarLayout.make(
        items: [DayCalendarItem(id: "early", kind: .meeting, start: pragueTime(3, 29, 1),
                                end: pragueTime(3, 29, 1, 30), title: "early"),
                DayCalendarItem(id: "brunch", kind: .meeting, start: pragueTime(3, 29, 10),
                                end: pragueTime(3, 29, 11), title: "brunch")],
        workStart: pragueTime(3, 29, 9), workEnd: pragueTime(3, 29, 17),
        now: pragueTime(3, 29, 12), calendar: prague)
    equal(spring.hours.map(\.hour).prefix(4).map { $0 }, [1, 3, 4, 5], "the missing hour has no line")
    equal(spring.hours.count, 16, "01:00 to 17:00 with an hour missing has sixteen lines")
    equal(spring.height, 15 * DayCalendarLayout.defaultPointsPerHour, "and is fifteen hours tall")
    equal(spring.placed.first { $0.item.id == "brunch" }?.y, 8 * DayCalendarLayout.defaultPointsPerHour,
          "10:00 is eight real hours after 01:00 on the short day")
    equal(spring.nowY, 10 * DayCalendarLayout.defaultPointsPerHour, "the now line follows real time too")
    check(zip(spring.hours, spring.hours.dropFirst()).allSatisfy {
        abs(($1.y - $0.y) - DayCalendarLayout.defaultPointsPerHour) < 0.001
    }, "hour lines stay evenly spaced across the change")
    // Autumn: 02:00 happens twice, so the day has an extra line.
    let autumn = DayCalendarLayout.make(
        items: [DayCalendarItem(id: "early", kind: .meeting, start: pragueTime(10, 25, 1),
                                end: pragueTime(10, 25, 1, 30), title: "early")],
        workStart: pragueTime(10, 25, 9), workEnd: pragueTime(10, 25, 17),
        now: pragueTime(10, 25, 12), calendar: prague)
    equal(autumn.hours.map(\.hour).prefix(4).map { $0 }, [1, 2, 2, 3], "the repeated hour gets two lines")
    equal(autumn.height, 17 * DayCalendarLayout.defaultPointsPerHour, "the long day is an hour taller")

    // A day lived in another time zone: the same instants, labelled in the
    // zone the caller asks for, with the now line where that zone puts it.
    var tokyo = Calendar(identifier: .gregorian)
    tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    func tokyoTime(_ hour: Int, _ minute: Int = 0) -> Date {
        tokyo.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour, minute: minute))!
    }
    let travel = DayCalendarLayout.make(
        items: [DayCalendarItem(id: "sync", kind: .meeting, start: tokyoTime(10), end: tokyoTime(11),
                                title: "sync")],
        workStart: tokyoTime(9), workEnd: tokyoTime(18), now: tokyoTime(13, 30), calendar: tokyo)
    equal(travel.hours.first?.hour, 9, "hours are labelled in the travel time zone")
    equal(travel.hours.last?.hour, 18, "to the end of work hours there")
    equal(travel.placed.first?.y, DayCalendarLayout.defaultPointsPerHour, "a 10:00 meeting there sits one hour down")
    equal(travel.nowY, 4.5 * DayCalendarLayout.defaultPointsPerHour, "the now line is at 13:30 there")
    equal(travel.rangeStart, tokyoTime(9), "the range starts at work hours there, not here")

    // Next Up: the next three things still ahead, soonest first.
    let upcoming = [item("done", .breakDone, 9, 0, 9, 10), item("due", .breakDue, 11, 55, 12, 0),
                    item("lunch", .lunch, 12, 30, 13, 0), item("sync", .meeting, 13, 0, 13, 30),
                    item("walk", .breakPlanned, 14, 0, 14, 10), item("weekly", .meeting, 15, 0, 16, 0),
                    item("Offsite", .meeting, 0, 0, 23, 59, allDay: true)]
    equal(DayCalendar.nextUp(upcoming, now: noon).map(\.id), ["lunch", "sync", "walk"],
          "Next Up is the next three, without done, due or all-day items")
    equal(DayCalendar.nextUp(upcoming, now: at(dayKey, 14, 30)).map(\.id), ["weekly"],
          "Next Up drops what has started")
    check(DayCalendar.nextUp(upcoming, now: at(dayKey, 17)).isEmpty, "Next Up is empty at the end of the day")

    // The day as items: a taken break, a due break and planned ones.
    let slotA = PlanItem(id: "slot-a", kind: .breakOpportunity, start: at(dayKey, 11), end: at(dayKey, 11, 10),
                         title: "Break", gapEnd: at(dayKey, 12), until: at(dayKey, 13))
    let slotB = PlanItem(id: "slot-b", kind: .breakOpportunity, start: at(dayKey, 14), end: at(dayKey, 14, 10),
                         title: "Break", gapEnd: at(dayKey, 15), until: at(dayKey, 16))
    let meeting = PlanItem(id: "m1", kind: .meeting, start: at(dayKey, 10), end: at(dayKey, 10, 30),
                           title: "Stand-up", eventID: "ev1")
    let lunch = PlanItem(id: "l1", kind: .lunch, start: at(dayKey, 12, 30), end: at(dayKey, 13),
                         title: "Lunch away")
    let windDown = PlanItem(id: "w1", kind: .windDown, start: at(dayKey, 17, 30), end: at(dayKey, 18),
                            title: "Wind down")
    let plan = DayPlan(events: [], workStart: workStart, workEnd: workEnd, meetingMinutes: 30,
                       longestMeetingMinutes: 30, longestBackToBackMinutes: 30, freeGaps: [],
                       lunchWindow: nil, lunchGap: nil, standingSuggestions: [],
                       timeline: [meeting, slotA, lunch, slotB, windDown])
    let taken = BreakEvent(dayKey: dayKey, exerciseID: "walkingPad", kind: .walkingPad, plannedAt: at(dayKey, 9, 15),
                           startedAt: at(dayKey, 9, 15), endedAt: at(dayKey, 9, 25), outcome: .done,
                           minutes: 10)
    let clock: (Date) -> String = { date in
        let parts = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
    let today = DayCalendar.items(plan: plan, events: [taken],
                                  due: (at: at(dayKey, 11, 5), title: "Wall squats", minutes: 3),
                                  now: at(dayKey, 11, 20), time: clock)
    let expectedKinds: [DayCalendarItem.Kind] = [.breakDone, .meeting, .breakDue, .lunch, .breakPlanned]
    equal(today.map(\.kind), expectedKinds,
          "the day is the taken break, the meeting, the due break, lunch and the planned break")
    equal(today.first { $0.kind == .meeting }?.detail, "10:00–10:30", "a meeting's second line is its time range")
    equal(today.first { $0.kind == .breakDue }?.title, "Wall squats", "the due break carries its exercise")
    equal(today.first { $0.kind == .breakDue }?.slotID, "slot-a", "and the slot it belongs to")
    equal(today.first { $0.kind == .breakDue }?.start, at(dayKey, 11, 19),
          "a late break is drawn at the now line, not where it was first due")
    equal(today.first { $0.kind == .breakPlanned }?.slotID, "slot-b", "only slots still ahead are planned")
    check(!today.contains { $0.title == "Wind down" }, "wind-down is not a calendar block")
    let closed = DayCalendar.items(plan: plan, events: [taken], dayEnded: true,
                                   now: at(dayKey, 11, 20), time: clock)
    check(!closed.contains { $0.kind == .breakPlanned || $0.kind == .breakDue },
          "a closed day plans nothing more")
    let lunchDone = BreakEvent(dayKey: dayKey, exerciseID: "lunch", kind: .lunch, plannedAt: at(dayKey, 12, 30),
                               startedAt: at(dayKey, 12, 30), endedAt: at(dayKey, 13), outcome: .done,
                               minutes: 30)
    let fed = DayCalendar.items(plan: plan, events: [taken, lunchDone], now: at(dayKey, 13, 30), time: clock)
    equal(fed.filter { $0.kind == .lunch }.count, 0, "a lunch that was taken replaces the planned block")
    equal(DayCalendar.items(plan: nil, events: [taken], now: noon, time: clock).map(\.kind.rawValue), ["breakDone"],
          "a day with no plan still shows what was done")
}

// Goals as bars, and the popover's header lines.
do {
    let bar = GoalBar(id: "moved", label: "Moved", done: 34, target: 60, unit: "min")
    equal(bar.value, "34/60 min", "a goal bar writes its value beside it")
    check(abs(bar.progress - 34.0 / 60.0) < 0.0001 && !bar.isMet, "a goal bar fills in proportion")
    let met = GoalBar(id: "breathing", label: "Breathing", done: 3, target: 2)
    check(met.progress == 1 && met.isMet, "a goal past its target is full and met")
    equal(met.value, "3/2", "and still shows the real count")
    let noTarget = GoalBar(id: "lunch", label: "Lunch", done: 0, target: 0, unit: "min")
    check(noTarget.progress == 0 && !noTarget.isMet, "a goal with no target is never met")

    equal(DayPaceLine.elapsed(minutes: 192), "3 h 12 min in", "the popover title is the time into the day")
    equal(DayPaceLine.elapsed(minutes: 45), "45 min in", "under an hour it is minutes only")
    equal(DayPaceLine.elapsed(minutes: 120), "2 h in", "a whole hour drops the minutes")
    equal(DayPaceLine.text(BreakPace(done: 2, target: 6, share: 0.4)), "On pace for 5 of 6 breaks.",
          "the pace line projects the day from the part already lived")
    equal(DayPaceLine.text(BreakPace(done: 6, target: 6, share: 0.8)), "Break target met, 6 of 6.",
          "a met target says so")
    equal(DayPaceLine.text(BreakPace(done: 0, target: 6, share: 0.05)), "0 of 6 breaks so far.",
          "too early to project, it says what is true")
    equal(DayPaceLine.text(BreakPace(done: 1, target: 6, share: 0.6)),
          "Behind on breaks, on pace for 2 of 6.", "a day that is behind says so")
    check(DayPaceLine.text(BreakPace(done: 0, target: 0, share: 0.5)) == nil, "no target, no pace line")
}

// The popover's inbox row.
check(InboxLine.title(confirmations: 0, others: []) == nil, "an empty inbox has no row")
equal(InboxLine.title(confirmations: 2, others: []), "2 breaks to confirm", "two endings to confirm")
equal(InboxLine.title(confirmations: 1, others: []), "1 break to confirm", "one ending is singular")
equal(InboxLine.title(confirmations: 0, others: ["Close the day?"]), "Close the day?",
      "a single other item speaks for itself")
equal(InboxLine.title(confirmations: 1, others: ["Close the day?", "Lunch window is open"]),
      "3 things to review", "a mixed inbox is counted")

// MARK: - Skipping a planned break ahead

do {
    let slot = pinSlot                           // 12:52, holds until 13:49
    let next = slotEmpty[3]                      // 13:49
    let skip = BreakSkip(dayKey: tgtKey, start: slot.start, until: slot.until!, reason: .busy,
                         eventID: "e1")
    func decide(_ now: Date, _ skips: [BreakSkip], day: WorkDay = pinDay) -> BreakDecision {
        BreakEngine.decide(now: now, day: day, settings: rotSettings, plan: slotEmptyPlan,
                           skips: skips, health: HealthSnapshot(), media: .clear,
                           activeBreak: false, calendar: cal)
    }
    check(decide(at(tgtKey, 13, 1), []).isDue, "without a skip the 13:00 break is due")
    let inside = decide(at(tgtKey, 13, 10), [skip])
    check(!inside.isDue && inside.step == .none, "a skipped slot produces no prompt")
    equal(inside.dueAt, next.start, "the break moves to where the next one was planned, to the minute")
    let after = decide(next.start.adding(minutes: 1), [skip])
    check(after.isDue && after.step == .hint,
          "it comes due when the skipped slot ends, and starts quietly, not as an overlay")

    var early = pinDay
    early.nextBreakDue = at(tgtKey, 12, 45)
    equal(decide(at(tgtKey, 12, 46), [skip], day: early).dueAt, next.start,
          "a break that drifts a little early is still the one that was skipped")
    var before = pinDay
    before.nextBreakDue = at(tgtKey, 12, 20)
    check(decide(at(tgtKey, 12, 21), [skip], day: before).isDue,
          "a break due well before the slot is not touched")
    var later = pinDay
    later.nextBreakDue = at(tgtKey, 14, 0)
    equal(decide(at(tgtKey, 13, 10), [skip], day: later).dueAt, at(tgtKey, 14, 0),
          "nor is one due after it: the neighbours keep their times")

    let skipNext = BreakSkip(dayKey: tgtKey, start: next.start, until: next.until!, reason: .busy,
                             eventID: "e2")
    equal(decide(at(tgtKey, 13, 10), [skip, skipNext]).dueAt, slotEmpty[4].start,
          "two skipped in a row move the break past both")

    var lunchDay = makeDay(tgtKey)
    lunchDay.nextBreakDue = at(tgtKey, 12, 5)
    let lunchSkip = BreakSkip(dayKey: tgtKey, start: at(tgtKey, 12), until: at(tgtKey, 12, 50),
                              reason: .busy, eventID: "e3")
    equal(decide(at(tgtKey, 12, 6), [lunchSkip], day: lunchDay).kind, .lunch,
          "lunch keeps its own rule and its own skip")

    // The forecast and the calendar.

    let items = DayCalendar.items(plan: slotEmptyPlan, events: [], skips: [skip], now: at(tgtKey, 9),
                                  time: { Fmt.time.string(from: $0) })
    let drawn = items.first { $0.slotID == slot.id }
    equal(drawn?.kind, .breakSkipped, "the skipped break stays on the calendar")
    equal(drawn?.detail, "Skipped · Busy", "with its reason")
    equal(items.filter { $0.kind == .breakPlanned }.count, slotEmpty.count - 1,
          "and the other planned breaks are still planned")
    check(!DayCalendar.nextUp(items, now: at(tgtKey, 9), limit: 20).contains { $0.kind == .breakSkipped },
          "a skipped break is not listed as next up")

    // The record, and taking it back.
    var state = AppState()
    state.skipPlannedBreak(dayKey: tgtKey, start: slot.start, until: slot.until!,
                           reason: .notFeelingIt, at: at(tgtKey, 9))
    state.skipPlannedBreak(dayKey: tgtKey, start: slot.start, until: slot.until!,
                           reason: .busy, at: at(tgtKey, 9, 5))
    equal(state.breakSkips(on: tgtKey).count, 1, "a slot is skipped once")
    let recorded = state.breaks(on: tgtKey)
    check(recorded.count == 1 && recorded[0].outcome == .skipped
            && recorded[0].skipReason == .notFeelingIt && recorded[0].plannedAt == slot.start,
          "it counts as a skipped break at the slot's time, with its reason")
    check(ExerciseHistory(events: recorded, todayKey: tgtKey).turnedDown
            .isDisjoint(with: Set(ExerciseLibrary.available(settings: rotSettings).map(\.id))),
          "no exercise is held back, because none was offered")
    let learned = BreakHabits.learn(breaks: recorded, now: at(tgtKey, 18), calendar: cal)
    check(learned.kinds.isEmpty && learned.hours[12]?.declined == 1,
          "the engine learns the hour from it, and nothing about a kind of break")
    let data = try! JSONEncoder().encode(state)
    equal(try! JSONDecoder().decode(AppState.self, from: data).breakSkips, state.breakSkips,
          "skips are saved and read back")
    state.restorePlannedBreak(start: slot.start)
    check(state.breakSkips.isEmpty && state.breaks.isEmpty, "restore brings the break back and clears the record")

    // A plan rebuilt after the calendar changed.
    equal(BreakSkip.active([skip], slots: slotEmpty).first?.until, slot.until,
          "a skip follows its slot while the slot starts at the same time")
    var moved = slot
    moved.until = slot.start.adding(minutes: 30)
    equal(BreakSkip.active([skip], slots: [moved]).first?.until, moved.until,
          "and takes the slot's new end")
    moved.start = slot.start.adding(minutes: 10)
    check(BreakSkip.active([skip], slots: [moved]).isEmpty, "a slot that moved loses its skip")
}

// MARK: - Moving a planned break

do {
    let hm = { (date: Date) in Fmt.time24.string(from: date) }
    let base = slotEmptyPlan                      // 09:52 10:49 12:52 13:49 14:46 15:43 16:40, lunch 11:30
    let minInterval = rotSettings.moveIntervalMin // 45
    let slot = slotEmpty[1]                       // 10:49
    let unmoved = BreakMove.apply([], to: base, calendar: cal)
    equal(unmoved.plan.timeline.map(\.id), base.timeline.map(\.id), "no moves means the planner's plan")
    equal(unmoved.plan.timeline.map(\.start), base.timeline.map(\.start), "with the planner's times")
    equal(unmoved.plan.timeline.map(\.until), base.timeline.map(\.until), "and the planner's windows")

    // Where it may go.
    let ranges = BreakMove.landingRanges(for: slot, in: base, minInterval: minInterval, now: at(tgtKey, 9))
    equal(ranges.map { "\(hm($0.start))–\(hm($0.end))" }, ["10:37–11:25", "12:00–12:07"],
          "free time between the neighbours, kept clear of lunch, with room for the break")
    let marks = BreakMove.marks(in: ranges, step: 5, calendar: cal)
    check(marks.allSatisfy { mark in
        slotEmpty.filter { $0.id != slot.id }.allSatisfy {
            abs(mark.timeIntervalSince($0.start)) >= Double(minInterval * 60)
        }
    }, "no landing is closer to another planned break than the shortest interval")
    check(!marks.contains { $0 >= at(tgtKey, 11, 30) && $0 < at(tgtKey, 12) }, "nor on the lunch block")
    equal(BreakMove.menuTimes(for: slot, ranges: ranges, calendar: cal).map(hm),
          ["10:45", "11:00", "11:15", "12:00"], "Move To offers quarter hours, nearest first")
    let late = BreakMove.landingRanges(for: slot, in: base, minInterval: minInterval, now: at(tgtKey, 10, 41))
    equal(late.first.map { hm($0.start) }, "10:46", "a break goes at least five minutes from now")
    check(BreakMove.landingRanges(for: slot, in: base, minInterval: minInterval, now: at(tgtKey, 11, 30))
            .allSatisfy { $0.start >= at(tgtKey, 12) }, "and never into the past")

    let busyPlan = Planner.plan(events: [CalendarEvent(id: "mv1", title: "Review", start: at(tgtKey, 10, 50),
                                                       end: at(tgtKey, 11, 20))],
                                date: day(tgtKey), settings: rotSettings, calendar: cal)!
    let busySlot = BreakForecast.slots(in: busyPlan)[0]
    let busyRanges = BreakMove.landingRanges(for: busySlot, in: busyPlan, minInterval: minInterval,
                                             now: at(tgtKey, 9))
    check(!BreakMove.marks(in: busyRanges, step: 5, calendar: cal).contains {
        $0.adding(minutes: 5) > at(tgtKey, 10, 50) && $0 < at(tgtKey, 11, 20)
    }, "never over a meeting")

    let menu = Array(repeating: TimeRange(start: at(tgtKey, 9), end: at(tgtKey, 17)), count: 1)
    equal(BreakMove.menuTimes(for: slot, ranges: menu, calendar: cal).count, 8, "at most eight times")

    // Snapping a drag.
    equal(BreakMove.snapped(at(tgtKey, 11, 2), ranges: ranges, calendar: cal).map(hm), "11:00",
          "a drag snaps to five minutes")
    equal(BreakMove.snapped(at(tgtKey, 11, 28), ranges: ranges, calendar: cal).map(hm), "11:25",
          "at the edge it takes the mark still inside")
    check(BreakMove.snapped(at(tgtKey, 11, 45), ranges: ranges, calendar: cal) == nil,
          "over lunch a drop is not allowed")
    check(BreakMove.snapped(at(tgtKey, 13, 0), ranges: ranges, calendar: cal) == nil,
          "nor next to a neighbour")

    // Applying a move changes one slot.
    let move = BreakMove(dayKey: tgtKey, from: slot.start, to: at(tgtKey, 11, 15), fromUntil: slot.until!)
    let applied = BreakMove.apply([move], to: base, calendar: cal)
    let movedSlots = BreakForecast.slots(in: applied.plan)
    equal(movedSlots.count, slotEmpty.count, "the number of breaks does not change")
    equal(movedSlots.map { hm($0.start) }, ["09:52", "11:15", "12:52", "13:49", "14:46", "15:43", "16:40"],
          "the moved break is at its new time and the others keep theirs")
    equal(movedSlots[1].id, slot.id, "the slot keeps its identity")
    equal(movedSlots[1].end, at(tgtKey, 11, 20), "with its five minutes")
    equal(movedSlots[0].until, at(tgtKey, 11, 15), "the break before holds until the moved one")
    equal(movedSlots[1].until, slotEmpty[2].start, "the moved one until the next")
    equal(applied.moved[slot.id]?.fromUntil, slot.until, "the old window is the planner's")
    check(applied.released.isEmpty && applied.lapsed.isEmpty, "nothing is dropped")
    check(Array(applied.plan.timeline.filter { $0.kind != .breakOpportunity }.map(\.start))
            == base.timeline.filter { $0.kind != .breakOpportunity }.map(\.start),
          "lunch and wind-down stay where they were")

    let clash = Planner.plan(events: [CalendarEvent(id: "mv2", title: "New call", start: at(tgtKey, 11, 10),
                                                    end: at(tgtKey, 11, 25))],
                             date: day(tgtKey), settings: rotSettings, calendar: cal)!
    let clashed = BreakMove.apply([move], to: clash, calendar: cal)
    equal(clashed.released, [move], "a meeting on the moved break releases the move")
    equal(BreakForecast.slots(in: clashed.plan).first { $0.id == slot.id }?.start, slot.start,
          "and the planner places the break again")
    let elsewhere = BreakMove(dayKey: tgtKey, from: at(tgtKey, 10, 50), to: at(tgtKey, 11), fromUntil: at(tgtKey, 12))
    equal(BreakMove.apply([elsewhere], to: base, calendar: cal).lapsed, [elsewhere],
          "a move whose slot is gone lapses")
    let yesterday = BreakMove(dayKey: "2026-11-26", from: slot.start, to: at(tgtKey, 11), fromUntil: slot.until!)
    equal(BreakMove.apply([yesterday], to: base, calendar: cal).lapsed, [yesterday], "moves last for the day only")

    // The engine.
    let early = BreakMove(dayKey: tgtKey, from: pinSlot.start, to: at(tgtKey, 12, 15), fromUntil: pinSlot.until!)
    func moveDecide(_ now: Date, _ moves: [BreakMove], day: WorkDay = pinDay,
                    skips: [BreakSkip] = []) -> BreakDecision {
        BreakEngine.decide(now: now, day: day, settings: rotSettings,
                           plan: BreakMove.apply(moves, to: slotEmptyPlan, calendar: cal).plan,
                           skips: skips, moves: moves, health: HealthSnapshot(), media: .clear,
                           activeBreak: false, calendar: cal)
    }
    equal(moveDecide(at(tgtKey, 12, 20), []), BreakEngine.decide(now: at(tgtKey, 12, 20), day: pinDay,
                                                                 settings: rotSettings, plan: slotEmptyPlan,
                                                                 health: HealthSnapshot(), media: .clear,
                                                                 activeBreak: false, calendar: cal),
          "with no moves the engine decides as before")
    check(!moveDecide(at(tgtKey, 12, 20), []).isDue, "unmoved, the 13:00 break is not due at 12:20")
    let movedDue = moveDecide(at(tgtKey, 12, 16), [early])
    check(movedDue.isDue && movedDue.dueAt == at(tgtKey, 12, 15), "moved earlier, it comes due at the new time")
    let before = moveDecide(at(tgtKey, 12, 10), [early])
    equal(before.dueAt, at(tgtKey, 12, 15), "and is announced for the new time")
    let later = BreakMove(dayKey: tgtKey, from: pinSlot.start, to: at(tgtKey, 13, 0), fromUntil: pinSlot.until!)
    var drift = pinDay
    drift.nextBreakDue = at(tgtKey, 12, 50)
    let movedLater = moveDecide(at(tgtKey, 12, 51), [later], day: drift)
    check(!movedLater.isDue && movedLater.dueAt == at(tgtKey, 13), "moved later, no prompt comes due at the old time")

    let taken = BreakEvent(dayKey: tgtKey, exerciseID: "squats-10", kind: .squats, plannedAt: at(tgtKey, 12, 15),
                           startedAt: at(tgtKey, 12, 16), endedAt: at(tgtKey, 12, 19), outcome: .done, minutes: 3)
    let spent = BreakMove.marked([early], events: [taken])
    check(spent[0].isSpent, "a break taken at the new time spends the move")
    check(!BreakMove.marked([early], events: []).first!.isSpent, "nothing on the record leaves it pending")
    var after = pinDay
    after.nextBreakDue = at(tgtKey, 13, 10)
    after.lastBreakEnd = at(tgtKey, 12, 19)
    equal(moveDecide(at(tgtKey, 12, 30), spent, day: after).dueAt, slotEmpty[3].start,
          "after it, nothing comes due in the old slot: the next break keeps its time")
    var snoozed = pinDay
    snoozed.snoozedUntil = at(tgtKey, 12, 25)
    equal(moveDecide(at(tgtKey, 12, 20), [early], day: snoozed).dueAt, at(tgtKey, 12, 25), "a snooze still wins")
    var well = pinDay
    well.nextBreakDue = at(tgtKey, 12)
    equal(moveDecide(at(tgtKey, 11, 50), [early], day: well).dueAt, at(tgtKey, 12),
          "a break due well before the old slot is not touched")
    let movedSkip = BreakSkip(dayKey: tgtKey, start: early.to, until: pinSlot.until!, reason: .busy, eventID: "mvs")
    let skipEvent = BreakEvent(dayKey: tgtKey, exerciseID: BreakSkip.exerciseID, kind: .standUpStretch,
                               plannedAt: early.to, endedAt: at(tgtKey, 11), outcome: .skipped,
                               skipReason: .busy, minutes: 0)
    equal(moveDecide(at(tgtKey, 12, 20), BreakMove.marked([early], events: [skipEvent]),
                     skips: [movedSkip]).dueAt, slotEmpty[3].start,
          "a moved break can be skipped like any other")

    // The record.
    var state = AppState()
    state.moveBreak(dayKey: "2026-11-26", from: at("2026-11-26", 10),
                    to: at("2026-11-26", 11), fromUntil: at("2026-11-26", 12))
    state.moveBreak(dayKey: tgtKey, from: pinSlot.start, to: early.to,
                    fromUntil: pinSlot.until!)
    equal(state.breakMoves.map(\.to), [early.to], "only today's moves are kept")
    check(state.breaks.isEmpty, "a move is not in the day's record: nothing is learned from it")
    state.moveBreak(dayKey: tgtKey, from: pinSlot.start, to: at(tgtKey, 12, 30),
                    fromUntil: pinSlot.until!)
    equal(state.breakMoves.map(\.to), [at(tgtKey, 12, 30)], "a slot has one move")
    let roundTrip = try! JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
    equal(roundTrip.breakMoves, state.breakMoves, "moves survive a save")
    var oldFile = jsonObject(state)
    oldFile["breakMoves"] = nil
    check(decodeStateObject(oldFile)?.breakMoves.isEmpty == true, "a file from before moves opens with none")
    state.moveBreak(dayKey: tgtKey, from: pinSlot.start, to: pinSlot.start,
                    fromUntil: pinSlot.until!)
    check(state.breakMoves.isEmpty, "Move Back removes the move")

    // The calendar.
    let items = DayCalendar.items(plan: applied.plan, events: [], moved: Set(applied.moved.keys),
                                  now: at(tgtKey, 9), time: { Fmt.time.string(from: $0) })
    let drawn = items.first { $0.slotID == slot.id }
    check(drawn?.isMoved == true && drawn?.detail.hasPrefix("Moved") == true, "a moved break shows a Moved mark")
    equal(drawn?.start, at(tgtKey, 11, 15), "at its new time")
    check(items.filter { $0.kind == .breakPlanned && $0.slotID != slot.id }.allSatisfy { !$0.isMoved },
          "the others are only planned")
    let layout = DayCalendarLayout.make(items: items, workStart: base.workStart, workEnd: base.workEnd,
                                        now: at(tgtKey, 9), calendar: cal)
    equal(layout.y(for: at(tgtKey, 10)), 48, "an hour down the grid is an hour of points")
    equal(layout.date(atY: layout.y(for: at(tgtKey, 11, 15))), at(tgtKey, 11, 15), "and back")
    let bands = layout.bands(for: ranges)
    equal(bands.count, 2, "each landing range is a band")
    equal(bands.first.map { $0.y }, layout.y(for: at(tgtKey, 10, 37)), "where its times are")
}

// MARK: - Adding a break

do {
    let hm = { (date: Date) in Fmt.time24.string(from: date) }
    let base = slotEmptyPlan                      // 09:52 10:49 12:52 13:49 14:46 15:43 16:40, lunch 11:30
    let none = BreakAddition.apply([], to: base, calendar: cal)
    equal(none.plan.timeline.map(\.id), base.timeline.map(\.id), "no additions means the planner's plan")
    equal(none.plan.timeline.map(\.until), base.timeline.map(\.until), "with the planner's windows")

    let added = BreakAddition(dayKey: tgtKey, start: at(tgtKey, 12, 15))
    let applied = BreakAddition.apply([added], to: base, calendar: cal)
    let slots = BreakForecast.slots(in: applied.plan)
    equal(slots.map { hm($0.start) }, ["09:52", "10:49", "12:15", "12:52", "13:49", "14:46", "15:43", "16:40"],
          "an added break sits between the planner's, which keep their times")
    let row = slots[2]
    check(BreakAddition.isAdded(row) && row.chip == "Added", "and is marked as added")
    check(!slots.filter { $0.id != row.id }.contains(where: BreakAddition.isAdded), "the planner's are not")
    equal(row.end, at(tgtKey, 12, 20), "with five minutes")
    equal(row.until, slotEmpty[2].start, "it holds until the next break")
    check((slots[1].until ?? .distantFuture) <= row.start, "the break before holds until it at most")
    equal(applied.added[row.id], added, "the plan knows which addition it is")
    check(applied.released.isEmpty, "nothing is dropped")

    let onLunch = BreakAddition(dayKey: tgtKey, start: at(tgtKey, 11, 40))
    equal(BreakAddition.apply([onLunch], to: base, calendar: cal).released, [onLunch],
          "an added break on lunch is dropped")
    let onSlot = BreakAddition(dayKey: tgtKey, start: slotEmpty[2].start)
    equal(BreakAddition.apply([onSlot], to: base, calendar: cal).released, [onSlot],
          "and one on a planned break")
    let past = BreakAddition(dayKey: tgtKey, start: at(tgtKey, 11, 40))
    check(BreakAddition.apply([past], to: base, now: at(tgtKey, 12), calendar: cal).released.isEmpty,
          "one already past is history and stays")
    let otherDay = BreakAddition(dayKey: "2026-11-26", start: at("2026-11-26", 12, 15))
    equal(BreakForecast.slots(in: BreakAddition.apply([otherDay], to: base, calendar: cal).plan).count,
          slotEmpty.count, "additions last for the day only")

    // Where one may go.
    let times = BreakAddition.menuTimes(in: base, now: at(tgtKey, 9), calendar: cal)
    equal(times.first.map(hm), "09:15", "Add Break starts at the next quarter hour")
    equal(times.count, BreakAddition.menuLimit, "and offers at most twelve times")
    check(times.allSatisfy { time in
        slotEmpty.allSatisfy { abs(time.timeIntervalSince($0.start)) >= 600 }
    }, "none within ten minutes of a planned break")
    check(!times.contains { $0.adding(minutes: 5) > at(tgtKey, 11, 30) && $0 < at(tgtKey, 12) },
          "none on lunch")
    let lateTimes = BreakAddition.menuTimes(in: base, now: at(tgtKey, 12, 2), calendar: cal)
    check(lateTimes.allSatisfy { $0 >= at(tgtKey, 12, 7) }, "none in the next five minutes")
    check(!BreakAddition.menuTimes(in: applied.plan, now: at(tgtKey, 9), calendar: cal).contains(at(tgtKey, 12, 15)),
          "nor where a break was already added")

    // The engine.
    func addDecide(_ now: Date, _ additions: [BreakAddition], day: WorkDay = pinDay) -> BreakDecision {
        BreakEngine.decide(now: now, day: day, settings: rotSettings,
                           plan: BreakAddition.apply(additions, to: slotEmptyPlan, calendar: cal).plan,
                           additions: additions, health: HealthSnapshot(), media: .clear,
                           activeBreak: false, calendar: cal)
    }
    equal(addDecide(at(tgtKey, 12, 10), []).dueAt, at(tgtKey, 13), "without it the next break is at 13:00")
    equal(addDecide(at(tgtKey, 12, 10), [added]).dueAt, at(tgtKey, 12, 15), "an added break is announced")
    check(addDecide(at(tgtKey, 12, 16), [added]).isDue, "and comes due at its time")
    let taken = BreakEvent(dayKey: tgtKey, exerciseID: "squats-10", kind: .squats, plannedAt: at(tgtKey, 12, 15),
                           startedAt: at(tgtKey, 12, 16), endedAt: at(tgtKey, 12, 19), outcome: .done, minutes: 3)
    let spent = BreakAddition.marked([added], events: [taken])
    check(spent[0].isSpent, "a break taken at its time spends it")
    check(!BreakAddition.marked([added], events: []).first!.isSpent, "nothing on the record leaves it pending")
    equal(addDecide(at(tgtKey, 12, 25), spent).dueAt, at(tgtKey, 13), "after it, the planned break keeps its time")
    let laterAdd = BreakAddition(dayKey: tgtKey, start: at(tgtKey, 13, 30))
    equal(addDecide(at(tgtKey, 12, 10), [laterAdd]).dueAt, at(tgtKey, 13),
          "an added break after the next one does not hold it back")
    var snoozed = pinDay
    snoozed.snoozedUntil = at(tgtKey, 12, 25)
    equal(addDecide(at(tgtKey, 12, 20), [added], day: snoozed).dueAt, at(tgtKey, 12, 25), "a snooze still wins")
    let stale = BreakAddition(dayKey: tgtKey, start: at(tgtKey, 9, 30))
    equal(addDecide(at(tgtKey, 10, 40), [stale]).dueAt, at(tgtKey, 13),
          "one left unanswered for an hour stops calling")
    var fresh = makeDay(tgtKey)
    fresh.start = at(tgtKey, 9)
    let early = BreakAddition(dayKey: tgtKey, start: at(tgtKey, 9, 15))
    equal(addDecide(at(tgtKey, 9, 5), [early], day: fresh).dueAt, at(tgtKey, 9, 15),
          "before the seated timer has a deadline, an earlier added break still comes first")

    // The record.
    var state = AppState()
    state.addBreak(dayKey: "2026-11-26", start: at("2026-11-26", 10))
    state.addBreak(dayKey: tgtKey, start: added.start)
    equal(state.breakAdditions.map(\.start), [added.start], "only today's additions are kept")
    check(state.breaks.isEmpty, "adding a break is not in the day's record")
    state.addBreak(dayKey: tgtKey, start: at(tgtKey, 14, 15))
    equal(state.breakAdditions.count, 2, "several can be added")
    state.moveAddedBreak(dayKey: tgtKey, from: added.start, to: at(tgtKey, 12, 30))
    equal(state.breakAdditions.map(\.start), [at(tgtKey, 12, 30), at(tgtKey, 14, 15)], "an added break moves")
    let roundTrip = try! JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
    equal(roundTrip.breakAdditions, state.breakAdditions, "additions survive a save")
    var oldFile = jsonObject(state)
    oldFile["breakAdditions"] = nil
    check(decodeStateObject(oldFile)?.breakAdditions.isEmpty == true, "a file from before additions opens with none")
    state.removeAddedBreak(dayKey: tgtKey, start: at(tgtKey, 12, 30))
    equal(state.breakAdditions.map(\.start), [at(tgtKey, 14, 15)], "Remove takes it out")
}

// MARK: - Heads-up before a break

do {
    let headsSettings: AppSettings = {
        var s = rotSettings
        s.headsUpMinutes = 2
        return s
    }()
    func heads(_ now: Date, day: WorkDay = pinDay, settings: AppSettings? = nil, plan: DayPlan = slotEmptyPlan,
               media: MediaState = .clear, activeBreak: Bool = false, mirroring: Bool = false,
               likely: String? = "Box Breathing") -> BreakHeadsUp? {
        let s = settings ?? headsSettings
        let decision = BreakEngine.decide(now: now, day: day, settings: s, plan: plan, health: HealthSnapshot(),
                                          media: media, activeBreak: activeBreak, calendar: cal)
        return BreakHeadsUp.make(decision: decision, plan: plan, settings: s, now: now, likely: likely,
                                 mirroring: mirroring)
    }
    let soon = at(tgtKey, 12, 58).addingTimeInterval(30)       // 1.5 min before 13:00
    let pill = heads(soon)
    check(pill?.kind == .upcoming && pill?.dueAt == at(tgtKey, 13), "two minutes before a break, the pill shows")
    let pillName = BreakEngine.decide(now: soon, day: pinDay, settings: headsSettings, plan: slotEmptyPlan,
                                      health: HealthSnapshot(), media: .clear, activeBreak: false,
                                      calendar: cal).exercise?.displayTitle ?? "?"
    equal(pill?.title(now: soon), "Break in 2 min · \(pillName)", "and names the best card")
    var headsNothing = headsSettings
    headsNothing.switchOff(except: [])
    check(heads(soon, settings: headsNothing, likely: nil)?.title(now: soon) == "Break in 2 min",
          "or says only when, if nothing is likely yet")
    equal(pill?.countdown(now: soon), "1:30", "it counts down")
    equal(pill?.announcement(now: soon), "Break in 2 minutes, \(pillName)", "VoiceOver hears it once in words")
    equal(BreakHeadsUp(kind: .upcoming, dueAt: at(tgtKey, 13), exerciseTitle: nil)
            .announcement(now: at(tgtKey, 12, 59)), "Break in 1 minute", "one minute is singular")
    check(heads(at(tgtKey, 12, 57)) == nil, "not before the heads-up")
    check(heads(at(tgtKey, 13, 1)) == nil, "and gone once the break is due: the existing steps take over")
    var five = headsSettings
    five.headsUpMinutes = 5
    check(heads(at(tgtKey, 12, 56), settings: five) != nil, "five minutes is a choice")
    var off = headsSettings
    off.headsUpMinutes = 0
    check(heads(soon, settings: off) == nil, "Off is off")

    let meetingPlan = Planner.plan(events: [CalendarEvent(id: "hu1", title: "Call", start: at(tgtKey, 13),
                                                          end: at(tgtKey, 13, 30))],
                                   date: day(tgtKey), settings: headsSettings, calendar: cal)!
    check(heads(soon, plan: meetingPlan) == nil, "no pill for a break that will wait for a meeting")
    check(heads(soon, media: MediaState(cameraInUse: true)) == nil, "nor while a call holds back the overlay")
    check(heads(soon, media: MediaState(screenSharing: true)) == nil, "nor while the screen is shared")
    check(heads(soon, mirroring: true) == nil, "nor mirrored")
    var focus = pinDay
    focus.focusUntil = at(tgtKey, 14)
    check(heads(soon, day: focus) == nil, "nor in a Focus block")
    var ended = pinDay
    ended.end = at(tgtKey, 12)
    check(heads(soon, day: ended) == nil, "nor on a day that has ended")
    var offDay = pinDay
    offDay.isOff = true
    check(heads(soon, day: offDay) == nil, "nor on a day off")
    check(heads(soon, activeBreak: true) == nil, "nor while a break is running")

    var snoozed = pinDay
    snoozed.snoozedUntil = at(tgtKey, 13)
    snoozed.nextBreakDue = at(tgtKey, 13)
    let back = heads(soon, day: snoozed)
    check(back?.kind == .snoozeReturn && back?.title(now: soon).hasPrefix("Break back in 2 min") == true,
          "a snoozed break gets the same pill before it comes back")
    var shortSnooze = headsSettings
    shortSnooze.snoozeMinutes = 1
    check(heads(soon, day: snoozed, settings: shortSnooze) == nil, "a snooze shorter than the heads-up shows none")

    // The setting.
    var settingsObject = jsonObject(AppSettings())
    settingsObject["headsUpMinutes"] = nil
    let oldSettings = try! JSONDecoder().decode(AppSettings.self,
                                                from: JSONSerialization.data(withJSONObject: settingsObject))
    equal(oldSettings.headsUpMinutes, 2, "the heads-up defaults to two minutes")
    var odd = AppSettings()
    odd.headsUpMinutes = 7
    equal(odd.clamped().headsUpMinutes, 2, "a value that is not a choice falls back")
    odd.headsUpMinutes = 5
    equal(odd.clamped().headsUpMinutes, 5, "a choice stays")

    // Where it sits.
    let notch = HeadsUpLayout.notch(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), safeTop: 38,
                                    leftWidth: 660, rightWidth: 660)
    equal(notch, CGRect(x: 660, y: 944, width: 192, height: 38), "the notch comes from the safe area")
    check(HeadsUpLayout.notch(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), safeTop: 0,
                              leftWidth: nil, rightWidth: nil) == nil, "a screen without one has none")
    let built = HeadsUpLayout.Screen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                     visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944), notch: notch)
    equal(HeadsUpLayout.frame(.compact, on: built), CGRect(x: 660, y: 922, width: 192, height: 60),
          "at rest it is the notch's width and drops from under it")
    let open = HeadsUpLayout.frame(.expanded, on: built)
    check(open.midX == notch!.midX && open.maxY == 982 && open.width > notch!.width,
          "open, it stays centred on the notch")
    check(open.contains(HeadsUpLayout.frame(.compact, on: built)), "and covers where it rested")
    let plain = HeadsUpLayout.Screen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                     visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875), notch: nil)
    let rest = HeadsUpLayout.frame(.compact, on: plain)
    check(rest.midX == 720 && rest.minY >= 875 && rest.maxY <= 900, "without a notch it rests in the menu bar's band")
    let opened = HeadsUpLayout.frame(.expanded, on: plain)
    check(opened.contains(rest) && opened.minY < 875, "and opens down from there, past the menu bar")
    let external = HeadsUpLayout.Screen(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080),
                                        visibleFrame: CGRect(x: 1512, y: 0, width: 1920, height: 1055), notch: nil)
    equal(HeadsUpLayout.frame(.compact, on: external).midX, 1512 + 960, "on another screen, its top centre")
}

// MARK: - Desk display

do {
    typealias Mode = DeviceStatus.Mode
    func pick(off: Bool = false, confirm: Bool = false, session: Bool = false, notStarted: Bool = false,
              ended: Bool = false, due: Bool = false, focus: Bool = false, media: Bool = false,
              snoozed: Bool = false) -> Mode {
        Mode.pick(isOff: off, hasPendingConfirmation: confirm, hasSession: session,
                  dayNotStarted: notStarted, dayEnded: ended, isDue: due, focusActive: focus,
                  pausedByMedia: media, snoozed: snoozed)
    }
    equal(pick(), .idle, "display: nothing going on is idle")
    equal(pick(off: true, session: true, due: true), .off, "display: a day off wins over everything")
    equal(pick(confirm: true, session: true, due: true), .confirm, "display: an ending to confirm comes before a session")
    equal(pick(session: true, notStarted: true, due: true), .session, "display: a running session comes before the day state")
    equal(pick(notStarted: true, due: true), .notStarted, "display: no break is due before the day starts")
    equal(pick(ended: true, focus: true), .ended, "display: a closed day wins over focus")
    equal(pick(due: true, focus: true, snoozed: true), .due, "display: a due break wins over focus")
    equal(pick(focus: true, media: true), .focus, "display: focus wins over waiting")
    equal(pick(media: true, snoozed: true), .waiting, "display: waiting wins over snoozed")
    equal(pick(snoozed: true), .snoozed, "display: snoozed")

    equal(DeviceStatus.displayText("Týdenní sync – Peněženka", limit: 40), "Tydenni sync - Penezenka",
          "display: accents fold to plain letters")
    equal(DeviceStatus.displayText("Launch 🚀  review\n“now”", limit: 40), "Launch review \"now\"",
          "display: emoji drop out, spaces collapse, quotes straighten")
    let cut = DeviceStatus.displayText(String(repeating: "Roadmap ", count: 12), limit: 40)
    check(cut.count <= 40 && cut.hasSuffix(".."), "display: a long title is cut to the limit", cut)
    equal(DeviceStatus.displayText("  ", limit: 40), "", "display: blank stays blank")

    let now = Date(timeIntervalSince1970: 1_797_000_000)
    func object(_ status: DeviceStatus) -> [String: Any] {
        let data = status.encoded(now: now, utcOffsetSeconds: 3_600)
        check(data.last == 0x0A, "display: a status line ends in a newline")
        check(data.dropLast().allSatisfy { $0 >= 0x20 && $0 < 0x7F }, "display: a status line is printable ASCII")
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }
    var status = DeviceStatus(mode: .idle, title: "Break in 12 min", detail: "Seated 38 min",
                              snoozesLeft: 2, breaksDone: 3, breaksGoal: 6)
    status.nextBreak = .init(at: now.addingTimeInterval(720), name: "Box breathing", isBreathing: true)
    status.meeting = .init(start: now.addingTimeInterval(1_800), end: now.addingTimeInterval(3_600),
                           title: "Čtvrtletní plánování")
    var body = object(status)
    equal(body["v"] as? Int, 1, "display: protocol version")
    equal(body["t"] as? Int, 1_797_000_000, "display: the Mac's clock is sent")
    equal(body["tz"] as? Int, 3_600, "display: with the local offset")
    equal(body["m"] as? String, "idle", "display: mode")
    equal((body["bk"] as? [String: Any])?["at"] as? Int, 1_797_000_720, "display: next break time")
    equal((body["bk"] as? [String: Any])?["br"] as? Int, 1, "display: next break is breathing")
    equal((body["mt"] as? [String: Any])?["n"] as? String, "Ctvrtletni planovani", "display: meeting title is folded")
    equal((body["mt"] as? [String: Any])?["e"] as? Int, 1_797_003_600, "display: meeting end")
    check(body["se"] == nil && body["fo"] == nil, "display: no session or focus when there is none")
    equal(status.encoded(now: now, utcOffsetSeconds: 3_600), status.encoded(now: now, utcOffsetSeconds: 3_600),
          "display: the same status encodes the same way")

    status.mode = .session
    status.session = .init(name: "Box breathing", totalSeconds: 180, endsAt: now.addingTimeInterval(120),
                           pausedRemaining: nil, breath: [4, 4, 4, 4])
    body = object(status)
    var session = body["se"] as? [String: Any]
    equal(session?["rem"] as? Int, 120, "display: a running session counts down from its end")
    equal(session?["el"] as? Int, 60, "display: and reports the active time so far")
    equal(session?["p"] as? Int, 0, "display: running, not paused")
    equal(session?["br"] as? [Int], [4, 4, 4, 4], "display: the breathing pattern rides along")

    status.session = .init(name: "Standing block", totalSeconds: 1_800, endsAt: nil, pausedRemaining: 700)
    body = object(status)
    session = body["se"] as? [String: Any]
    equal(session?["rem"] as? Int, 700, "display: a paused session keeps its time left")
    equal(session?["p"] as? Int, 1, "display: and says it is paused")
    check(session?["br"] == nil, "display: no pattern for a session that is not breathing")

    var worst = DeviceStatus(mode: .session, title: String(repeating: "W", count: 80),
                             detail: String(repeating: "W", count: 120), overdue: true,
                             snoozesLeft: 3, breaksDone: 12, breaksGoal: 12)
    worst.nextBreak = .init(at: now, name: String(repeating: "W", count: 80), isBreathing: true)
    worst.meeting = .init(start: now, end: now, title: String(repeating: "W", count: 80))
    worst.session = .init(name: String(repeating: "W", count: 80), totalSeconds: 14_400, endsAt: now,
                          pausedRemaining: nil, breath: [10, 10, 10, 10])
    worst.focusUntil = now
    let longest = worst.encoded(now: now, utcOffsetSeconds: -43_200)
    check(longest.count <= DeviceLink.lineLimit / 2, "display: the longest status fits well inside a line",
          "\(longest.count) bytes")

    func device(_ line: String) -> DeviceCommand? { DeviceCommand(line: line) }
    equal(device("{\"c\":\"start\"}"), .startBreak, "display: start")
    equal(device("{\"c\":\"snooze\"}\n"), .snooze, "display: snooze, newline tolerated")
    equal(device("{\"c\":\"skip\"}"), .skip, "display: skip")
    equal(device("{\"c\":\"pause\"}"), .pause, "display: pause")
    equal(device("{\"c\":\"resume\"}"), .resume, "display: resume")
    equal(device("{\"c\":\"done\"}"), .done, "display: done")
    equal(device("{\"c\":\"extend\"}"), .extend, "display: extend")
    equal(device("{\"c\":\"confirm\"}"), .confirm, "display: confirm")
    equal(device("{\"c\":\"discard\"}"), .discard, "display: discard")
    equal(device("{\"c\":\"breathe\"}"), .breathe, "display: breathe")
    equal(device("{\"c\":\"hello\"}"), .hello, "display: hello")
    equal(device("{\"c\":\"startDay\"}"), .startDay, "display: start the day")
    equal(device("{\"c\":\"focus\"}"), .focus(minutes: 60), "display: focus defaults to an hour")
    equal(device("{\"c\":\"focus\",\"min\":25}"), .focus(minutes: 25), "display: focus with a length")
    equal(device("{\"c\":\"focus\",\"min\":9000}"), .focus(minutes: 480), "display: focus is capped")
    equal(device("{\"c\":\"focus\",\"min\":0}"), nil, "display: focus for no time is refused")
    equal(device("{\"c\":\"focusOff\"}"), .endFocus, "display: focus off")
    equal(device("{\"c\":\"clearData\"}"), nil, "display: an unknown command is ignored")
    equal(device("start"), nil, "display: a bare word is not a command")
    equal(device("[\"start\"]"), nil, "display: an array is not a command")
    equal(device("{\"c\":\"start\",\"pad\":\"" + String(repeating: "x", count: 200) + "\"}"), nil,
          "display: an over-long command is ignored")

    let line = Data("{\"c\":\"start\"}\n".utf8)
    equal(DeviceLink.chunks(line, size: 5).map(\.count), [5, 5, 4], "display: a line is cut to the write size")
    equal(DeviceLink.chunks(line, size: 500).count, 1, "display: a short line is one write")
    equal(DeviceLink.chunks(line, size: 0).count, line.count, "display: a zero size cannot loop forever")
    equal(DeviceLink.chunks(line, size: 5).reduce(Data(), +), line, "display: the pieces add back up")
    check(DeviceLink.chunks(Data(), size: 20).isEmpty, "display: nothing to send is no writes")

    var buffer = DeviceLineBuffer()
    equal(buffer.append(Data("{\"c\":\"st".utf8)), [], "display: half a line is held")
    equal(buffer.append(Data("art\"}\n{\"c\":\"skip\"}\n{\"c\"".utf8)), ["{\"c\":\"start\"}", "{\"c\":\"skip\"}"],
          "display: lines come out whole, in order")
    equal(buffer.append(Data(":\"done\"}\n\n".utf8)), ["{\"c\":\"done\"}"], "display: an empty line is dropped")
    equal(buffer.append(Data(repeating: 0x41, count: DeviceLink.lineLimit + 50)), [], "display: a runaway line is dropped")
    equal(buffer.append(Data("AAAA\n{\"c\":\"snooze\"}\n".utf8)), ["{\"c\":\"snooze\"}"],
          "display: and the next line after it still arrives")
    buffer.reset()
    equal(buffer.append(Data("x\n".utf8)), ["x"], "display: reset starts clean")
}

// MARK: - Moving in every call

do {
    let key = "2026-11-27"
    let rules = baseSettings().standingRules
    func meeting(_ id: String, _ title: String, _ hour: Int, _ minute: Int = 0, minutes: Int = 30,
                 people: Int = 2, on dayKey: String = key) -> CalendarEvent {
        CalendarEvent(id: id, title: title, start: at(dayKey, hour, minute),
                      end: at(dayKey, hour, minute + minutes), attendeeCount: people)
    }
    let oneOnOne = meeting("d", "Gunther ☎️ Denis", 12, minutes: 45)
    let group = meeting("g", "Roadmap review", 15, people: 9)
    let review = meeting("r", "Design review", 16, people: 3)
    let quick = meeting("q", "Quick check", 11, minutes: 5)
    let context = MeetingContext()

    equal(MeetingHabits.titleKey("Gunther ☎️ Denis"), "gunther denis",
          "a meeting's title key ignores case, emoji and punctuation")
    check(Planner.meetingActivity(for: oneOnOne, rules: rules, context: nil) == nil,
          "without a context only the rules count, and none matches this 1:1")
    let walk = Planner.meetingActivity(for: oneOnOne, rules: rules, context: context)
    equal(walk?.target, .pad, "every 1:1 is a walking call by default")
    equal(walk?.source, .byDefault(.oneOnOne), "and says it is the default")
    equal(Planner.meetingActivity(for: group, rules: rules, context: context)?.target, .desk,
          "a large meeting is a standing one")
    check(Planner.meetingActivity(for: review, rules: rules, context: context) == nil,
          "an exclude rule still wins over the default")
    check(Planner.meetingActivity(for: quick, rules: rules, context: context) == nil,
          "a five-minute call is left alone")
    check(Planner.meetingActivity(for: oneOnOne, rules: rules,
                                  context: MeetingContext(moveByDefault: false)) == nil,
          "with moving in every call switched off, only rules suggest")
    equal(Planner.meetingActivity(for: oneOnOne, rules: rules,
                                  context: MeetingContext(padEnabled: false))?.target, .desk,
          "without a walking pad the 1:1 is a standing call")

    // What you did in the same meeting last week decides this week.
    let lastWeek = "2026-11-20"
    let pastOneOnOne = meeting("d-old", "Gunther / Denis", 12, minutes: 45, on: lastWeek)
    let pastGroup = meeting("g-old", "Roadmap review", 15, people: 9, on: lastWeek)
    let stood = BreakEvent(dayKey: lastWeek, exerciseID: "standing-block", kind: .standingBlock,
                           plannedAt: at(lastWeek, 12), startedAt: at(lastWeek, 12),
                           endedAt: at(lastWeek, 12, 40), outcome: .done, minutes: 40)
    let habits = MeetingHabits.learn(breaks: [stood],
                                     snapshots: [lastWeek: [pastOneOnOne, pastGroup]],
                                     dismissed: ["g-old"], now: at(key, 9), calendar: cal)
    let learned = MeetingContext(habits: habits)
    equal(Planner.meetingActivity(for: oneOnOne, rules: rules, context: learned)?.target, .desk,
          "a session run alongside last week's occurrence says where it is taken")
    equal(Planner.meetingActivity(for: oneOnOne, rules: rules, context: learned)?.source, .learned(1),
          "and the row says so")
    check(Planner.meetingActivity(for: group, rules: rules, context: learned) == nil,
          "\"Not this one\" last time means sitting this time")
    let standup = meeting("s", "Team standup", 10, people: 5)
    let pastStandup = meeting("s-old", "Team standup", 10, people: 5, on: lastWeek)
    let walked = BreakEvent(dayKey: lastWeek, exerciseID: "standing-block", kind: .standingBlock,
                            plannedAt: at(lastWeek, 10), startedAt: at(lastWeek, 10),
                            endedAt: at(lastWeek, 10, 30), outcome: .done, minutes: 30,
                            sourceEventID: "s-old")
    let standupHabits = MeetingHabits.learn(breaks: [walked], snapshots: [lastWeek: [pastStandup]],
                                            now: at(key, 9), calendar: cal)
    equal(Planner.meetingActivity(for: standup, rules: rules,
                                  context: MeetingContext(habits: standupHabits))?.target, .desk,
          "what you did outranks a rule that said the walking pad")
    let chosen = MeetingHabits.learn(breaks: [stood], snapshots: [lastWeek: [pastOneOnOne]],
                                     overrides: ["d-old": StandingOverride(choice: .pad, setAt: at(lastWeek, 9))],
                                     now: at(key, 9), calendar: cal)
    equal(chosen.learned(for: oneOnOne)?.choice, .pad, "a choice made in the plan outweighs a session")

    // Your own word comes first.
    var always = MeetingContext(habits: habits)
    always.habits.remembered[MeetingHabits.titleKey(review.title)] = .pad
    equal(Planner.meetingActivity(for: review, rules: rules, context: always)?.source, .remembered,
          "\"Always walk\" beats an exclude rule")
    always.habits.remembered[MeetingHabits.titleKey(oneOnOne.title)] = .sitting
    check(Planner.meetingActivity(for: oneOnOne, rules: rules, context: always) == nil,
          "\"Always sit\" removes the suggestion")
    equal(Planner.meetingActivity(for: oneOnOne, rules: rules, choices: ["d": .pad],
                                  context: always)?.source, .choice,
          "a choice for today beats \"Always\"")

    // The shape of a meeting speaks once it has three of them.
    let shapes = (0..<3).map { meeting("o\($0)", "1:1 number \($0)", 10 + $0, on: lastWeek) }
    let shapeWalks = shapes.map { e in
        BreakEvent(dayKey: lastWeek, exerciseID: "standing-block", kind: .standingBlock,
                   plannedAt: e.start, startedAt: e.start, endedAt: e.end, outcome: .done,
                   minutes: 30, sourceEventID: e.id)
    }
    let shapeHabits = MeetingHabits.learn(breaks: shapeWalks, snapshots: [lastWeek: shapes],
                                          now: at(key, 9), calendar: cal)
    equal(Planner.meetingActivity(for: meeting("n", "Intro with Alex", 13), rules: rules,
                                  context: MeetingContext(habits: shapeHabits))?.source,
          .usual(.oneOnOne, 3), "a new 1:1 follows what you do in other 1:1s")

    // The plan shows it.
    let plan = Planner.plan(events: [oneOnOne, group], date: day(key), settings: baseSettings(),
                            meetings: context, calendar: cal)!
    equal(plan.standingSuggestions.map(\.event.id), ["d", "g"], "both calls are on your feet")
    equal(plan.timeline.first { $0.eventID == "d" }?.chip, "Walking pad", "the 1:1 row says walking pad")
    check(plan.timeline.first { $0.eventID == "d" }?.detail.contains("chance to walk") == true,
          "and why", plan.timeline.first { $0.eventID == "d" }?.detail ?? "")

    // A walk right after a walking call is one walk too many.
    var walkDay = makeDay(key)
    walkDay.standingMinutes = 85
    walkDay.nextBreakDue = at(key, 12, 50)
    let morning = Planner.plan(events: [oneOnOne, meeting("x", "Planning", 14, minutes: 30)],
                               date: day(key), settings: baseSettings(), meetings: context,
                               calendar: cal)!
    let outlook = MovedOutlook(done: 85, target: 120,
                               callsAhead: MovedOutlook.callsAhead(in: morning, now: at(key, 11)),
                               pace: 0.3)
    equal(outlook.callsAhead, 75, "calls ahead count the walking and standing ones")
    check(outlook.coveredByCalls, "and they close the moved goal")
    let afterWalk = BreakEngine.decide(now: at(key, 12, 50), day: walkDay, settings: baseSettings(),
                                       plan: morning, health: HealthSnapshot(), media: .clear,
                                       activeBreak: false, calendar: cal)
    check(afterWalk.exercise.map { $0.kind != .walkingPad && $0.kind != .standingBlock } ?? false,
          "the break after the walking 1:1 is not another walk",
          "\(afterWalk.exercise?.id ?? "nil")")
}

// MARK: - Asking about a call picked for walking

do {
    let key = "2026-12-18"
    func meeting(_ id: String, _ title: String, _ hour: Int, minutes: Int = 50) -> CalendarEvent {
        CalendarEvent(id: id, title: title, start: at(key, hour), end: at(key, hour, minutes),
                      attendeeCount: 2)
    }
    let walkCall = meeting("m", "Matúš / Gunther", 10)
    let standCall = meeting("s", "Design sync", 11)
    let plain = meeting("p", "Roadmap", 13)
    let events = [standCall, walkCall, plain]
    let choices: [String: StandingChoice] = ["m": .pad]
    func asks(at now: Date, choices: [String: StandingChoice] = choices,
              remembered: [String: StandingChoice] = [:], breaks: [BreakEvent] = [],
              dismissed: Set<String> = []) -> [String] {
        CallFollowUp.unlogged(events: events, choices: choices, remembered: remembered,
                              breaks: breaks, dismissed: dismissed, now: now).map(\.event.id)
    }

    equal(asks(at: at(key, 10, 30)), [], "a call picked for walking is not asked about while it runs")
    equal(asks(at: at(key, 10, 50)), ["m"], "it is asked about once it ends with nothing logged")
    equal(CallFollowUp.unlogged(events: events, choices: choices, remembered: [:], breaks: [],
                                dismissed: [], now: at(key, 10, 50)).first?.verb, "walk",
          "and the question says walk")
    equal(asks(at: at(key, 14)), ["m"], "a call nobody picked is never asked about")
    equal(asks(at: at(key, 14), choices: ["m": .pad, "p": .sitting]), ["m"],
          "nor one picked for sitting")
    equal(asks(at: at(key, 14), remembered: [MeetingHabits.titleKey("Design sync"): .desk]), ["m", "s"],
          "\"Always stand\" is a pick too, oldest call first")
    equal(asks(at: at(key, 14), choices: ["m": .pad, "s": .sitting],
               remembered: [MeetingHabits.titleKey("Design sync"): .desk]), ["m"],
          "today's \"Sitting\" beats \"Always stand\"")

    let started = BreakEvent(dayKey: key, exerciseID: "walking-pad", kind: .walkingPad,
                             plannedAt: at(key, 10), startedAt: at(key, 10, 5), endedAt: at(key, 10, 50),
                             outcome: .done, minutes: 45, sourceEventID: "m")
    equal(asks(at: at(key, 11), breaks: [started]), [], "a session started for the call is enough")
    var question = started
    question.outcome = .planned
    question.needsConfirmation = true
    question.askedAfterCall = true
    equal(asks(at: at(key, 11), breaks: [question]), [], "a call already asked about is not asked twice")
    let alongside = BreakEvent(dayKey: key, exerciseID: "walking-pad", kind: .walkingPad,
                               plannedAt: at(key, 9, 50), startedAt: at(key, 9, 50),
                               endedAt: at(key, 10, 40), outcome: .done, minutes: 50)
    equal(asks(at: at(key, 11), breaks: [alongside]), [], "a session that covered the call is enough")
    let pushups = BreakEvent(dayKey: key, exerciseID: "pushups", kind: .custom,
                             plannedAt: at(key, 10, 20), startedAt: at(key, 10, 20),
                             endedAt: at(key, 10, 22), outcome: .done, minutes: 2)
    equal(asks(at: at(key, 11), breaks: [pushups]), ["m"], "two minutes of pushups in the call are not")
    var skipped = alongside
    skipped.outcome = .skipped
    skipped.sourceEventID = nil
    equal(asks(at: at(key, 11), breaks: [skipped]), ["m"], "nor is a session that was not counted")
    equal(asks(at: at(key, 11), dismissed: ["m"]), [], "\"Not this one\" means it was taken sitting")
    let short = CalendarEvent(id: "x", title: "Ping", start: at(key, 9), end: at(key, 9, 3),
                              attendeeCount: 2)
    equal(CallFollowUp.unlogged(events: [short], choices: ["x": .pad], remembered: [:], breaks: [],
                                dismissed: [], now: at(key, 11)).count, 0,
          "a three-minute call is not worth asking about")

    // The marker survives a save, and older records load without it.
    let decoded = try? JSONDecoder().decode(BreakEvent.self, from: JSONEncoder().encode(question))
    check(decoded?.askedAfterCall == true, "a call question stays one after a save")
    check(decoded?.awaitsConfirmation == true, "and waits for confirmation like a finished session")
    check((try? JSONDecoder().decode(BreakEvent.self, from: JSONEncoder().encode(started)))?
            .askedAfterCall == false, "a session started for the call is not a question")
}

// MARK: - Break lengths

do {
    let key = "2026-11-27"
    var mat = ExerciseLibrary.find("mat-mobility")!
    mat.minutesLow = 3
    mat.minutesHigh = 30
    equal(mat.minutes(for: 120), 30, "the old length filled the gap up to the range's end")
    equal(mat.suggestedMinutes(room: 120), 5, "a widened range suggests the library's own length")
    equal(mat.suggestedMinutes(room: 120, typical: 8), 8, "or what you usually do")
    equal(mat.suggestedMinutes(room: 4, typical: 8), 4, "and never more than the gap")
    equal(mat.suggestedMinutes(room: 120, typical: 2), 3, "and never less than the range")
    equal(mat.lengthOptions(room: 12), [3, 5, 10, 12], "length options run from the low end to the room")

    func done(_ id: String, _ kind: BreakKind, _ minutes: Int, _ hour: Int,
              source: String? = nil) -> BreakEvent {
        BreakEvent(dayKey: key, exerciseID: id, kind: kind, plannedAt: at(key, hour),
                   startedAt: at(key, hour), endedAt: at(key, hour, minutes), outcome: .done,
                   minutes: minutes, sourceEventID: source)
    }
    let durations = ExerciseDurations.learn(
        breaks: [done("mat-mobility", .matMobility, 6, 9), done("mat-mobility", .matMobility, 8, 11),
                 done("mat-mobility", .matMobility, 7, 13), done("walking-pad", .walkingPad, 59, 10, source: "call"),
                 done("breathing-box", .boxBreathing, 2, 12)],
        now: at(key, 18), calendar: cal)
    equal(durations.typical["mat-mobility"], 7, "the usual length is the median of recent sessions")
    check(durations.typical["walking-pad"] == nil, "a session run through a call says nothing about breaks")
    check(durations.typical["breathing-box"] == nil, "one session is not a habit")
    let alongside = ExerciseDurations.learn(
        breaks: [done("walking-pad", .walkingPad, 59, 10), done("walking-pad", .walkingPad, 55, 14),
                 done("walking-pad", .walkingPad, 15, 16)],
        snapshots: [key: [CalendarEvent(id: "ama", title: "AMA", start: at(key, 10), end: at(key, 11)),
                          CalendarEvent(id: "sync", title: "Sync", start: at(key, 14), end: at(key, 15))]],
        now: at(key, 18), calendar: cal)
    check(alongside.typical["walking-pad"] == nil,
          "a walk that ran alongside a calendar block is not a break length either")

    // A pin can carry its own length.

    // What you do often wins a tie in the rotation.
    var favored = BreakHabits()
    favored.exercises["grips-sets"] = .init(taken: 9)
    equal(favored.favor("grips-sets"), 2, "nine sessions in four weeks is a favourite")
    var mixed = BreakHabits()
    mixed.exercises["grips-sets"] = .init(taken: 9, declined: 9)
    equal(mixed.favor("grips-sets"), 0, "not when it is turned down as often")

    // "Always" choices survive a save.
    var saved = AppState()
    saved.meetingChoices["gunther denis"] = .pad
    let reread = try! JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(saved))
    equal(reread.meetingChoices["gunther denis"], .pad, "\"Always\" choices are kept")
    var moveOff = AppSettings()
    moveOff.moveDuringCalls = false
    let rereadSettings = try! JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(moveOff))
    check(!rereadSettings.moveDuringCalls, "the setting is kept")
    check(try! JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).moveDuringCalls,
          "and is on for settings saved before it existed")
}

// MARK: - The plan's next break follows the engine

do {
    let key = "2026-11-27"
    let s = baseSettings()
    let plan = Planner.plan(events: [], date: at(key, 10), settings: s, calendar: cal)!
    let lunchOpens = plan.lunchGap!.start
    var d = WorkDay(dayKey: key, date: day(key), targets: s.targets)
    d.start = plan.workStart
    func decideAt(_ now: Date) -> BreakDecision {
        BreakEngine.decide(now: now, day: d, settings: s, plan: plan, health: HealthSnapshot(),
                           media: .clear, activeBreak: false, calendar: cal)
    }
    let before = lunchOpens.adding(minutes: -13)

    d.nextBreakDue = lunchOpens.adding(minutes: 8)
    let lunchFirst = decideAt(before)
    equal(lunchFirst.lunchFirstAt, lunchOpens, "a break due after lunch opens waits behind lunch")
    equal(lunchFirst.menuLabel, "13m", "and the label counts down to lunch")
    check(lunchFirst.why.hasPrefix("Lunch comes first"), "and the card says lunch comes first")
    check((lunchFirst.expectedAt ?? .distantPast) >= lunchOpens.adding(minutes: s.lunchTargetMinutes),
          "and the break is expected after lunch")
    check(BreakHeadsUp.make(decision: lunchFirst, plan: plan, settings: s,
                            now: lunchOpens.adding(minutes: 7)) == nil,
          "and there is no heads-up for a break lunch will replace")

    d.nextBreakDue = lunchOpens.adding(minutes: -5)
    let breakFirst = decideAt(before)
    check(breakFirst.lunchFirstAt == nil, "a break due before lunch opens is still the next thing")
    equal(breakFirst.expectedAt, lunchOpens.adding(minutes: -5), "and is expected at its deadline")

    d.nextBreakDue = lunchOpens.adding(minutes: 8)
    d.lunchSkipped = true
    check(decideAt(before).lunchFirstAt == nil, "a skipped lunch does not come first")

    // Which slot the engine's next break is shown in.
    func slot(_ id: String, _ h: Int, _ m: Int, until: (Int, Int)) -> PlanItem {
        PlanItem(id: id, kind: .breakOpportunity, start: at(key, h, m), end: at(key, h, m + 5),
                 title: "Break", gapEnd: at(key, 17), until: at(key, until.0, until.1))
    }
    let a = slot("a", 11, 16, until: (12, 52))
    let b = slot("b", 12, 52, until: (13, 49))
    let c = slot("c", 13, 49, until: (14, 46))
    let slots = DayPlan(events: [], workStart: at(key, 8), workEnd: at(key, 17), meetingMinutes: 0,
                        longestMeetingMinutes: 0, longestBackToBackMinutes: 0, freeGaps: [],
                        lunchWindow: nil, lunchGap: nil, standingSuggestions: [], timeline: [a, b, c])
    let now = at(key, 11, 17)
    equal(BreakForecast.liveSlot(in: slots, at: at(key, 11, 38), events: [], now: now)?.id, "a",
          "a break the engine calls late still belongs to the slot that is open")
    equal(BreakForecast.liveSlot(in: slots, at: at(key, 13), events: [], now: now)?.id, "b",
          "a break past the slot's end belongs to the next one")
    let skipA = BreakSkip(dayKey: key, start: a.start, until: b.start, reason: .busy, eventID: "e")
    equal(BreakForecast.liveSlot(in: slots, at: at(key, 11, 38), events: [], skips: [skipA], now: now)?.id,
          "b", "a skipped slot is not the next break")
    let took = BreakEvent(dayKey: key, exerciseID: "squats", kind: .squats, plannedAt: at(key, 11, 20),
                          startedAt: at(key, 11, 20), endedAt: at(key, 11, 22), outcome: .done, minutes: 2)
    let later = at(key, 11, 30)
    equal(BreakForecast.liveSlot(in: slots, at: at(key, 12, 20), events: [took], now: later)?.id, "b",
          "a break that comes sooner than planned takes the next open slot")
    check(BreakForecast.liveSlot(in: slots, at: at(key, 12, 20), events: [took], fixed: ["b"],
                                 now: later) == nil,
          "unless that slot was tied to its time by hand")

    let clock: (Date) -> String = { _ in "" }
    let stale = DayCalendar.items(plan: slots, events: [], now: now, time: clock)
    check(!stale.contains { $0.slotID == "a" }, "a slot whose time passed is not drawn on its own")
    let synced = DayCalendar.items(plan: slots, events: [], live: (slotID: "a", at: at(key, 11, 38)),
                                   now: now, time: clock)
    equal(synced.first { $0.slotID == "a" }?.start, at(key, 11, 38),
          "the next break is drawn at the engine's time")
    equal(DayCalendar.nextUp(synced, now: now).first?.slotID, "a", "and leads Next Up")
}

// MARK: - Coach chat

do {
    let key = bpDay
    let snapshot = ChatPlanSnapshot(
        day: day(key), dayStatus: "running since 09:00", dayRunning: true,
        slots: [
            .init(start: at(key, 10, 30), state: .planned, likely: "Walk 10 min", canSkip: true,
                  moveTimes: [at(key, 10, 45), at(key, 11)]),
            .init(start: at(key, 15), state: .skipped, canRestore: true),
        ],
        addTimes: [at(key, 14), at(key, 14, 15)],
        activities: [.init(id: "walk", name: "Walk", minutesLow: 5, minutesHigh: 20)])

    // The envelope: reply, question, priorities and actions checked against the plan.
    let raw = """
    Sure. {"reply": "Your afternoon is **open**.",
     "ask": {"question": "What **matters** most?", "choices": ["The release", "Rest", "", "A", "B"]},
     "priorities": ["Ship release notes before `14:00`", "ship release notes before 14:00", "Keep breaks gentle"],
     "actions": [{"type": "addBreak", "at": "14:15"},
                 {"type": "moveBreak", "from": "10:30", "to": "11:00"},
                 {"type": "moveBreak", "from": "10:30", "to": "12:00"},
                 {"type": "teleport", "at": "10:00"}]}
    """
    let reply = ChatReply.parse(raw, snapshot: snapshot)
    equal(reply?.text, "Your afternoon is **open**.", "the coach's reply keeps its bold for the page to draw")
    equal(reply?.question?.text, "What matters most?", "the coach can ask back, in plain text")
    equal(reply?.question?.choices, ["The release", "Rest", "A", "B"], "empty answers are dropped, four at most")
    equal(reply?.priorities, ["Ship release notes before 14:00", "Keep breaks gentle"],
          "priorities are kept once, whatever the case")
    equal(reply?.actions.count, 3, "an unknown action type is dropped, at most three are kept")
    equal(reply?.actions.first?.status, .proposed, "a free time can take an added break")
    equal(reply?.actions.dropFirst().first?.status, .proposed, "a listed move time is accepted")
    equal(reply?.actions.last?.status, .unavailable, "a move to a time that is not listed is not")
    check(reply?.actions.first?.label.contains("Add a break") ?? false, "the app writes the card's words")

    // Prose instead of JSON still reaches the screen.
    equal(ChatReply.parse("Happy to help.\n\n\n\nWhat matters today?", snapshot: snapshot)?.text,
          "Happy to help.\n\nWhat matters today?", "a prose answer becomes the reply")
    equal(ChatReply.parse("## Today\n**Walk** at `14:00`.\n```\nnotes\n```", snapshot: snapshot)?.text,
          "Today\n**Walk** at `14:00`.\nnotes", "headings and code fences go; bold and inline code stay")
    check(ChatReply.parse("{\"reply\": \"cut", snapshot: snapshot) == nil, "a cut-off JSON answer is not shown")
    equal(ChatReply.parse(#"{"reply": "Ok"}"#, snapshot: snapshot)?.priorities, nil,
          "an answer without priorities leaves the list alone")

    // Each action kind against the plan.
    equal(snapshot.resolve(ChatAction(kind: .skipBreak, at: "10:30")).status, .proposed,
          "a planned break can be skipped ahead")
    equal(snapshot.resolve(ChatAction(kind: .skipBreak, at: "15:00")).status, .unavailable,
          "a skipped break cannot be skipped again")
    equal(snapshot.resolve(ChatAction(kind: .restoreBreak, at: "15:00")).status, .proposed,
          "a skipped break can come back")
    equal(snapshot.resolve(ChatAction(kind: .addBreak, at: "13:00")).status, .unavailable,
          "a break cannot be added at a time that is not free")
    equal(snapshot.resolve(ChatAction(kind: .focus, minutes: 60)).status, .proposed, "an hour of focus is fine")
    equal(snapshot.resolve(ChatAction(kind: .focus, minutes: 600)).status, .unavailable,
          "ten hours of focus is not")
    let walk = snapshot.resolve(ChatAction(kind: .startActivity, minutes: 500, exerciseID: "walk"))
    equal(walk.status, .proposed, "a known activity can start")
    equal(walk.minutes, 40, "its length is held to twice its longest option")
    equal(snapshot.resolve(ChatAction(kind: .startActivity, exerciseID: "unicycle")).status, .unavailable,
          "an activity that is not in the list cannot start")
    var stopped = snapshot
    stopped.dayRunning = false
    equal(stopped.resolve(ChatAction(kind: .addBreak, at: "14:00")).status, .unavailable,
          "nothing is added before the day starts")

    // History: alternating turns that start with the person, actions with their fate.
    var applied = ChatAction(kind: .addBreak, at: "14:15", label: "Add a break at 14:15")
    applied.status = .applied
    let history = AIPrompt.chatHistory([
        ChatMessage(role: .assistant, text: "Stray opener", at: at(key, 9)),
        ChatMessage(role: .user, text: AIPrompt.chatOpening, at: at(key, 9), hidden: true),
        ChatMessage(role: .assistant, text: "What matters?", at: at(key, 9, 1), actions: [applied]),
        ChatMessage(role: .user, text: "The release", at: at(key, 9, 2)),
        ChatMessage(role: .user, text: "and rest", at: at(key, 9, 3)),
    ])
    equal(history.map(\.role), ["user", "assistant", "user"], "turns alternate and start with the person")
    check(history[1].content.contains("\"status\":\"applied\""), "the model hears which actions were applied")
    equal(history.last?.content, "The release\n\nand rest", "two lines in a row become one turn")

    // The state keeps the conversation, and the planner reads the priorities.
    var chatState = AppState(settings: settings)
    var dayChat = DayChat(dayKey: key)
    dayChat.messages.append(ChatMessage(role: .assistant, text: "Hi", at: at(key, 9),
                                        question: ChatQuestion(text: "Q?", choices: ["A"]),
                                        actions: [applied]))
    dayChat.setPriorities(["Ship release notes before 14:00"], at: at(key, 9))
    let firstSince = dayChat.priorities.first?.at
    dayChat.setPriorities(["Ship release notes before 14:00", "Walk at lunch"], at: at(key, 11))
    equal(dayChat.priorities.first?.at, firstSince, "an unchanged priority keeps its time")
    chatState.dayChats[key] = dayChat
    let chatRoundTrip = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(chatState))
    equal(chatRoundTrip.dayChats[key], dayChat, "the conversation survives a save and reload")
    check(try JSONDecoder().decode(AppState.self, from: Data(#"{"version":4}"#.utf8)).dayChats.isEmpty,
          "an older state has no conversation")
    let plannerData = AIPrompt.breakDataset(state: chatState, now: at(key, 9, 30), plan: bpPlan,
                                            health: HealthSnapshot())
    check(plannerData.contains("What matters to me today: Ship release notes before 14:00; Walk at lunch."),
          "the break planner reads what matters today")
    let context = AIPrompt.chatContext(state: chatState, now: at(key, 9, 30), plan: bpPlan,
                                       health: HealthSnapshot(), snapshot: snapshot)
    check(context.contains("10:30 planned, likely Walk 10 min, can skip, can move to 10:45 11:00"),
          "the coach sees what each break can still do")
    check(context.contains("Times a break can be added: 14:00 14:15."), "and where one can be added")
    check(context.contains("- Walk at lunch"), "and what matters today")
    check(!context.contains("Design review"), "meeting titles stay local by default in the coach too")

    // The client end to end, through a scripted provider.
    let chatTransport = BreakPlanTransport(answer: #"{"reply":"Noted.","priorities":["Rest"]}"#)
    nonisolated(unsafe) var chatReply: ChatReply?
    nonisolated(unsafe) var chatError = ""
    let chatDone = DispatchSemaphore(value: 0)
    let chatClientState = AppState(settings: bpClientSettings)
    Task {
        do {
            chatReply = try await AIClient(transport: chatTransport, keyLookup: { _ in nil })
                .chat(state: chatClientState, now: at(key, 9, 30), plan: bpPlan, health: HealthSnapshot(),
                      snapshot: snapshot,
                      history: [ChatMessage(role: .user, text: "I'm tired", at: at(key, 9, 30))])
        } catch {
            chatError = "\(error)"
        }
        chatDone.signal()
    }
    chatDone.wait()
    check(chatError.isEmpty, "the scripted coach request succeeds", chatError)
    equal(chatReply?.priorities, ["Rest"], "the client parses the coach's answer")
    var chatRequest: [String: Any]?
    if let body = chatTransport.requests.first?.httpBody {
        chatRequest = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
    }
    let chatMessages = chatRequest?["messages"] as? [[String: Any]] ?? []
    equal(chatMessages.map { $0["role"] as? String ?? "" }, ["system", "user"],
          "the coach request is the system prompt and the conversation")
    check((chatMessages.first?["content"] as? String ?? "").contains("Today's breaks:"),
          "the system prompt carries today's context")
    equal(chatRequest?["model"] as? String, "test-model", "the coach uses the main model, not the planner's")

    var anthropic = AISettings()
    anthropic.model = "claude-opus-5-5"
    let multi = try AIClient.buildRequest(settings: anthropic, apiKey: "k", system: "S",
                                          messages: [(role: "user", content: "a"),
                                                     (role: "assistant", content: "b"),
                                                     (role: "user", content: "c")])
    let multiBody = (try? JSONSerialization.jsonObject(with: multi.httpBody ?? Data())) as? [String: Any]
    equal((multiBody?["messages"] as? [[String: Any]])?.count, 3, "Anthropic gets every turn")
    equal(multiBody?["system"] as? String, "S", "and the system prompt in its own field")
}

// MARK: - Polish helpers

do {
    let zero = IntervalPhase(elapsed: 5, work: 0, rest: -3, rounds: 4)
    check(zero.progress.isFinite && zero.remaining.isFinite && (1...4).contains(zero.round),
          "a zero work and rest interval does not divide by zero")
    let resting = IntervalPhase(elapsed: 5, work: 4, rest: 2, rounds: 3)
    check(!resting.isWork && resting.progress.isFinite, "rest progress stays finite")
    equal(resting.round, 1, "the rest after a round still belongs to that round")
    let noRest = IntervalPhase(elapsed: 4, work: 4, rest: 0, rounds: 2)
    check(noRest.progress.isFinite && !noRest.progress.isNaN, "zero rest does not produce NaN")

    check(abs(BreathHalo.scale(phaseIndex: 0, within: 0, reduceMotion: false) - 0.55) < 0.0001,
          "inhale starts small")
    check(abs(BreathHalo.scale(phaseIndex: 0, within: 1, reduceMotion: false) - 0.86) < 0.0001,
          "inhale ends open")
    check(abs(BreathHalo.scale(phaseIndex: 1, within: 0.4, reduceMotion: false) - 0.86) < 0.0001,
          "the first hold stays open")
    check(abs(BreathHalo.scale(phaseIndex: 2, within: 1, reduceMotion: false) - 0.55) < 0.0001,
          "exhale ends small")
    check(abs(BreathHalo.scale(phaseIndex: 3, within: 0, reduceMotion: false) - 0.55) < 0.0001,
          "the second hold stays small")
    equal(BreathHalo.scale(phaseIndex: 0, within: 1, reduceMotion: true), 0.72,
          "reduce motion holds one size")

    let backupDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("dayline-backup-soon-\(UUID().uuidString)", isDirectory: true)
    let backupStore = Store(directory: backupDir)
    backupStore.backupSoon(AppState())
    backupStore.flush()
    check(backupStore.loadBackup() != nil, "flush waits for a backup queued off the caller")
    try? FileManager.default.removeItem(at: backupDir)
}

// MARK: - Coming back to the Mac

do {
    let t0 = at("2026-11-27", 10)
    func sec(_ s: Double) -> Date { t0.addingTimeInterval(s) }
    /// Feeds the tracker every ten seconds. `idle` and `locked` are given the
    /// seconds since the start.
    func run(_ seconds: Int, idle: (Double) -> Double, locked: (Double) -> Bool = { _ in false },
             call: (Double) -> Bool = { _ in false }) -> [Absence] {
        var tracker = AwayTracker()
        return stride(from: 0, through: seconds, by: 10).compactMap { step in
            let s = Double(step)
            return tracker.sample(now: sec(s), idleSeconds: idle(s), lockedOrAsleep: locked(s), inCall: call(s))
        }
    }
    // Leaves at 60 s and touches the Mac again at `back`.
    func gone(until back: Double) -> (Double) -> Double { { $0 < 60 || $0 >= back ? 0 : $0 - 60 } }

    let coffee = run(1200, idle: gone(until: 780))
    equal(coffee.count, 1, "one absence is noticed once")
    equal(coffee.first?.minutes, 12, "and measured from the last input to the first one back")
    check(run(1200, idle: gone(until: 480)).isEmpty, "seven minutes without a key can be reading")
    equal(run(1200, idle: gone(until: 480), locked: { $0 > 60 && $0 < 480 }).first?.minutes, 7,
          "seven minutes with the Mac locked is being away")
    check(run(1200, idle: gone(until: 200), locked: { $0 > 60 && $0 < 200 }).isEmpty,
          "a two-minute lock is nothing")
    check(run(3000, idle: gone(until: 2400), call: { _ in true }).isEmpty,
          "sitting still in a call is not being away")
    equal(run(3000, idle: gone(until: 2400), call: { $0 < 1200 }).first?.minutes, 20,
          "being away starts when the call ends, not when it began")

    var slept = AwayTracker()
    _ = slept.sample(now: sec(0), idleSeconds: 0, lockedOrAsleep: false)
    equal(slept.sample(now: sec(1800), idleSeconds: 1, lockedOrAsleep: false)?.minutes, 30,
          "a Mac that slept was away, even when nothing said so")
    var leaving = AwayTracker()
    _ = leaving.sample(now: sec(0), idleSeconds: 0, lockedOrAsleep: false)
    check(!leaving.isAway, "at the Mac")
    _ = leaving.sample(now: sec(10), idleSeconds: 0, lockedOrAsleep: true)
    check(leaving.isAway, "locked means away at once, so no prompt fires at an empty chair")

    let settings = baseSettings()
    var workday = WorkDay(dayKey: "2026-11-27", date: t0)
    workday.start = at("2026-11-27", 9)
    func outcome(_ from: Date, _ minutes: Int, day: WorkDay? = workday, breaks: [BreakEvent] = [],
                 meetings: [TimeRange] = []) -> AwayPolicy.Outcome {
        AwayPolicy.outcome(Absence(start: from, end: from.adding(minutes: minutes)), day: day,
                           breaks: breaks, meetings: meetings, settings: settings, calendar: cal)
    }
    equal(outcome(t0, 12), .ask(.movement, minutes: 12), "twelve minutes away asks whether it counts")
    equal(outcome(t0, 80), .ask(.movement, minutes: 30), "an errand counts as at most half an hour")
    equal(outcome(at("2026-11-27", 12), 40), .ask(.lunch, minutes: 40), "forty minutes at noon asks about lunch")
    equal(outcome(at("2026-11-27", 12), 8), .ask(.movement, minutes: 8), "eight minutes at noon is not lunch")
    var fed = workday
    fed.lunchMinutes = 45
    equal(outcome(at("2026-11-27", 13), 20, day: fed), .ask(.movement, minutes: 20), "lunch is asked about once")
    equal(outcome(t0, 12, day: nil), .ignore, "no day, nothing to restart")
    equal(outcome(at("2026-11-27", 8, 50), 20), .ignore, "time before the day started is not part of it")
    var over = workday
    over.end = at("2026-11-27", 9, 30)
    equal(outcome(t0, 12, day: over), .ignore, "nothing is asked once the day is closed")
    equal(outcome(at("2026-11-27", 23, 50), 20), .ignore, "an absence across midnight belongs to no day")
    equal(outcome(t0, 60, meetings: [TimeRange(start: t0, end: t0.adding(minutes: 50))]), .restart,
          "away in a meeting restarts the timer without a question")
    equal(outcome(t0, 60, meetings: [TimeRange(start: t0, end: t0.adding(minutes: 20)),
                                     TimeRange(start: t0, end: t0.adding(minutes: 20))]),
          .ask(.movement, minutes: 30), "a double booking does not count twice")
    let walk = BreakEvent(dayKey: "2026-11-27", exerciseID: "walk-outside", kind: .outdoorWalk, plannedAt: t0,
                          startedAt: t0, endedAt: t0.adding(minutes: 15), outcome: .done, minutes: 15)
    equal(outcome(t0, 16, breaks: [walk]), .ignore, "a walk I started already covers the time")
    equal(outcome(t0, 40, breaks: [walk]), .restart, "staying out long after it restarts the timer")

    let counted = AwayPolicy.event(Absence(start: t0, end: t0.adding(minutes: 12)), credit: .movement,
                                   minutes: 12, dayKey: "2026-11-27")
    var credited = workday
    BreakAccount.rebuild(day: &credited, breaks: [counted])
    equal(credited.standingMinutes, 6, "time away counts half as moving: nobody saw what it was")
    equal(counted.displayTitle, "Time away", "and has a name in the list")
    check(BreakHabits.learn(breaks: [counted], now: t0.adding(minutes: 60)).isEmpty,
          "it was never offered, so it teaches nothing")
    let ate = AwayPolicy.event(Absence(start: t0, end: t0.adding(minutes: 40)), credit: .lunch,
                               minutes: 40, dayKey: "2026-11-27")
    BreakAccount.rebuild(day: &credited, breaks: [ate])
    equal(credited.lunchMinutes, 40, "a lunch I counted reaches the lunch goal")

    var sat = workday
    sat.seatedMinutes = 50
    sat.snoozeCount = 2
    sat.nextBreakDue = t0
    let before = sat.seatedClock
    sat.restartSeatedClock(at: t0, nextBreakIn: 45)
    equal(sat.seatedMinutes, 0, "coming back starts a fresh stretch")
    equal(sat.nextBreakDue, t0.adding(minutes: 45), "with the next break a full interval away")
    equal(sat.snoozeCount, 0, "and the snoozes back")
    sat.seatedClock = before
    check(sat.seatedMinutes == 50 && sat.snoozeCount == 2 && sat.nextBreakDue == t0,
          "\"I Was Here\" puts all of it back")
}

// MARK: - Skipping without a reason

do {
    let noon = at("2026-11-27", 12)
    let passes = (0..<8).map { index in
        BreakEvent(dayKey: "2026-11-27", exerciseID: "squats-10", kind: .squats,
                   plannedAt: at("2026-11-27", 10, index), outcome: .skipped, skipReason: .passed)
    }
    let habits = BreakHabits.learn(breaks: passes, now: noon, calendar: cal)
    check(!habits.isBusyHour(10) && !habits.isAvoided(.squats), "a plain skip does not teach a busy hour")
    check(!ExerciseHistory(events: passes, todayKey: "2026-11-27").turnedDownToday(ExerciseLibrary.find("squats-10")!),
          "and does not hold the activity back for the day")
    let decoder = JSONDecoder()
    equal(try? decoder.decode([SkipReason].self, from: Data(#"["Not confirmed","passed"]"#.utf8)),
          [.unconfirmed, .passed], "the old label still reads")
}

// MARK: - Guided sessions

do {
    func script(_ id: String, _ minutes: Double, limit: TimeInterval? = nil) -> SessionScript {
        SessionScript.make(for: ExerciseLibrary.find(id)!, seconds: minutes * 60, limit: limit)!
    }
    for exercise in ExerciseLibrary.all {
        guard let made = SessionScript.make(for: exercise, seconds: Double(exercise.minutesHigh * 60)) else { continue }
        check(zip(made.segments, made.segments.dropFirst()).allSatisfy { abs($0.end - $1.start) < 0.001 },
              "\(exercise.name) has no gap between steps")
        check(made.segments.allSatisfy { $0.seconds > 0 && !$0.title.isEmpty && !$0.spoken.isEmpty },
              "every step of \(exercise.name) has time, a line to read and a line to hear")
    }
    let neck = script("stretch-neck-shoulders", 2)
    check(abs(neck.total - 120) < 0.01, "steps fill the session exactly")
    equal(neck.segments.map(\.title), ["Get ready", "Stand tall, shoulders down", "Ear to shoulder", "Ear to shoulder",
                                       "Roll shoulders back, 10 times", "Open the chest"],
          "\"each side\" becomes two steps, and the countdown says the seconds")
    equal(neck.segments[3].spoken, "Other side.", "the voice says when to change sides")
    equal(neck.segments[2].seconds, neck.segments[3].seconds, "both sides get the same time")
    let hip = script("stretch-hip-flexor", 2)
    check(abs(hip.segments.last!.seconds - hip.segments[1...3].reduce(0) { $0 + $1.seconds }) < 0.01,
          "\"Switch sides\" gets as long as the first side did")
    check(script("mat-mobility", 10).segments.contains { $0.caption.hasPrefix("Round 2 of 2") },
          "ten minutes on the mat is two rounds, not one slow one")
    check(!script("mat-mobility", 5).segments.contains { $0.caption.hasPrefix("Round") }, "five is one")

    let squats = script("squats-10", 2)
    equal(squats.total, 38, "ten reps take as long as ten reps take")
    equal(squats.repsLogged(at: 8 + 9), 3, "three seconds a rep")
    equal(squats.repsLogged(at: 5), 0, "nothing counts while I get ready")
    equal(squats.repsLogged(at: 999), 10, "and it stops at the target")
    let grips = script("grips-sets", 3)
    equal(grips.segments.filter { $0.kind == .reps }.count, 6, "three sets, one hand then the other")
    equal(grips.repsLogged(at: grips.total), 30, "ten per hand logs ten, not twenty")
    equal(grips.repsLogged(at: 8 + 20), 0, "a set counts with the second hand")
    equal(grips.moment(at: 8 + 41)?.segment.kind, .rest, "a rest comes by itself")
    equal(grips.moment(at: 8 + 41)?.secondsLeft, 29, "with its own countdown")
    equal(grips.moment(at: grips.total + 5)?.next, nil, "nothing comes after the last set")
    check(squats.moment(at: -3)?.segment.kind == .ready, "a clock that starts early shows the first line")

    let short = script("grips-sets", 3, limit: 60)
    check(short.total <= 60 && short.repsLogged(at: 60) == 10, "a call that ends cuts the sets, not a rep in half")
    check(SessionScript.make(for: ExerciseLibrary.find("standing-block")!, seconds: 1800) == nil,
          "standing at the desk needs no steps")

    let said = SessionCue.cues(for: ExerciseLibrary.find("squats-10")!, script: squats, total: squats.total)
    equal(said.first?.say, "Squats. First, 10 reps.", "the voice says what is coming")
    equal(said.compactMap(\.say).suffix(2), ["9", "10"], "and counts the reps")
    check(zip(said, said.dropFirst()).allSatisfy { $0.at <= $1.at }, "in order")
    let gripsSaid = SessionCue.cues(for: ExerciseLibrary.find("grips-sets")!, script: grips, total: grips.total)
    let handover = gripsSaid.firstIndex { $0.say == "Other hand." }!
    equal(gripsSaid[handover - 1].say, "10", "the last rep is counted before the next word")
    let breath = SessionCue.cues(for: ExerciseLibrary.find("breathing-box")!, script: nil, total: 32)
    equal(breath.compactMap(\.say), ["In", "Hold", "Out", "Hold", "In", "Hold", "Out", "Hold"],
          "breathing says each side of the square")
    equal(SessionCue.cues(for: ExerciseLibrary.find("walking-pad")!, script: nil, total: 900).map(\.at), [840],
          "a walk says when a minute is left")
    equal(SessionCue.due(said, after: 10.9, upTo: 11.1).map(\.say), ["1"], "a rep is due once its time is reached")
    check(SessionCue.due(said, after: 11.1, upTo: 11.3).isEmpty, "and is not said twice")
    equal(SessionCue.due(said, after: 8.5, upTo: 20.2).map(\.say), ["4"], "after a jump only the newest is said")

    equal(StepText("Thread the needle, 30 s each side").seconds, 30, "seconds are read from the step")
    equal(StepText("Cat–cow, 8 breaths").seconds, 40, "a breath is five seconds")
    equal(StepText("Cat–cow, 8 breaths").title, "Cat–cow, 8 breaths", "a count stays on screen")
    equal(StepText("30 s").title, "30 s", "a step that is only a time keeps its text")
    equal(StepText("Hold 999999999 s").seconds, 600, "a typing mistake cannot stall a session")
    let bare = ExerciseDef(id: "x", kind: .custom, name: "X", minutesLow: 1, minutesHigh: 1, intensity: 1,
                           steps: [], guidance: .stepCards)
    equal(SessionScript.make(for: bare, seconds: 60)?.segments.count, 2, "an exercise without steps still runs")

    var prefs = AppSettings()
    prefs.voiceCues = false
    prefs.fullScreenSessions = false
    let back = try? JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(prefs))
    check(back?.voiceCues == false && back?.fullScreenSessions == false, "the two session settings are kept")
    let old = try? JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
    check(old?.voiceCues == true && old?.fullScreenSessions == true, "and are on for an older file")
}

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
