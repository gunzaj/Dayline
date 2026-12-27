import AppKit
import Combine
import DaylineCore
import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var state: AppState
    /// Replaced by `AppClock`. Kept as a computed property so the model's many
    /// internal reads stay unchanged, without publishing a change every tick.
    var now: Date { clock.now }
    let clock = AppClock()
    /// One-second clock for a running session. Only the session window and
    /// the live countdown on the status card observe it, so a break does not
    /// redraw the journal, the plan or the summaries every second.
    let sessionClock = AppClock()
    @Published private(set) var decision: BreakDecision
    @Published private(set) var health = HealthSnapshot()
    @Published private(set) var media = MediaState.clear
    @Published private(set) var meetingAnalysis: MeetingAnalysis?
    @Published private(set) var meetingWarning: MeetingWarning?
    @Published private(set) var session: BreakSession?
    @Published private(set) var sessionSecondsRemaining = 0
    @Published var pendingConfirmation: PendingConfirmation?
    /// The two floating cards: the day-start question and "plan is ready".
    @Published var dayStartQuestion: DayStartQuestion?
    @Published var planReadyNotice: PlanReadyNotice?
    /// "Your 11:15 break is back at 10:49": a moved break a meeting displaced.
    @Published private(set) var breakMoveNotice: BreakMoveNotice?
    /// The heads-up pill before a break comes due, or nil. The pill itself
    /// also stays away over a full-screen app (see `HeadsUpPillController`).
    @Published private(set) var headsUp: BreakHeadsUp?
    @Published var toast: String? {
        didSet {
            // An Undo offer belongs to the message that announced it. Advancing
            // the generation drops a stale offer as soon as any other toast
            // (pause, resume, save) replaces that message.
            toastGeneration += 1
            if toastGeneration != undoGeneration { undo = nil }
            guard toast != nil else { return }
            // Messages used to stay until manually dismissed, which left a
            // stale "Undo" around long after the action was safe to forget.
            toastDismissTask?.cancel()
            let delay: UInt64 = undo == nil ? 5_000_000_000 : 8_000_000_000
            toastDismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled else { return }
                self?.toast = nil
            }
        }
    }
    @Published var saveError: String?
    @Published var undo: UndoState?
    @Published var garminBusy = false
    @Published var garminMFA: GarminMFARequest?
    @Published var garminError: String?
    @Published var aiBusy = false
    @Published var aiError: String?
    /// Break planning has its own busy flag and error field, so a slow plan
    /// never blocks, delays or shows up in the insight flow.
    /// The entry a reflection paragraph is being written for, if any.
    @Published private(set) var reflectionParagraphEntryID: String?
    /// The last problem writing a lunch hold, shown in Settings → Calendar.
    @Published private(set) var lunchHoldError: String?
    @Published private(set) var lunchHoldCount = 0
    @Published private(set) var planBusy = false
    @Published private(set) var breakAdviceError: String?
    /// An on-demand exercise for the current gap, overriding the card.
    @Published private(set) var breakAdvice: BreakAdvice?
    /// What the model proposed for a piece of equipment, waiting for my yes.
    @Published private(set) var activityProposals: [ActivityProposal] = []
    @Published private(set) var proposalEquipmentID: String?
    @Published private(set) var proposalBusy = false
    @Published private(set) var proposalError: String?
    /// How often I pressed "Something Else" for the break that is due.
    @Published private(set) var suggestionIndex = 0
    private var suggestionDue: Date?
    /// "Welcome back": time away that is waiting for an answer.
    @Published var awayQuestion: AwayQuestion?
    /// The session that was counted last, while it can still be changed.
    @Published private(set) var countedSession: CountedSession?
    @Published var summaryTab: SummaryTab = .day
    /// The pane Settings shows. Remembered between launches, so reopening
    /// Settings comes back to the last one used.
    @Published var settingsTab: SettingsTab = AppModel.storedSettingsTab() {
        didSet { UserDefaults.standard.set(settingsTab.rawValue, forKey: AppModel.settingsTabKey) }
    }
    private nonisolated static let settingsTabKey = "dayline.settingsTab"
    private nonisolated static func storedSettingsTab() -> SettingsTab {
        UserDefaults.standard.string(forKey: settingsTabKey).flatMap(SettingsTab.init(rawValue:)) ?? .general
    }
    @Published var mainSection: MainSection = .overview
    /// The main window's sidebar. View › Hide Sidebar and the toolbar toggle it.
    @Published var sidebarVisible = true
    /// Set when an activity is picked without a preset length.
    @Published var activityDraft: ActivityStartDraft?
    /// The day shown in the activity editor.
    @Published var activitiesDayKey: String = DayKey.make(Date())
    @Published var reflectionDayKey: String = DayKey.make(Date())
    /// Why the check-in window opened, so its heading matches the prompt.
    @Published var checkInSource: CheckInSource = .manual
    @Published var pendingWrapUpDay: String?
    @Published var isPopoverOpen = false
    @Published var lastSyncedText = ""
    /// The end-of-day choice card: finish or keep working.
    @Published var windDownPrompt = false
    @Published var lunchReminder = false
    @Published var onboardingStep: Int?

    var requestWindow: ((WindowRoute) -> Void)?
    var closePopover: (() -> Void)?
    /// The onboarding window has no route of its own; finish has to close it.
    var closeOnboarding: (() -> Void)?
    var onDecisionChanged: (() -> Void)?
    var onMeetingLoadChanged: (() -> Void)?
    var onAppearanceChanged: (() -> Void)?

    let store: Store
    let calendarService = CalendarService()
    let notifications = NotificationService()
    let hotKeys = HotKeyManager(identifier: 1)
    let breakHotKeys = HotKeyManager(identifier: 2)
    /// The optional desk display. Idle, with no Bluetooth use, until it is
    /// switched on in Settings. See `DeviceBridge.swift`.
    let deviceBridge = DeviceBridge()
    @Published var deviceConnection: DeviceConnectionState = .off
    var deviceObserver: AnyCancellable?
    var deviceSyncScheduled = false
    var deviceLastStatus: DeviceStatus?
    var deviceLastSentAt: Date = .distantPast

    private let idleMonitor = IdleMonitor()
    private let mediaMonitor = MediaMonitor()
    private var timer: Timer?
    private var sessionTicker: Timer?
    /// Keeps App Nap from stretching the one-second session timer while a
    /// break is running. Released the moment the session ends.
    private var sessionActivity: NSObjectProtocol?
    private var lastCalendarRefresh: Date = .distantPast
    private var calendarBusy = false
    private var calendarRefreshPending = false
    private var lastGarminSync: Date = .distantPast
    /// Bumped whenever the Garmin account changes. A sync that started under
    /// the previous account must not write its tokens or results back.
    private var garminEpoch = 0
    private var lastPromptedDue: Date?
    private var lastOverlayDue: Date?
    private var lastStandingNoticeEventID: String?
    private var lastSaved = Date()
    private var dirty = false
    private var saveErrorShown = false
    private var lastMediaSample: Date = .distantPast
    /// A slow CoreAudio or camera query must not queue a second one behind it.
    private var mediaBusy = false
    private var lastMorningCheckInDay: String?
    private var activityStreak = ActivityStreak()
    private var dayStartSnoozedUntil: Date?
    private var awayTracker = AwayTracker()
    private let coach = SessionCoach()
    private var coachSessionID: String?
    private var coachedUntil: TimeInterval = -1
    private var coachTotal: TimeInterval?
    private var coachCues: [SessionCue] = []
    /// Whether the session has the whole screen. The app shell owns the window.
    @Published private(set) var stageShowing = false
    private var stageCloseTask: Task<Void, Never>?
    var onStageChanged: ((Bool) -> Void)?
    private var lastWeeklyInsightAttemptAt: Date?
    /// Bumped whenever state is replaced, so a plan that started against the
    /// old file cannot write into the new one.
    private var planEpoch = 0
    private var adviceCache: [AdviceCacheKey: BreakPlanItem] = [:]
    /// When calendar events last landed in state. `lastCalendarRefresh` is
    /// stamped when a fetch starts, which is too early to plan against.
    private var lastCalendarMerge: Date = .distantPast
    private var settingsRecomputeTask: Task<Void, Never>?
    private var settingsSaveTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    /// Bumped on every toast change so an old Undo offer cannot attach itself
    /// to an unrelated message.
    private var toastGeneration = 0
    private var undoGeneration = 0
    private var seatedRemainder: TimeInterval = 0
    private var lastLunchReminderDay: String?
    private var confirmationsDeferredUntil: Date?
    private var isEvaluating = false
    private var overlayShowing = false
    private var lastWeeklyInsightCheck = Date.distantPast
    private var cachedTodayMetrics: DayMetrics?
    private var cachedMetricsKey: String?
    private var cachedPlan: DayPlan?
    private var cachedPlanKey: String?
    private var cachedPlanEvents: [CalendarEvent]?
    private var cachedPlanSettings: AppSettings?
    private var cachedPlanChoices: [String: StandingChoice]?
    /// Bumped whenever the planner runs, so the plan with moves applied knows
    /// when its base changed.
    private var planGeneration = 0
    /// Read by the calendar cache. Bumped only when the planner runs.
    var calendarPlanGeneration: Int { planGeneration }
    private var dayCalendarCacheKey: String?
    private var dayCalendarItemsCache: [DayCalendarItem]?
    private var dayCalendarLayoutCache: DayCalendarLayout?
    private var cachedApplied: BreakMove.Applied?
    private var cachedAppliedGeneration = -1
    private var cachedAppliedMoves: [BreakMove] = []
    private var cachedAppliedAfterNow = false
    private var cachedAppliedAdditions: [BreakAddition] = []
    private var cachedAdded: BreakAddition.Applied?
    private var cachedForecast: DayForecast?
    private var cachedForecastKey: String?
    private var cachedRates: TakeRates?
    private var cachedRatesKey: String?
    private var cachedStreaks: [Streak]?
    private var cachedWeek: WeekSummary?
    private var summaryCacheKey: String?
    private var metricsByDay: [String: DayMetrics] = [:]
    private var healthSamplesByDay: [String: [HealthSample]] = [:]
    private var healthSampleSignature: Int = -1
    private var journalDayKeysCache: [String] = []
    private var cachedHabits: BreakHabits?
    private var cachedHabitsKey: String?
    private var cachedMeetingContext: MeetingContext?
    private var cachedMeetingContextKey: String?
    private var cachedPlanMeetings: MeetingContext?
    private var cachedEffects: BreakEffectReport?
    private var cachedFindings: [Finding]?
    private var learningCacheKey: String?
    private var journalDaySignature = -1

    init(store: Store = Store()) {
        self.store = store
        var loaded = store.load()
        if ProcessInfo.processInfo.environment["DAYLINE_DEMO"] == "1" && loaded.days.isEmpty {
            DemoData.seed(into: &loaded)
        }
        self.state = loaded
        let today = loaded.day(DayKey.make(Date()))
        let plan = AppModel.plan(for: Date(), events: loaded.events(on: DayKey.make(Date())),
                                 settings: loaded.settings, choices: loaded.standingChoices,
                                 meetings: AppModel.meetingContext(state: loaded, now: Date()))
        self.decision = BreakEngine.decide(now: Date(), day: today, settings: loaded.settings,
                                          plan: plan, health: HealthSnapshot(), media: .clear,
                                          activeBreak: false)
        SettingsRef.ignoreBundleIDs = loaded.settings.micIgnoreBundleIDs
        notifications.onStartBreak = { [weak self] due in
            guard let self, self.breakActionStillApplies(due) else { return }
            self.startBreakNow()
        }
        notifications.onSnooze = { [weak self] due in
            guard let self, self.breakActionStillApplies(due) else { return }
            self.snoozeBreak()
        }
        notifications.onSkip = { [weak self] due in
            guard let self, self.breakActionStillApplies(due) else { return }
            self.skipDueBreak()
        }
        notifications.onUndoSession = { [weak self] eventID in
            self?.uncountSession(eventID: eventID)
        }
        notifications.onOpenReflection = { [weak self] in
            self?.openReflection()
        }
        notifications.onTakeStandingCall = { [weak self] eventID in
            self?.takeStandingCall(eventID: eventID)
        }
        notifications.onConfirmSession = { [weak self] eventID in
            guard let self else { return }
            if let eventID {
                // The notification names its own activity. If it has already
                // been resolved, an old banner must not count a different
                // session that happens to be waiting for confirmation.
                guard self.state.breaks.contains(where: {
                    $0.id == eventID && $0.awaitsConfirmation
                }) else { return }
                self.confirmUnresolved(eventID: eventID, done: true)
            } else {
                self.confirmPending(done: true)
            }
        }
        notifications.onDiscardSession = { [weak self] eventID in
            guard let self else { return }
            if let eventID {
                guard self.state.breaks.contains(where: {
                    $0.id == eventID && $0.awaitsConfirmation
                }) else { return }
                self.confirmUnresolved(eventID: eventID, done: false)
            } else {
                self.confirmPending(done: false)
            }
        }
        notifications.onDismissStanding = { [weak self] eventID in
            self?.dismissStandingCall(eventID: eventID)
        }
        notifications.onWindDownEndDay = { [weak self] in self?.endDayFromPrompt() }
        notifications.onWindDownLater = { [weak self] in self?.extendDaysWork() }
        calendarService.onChange = { [weak self] in
            Task { @MainActor in self?.refreshCalendar(force: true) }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.checkTimeZone() }
        }
        registerHotKey()
        self.health = snapshotHealth()
        self.lastSyncedText = relativeSyncText()
        if let note = store.lastLoadNote {
            self.toast = note
        }
        if !loaded.settings.hasCompletedOnboarding {
            self.onboardingStep = 0
        }
        DaylineLog.app.info("Launched with \(loaded.days.count) days, \(loaded.breaks.count) sessions, \(loaded.journal.count) journal entries")
        restorePendingConfirmation()
    }

    /// A session whose timer ran out keeps waiting for the end confirmation
    /// across launches and across midnight. Nothing is counted until the user
    /// answers, and the queue is never cleared just because the day rolled.
    func restorePendingConfirmation() {
        guard session == nil else { return }
        if let deferred = confirmationsDeferredUntil, deferred > Date() { return }
        guard pendingConfirmation == nil else { return }
        guard let event = state.unresolvedConfirmations().first,
              let startedAt = event.startedAt, let endedAt = event.endedAt else { return }
        let log = logStart(exerciseID: event.exerciseID, minutes: event.minutes)
        pendingConfirmation = PendingConfirmation(
            eventID: event.id, kind: event.kind, title: event.displayTitle,
            startedAt: startedAt, endedAt: endedAt, minutes: event.minutes,
            prompt: event.askedAfterCall ? callQuestion(event) : endPrompt(kind: event.kind, at: endedAt),
            activity: log?.activity, amount: log?.amount)
    }

    // MARK: Calls picked for walking or standing

    /// A call I picked for the walking pad or the standing desk counts only
    /// once a session is logged for it. When one ends with nothing logged,
    /// it waits as a confirmation over the call's window, the same card a
    /// finished session shows, so I can count it, change the minutes, or say
    /// it did not happen.
    private func askAboutUnloggedCalls() {
        let key = todayKey()
        guard let day = today, day.start != nil, day.end == nil else { return }
        let asks = CallFollowUp.unlogged(events: state.events(on: key),
                                         choices: state.standingChoices,
                                         remembered: state.meetingChoices,
                                         breaks: state.breaks(on: key),
                                         dismissed: Set(state.dismissedStandingEventIDs),
                                         now: now)
        for ask in asks {
            let settings = state.settings
            guard let option = settings.callOption(ask.choice == .pad ? .walking : .standing)
                    ?? settings.callOption(.standing) ?? settings.callOption(.walking) else { continue }
            let event = BreakEvent(dayKey: key, exerciseID: option.exercise.id, kind: option.kind,
                                   plannedAt: ask.event.start,
                                   startedAt: ask.event.start, endedAt: ask.event.end,
                                   outcome: .planned,
                                   minutes: ask.event.minutes,
                                   needsConfirmation: true,
                                   sourceEventID: ask.event.id,
                                   title: option.kind == .custom ? option.exercise.name : nil,
                                   countsAsStanding: customCountsAsStanding(exerciseID: option.exercise.id),
                                   askedAfterCall: true)
            state.breaks.append(event)
            dirty = true
            notifications.clearStandingNotification(eventID: ask.event.id)
            notifications.postSessionConfirmation(
                title: callQuestion(event),
                body: "\(event.minutes) min, if you did the whole call. Count it, or open Dayline to change the minutes.",
                eventID: event.id)
        }
    }

    /// "Did you walk during Matúš / Gunther?"
    private func callQuestion(_ event: BreakEvent) -> String {
        let posture = state.settings.activity(event.exerciseID)?.resolvedPosture
        let verb = posture == .walking || event.kind == .walkingPad ? "walk" : "stand"
        let title = event.sourceEventID.flatMap { id in
            state.events(on: event.dayKey).first { $0.id == id }?.title
        }
        return title.map { "Did you \(verb) during \($0)?" } ?? "Did you \(verb) during that call?"
    }

    /// "No" to a call question: there was never a session, so nothing is
    /// recorded as skipped. The call is remembered as taken sitting, which
    /// also keeps it from being asked about again.
    private func dropCallQuestion(_ event: BreakEvent) {
        armUndo(UndoState(kind: .discarded(event), event: event))
        state.breaks.removeAll { $0.id == event.id }
        if let call = event.sourceEventID, !state.dismissedStandingEventIDs.contains(call) {
            state.dismissedStandingEventIDs.append(call)
            state.dismissedStandingEventIDs = Array(state.dismissedStandingEventIDs.suffix(200))
        }
        cachedMeetingContext = nil
        toast = "Not counted."
    }

    var unresolvedConfirmations: [BreakEvent] {
        state.unresolvedConfirmations()
    }

    /// Keep the ending for later instead of blocking a new session.
    func deferConfirmation() {
        confirmationsDeferredUntil = Date().addingTimeInterval(10 * 60)
        pendingConfirmation = nil
        recomputeDecision()
    }

    // MARK: - Lifecycle

    func start() {
        notifications.configure(snoozeMinutes: state.settings.snoozeMinutes)
        // If the user turned Dayline off in Login Items, stop showing the
        // setting as on. Pending approval keeps the stored intent. A debug
        // binary without a bundle has no Login Items entry, so leave it alone.
        if state.settings.launchAtLogin,
           Bundle.main.bundleIdentifier != nil,
           !LaunchAtLogin.isEnabled,
           !LaunchAtLogin.isPendingApproval {
            state.settings.launchAtLogin = false
            dirty = true
        }
        if let active = state.activeTalkSession,
           now.timeIntervalSince(active.end) > Tuning.sleepGapSeconds {
            finishTalkSession(active)
        }
        checkTimeZone()
        refreshCalendar(force: true)
        if Meetings.freezeCompletedWeeks(in: &state, now: now) { dirty = true }
        pruneDerivedHistory()
        rebuildMeetingAnalysis()
        restoreLiveSession()
        startDeviceLink()
        evaluate(forceTick: true)
        timer?.invalidate()
        let t = Timer(timeInterval: Tuning.tickSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.evaluate() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if state.settings.hasCompletedOnboarding {
            requestCalendarIfNeeded()
            syncGarminIfPossible(force: false)
        }
    }

    private static func plan(for date: Date, events: [CalendarEvent], settings: AppSettings,
                             choices: [String: StandingChoice],
                             meetings: MeetingContext?) -> DayPlan? {
        Planner.plan(events: events, date: date, settings: settings, standingChoices: choices,
                     meetings: meetings)
    }

    /// What earlier meetings say about where each one is taken, with the
    /// settings that decide what is suggested by default.
    static func meetingContext(state: AppState, now: Date) -> MeetingContext {
        let habits = MeetingHabits.learn(breaks: state.breaks, snapshots: state.calendarSnapshots,
                                         overrides: state.standingOverrides,
                                         dismissed: Set(state.dismissedStandingEventIDs),
                                         remembered: state.meetingChoices, now: now)
        return MeetingContext(settings: state.settings, habits: habits)
    }

    func todayKey() -> String { DayKey.make(now) }

    var today: WorkDay? { state.day(todayKey()) }

    var settings: AppSettings { state.settings }

    var isFocusActive: Bool {
        if let focusUntil = decision.focusUntil { return focusUntil > now }
        return false
    }

    /// Seconds until the next thing is called: lunch when it comes first,
    /// otherwise the break.
    var secondsUntilDue: Int? {
        guard let dueAt = decision.lunchFirstAt ?? decision.dueAt, dueAt > now else { return nil }
        return Int(dueAt.timeIntervalSince(now))
    }

    var nextBreakLabel: String {
        if decision.isDue {
            return decision.exercise?.displayTitle ?? "Break"
        }
        if let seconds = secondsUntilDue {
            let minutes = max(1, Int(ceil(Double(seconds) / 60.0)))
            return "\(decision.lunchFirstAt == nil ? "Break" : "Lunch") in \(minutes) min"
        }
        return "No break planned"
    }

    /// Today's plan with the user's moves applied. Everything that draws or
    /// times breaks reads this one; with no moves it is the planner's.
    var todayPlan: DayPlan? { appliedPlan?.plan }

    /// The planner's plan with each moved break at its new time and each
    /// added break in place, and the moves that a changed calendar released
    /// or let lapse.
    var appliedPlan: BreakMove.Applied? {
        guard let base = basePlan else { return nil }
        let key = todayKey()
        let moves = state.breakMoves(on: key)
        let additions = state.breakAdditions(on: key)
        // A move or an addition whose time has passed is kept whatever lands
        // on it later; the answer changes only when one of them passes.
        let anyPassed = moves.contains { $0.to <= now } || additions.contains { $0.start <= now }
        if let cachedApplied, cachedAppliedGeneration == planGeneration, cachedAppliedMoves == moves,
           cachedAppliedAdditions == additions, cachedAppliedAfterNow == anyPassed {
            return cachedApplied
        }
        var applied = BreakMove.apply(moves, to: base, now: now)
        let added = BreakAddition.apply(additions, to: applied.plan, now: now)
        applied.plan = added.plan
        cachedApplied = applied
        cachedAdded = added
        cachedAppliedGeneration = planGeneration
        cachedAppliedMoves = moves
        cachedAppliedAdditions = additions
        cachedAppliedAfterNow = anyPassed
        return applied
    }

    /// The added breaks in today's plan, by slot id, and the ones that a
    /// changed calendar released.
    var addedBreaks: BreakAddition.Applied? {
        _ = appliedPlan
        return cachedAdded
    }

    /// The planner's plan for today, before any move.
    var basePlan: DayPlan? {
        let key = todayKey()
        let events = state.events(on: key)
        let choices = state.standingChoices
        let meetings = meetingContext
        // `body` reads this many times per render and the tick fires every
        // 10 seconds; only replan when a real input changed.
        if let cachedPlan,
           cachedPlanKey == key,
           cachedPlanEvents == events,
           cachedPlanSettings == state.settings,
           cachedPlanChoices == choices,
           cachedPlanMeetings == meetings {
            return cachedPlan
        }
        let plan = Planner.plan(events: events, date: now, settings: state.settings,
                                standingChoices: choices, meetings: meetings)
        planGeneration += 1
        cachedPlan = plan
        cachedPlanKey = key
        cachedPlanEvents = events
        cachedPlanSettings = state.settings
        cachedPlanChoices = choices
        cachedPlanMeetings = meetings
        return plan
    }

    /// Meeting habits are learned from the record; rebuild them only when a
    /// session, a choice or a dismissal was added, or the day changed.
    var meetingContext: MeetingContext {
        let key = [todayKey(), "\(state.breaks.count)", "\(state.standingOverrides.hashValue)",
                   "\(state.dismissedStandingEventIDs.count)", "\(state.meetingChoices.hashValue)",
                   "\(state.calendarSnapshots.count)", "\(state.settings.moveDuringCalls)",
                   "\(state.settings.callOption(.standing)?.id ?? "")",
                   "\(state.settings.callOption(.walking)?.id ?? "")",
                   "\(Int(now.timeIntervalSince1970) / 900)"].joined(separator: "|")
        if let cachedMeetingContext, cachedMeetingContextKey == key { return cachedMeetingContext }
        let context = AppModel.meetingContext(state: state, now: now)
        cachedMeetingContext = context
        cachedMeetingContextKey = key
        return context
    }

    /// The length to suggest for this exercise right now: the session I set,
    /// inside the room there is.
    func suggestedMinutes(for exercise: ExerciseDef, room: Int? = nil) -> Int {
        if room == nil, decision.exercise?.id == exercise.id, let minutes = decision.minutes {
            return minutes
        }
        let session = state.settings.activity(exercise.id)?.sessionMinutes ?? exercise.defaultMinutes
        return max(1, min(session, max(exercise.minutesLow, room ?? decision.gapMinutes ?? 60)))
    }

    var todayMetrics: DayMetrics {
        let key = todayKey()
        if let cachedTodayMetrics, cachedMetricsKey == key { return cachedTodayMetrics }
        let metrics = Summarizer.metrics(dayKey: key, state: state)
        cachedTodayMetrics = metrics
        cachedMetricsKey = key
        return metrics
    }

    /// In-progress standing calls stay suggested. A late start is confirmed by
    /// the user and only the remaining window is ever offered. A call that ran
    /// late can still be taken during a short grace period.
    var todayStandingSuggestion: StandingSuggestion? {
        guard let plan = todayPlan else { return nil }
        let handled = Set(state.breaks(on: todayKey()).compactMap(\.sourceEventID))
        let dismissed = Set(state.dismissedStandingEventIDs)
        let candidates = plan.standingSuggestions.filter {
            !handled.contains($0.event.id) && !dismissed.contains($0.event.id)
        }
        if let active = candidates.first(where: { $0.isActive(at: now) }) {
            return active
        }
        if let ranLate = candidates.first(where: {
            $0.event.end <= now && now.timeIntervalSince($0.event.end) <= 10 * 60
        }) {
            return ranLate
        }
        let lead = TimeInterval(max(2, state.settings.standingLeadMinutes) * 60)
        return candidates
            .filter { $0.event.start > now && $0.event.start.timeIntervalSince(now) <= lead }
            .min { $0.event.start < $1.event.start }
    }

    /// The standing card is hidden while a session or its confirmation is open.
    var standingSuggestionForDisplay: StandingSuggestion? {
        guard session == nil, pendingConfirmation == nil else { return nil }
        // The engine has no view of dismissed or already-taken calls, so a
        // suggestion it repopulates must be filtered here as well. Otherwise
        // "Not this one" comes straight back and a call can be taken twice.
        if let fromEngine = decision.suggestedStandingCall,
           !state.isStandingEventDismissed(fromEngine.event.id),
           !state.breaks(on: todayKey()).contains(where: { $0.sourceEventID == fromEngine.event.id }) {
            return fromEngine
        }
        return todayStandingSuggestion
    }

    // MARK: - Tick

    func evaluate(forceTick: Bool = false) {
        guard !isEvaluating else { return }
        isEvaluating = true
        defer { isEvaluating = false }

        let previous = now
        clock.tick()
        // A Mac that slept (or a debugger pause) must never turn the gap into
        // seated minutes. Anything over two minutes is treated as a reset.
        let rawDelta = max(0, now.timeIntervalSince(previous))
        checkTimeZone()
        rolloverDayIfNeeded(previous: previous)
        checkDayStartQuestion(rawDelta: rawDelta)
        noticeAbsence()
        if idleMonitor.isLockedOrAsleep || rawDelta > Tuning.sleepGapSeconds {
            resetSeatedClock()
        } else {
            // Credit the whole gap up to the two-minute sleep cutoff. Clamping
            // at 60 s silently dropped half of every 90 s tick.
            accumulateSeated(delta: rawDelta)
        }
        refreshMedia()
        updateSession()
        if forceTick || now.timeIntervalSince(lastCalendarRefresh) > 180 {
            refreshCalendar(force: false)
        }
        askAboutUnloggedCalls()
        restorePendingConfirmation()
        recomputeDecision()
        escalateIfNeeded()
        checkWindDown()
        checkLunchReminder()
        checkStandingSuggestion()
        checkWeeklyInsight()
        checkBreakPlan()
        if now.timeIntervalSince(lastGarminSync) > TimeInterval(max(5, state.settings.garmin.syncMinutes) * 60) {
            syncGarminIfPossible(force: false)
        }
        if dirty && now.timeIntervalSince(lastSaved) > 20 {
            saveIfNeeded()
        }
        if let error = saveError, !saveErrorShown {
            saveErrorShown = true
            toast = error
        }
        updateHealthSnapshot()
        refreshTodayMetricsCache()
        onDecisionChanged?()
        syncDevice()
    }

    /// Weekly insights and frozen meeting weeks are derived records. Without a
    /// limit they grow forever at one or two entries a week. Journals, breaks
    /// and check-ins are the user's own writing and are never pruned.
    private func pruneDerivedHistory() {
        let cutoff = now.adding(days: -3 * 365)
        let cutoffKey = DayKey.make(cutoff)
        state.insights.removeAll { DayKey.make($0.periodStart) < cutoffKey }
        // Break plans are cheap to recreate and worthless after the day. Keep a
        // month so the Plan view and the rollout comparison can look back.
        let planCutoffKey = DayKey.make(now.adding(days: -30))
        let keptPlans = state.breakPlans.filter { $0.key >= planCutoffKey }
        if keptPlans.count != state.breakPlans.count {
            state.breakPlans = keptPlans
            dirty = true
        }
        // The coach conversation is a working chat for its day, not a diary.
        let chatCutoffKey = DayKey.make(now.adding(days: -DayChat.keepDays))
        let keptChats = state.dayChats.filter { $0.key >= chatCutoffKey }
        if keptChats.count != state.dayChats.count {
            state.dayChats = keptChats
            dirty = true
        }
        if let weekStart = DayKey.date(from: cutoffKey) {
            let cutoffWeek = Meetings.weekKey(for: DayKey.monday(of: weekStart))
            let kept = state.meetingWeeks.filter { $0.key >= cutoffWeek }
            if kept.count != state.meetingWeeks.count {
                state.meetingWeeks = kept
                dirty = true
            }
        }
    }

    /// Notices that the Mac moved to another time zone, on the system's
    /// notification, at launch and on the tick in case the notification was
    /// missed while asleep. Work hours follow local time; what must not move
    /// is the day a record belongs to, which `Travel.reconcile` protects.
    func checkTimeZone() {
        // Foundation caches the system zone; without this the process keeps
        // the zone it launched in.
        NSTimeZone.resetSystemTimeZone()
        let zone = TimeZone.current
        guard zone.identifier != state.lastTimeZoneID else { return }
        let outcome = Travel.reconcile(state: &state, zoneID: zone.identifier, now: now)
        dirty = true
        guard case .changed = outcome else { return }
        Fmt.useTimeZone(zone)
        // Every cached plan, metric and prompt was computed for the old day
        // boundaries, exactly as at midnight.
        lastPromptedDue = nil
        lastOverlayDue = nil
        lastLunchReminderDay = nil
        windDownPrompt = false
        lunchReminder = false
        breakAdvice = nil
        adviceCache.removeAll()
        invalidateMetricsCache()
        save()
        refreshCalendar(force: true)
        recomputeDecision()
        if let message = Travel.message(outcome, settings: state.settings, now: now) {
            toast = message
        }
        DaylineLog.app.info("Time zone changed to \(zone.identifier, privacy: .public)")
    }

    private func rolloverDayIfNeeded(previous: Date) {
        let previousKey = DayKey.make(previous)
        guard previousKey != todayKey() else { return }
        pruneDerivedHistory()
        dayStartQuestion = nil
        dayStartSnoozedUntil = nil
        planReadyNotice = nil
        lastPromptedDue = nil
        lastOverlayDue = nil
        lastStandingNoticeEventID = nil
        awayQuestion = nil
        countedSession = nil
        lastLunchReminderDay = nil
        windDownPrompt = false
        lunchReminder = false
        confirmationsDeferredUntil = nil
        breakAdvice = nil
        breakAdviceError = nil
        adviceCache.removeAll()
        // The day key changed, so every cached plan, metric and streak is
        // stamped with the previous day.
        invalidateMetricsCache()
        // Confirmations belong to the day they happened. They stay in state
        // and are restored after the rollover instead of being thrown away.
        pendingConfirmation = nil
        if let yesterday = state.day(previousKey),
           !yesterday.isOff,
           state.settings.offerWrapUpYesterday,
           state.journal(on: previousKey).first(where: { $0.kind == .reflection }) == nil,
           state.settings.schedule(for: DayKey.date(from: previousKey) ?? previous) != nil {
            pendingWrapUpDay = previousKey
        }
        refreshCalendar(force: true)
        restorePendingConfirmation()
    }

    private func resetSeatedClock() {
        seatedRemainder = 0
        guard var day = today, day.start != nil, day.end == nil else { return }
        day.seatedSince = now
        // While the screen is locked this runs every tick. Marking it dirty
        // rewrote the whole state every 20 seconds all night, for a value that
        // cannot be observed until the user is back.
        updateDay(day, markDirty: false)
    }

    /// The day never starts on its own. Sustained activity inside the ask
    /// window puts "Has your workday started?" on screen, and it stays there
    /// until it is answered or today can no longer be started.
    private func checkDayStartQuestion(rawDelta: TimeInterval) {
        let away = idleMonitor.isLockedOrAsleep || rawDelta > Tuning.sleepGapSeconds
        activityStreak.sample(now: now, idleSeconds: idleMonitor.idleSeconds(), away: away)
        if let notice = planReadyNotice, notice.dayKey != todayKey() {
            planReadyNotice = nil
        }
        guard onboardingStep == nil, !state.settings.showDemoData,
              DayStartPrompt.isEligible(state: state, now: now) else {
            if dayStartQuestion != nil { dayStartQuestion = nil }
            return
        }
        guard dayStartQuestion == nil,
              DayStartPrompt.shouldAsk(state: state, now: now, streak: activityStreak,
                                       snoozedUntil: dayStartSnoozedUntil) else { return }
        dayStartQuestion = DayStartQuestion(activeSince: activityStreak.startedAt ?? now)
    }

    /// "Yes": the day starts when the activity began, not at the click.
    func confirmDayStart() {
        let since = dayStartQuestion?.activeSince
        dayStartQuestion = nil
        startDay(since: since)
    }

    /// "Not yet": ask again in half an hour if the activity continues.
    func snoozeDayStart() {
        dayStartSnoozedUntil = now.addingTimeInterval(DayStartPrompt.snoozeSeconds)
        dayStartQuestion = nil
    }

    func declineDayStart() {
        dayStartQuestion = nil
        if today?.isOff != true { toggleOffToday() }
    }

    func openPlanFromNotice() {
        planReadyNotice = nil
        requestWindow?(.plan)
    }

    private func accumulateSeated(delta: TimeInterval) {
        guard var day = today, day.start != nil, day.end == nil else { return }
        guard session == nil, !day.isOff else { return }
        // Nothing accrues after the workday ends unless the user chose to keep
        // working. Otherwise an evening at the desk looked like a long shift.
        if let range = state.settings.workRange(for: now),
           now >= range.end,
           (day.extendedUntil.map { $0 <= now } ?? true) {
            return
        }
        let idle = idleMonitor.idleSeconds()
        // Time without input is not sitting. What it was instead is settled
        // when I am back, in `noticeAbsence`.
        guard idle < Tuning.idleResetSeconds else { return }
        seatedRemainder += delta
        let minutes = Int(seatedRemainder / 60)
        guard minutes > 0 else {
            if day.seatedSince == nil {
                day.seatedSince = now
                updateDayIfChanged(day)
            }
            return
        }
        seatedRemainder -= Double(minutes * 60)
        day.seatedMinutes += minutes
        if day.seatedSince == nil { day.seatedSince = now }
        day.longestSeatedMinutes = max(day.longestSeatedMinutes, day.seatedMinutes)
        updateDayIfChanged(day)
    }

    // MARK: Coming back

    /// Being away is a break from the chair, whatever it was for, so the
    /// timer restarts. Whether it counts is my call: away is not always moving.
    private func noticeAbsence() {
        if let question = awayQuestion,
           now.timeIntervalSince(question.absence.end) > AwayPolicy.questionSeconds {
            awayQuestion = nil
        }
        if let counted = countedSession,
           now.timeIntervalSince(counted.countedAt) > CountedSession.shownSeconds {
            countedSession = nil
        }
        guard let absence = awayTracker.sample(now: now, idleSeconds: idleMonitor.idleSeconds(),
                                               lockedOrAsleep: idleMonitor.isLockedOrAsleep,
                                               inCall: media.callDetected) else { return }
        // A session that is still running, or one waiting for its answer,
        // already covers the time.
        guard session == nil, pendingConfirmation == nil, var day = today else { return }
        let outcome = AwayPolicy.outcome(absence, day: day, breaks: state.breaks(on: day.dayKey),
                                         meetings: (todayPlan?.events ?? []).filter(Meetings.isMeetingCandidate)
                                             .map { TimeRange(start: $0.start, end: $0.end) },
                                         settings: state.settings)
        guard outcome != .ignore else { return }
        let before = day.seatedClock
        day.restartSeatedClock(at: now, nextBreakIn: nextBreakInterval())
        seatedRemainder = 0
        updateDay(day)
        dismissOverlay()
        notifications.clearNotifications(prefix: "break-")
        lastPromptedDue = nil
        lastOverlayDue = nil
        if case .ask(let credit, let minutes) = outcome {
            awayQuestion = AwayQuestion(absence: absence, credit: credit, minutes: minutes, clock: before)
        }
    }

    /// "Count It": the time away goes into the day like any other session.
    func countAway() {
        guard let question = awayQuestion else { return }
        awayQuestion = nil
        let event = AwayPolicy.event(question.absence, credit: question.credit,
                                     minutes: question.minutes, dayKey: DayKey.make(question.absence.start))
        state.breaks.append(event)
        if question.credit == .lunch { lunchReminder = false }
        activitiesChanged(on: event.dayKey)
        showCounted(event, clock: nil)
    }

    /// "Don't Count": the timer has restarted, and that is all.
    func dismissAway() {
        awayQuestion = nil
    }

    /// "I Was Here": reading, or on the phone at the desk. The timer goes on
    /// from where it was, with the time in between as sitting.
    func wasNotAway() {
        guard let question = awayQuestion else { return }
        awayQuestion = nil
        guard var day = today, day.dayKey == DayKey.make(question.absence.start) else { return }
        // A break handled since then has its own say about the timer.
        guard day.lastBreakEnd == question.clock.lastBreakEnd else { return }
        let sinceBack = day.seatedMinutes
        day.seatedClock = question.clock
        day.seatedMinutes += question.absence.minutes + sinceBack
        day.longestSeatedMinutes = max(day.longestSeatedMinutes, day.seatedMinutes)
        updateDay(day)
        save()
        recomputeDecision()
    }

    private func refreshMedia() {
        guard now.timeIntervalSince(lastMediaSample) >= 10 else { return }
        guard !mediaBusy else { return }
        lastMediaSample = now
        mediaBusy = true
        let inEvent = todayPlan?.currentMeeting(at: now) != nil
        let moment = now
        // Workspace queries stay on the main thread. The audio and camera
        // queries below do not.
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let monitor = mediaMonitor
        Task { @MainActor in
            let nextMedia = await monitor.sampleOffMain(now: moment, hasCalendarEvent: inEvent,
                                                        frontmost: frontmost, runningBundleIDs: running)
            self.mediaBusy = false
            if nextMedia != self.media { self.media = nextMedia }
            self.trackTalkSession()
        }
    }

    /// Calls are recorded from the camera/mic signal in known conferencing
    /// apps. A short gap is bridged so switching windows does not split a call,
    /// and anything under the minimum is thrown away as a false positive.
    private func trackTalkSession() {
        guard state.settings.meetingCountDetectedCalls else {
            if let active = state.activeTalkSession {
                finishTalkSession(active)
            }
            return
        }

        if media.callDetected {
            let bundle = media.callBundleID
            // A stale session can survive a crash. Never merge a call from a
            // previous launch into today's one.
            if var active = state.activeTalkSession,
               now.timeIntervalSince(active.end) <= Tuning.sleepGapSeconds {
                if active.bundleID == bundle || active.bundleID == nil || bundle == nil {
                    active.end = now
                    active.usedCamera = active.usedCamera || media.cameraInUse
                    active.usedMicrophone = active.usedMicrophone
                        || (media.microphoneInUse && !media.microphoneIgnored)
                    active.bundleID = active.bundleID ?? bundle
                    active.appName = active.appName.isEmpty
                        ? (media.callAppName ?? "Call") : active.appName
                    state.activeTalkSession = active
                } else {
                    finishTalkSession(active)
                    state.activeTalkSession = TalkSession(
                        start: now, end: now,
                        appName: media.callAppName ?? "Call", bundleID: bundle,
                        usedCamera: media.cameraInUse,
                        usedMicrophone: media.microphoneInUse && !media.microphoneIgnored)
                }
            } else {
                if let stale = state.activeTalkSession {
                    finishTalkSession(stale)
                }
                state.activeTalkSession = TalkSession(
                    start: now, end: now,
                    appName: media.callAppName ?? "Call", bundleID: bundle,
                    usedCamera: media.cameraInUse,
                    usedMicrophone: media.microphoneInUse && !media.microphoneIgnored)
            }
            dirty = true
            return
        }

        guard let active = state.activeTalkSession else { return }
        // The media signal drops between samples and while the user switches
        // apps. Only end the call after a real absence.
        if now.timeIntervalSince(active.end) > Tuning.sleepGapSeconds {
            finishTalkSession(active)
        }
    }

    private func finishTalkSession(_ session: TalkSession, refresh: Bool = true) {
        state.activeTalkSession = nil
        let minimum = max(1, state.settings.meetingMinimumCallMinutes) * 60
        if session.seconds >= Double(minimum) {
            state.talkSessions.append(session)
            let cutoff = now.adding(days: -Tuning.insightHistoryDays)
            state.talkSessions.removeAll { $0.end < cutoff }
            DaylineLog.app.info("Detected \(session.signal.lowercased()) call in \(session.appName, privacy: .public), \(session.minutes) min")
        }
        dirty = true
        if refresh { rebuildMeetingAnalysis() }
    }

    private func updateSession() {
        if let active = session {
            // The session countdown is the one place that needs a one-second
            // clock. The general clock stays on the ten-second evaluate, so
            // screens that are not the session do not redraw every second.
            let moment = Date()
            sessionClock.tick(moment)
            let transition = SessionReducer.reduce(active.snapshot, .tick, now: moment)
            let remaining = active.secondsRemaining(at: moment)
            let minute = (remaining + 59) / 60
            let publishedMinute = (sessionSecondsRemaining + 59) / 60
            if minute != publishedMinute || (remaining == 0 && sessionSecondsRemaining != 0) {
                sessionSecondsRemaining = remaining
                onDecisionChanged?()
            }
            if transition.outcome == .timeUp {
                finishSession(byHand: false)
            }
        } else if sessionSecondsRemaining != 0 {
            sessionSecondsRemaining = 0
        }
        updateSessionTicker()
    }

    /// A one-second clock while a session runs. The ten-second tick left the
    /// session window sitting at 0:00, sometimes for most of a tick, and App
    /// Nap could stretch that further on a background window.
    private func updateSessionTicker() {
        let running = session != nil && session?.pausedAt == nil
        if running {
            coach.start { [weak self] in self?.coachTick() }
        } else {
            coach.stop()
        }
        if running {
            guard sessionTicker == nil else { return }
            sessionClock.tick()
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.updateSession() }
            }
            RunLoop.main.add(t, forMode: .common)
            sessionTicker = t
            // App Nap throttles timers of an app whose windows are not visible.
            // Keep this one honest without preventing the Mac from sleeping.
            sessionActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Break session countdown")
        } else if sessionTicker != nil {
            sessionTicker?.invalidate()
            sessionTicker = nil
            if let activity = sessionActivity {
                ProcessInfo.processInfo.endActivity(activity)
                sessionActivity = nil
            }
        }
    }

    private func recomputeDecision() {
        let key = todayKey()
        let day = state.day(key)
        // `todayPlan` caches by day, events and settings. Planning again here
        // repeated the same work on every 10-second tick.
        dropReleasedBreakMoves()
        dropReleasedBreakAdditions()
        let plan = todayPlan
        dropLapsedBreakSkips()
        func decide(_ inputs: ScoreInputs) -> BreakDecision {
            BreakEngine.decide(now: now, day: day, settings: state.settings, plan: plan,
                               habits: habits, history: exerciseHistory, score: inputs,
                               skips: activeBreakSkips, moves: activeBreakMoves,
                               additions: activeBreakAdditions, health: health, media: media,
                               activeBreak: session != nil || pendingConfirmation != nil,
                               activeKind: session?.kind)
        }
        // The forecast needs to know when the next break comes, and the menu
        // needs to know what the forecast says would be missed. Timing never
        // depends on the boost, so the second pass only settles the cards.
        var inputs = scoreInputs
        inputs.boost = cachedForecast?.boost ?? []
        var next = decide(inputs)
        let forecast = forecast(next: next.isDue ? now : (next.dueAt ?? next.expectedAt), inputs: inputs)
        if forecast.boost != inputs.boost {
            inputs.boost = forecast.boost
            next = decide(inputs)
        }
        // A new break starts from the best fit.
        if next.dueAt != suggestionDue {
            suggestionDue = next.dueAt
            if suggestionIndex != 0 { suggestionIndex = 0 }
        }
        applyBreakAdvice(to: &next, plan: plan)
        if let suggestion = next.suggestedStandingCall {
            let handled = state.breaks(on: key).contains { $0.sourceEventID == suggestion.event.id }
            let dismissed = state.isStandingEventDismissed(suggestion.event.id)
            if suggestion.event.end <= now || handled || dismissed {
                next.suggestedStandingCall = nil
            }
        }
        // Only publish a new decision when it differs. Every screen that
        // observes the model otherwise redraws on each 10-second tick.
        if next != decision { decision = next }
        let heads = BreakHeadsUp.make(decision: next, plan: plan, settings: state.settings, now: now,
                                      likely: next.exercise == nil ? likelyExercise(at: next.dueAt) : nil,
                                      mirroring: DisplayMirroring.isActive)
        if heads != headsUp { headsUp = heads }
        // Ending the day, starting Focus, going Off, midnight or the user
        // closing the prompt all stop the overlay being the right surface.
        if overlayShowing, !(next.isDue && next.step == .overlay) {
            dismissOverlay()
        }
    }

    /// The on-demand answer and "Pick something else" replace only which
    /// exercise the card shows. Timing, escalation and the day's counters stay
    /// with the engine. A suggestion that no longer fits the gap is dropped.
    private func applyBreakAdvice(to decision: inout BreakDecision, plan: DayPlan?) {
        // A suggestion is for a break that has not started. A late answer must
        // not rewrite the exercise or kind of the session already running.
        guard session == nil, pendingConfirmation == nil else { return }
        guard let advice = breakAdvice else { return }
        let available = ExerciseLibrary.available(settings: state.settings)
        guard let plan, let gap = plan.gap(at: now),
              gap.start == advice.gapStart, gap.end == advice.gapEnd,
              TimeRange.minutesBetween(now, gap.end) >= advice.exercise.minutesLow,
              available.contains(where: { $0.id == advice.exercise.id }) else {
            breakAdvice = nil
            return
        }
        // Stress, Body Battery, sleep and lunch are measured now. A preview
        // asked for before the break was due does not outrank them.
        if !advice.requestedWhileDue, decision.isDue, decision.reason.outranksEarlierAdvice {
            breakAdvice = nil
            return
        }
        decision.exercise = advice.exercise
        decision.kind = advice.exercise.kind
        decision.minutes = suggestedMinutes(for: advice.exercise,
                                            room: TimeRange.minutesBetween(now, gap.end))
        decision.isPlanned = advice.isFromModel
        decision.planWhy = advice.why
        // The base decision's plan item belongs to the exercise it replaced.
        decision.planItemID = nil
    }

    private func escalateIfNeeded() {
        // Nobody is there to see it, and leaving is the break.
        guard decision.isDue, !awayTracker.isAway else { return }
        guard decision.dueAt != lastPromptedDue else {
            if decision.step == .overlay, lastOverlayDue != decision.dueAt {
                lastOverlayDue = decision.dueAt
                showOverlay()
            }
            return
        }
        if decision.step >= .notification {
            lastPromptedDue = decision.dueAt
            let title = decision.exercise?.displayTitle ?? "Time to move"
            notifications.postBreak(title: title,
                                    body: decision.why.isEmpty ? "You have been seated for a while." : decision.why,
                                    dueAt: decision.dueAt ?? now)
            SoundPlayer.breakStart(enabled: state.settings.sounds)
        }
        if decision.step == .overlay, decision.dueAt != lastOverlayDue {
            lastOverlayDue = decision.dueAt
            showOverlay()
        }
    }

    private func checkWindDown() {
        guard var day = today, day.start != nil, day.end == nil, !day.isOff else { return }
        // "Keep working" extends the day; do not re-prompt until it expires.
        if let extended = day.extendedUntil, extended > now { return }
        guard day.windDownPromptedAt == nil else { return }
        var target = state.settings.windDown.date(on: now)
        if let last = state.events(on: todayKey()).filter({ $0.blocksTime }).map(\.end).max(),
           last > target {
            target = last.adding(minutes: 2)
        }
        guard now >= target else { return }
        day.windDownPromptedAt = now
        updateDay(day)
        windDownPrompt = true
        let summary = Summarizer.metrics(dayKey: todayKey(), state: state)
        notifications.postWindDown(
            body: "\(summary.movedMinutes) min moving, \(Fmt.count(summary.breaksTaken, "break")), lunch \(summary.lunchMinutes) min. Finish the day or keep working?")
    }

    private func checkLunchReminder() {
        guard let day = today, day.start != nil, day.end == nil, !day.isOff else { return }
        guard !day.lunchSkipped, day.lunchMinutes < state.settings.lunchTargetMinutes else { return }
        guard lastLunchReminderDay != day.dayKey else { return }
        let windowStart = state.settings.lunchWindowStart.date(on: now)
        var windowEnd = state.settings.lunchWindowEnd.date(on: now)
        if windowEnd <= windowStart { windowEnd = windowEnd.adding(days: 1) }
        let remindAt = windowStart.adding(minutes: -max(0, state.settings.lunchReminderMinutes))
        // With a lead of 0 the reminder is due at the window start, not never.
        // Allowing the whole window also catches the case where the Mac was
        // asleep during the pre-window slice.
        guard now >= remindAt, now < windowEnd else { return }
        guard todayPlan?.lunchGap != nil else { return }
        lastLunchReminderDay = day.dayKey
        lunchReminder = true
        notifications.postLunchReminder(body: "Your lunch window opens at \(Fmt.time.string(from: windowStart)). Head out, or take it later from the popover.")
    }

    private func checkWeeklyInsight() {
        guard state.settings.ai.weeklyInsights, !state.settings.showDemoData else { return }
        guard now.timeIntervalSince(lastWeeklyInsightCheck) > 3600 else { return }
        lastWeeklyInsightCheck = now
        weeklyInsightIfNeeded()
    }

    private func checkStandingSuggestion() {
        guard let suggestion = standingSuggestionForDisplay else { return }
        guard now >= suggestion.suggestAt else { return }
        guard lastStandingNoticeEventID != suggestion.event.id else { return }
        lastStandingNoticeEventID = suggestion.event.id
        let where_ = suggestion.target == .pad ? "walking pad" : (suggestion.target == .desk ? "standing desk" : "standing")
        let body: String
        if suggestion.isActive(at: now) {
            body = "Started. \(suggestion.minutesRemaining(at: now)) min left. Take it on the \(where_) and confirm the end."
        } else if suggestion.event.end <= now {
            body = "That call ran late. A short standing break still counts."
        } else {
            body = "Starts in \(max(1, TimeRange.minutesBetween(now, suggestion.event.start))) min. Take it on the \(where_)."
        }
        notifications.postStandingCall(title: suggestion.event.title, body: body,
                                       eventID: suggestion.event.id)
    }
}

// MARK: - Day lifecycle

extension AppModel {
    /// `since` backdates a start confirmed from the day-start question to the
    /// moment the activity began, so that stretch counts as seated time.
    func startDay(since: Date? = nil) {
        let key = todayKey()
        var day = state.day(key) ?? WorkDay(dayKey: key, date: now, targets: state.settings.targets)
        guard day.start == nil else { return }
        // A day marked off before it started still carries that marker and an
        // end time. Starting it is an explicit "I'm working", so clear both.
        if day.isOff || state.offDays.contains(key) {
            day.isOff = false
            state.offDays.removeAll { $0 == key }
        }
        day.end = nil
        day.endSource = nil
        let start = DayStartPrompt.startTime(activeSince: since, now: now, settings: state.settings)
        day.start = start
        day.startSource = .manual
        day.timeZoneID = TimeZone.current.identifier
        day.targets = state.settings.targets
        // The interval follows the readings, the habits and the pace of the day.
        let interval = nextBreakInterval()
        day.nextBreakDue = max(start.adding(minutes: interval),
                               now.addingTimeInterval(DayStartPrompt.firstBreakFloorSeconds))
        day.seatedSince = start
        let backfilled = TimeRange.minutesBetween(start, now)
        if backfilled > 0 {
            day.seatedMinutes += backfilled
            day.longestSeatedMinutes = max(day.longestSeatedMinutes, day.seatedMinutes)
        }
        dayStartQuestion = nil
        dayStartSnoozedUntil = nil
        updateDay(day)
        save()
        refreshCalendar(force: true)
        toast = backfilled > 0 ? "Day started at \(Fmt.time.string(from: start))." : "Day started."
        if state.settings.checkInMorning,
           state.checkIns(on: key).isEmpty,
           lastMorningCheckInDay != key {
            lastMorningCheckInDay = key
            openCheckIn(source: .morning)
        }
    }

    func endDay() {
        if let active = session {
            toast = "Finish or stop the \(active.kind.shortTitle.lowercased()) first."
            return
        }
        guard var day = today else { return }
        if day.end == nil {
            day.end = now
            day.endSource = .manual
            day.nextBreakDue = nil
            day.snoozedUntil = nil
            day.extendedUntil = nil
            updateDay(day)
            // The skips were for breaks that will not come now. Their records
            // stay in the day's numbers.
            state.breakSkips.removeAll()
            // Moves last for the day; tomorrow is planned as if none was made.
            state.breakMoves.removeAll()
            breakMoveNotice = nil
            windDownPrompt = false
            notifications.clearNotifications(prefix: "break-")
            notifications.clearNotifications(prefix: "lunch-")
            notifications.clearNotifications(prefix: "winddown-")
            save()
            toast = "Day ended. \(Fmt.count(todayMetrics.breaksTaken, "break")), \(Fmt.compactDuration(todayMetrics.movedMinutes)) moving."
            if state.settings.checkInEndOfDay {
                openReflection(dayKey: todayKey())
            }
        }
    }

    func endDayFromPrompt() {
        windDownPrompt = false
        endDay()
    }

    /// "Keep working" clears the wind-down card and keeps seated time and
    /// breaks running for a while instead of silently accumulating all night.
    func extendDaysWork(minutes: Int? = nil) {
        guard var day = today else { return }
        let length = max(5, minutes ?? state.settings.extendWorkMinutes)
        day.extendedUntil = now.adding(minutes: length)
        day.windDownPromptedAt = nil
        day.nextBreakDue = now.adding(minutes: nextBreakInterval())
        updateDay(day)
        windDownPrompt = false
        notifications.clearNotifications(prefix: "winddown-")
        save()
        toast = "Working for another \(length) min."
    }

    func toggleOffToday() {
        guard session == nil else {
            toast = "Finish or stop the \(session?.kind.shortTitle.lowercased() ?? "session") first."
            return
        }
        let key = todayKey()
        var day = state.day(key) ?? WorkDay(dayKey: key, date: now, targets: state.settings.targets)
        day.isOff.toggle()
        if day.isOff {
            day.end = now
            day.endSource = .manual
            day.nextBreakDue = nil
            day.snoozedUntil = nil
            if !state.offDays.contains(key) { state.offDays.append(key) }
            windDownPrompt = false
            lunchReminder = false
            toast = "Off today. No prompts."
        } else {
            day.end = nil
            if day.start == nil {
                day.start = now
                day.startSource = .manual
            }
            // Coming back mid-day starts a fresh stretch instead of reviving
            // a break that was due while the day was off.
            day.seatedMinutes = 0
            day.seatedSince = now
            seatedRemainder = 0
            day.clearSnooze()
            day.nextBreakDue = now.adding(minutes: nextBreakInterval())
            state.offDays.removeAll { $0 == key }
            toast = "Day back on."
        }
        updateDay(day)
        save()
    }

}

// MARK: - Breaks

extension AppModel {
    /// A notification action is only valid for the break it was posted for.
    /// Without this, a banner left in Notification Center hours ago could
    /// record a skip for an unrelated break or burn a snooze.
    private func breakActionStillApplies(_ due: Date?) -> Bool {
        guard decision.isDue else {
            notifications.clearNotifications(prefix: "break-")
            return false
        }
        if let due, let current = decision.dueAt,
           abs(current.timeIntervalSince(due)) >= 2 {
            notifications.clearNotifications(prefix: "break-")
            return false
        }
        return true
    }

    func startBreakNow() {
        // What starts is what is showing, also after "Something Else".
        if decision.isDue, suggestionIndex > 0, let suggestion {
            startFromMenu(suggestion)
            return
        }
        guard let exercise = decision.exercise ?? ExerciseLibrary.available(settings: state.settings).first else {
            toast = "No break available right now."
            return
        }
        // Only a break the rules chose says anything about the rules.
        if decision.isDue, decision.exercise != nil, breakAdvice == nil {
            recordShadowComparison(started: exercise)
        }
        // What was on screen, and what was started from it.
        if let menu = decision.menu, decision.kind != .lunch {
            state.recordOffer(shown: orderedMenu(menu).shown(through: suggestionIndex), started: exercise.id, at: now)
        }
        startBreak(exercise: exercise, kind: exercise.kind, plannedAt: decision.dueAt ?? now,
                   minutes: nil, meetingTitle: nil, planItemID: decision.planItemID)
    }

    // MARK: The menu

    /// The one thing to do now: the best fit, with an answer from the model
    /// put first when there is one, or what "Something Else" moved on to.
    var suggestion: Scored? {
        guard let menu = decision.menu, decision.kind != .lunch else { return nil }
        return orderedMenu(menu).suggestion(suggestionIndex)
    }

    /// Everything that is not suggested, with what holds each one back.
    var otherSuggestions: [Scored] {
        guard let menu = decision.menu, decision.kind != .lunch else { return [] }
        let shown = suggestion?.id
        return (orderedMenu(menu).cards + menu.out).filter { $0.id != shown }
    }

    var hasOtherSuggestions: Bool { (decision.menu?.cards.count ?? 0) > 1 }

    private func orderedMenu(_ menu: BreakMenu) -> BreakMenu {
        guard let advised = breakAdvice?.exercise.id, decision.exercise?.id == advised,
              let index = menu.cards.firstIndex(where: { $0.id == advised }), index > 0 else { return menu }
        var ordered = menu
        ordered.cards.insert(ordered.cards.remove(at: index), at: 0)
        return ordered
    }

    /// "Something Else": the next best that fits, and round again.
    func showSomethingElse() {
        guard let menu = decision.menu, hasOtherSuggestions else { return }
        suggestionIndex = (suggestionIndex + 1) % menu.cards.count
    }

    /// Starts one card. The break moment records what was shown and what I
    /// started, which is what "You take it" learns from.
    func startFromMenu(_ card: Scored) {
        guard session == nil, let menu = decision.menu, menu.option(card.id) != nil else {
            startActivity(id: card.id, minutes: card.minutes)
            return
        }
        state.recordOffer(shown: orderedMenu(menu).shown(through: suggestionIndex), started: card.id, at: now)
        startBreak(exercise: card.activity.exercise, kind: card.activity.kind,
                   plannedAt: decision.dueAt ?? now, minutes: card.minutes, meetingTitle: nil)
    }

    /// Starts what is showing, by its button or by Return.
    func startSuggestion() {
        if let suggestion { startFromMenu(suggestion) } else { startBreakNow() }
    }

    /// The second button of a due break: later while there are snoozes left,
    /// then skip. One button, so there is never a choice between two ways of
    /// putting it off.
    var canPostpone: Bool { decision.snoozesLeft > 0 }

    var postponeLabel: String {
        canPostpone ? "Later, in \(state.settings.snoozeMinutes) Min" : "Skip This Break"
    }

    func postponeBreak() {
        if canPostpone { snoozeBreak() } else { skipDueBreak() }
    }

    /// Lets this break go. The next one is a full interval away, the activity
    /// can come up again, and the hour is not marked as a busy one.
    func skipDueBreak() {
        guard decision.isDue else {
            notifications.clearNotifications(prefix: "break-")
            return
        }
        if let menu = decision.menu, decision.kind != .lunch {
            state.recordOffer(shown: orderedMenu(menu).shown(through: 0), started: nil, at: now)
        }
        let next = nextBreakInterval()
        skipBreak(reason: .passed, retryMinutes: next, message: "Skipped. Next break in \(next) min.")
    }

    // MARK: In a call

    /// What could be done in the call that is running. Never a prompt.
    var callMenu: BreakMenu? {
        guard session == nil, pendingConfirmation == nil else { return nil }
        return decision.callMenu
    }

    /// Starts one card of the in-call menu. It runs until the call ends at
    /// the latest, and a walk or a stand counts as that call's.
    func startFromCallMenu(_ card: Scored) {
        guard let menu = decision.callMenu, let event = decision.waitingForMeeting,
              menu.option(card.id) != nil else { return }
        state.recordOffer(shown: menu.callCards.map(\.id), started: card.id, at: now)
        let moving = card.activity.resolvedPosture != .other
        let left = TimeRange.minutesBetween(now, event.end)
        startBreak(exercise: card.activity.exercise, kind: card.activity.kind, plannedAt: now,
                   minutes: moving ? max(2, left) : card.minutes,
                   meetingTitle: event.title, endAt: event.end,
                   sourceEventID: moving ? event.id : nil)
    }

    /// The camera rule for one of today's meetings, and my override of it.
    func isCameraOn(eventID: String) -> Bool? {
        guard let event = state.events(on: todayKey()).first(where: { $0.id == eventID }),
              Meetings.isMeetingCandidate(event) else { return nil }
        return CameraRule.isCameraOn(event, cameraOff: Set(state.cameraOffMeetings))
    }

    func isCameraOffChosen(eventID: String) -> Bool {
        state.events(on: todayKey()).first { $0.id == eventID }
            .map { state.isCameraOff(title: $0.title) } ?? false
    }

    /// "Camera off in This Meeting": kept for every meeting with this title.
    func setCameraOff(_ off: Bool, eventID: String) {
        guard let event = state.events(on: todayKey()).first(where: { $0.id == eventID }) else { return }
        state.setCameraOff(off, title: event.title)
        cachedForecast = nil
        save()
        toast = off ? "Camera off for \(event.title), every time." : "Back to the usual for \(event.title)."
        recomputeDecision()
    }

    /// Quick-start from the menu bar or the break hotkey.
    func startBreak(kind: BreakKind) {
        guard let exercise = ExerciseLibrary.forKind(kind, settings: state.settings).first else { return }
        startBreak(exercise: exercise, kind: kind, plannedAt: now, minutes: nil,
                   meetingTitle: nil)
    }

    /// Starts any activity on demand, not just the one the engine picked. The
    /// length comes from the picker; the seated reset, goal credits and the
    /// next due break behave exactly as they do for a suggested break.
    func startActivity(id exerciseID: String, minutes: Int) {
        guard let exercise = activityChoices.first(where: { $0.id == exerciseID }) else {
            toast = "That activity is not available."
            return
        }
        guard today?.start != nil, today?.end == nil else {
            activityDraft = nil
            toast = "Start the day first."
            return
        }
        activityDraft = nil
        startBreak(exercise: exercise, kind: exercise.kind, plannedAt: now,
                   minutes: max(1, minutes), meetingTitle: nil)
    }

    /// Opens the custom-minutes sheet for an activity that has no preset the
    /// user wants. The picker lives in the main window, so bring it forward.
    func openActivityPicker(exerciseID: String, minutes: Int? = nil) {
        guard let exercise = activityChoices.first(where: { $0.id == exerciseID }) else { return }
        closePopover?()
        mainSection = .overview
        requestWindow?(.main)
        activityDraft = ActivityStartDraft(exerciseID: exercise.id,
                                           minutes: minutes ?? exercise.minutesLow)
    }

    func startBreak(exercise: ExerciseDef, kind: BreakKind, plannedAt: Date,
                    minutes: Int?, meetingTitle: String?, endAt: Date? = nil,
                    sourceEventID: String? = nil, planItemID: String? = nil) {
        if session != nil {
            openSessionWindow()
            return
        }
        guard let day = today, day.start != nil, day.end == nil else {
            toast = "Start the day first."
            return
        }
        closePopover?()
        dismissOverlay()
        // The banner that offered this break has done its job.
        notifications.clearNotifications(prefix: "break-")
        notifications.clearNotifications(prefix: "lunch-")
        let requested = max(1, minutes ?? suggestedMinutes(for: exercise))
        // The session starts at the click, not at the last ten-second tick.
        // `now` can lag the wall clock by a whole tick, and the session window
        // measures from the real clock, so a stale start opened box breathing
        // up to ten seconds into its first cycle.
        let start = Date()
        var endsAt = SessionTiming.end(start: start, requestedMinutes: requested, hardEnd: endAt)
        guard endsAt.timeIntervalSince(start) >= 60 else {
            toast = "Not enough time left for this block."
            return
        }
        // Steps fill the session. Reps take as long as they take, so the
        // session ends with the last one.
        let script = SessionScript.make(for: exercise, seconds: endsAt.timeIntervalSince(start),
                                        limit: endAt?.timeIntervalSince(start))
        if let script { endsAt = start.addingTimeInterval(script.total) }
        // The timer can be shorter than the requested block when a standing
        // call is started late. Only the confirmed window can be credited.
        let length = max(1, SessionTiming.confirmedMinutes(startedAt: start, endedAt: endsAt,
                                                           plannedMinutes: requested))
        let event = BreakEvent(dayKey: DayKey.make(start), exerciseID: exercise.id, kind: kind,
                               plannedAt: plannedAt,
                               escalationStep: decision.step.rawValue,
                               startedAt: start,
                               outcome: .planned,
                               minutes: length,
                               needsConfirmation: true,
                               sourceEventID: sourceEventID,
                               title: kind == .custom ? exercise.name : nil,
                               countsAsStanding: customCountsAsStanding(exerciseID: exercise.id),
                               planItemID: planItemID)
        state.breaks.append(event)
        if let planItemID { markPlanItemUsed(planItemID) }
        // The advice has served its purpose, and the cache belongs to the gap
        // whose break just started.
        breakAdvice = nil
        breakAdviceError = nil
        adviceCache.removeAll()
        dirty = true
        session = BreakSession(id: event.id, eventID: event.id, exercise: exercise, kind: kind,
                               startedAt: start, endsAt: endsAt,
                               plannedAt: plannedAt, meetingTitle: meetingTitle,
                               isLunch: kind == .lunch, script: script)
        awayQuestion = nil
        countedSession = nil
        syncLiveSession()
        sessionSecondsRemaining = max(0, Int(endsAt.timeIntervalSince(start).rounded()))
        lastPromptedDue = nil
        lastOverlayDue = nil
        SoundPlayer.breakStart(enabled: state.settings.sounds)
        notifications.clearNotifications(prefix: "counted-")
        // Guided steps need a screen. Everything else done standing, walking
        // or away from the Mac keeps to the menu bar.
        if state.settings.compactSessions, script == nil || isInCall,
           kind.isAwayFromMac || (state.settings.activity(exercise.id)?.resolvedPosture ?? .other) != .other {
            // The last session's count may still be up there.
            if stageShowing { closeStage() }
            toast = "\(exercise.displayTitle) started · \(length) min. The menu bar shows the countdown."
        } else {
            if canUseStage { showStage() } else { requestWindow?(.session) }
        }
        updateSessionTicker()
        recomputeDecision()
    }

    func openSessionWindow() {
        if session == nil, pendingConfirmation == nil, countedSession == nil { return }
        requestWindow?(.session)
    }

    func takeStandingCall(as target: StandingTarget? = nil, eventID: String? = nil) {
        guard var suggestion = standingSuggestionForDisplay else { return }
        // A banner from an earlier call must not start whichever call is
        // current now, and must not start one the calendar already dropped.
        if let eventID {
            guard suggestion.event.id == eventID else {
                notifications.clearStandingNotification(eventID: eventID)
                return
            }
        }
        if let target { suggestion.target = target }
        let ranLate = suggestion.event.end <= now
        if ranLate && now.timeIntervalSince(suggestion.event.end) > 10 * 60 {
            toast = "That standing block has ended."
            return
        }
        let remaining = suggestion.minutesRemaining(at: now)
        let lateMinutes = ranLate ? 5 : remaining
        guard lateMinutes >= 2 else {
            toast = "Only \(remaining) min left. Too short to start."
            return
        }
        // Whichever of my options is the walking one, or the standing one.
        guard let option = state.settings.callOption(suggestion.target == .pad ? .walking : .standing)
                ?? state.settings.callOption(.standing) ?? state.settings.callOption(.walking) else {
            toast = "Nothing you set up can be done standing or walking in a call."
            return
        }
        let exercise = option.exercise
        let kind = option.kind
        // The block itself is the hard end: starting late leaves only what is
        // left of it, and starting early still stops when the call ends. A
        // meeting that ran late gets a short five-minute standing break.
        startBreak(exercise: exercise, kind: kind, plannedAt: suggestion.event.start,
                   minutes: max(2, lateMinutes), meetingTitle: suggestion.event.title,
                   endAt: ranLate ? now.adding(minutes: 5) : suggestion.event.end,
                   sourceEventID: suggestion.event.id)
    }

    /// "Not this one": hide this occurrence without recording a skipped break.
    func dismissStandingCall(eventID: String? = nil) {
        guard let suggestion = standingSuggestionForDisplay else {
            if let eventID { notifications.clearStandingNotification(eventID: eventID) }
            return
        }
        if let eventID, suggestion.event.id != eventID {
            notifications.clearStandingNotification(eventID: eventID)
            return
        }
        if !state.dismissedStandingEventIDs.contains(suggestion.event.id) {
            state.dismissedStandingEventIDs.append(suggestion.event.id)
        }
        state.dismissedStandingEventIDs = Array(state.dismissedStandingEventIDs.suffix(200))
        lastStandingNoticeEventID = suggestion.event.id
        notifications.clearStandingNotification(eventID: suggestion.event.id)
        save()
        toast = "Not this one. It won't be suggested again."
        recomputeDecision()
    }

    /// What Dayline suggests for one of today's meetings without a choice
    /// for this occurrence: an "Always", what you usually do, the rules, the
    /// default for its size.
    func standingRuleTarget(eventID: String) -> StandingTarget? {
        automaticMeetingActivity(eventID: eventID)?.target
    }

    func automaticMeetingActivity(eventID: String) -> MeetingActivity? {
        guard let event = state.events(on: todayKey()).first(where: { $0.id == eventID }) else { return nil }
        return Planner.meetingActivity(for: event, rules: state.settings.standingRules,
                                       context: meetingContext)
    }

    /// The "Always" choice for meetings with this one's title, if any.
    func rememberedMeetingChoice(eventID: String) -> StandingChoice? {
        guard let event = state.events(on: todayKey()).first(where: { $0.id == eventID }) else { return nil }
        return state.meetingChoices[MeetingHabits.titleKey(event.title)]
    }

    /// Makes a choice the standing answer for every meeting with this title,
    /// today's included. `nil` forgets it and lets Dayline learn again.
    func rememberMeetingChoice(_ choice: StandingChoice?, eventID: String) {
        guard let event = state.events(on: todayKey()).first(where: { $0.id == eventID }) else { return }
        let key = MeetingHabits.titleKey(event.title)
        guard !key.isEmpty else { return }
        state.meetingChoices[key] = choice
        // Today's occurrence follows the new standing answer.
        state.setStandingChoice(nil, for: eventID, at: now)
        if choice == .sitting {
            notifications.clearStandingNotification(eventID: eventID)
        } else if choice != nil {
            state.dismissedStandingEventIDs.removeAll { $0 == eventID }
        }
        cachedMeetingContext = nil
        save()
        switch choice {
        case .some(.sitting): toast = "Always sitting for \(event.title)."
        case .some(.desk): toast = "Always standing for \(event.title)."
        case .some(.pad): toast = "Always walking for \(event.title)."
        case .none: toast = "Dayline learns where you take \(event.title) again."
        }
        recomputeDecision()
    }

    /// Edits where one of today's meetings is taken. `nil` hands it back to
    /// the rules. Only this occurrence changes; the rules stay as they are.
    func setStandingChoice(_ choice: StandingChoice?, eventID: String) {
        guard let event = state.events(on: todayKey()).first(where: { $0.id == eventID }) else { return }
        // Kept even when it says what Dayline would suggest anyway: a call I
        // picked by hand is one I am asked about if it ends with nothing logged.
        state.setStandingChoice(choice, for: eventID, at: now)
        if choice == .sitting {
            notifications.clearStandingNotification(eventID: eventID)
        } else if choice != nil {
            // Picking a place for a call brings back one hidden with "Not this one".
            state.dismissedStandingEventIDs.removeAll { $0 == eventID }
        }
        save()
        switch choice {
        case .some(.sitting): toast = "Sitting for \(event.title)."
        case .some(let picked): toast = "\(picked.title) for \(event.title)."
        case .none: toast = "Back to your rules for \(event.title)."
        }
        recomputeDecision()
    }

    /// Everything the scorer reads besides the moment. The menu and the
    /// forecast are handed the same one.
    var scoreInputs: ScoreInputs {
        let week = Set(ActivityTargets.weekKeys(containing: now))
        return ScoreInputs(events: state.breaks.filter { week.contains($0.dayKey) },
                           offDays: Set(state.offDays), rates: takeRates,
                           boost: cachedForecast?.boost ?? [],
                           cameraOff: Set(state.cameraOffMeetings), meetings: meetingContext.habits)
    }

    /// How often I start each activity when it is shown.
    var takeRates: TakeRates {
        let key = "\(todayKey())|\(state.breakOffers.count)|\(BreakMoment.isMorning(now))"
        if let cachedRates, cachedRatesKey == key { return cachedRates }
        let learned = TakeRates.learn(offers: state.breakOffers, now: now)
        cachedRates = learned
        cachedRatesKey = key
        return learned
    }

    /// The likely plan for the rest of today and what will fall short. The
    /// plan screen redraws every second, so this is rebuilt at most once a
    /// minute and whenever the record, the activities or the readings change.
    private func forecast(next: Date?, inputs: ScoreInputs) -> DayForecast {
        guard let plan = todayPlan else {
            cachedForecast = nil
            return .empty
        }
        let key = todayKey()
        let skips = activeBreakSkips
        let stressed = (health.stress ?? 0) >= state.settings.garmin.stressHigh
        let signature = [key, "\(Int(now.timeIntervalSince1970) / 60)", "\(state.breaks.count)",
                         "\(state.breaks.last?.outcome.rawValue ?? "")", "\(skips.hashValue)",
                         "\(plan.timeline.count)", "\(plan.events.count)",
                         "\(state.breakMoves.hashValue)", "\(state.breakAdditions.hashValue)",
                         "\(state.settings.activities.hashValue)", "\(state.settings.equipment.hashValue)",
                         "\(state.cameraOffMeetings.count)", "\(state.breakOffers.count)",
                         "\(next.map { Int($0.timeIntervalSince1970) / 60 } ?? 0)",
                         "\(health.bodyBattery ?? -1)", "\(health.sleepScore ?? -1)",
                         "\(stressed)", "\(session == nil)"].joined(separator: "|")
        if let cachedForecast, cachedForecastKey == signature { return cachedForecast }
        let made = BreakForecast.forecast(plan: plan, day: today, settings: state.settings,
                                          inputs: inputs, health: health, skips: skips,
                                          next: next, now: now)
        cachedForecast = made
        cachedForecastKey = signature
        return made
    }

    /// The forecast as the last tick made it.
    var dayForecast: DayForecast { cachedForecast ?? .empty }

    /// What each remaining break slot in today's plan is likely to be.
    var breakForecast: [String: SlotForecast] { dayForecast.slots }

    /// The engine's next break, as a row of today's plan: which slot it
    /// belongs to and when it will be called. The plan and the menu bar both
    /// read the engine, so they name the same break at the same time.
    struct LiveBreak: Equatable {
        var slotID: String
        var at: Date
        var isDue: Bool
    }

    var liveBreak: LiveBreak? {
        guard let plan = todayPlan, let day = today, day.start != nil, day.end == nil, !day.isOff,
              session == nil, pendingConfirmation == nil, decision.phase == .active else { return nil }
        let isDue = decision.isDue && decision.kind != .lunch
        guard let at = isDue ? now : (decision.isDue ? nil : decision.expectedAt) else { return nil }
        let key = todayKey()
        // A slot the user tied to a time keeps it.
        var fixed = Set(appliedPlan?.moved.keys.map { $0 } ?? [])
        fixed.formUnion(addedBreaks?.added.keys.map { $0 } ?? [])
        guard let slot = BreakForecast.liveSlot(in: plan, at: at, events: state.breaks(on: key),
                                                skips: activeBreakSkips, fixed: fixed, now: now)
        else { return nil }
        return LiveBreak(slotID: slot.id, at: at, isDue: isDue)
    }

    /// Whether the rest of today can still reach the targets. `nil` when the
    /// day is off, over, or has no work hours.
    var feasibility: FeasibilityReport? {
        guard let plan = todayPlan else { return nil }
        let key = todayKey()
        return Feasibility.report(plan: plan, day: today, settings: state.settings,
                                  events: state.breaks(on: key), shortfalls: dayForecast.shortfalls,
                                  standingChoices: state.standingChoices,
                                  dismissedEventIDs: Set(state.dismissedStandingEventIDs),
                                  now: now)
    }

    /// Takes the feasibility card's advice: stand for the calls it named.
    /// Only those occurrences change; the standing rules stay as they are.
    func standForSuggestedCalls() {
        guard let report = feasibility, let target = report.standTarget, !report.standFor.isEmpty else {
            return
        }
        for call in report.standFor {
            state.setStandingChoice(target, for: call.id, at: now)
            state.dismissedStandingEventIDs.removeAll { $0 == call.id }
        }
        save()
        toast = "\(target.title) for \(Fmt.count(report.standFor.count, "call"))."
        recomputeDecision()
    }

    // MARK: Skipping a break that is still ahead

    /// Today's skipped-ahead breaks whose slot is still in the plan.
    var activeBreakSkips: [BreakSkip] {
        guard let plan = todayPlan else { return [] }
        return BreakSkip.active(state.breakSkips(on: todayKey()), slots: BreakForecast.slots(in: plan))
    }

    func breakSkip(for slot: PlanItem) -> BreakSkip? {
        activeBreakSkips.first { $0.start == slot.start }
    }

    /// A slot can be skipped ahead while it has not started. Once it has, the
    /// break is due or about to be, and the ordinary skip applies.
    func canSkipAhead(_ slot: PlanItem) -> Bool {
        guard slot.kind == .breakOpportunity, slot.start > now, !BreakAddition.isAdded(slot),
              let day = today, day.start != nil, day.end == nil, !day.isOff else { return false }
        return breakSkip(for: slot) == nil
    }

    /// Drops one planned break before it comes due. Nothing else moves.
    func skipPlannedBreak(_ slot: PlanItem, reason: SkipReason) {
        guard canSkipAhead(slot) else { return }
        state.skipPlannedBreak(dayKey: todayKey(), start: slot.start,
                               until: slot.until ?? slot.gapEnd ?? slot.end,
                               reason: reason, at: now)
        cachedForecast = nil
        save()
        toast = "The \(Fmt.time.string(from: slot.start)) break is skipped."
        recomputeDecision()
    }

    /// Puts a skipped break back, while its slot has not passed.
    func restorePlannedBreak(_ slot: PlanItem) {
        guard let skip = breakSkip(for: slot), skip.until > now else { return }
        state.restorePlannedBreak(start: skip.start)
        cachedForecast = nil
        save()
        toast = "The \(Fmt.time.string(from: slot.start)) break is back."
        recomputeDecision()
    }

    /// A skip whose slot is no longer in the plan, because the calendar
    /// changed, lapses with its record. One whose slot has passed is history
    /// and stays.
    private func dropLapsedBreakSkips() {
        guard let plan = todayPlan else { return }
        let key = todayKey()
        let starts = Set(BreakForecast.slots(in: plan).map(\.start))
        let lapsed = state.breakSkips.filter {
            $0.dayKey == key && $0.start > now && !starts.contains($0.start)
        }
        guard !lapsed.isEmpty else { return }
        for skip in lapsed { state.restorePlannedBreak(start: skip.start) }
        cachedForecast = nil
        save()
    }

    // MARK: Moving a break that is still ahead

    /// Today's moves in force, marked when their break has already come due.
    var activeBreakMoves: [BreakMove] {
        guard let applied = appliedPlan else { return [] }
        return BreakMove.marked(applied.moved.values.sorted { $0.from < $1.from },
                                events: state.breaks(on: todayKey()))
    }

    func breakMove(for slot: PlanItem) -> BreakMove? {
        appliedPlan?.moved[slot.id]
    }

    /// Only a planned break moves: not the due one, not one that was taken or
    /// skipped, not lunch or a meeting, and only while the day is running.
    func canMove(_ slot: PlanItem) -> Bool {
        guard slot.kind == .breakOpportunity, slot.start > now,
              let day = today, day.start != nil, day.end == nil, !day.isOff,
              breakSkip(for: slot) == nil,
              BreakForecast.record(for: slot, events: state.breaks(on: todayKey())) == nil,
              let plan = todayPlan else { return false }
        if decision.isDue, let due = decision.dueAt,
           BreakForecast.slots(in: plan).last(where: { $0.start <= due.addingTimeInterval(60) })?.id == slot.id {
            return false
        }
        return true
    }

    /// The times this break may start at, as closed ranges.
    func moveRanges(for slot: PlanItem) -> [TimeRange] {
        guard canMove(slot), let plan = todayPlan else { return [] }
        return BreakMove.landingRanges(for: slot, in: plan, minInterval: state.settings.moveIntervalMin,
                                       now: now)
    }

    /// Move To's list: quarter hours either side, nearest first.
    func moveTimes(for slot: PlanItem) -> [Date] {
        BreakMove.menuTimes(for: slot, ranges: moveRanges(for: slot))
    }

    /// Moves one planned break. Its exercise and any pin come with it; the
    /// other breaks keep their times.
    func moveBreak(_ slot: PlanItem, to date: Date) {
        guard canMove(slot), BreakMove.isAllowed(date, in: moveRanges(for: slot)) else {
            toast = "A break cannot go there."
            return
        }
        if BreakAddition.isAdded(slot) {
            let key = todayKey()
            state.moveAddedBreak(dayKey: key, from: slot.start, to: date)
            cachedForecast = nil
            save()
            recomputeDecision()
            toast = "The break is now at \(Fmt.time.string(from: date))."
            return
        }
        let current = breakMove(for: slot)
        applyMove(slot, from: current?.from ?? slot.start,
                  fromUntil: current?.fromUntil ?? slot.until ?? slot.gapEnd ?? slot.end, to: date)
        toast = "The break is now at \(Fmt.time.string(from: date))."
    }

    /// Undoes a move: the break goes back to where the planner put it.
    func moveBreakBack(_ slot: PlanItem) {
        guard canMove(slot), let move = breakMove(for: slot) else { return }
        applyMove(slot, from: move.from, fromUntil: move.fromUntil, to: move.from)
        toast = "The break is back at \(Fmt.time.string(from: move.from))."
    }

    private func applyMove(_ slot: PlanItem, from: Date, fromUntil: Date, to date: Date) {
        let key = todayKey()
        state.moveBreak(dayKey: key, from: from, to: date, fromUntil: fromUntil)
        breakMoveNotice = nil
        cachedForecast = nil
        save()
        recomputeDecision()
    }

    /// A move whose new time a meeting or lunch now covers is dropped, and the
    /// planner places the break again; the popover says so. One whose slot the
    /// planner no longer has lapses quietly, as a skip does.
    private func dropReleasedBreakMoves() {
        guard let applied = appliedPlan, !(applied.released.isEmpty && applied.lapsed.isEmpty) else { return }
        let key = todayKey()
        for move in applied.released + applied.lapsed {
            state.moveBreak(dayKey: key, from: move.from, to: move.from,
                            fromUntil: move.fromUntil)
        }
        if let move = applied.released.filter({ $0.to > now }).max(by: { $0.to < $1.to }) {
            breakMoveNotice = BreakMoveNotice(
                dayKey: key,
                text: "Your \(Fmt.time.string(from: move.to)) break moved back to \(Fmt.time.string(from: move.from)): that time is now taken.")
        }
        cachedForecast = nil
        save()
    }

    func dismissBreakMoveNotice() { breakMoveNotice = nil }

    // MARK: Adding a break

    /// Today's added breaks in the plan, marked when their break has already
    /// come due.
    var activeBreakAdditions: [BreakAddition] {
        guard let added = addedBreaks else { return [] }
        return BreakAddition.marked(added.added.values.sorted { $0.start < $1.start },
                                    events: state.breaks(on: todayKey()))
    }

    /// Whether a break can be added: only while the day is running.
    var canAddBreak: Bool {
        guard let day = today, day.start != nil, day.end == nil, !day.isOff else { return false }
        return todayPlan != nil
    }

    /// The times Add Break offers: quarter hours in free time, soonest first.
    var addBreakTimes: [Date] {
        guard canAddBreak, let plan = todayPlan else { return [] }
        return BreakAddition.menuTimes(in: plan, now: now)
    }

    /// Adds a break at `date`. What it is gets picked when it comes due.
    func addBreak(at date: Date) {
        guard canAddBreak, addBreakTimes.contains(date) else {
            toast = "A break cannot go there."
            return
        }
        state.addBreak(dayKey: todayKey(), start: date)
        cachedForecast = nil
        save()
        recomputeDecision()
        toast = "Break added at \(Fmt.time.string(from: date))."
    }

    /// Takes an added break out of today's plan.
    func removeAddedBreak(_ slot: PlanItem) {
        guard BreakAddition.isAdded(slot) else { return }
        state.removeAddedBreak(dayKey: todayKey(), start: slot.start)
        cachedForecast = nil
        save()
        recomputeDecision()
        toast = "The \(Fmt.time.string(from: slot.start)) break is removed."
    }

    /// An added break whose time a meeting or lunch now takes is dropped.
    private func dropReleasedBreakAdditions() {
        guard let added = addedBreaks, !added.released.isEmpty else { return }
        let key = todayKey()
        for addition in added.released {
            state.removeAddedBreak(dayKey: key, start: addition.start)
        }
        if let addition = added.released.max(by: { $0.start < $1.start }) {
            breakMoveNotice = BreakMoveNotice(
                dayKey: key,
                text: "Your \(Fmt.time.string(from: addition.start)) break is gone: that time is now taken.")
        }
        cachedForecast = nil
        save()
    }

    /// The likely pick for a slot, from the forecast.
    func slotPick(_ slot: PlanItem) -> (exercise: ExerciseDef, minutes: Int)? {
        guard let pick = breakForecast[slot.id] else { return nil }
        return (pick.exercise, pick.minutes)
    }

    /// Starts a planned break now instead of waiting for its time.
    func startSlotNow(_ slot: PlanItem) {
        guard let pick = slotPick(slot) else { return }
        startActivity(id: pick.exercise.id, minutes: pick.minutes)
    }

    /// True when today's plan carries any hand edit: a skipped, moved or
    /// added break, or a meeting moved between desk, pad and chair.
    var hasPlanChanges: Bool {
        let key = todayKey()
        let events = Set(state.events(on: key).map(\.id))
        return !activeBreakSkips.filter({ $0.until > now }).isEmpty
            || !state.breakMoves(on: key).isEmpty
            || state.breakAdditions(on: key).contains { $0.start > now }
            || state.standingOverrides.keys.contains { events.contains($0) }
    }

    /// Hands today back to Dayline: skips still ahead, moves, added
    /// breaks still ahead and today's meeting choices go. "Always" choices stay; they are settings.
    func resetPlanChanges() {
        let key = todayKey()
        for skip in activeBreakSkips where skip.until > now {
            state.restorePlannedBreak(start: skip.start)
        }
        state.breakMoves.removeAll { $0.dayKey == key }
        state.breakAdditions.removeAll { $0.dayKey == key && $0.start > now }
        breakMoveNotice = nil
        let events = Set(state.events(on: key).map(\.id))
        for id in state.standingOverrides.keys where events.contains(id) {
            state.setStandingChoice(nil, for: id, at: now)
        }
        cachedForecast = nil
        save()
        toast = "Today's plan is back to Dayline's suggestions."
        recomputeDecision()
    }

    /// The forecast's exercise for the slot a break at `date` belongs to, so
    /// the heads-up can name it before the engine does.
    private func likelyExercise(at date: Date?) -> String? {
        guard let date, let plan = todayPlan else { return nil }
        let slot = BreakForecast.slots(in: plan).last { $0.start.adding(minutes: -BreakSkip.leadMinutes) <= date }
        guard let slot, (slot.until ?? slot.end) > date else { return nil }
        return breakForecast[slot.id]?.exercise.displayTitle
    }

    /// Snooze from the heads-up or the Break menu before the break is due:
    /// it comes back one snooze after it would have come due. Once it is due,
    /// this is the ordinary snooze.
    func snoozeUpcomingBreak() {
        if decision.isDue { snoozeBreak(); return }
        guard headsUp != nil, let due = decision.dueAt, due > now, var day = today else { return }
        let left = max(0, state.settings.snoozeLimit - day.snoozeCount)
        guard left > 0 else {
            toast = "No snoozes left. Start or skip."
            return
        }
        let until = due.adding(minutes: state.settings.snoozeMinutes)
        day.snoozeCount += 1
        day.snoozedUntil = until
        day.nextBreakDue = until
        updateDay(day)
        state.breaks.append(BreakEvent(dayKey: todayKey(),
                                       exerciseID: decision.exercise?.id ?? "snooze",
                                       kind: decision.kind ?? .standUpStretch,
                                       plannedAt: due, escalationStep: EscalationStep.none.rawValue,
                                       outcome: .snoozed, minutes: 0))
        save()
        toast = "Break at \(Fmt.time.string(from: until)). \(left - 1) \(left - 1 == 1 ? "snooze" : "snoozes") left."
        recomputeDecision()
    }

    func snoozeBreak() {
        guard decision.isDue else {
            notifications.clearNotifications(prefix: "break-")
            return
        }
        guard var day = today else { return }
        let left = max(0, state.settings.snoozeLimit - day.snoozeCount)
        guard left > 0 else {
            toast = "No snoozes left. Start or skip."
            return
        }
        day.snoozeCount += 1
        day.snoozedUntil = now.adding(minutes: state.settings.snoozeMinutes)
        day.nextBreakDue = day.snoozedUntil
        updateDay(day)
        state.breaks.append(BreakEvent(dayKey: todayKey(),
                                       exerciseID: decision.exercise?.id ?? "snooze",
                                       kind: decision.kind ?? .standUpStretch,
                                       plannedAt: decision.dueAt ?? now,
                                       escalationStep: decision.step.rawValue,
                                       outcome: .snoozed,
                                       minutes: 0))
        dismissOverlay()
        closePopover?()
        notifications.clearNotifications(prefix: "break-")
        save()
        lastPromptedDue = nil
        lastOverlayDue = nil
        toast = "Snoozed \(state.settings.snoozeMinutes) min. \(left - 1) left."
        recomputeDecision()
    }

    func skipBreak(reason: SkipReason, plannedAt: Date? = nil, kind: BreakKind? = nil,
                   retryMinutes: Int? = nil, message: String? = nil) {
        // A skip of "whatever is current" only makes sense while a break is
        // due. Lunch at the desk is an explicit choice that stands on its own.
        if plannedAt == nil, kind != .lunch, !decision.isDue {
            notifications.clearNotifications(prefix: "break-")
            return
        }
        guard var day = today else { return }
        // A skipped planned break keeps its plan item, so skip rates can be
        // compared, and uses it up: the next break in the gap gets the next
        // item rather than the exercise just turned down.
        let skippedPlanItem = plannedAt == nil && decision.isDue ? decision.planItemID : nil
        // The exercise that was on the card, not just its kind: the engine
        // holds exactly that one back for the rest of the day.
        let offered = kind == nil ? decision.exercise : nil
        let event = BreakEvent(dayKey: todayKey(),
                               exerciseID: offered?.id
                                   ?? (kind ?? decision.kind).map { $0.rawValue } ?? "skip",
                               kind: kind ?? decision.kind ?? .standUpStretch,
                               plannedAt: plannedAt ?? decision.dueAt ?? now,
                               escalationStep: decision.step.rawValue,
                               endedAt: now,
                               outcome: .skipped,
                               skipReason: reason,
                               minutes: 0,
                               title: offered?.kind == .custom ? offered?.name : nil,
                               planItemID: skippedPlanItem)
        state.breaks.append(event)
        if let skippedPlanItem { markPlanItemUsed(skippedPlanItem) }
        if reason == .ateAtDesk { day.lunchSkipped = true }
        day.clearSnooze()
        day.longBlockHandledAt = now
        let retry = retryMinutes ?? (state.settings.adaptToHabits
            ? habits.retryMinutes(after: reason, now: now)
            : (reason == .busy ? 20 : 15))
        day.nextBreakDue = now.adding(minutes: retry)
        updateDay(day)
        dismissOverlay()
        closePopover?()
        notifications.clearNotifications(prefix: "break-")
        if kind == .lunch || reason == .ateAtDesk {
            notifications.clearNotifications(prefix: "lunch-")
        }
        armUndo(UndoState(kind: .skipped(event), event: event))
        save()
        lastPromptedDue = nil
        lastOverlayDue = nil
        toast = message ?? "Skipped. \(reason.label.lowercased()) noted."
        recomputeDecision()
    }

    func skipLunchAtDesk() {
        skipBreak(reason: .ateAtDesk, kind: .lunch)
        lunchReminder = false
    }

    func startLunchNow() {
        guard let exercise = ExerciseLibrary.forKind(.lunch, settings: state.settings).first else { return }
        lunchReminder = false
        startBreak(exercise: exercise, kind: .lunch, plannedAt: now,
                   minutes: state.settings.lunchTargetMinutes, meetingTitle: nil)
    }

    /// The end of a session, by the timer or by hand. I started it, so it
    /// counts at once; the counted card can change the amount or undo it.
    func finishSession(byHand: Bool) {
        guard let active = session else { return }
        let moment = byHand ? Date() : max(now, active.effectiveEnd)
        // Ending while paused must not credit the current pause either.
        let paused = active.totalPausedSeconds(at: moment)
        let endedAt = min(moment, active.endsAt.addingTimeInterval(paused))
        // Half a second of grace: a session that ran to its end is whole,
        // whatever the clock's last digit says.
        var minutes = SessionTiming.confirmedMinutes(startedAt: active.startedAt,
                                                     endedAt: endedAt.addingTimeInterval(0.5),
                                                     plannedMinutes: active.minutes,
                                                     pausedSeconds: paused)
        var amount: Int?
        if let activity = state.settings.activity(active.exercise.id), activity.measure == .reps {
            let reps = active.script == nil ? activity.fullAmount : active.repsLogged(at: endedAt)
            amount = reps
            // Ten squats take under a minute and are still a session.
            if reps > 0 { minutes = max(1, minutes) }
        }
        guard minutes > 0, amount != 0 else {
            // Started and ended at once: there is nothing to count.
            abandonSession(reason: .unconfirmed)
            return
        }
        let before = state.breaks.first { $0.id == active.eventID }
            .flatMap { state.day($0.dayKey)?.seatedClock }
        let onStage = stageShowing
        let speaks = canSpeak
        session = nil
        syncLiveSession()
        sessionSecondsRemaining = 0
        updateSessionTicker()
        completeBreak(eventID: active.eventID, outcome: .done, verifiedBy: byHand ? .confirm : .auto,
                      minutes: minutes, kind: active.kind, endedAt: endedAt,
                      pausedSeconds: paused, amount: amount)
        if let event = state.breaks.first(where: { $0.id == active.eventID }) {
            showCounted(event, clock: before)
        }
        if speaks, let counted = countedSession {
            coach.say(amount == nil ? "Done." : "Done. \(counted.amountText).")
        } else {
            SoundPlayer.breakEnd(enabled: state.settings.sounds)
        }
        notifications.clearSessionNotifications()
        if byHand, amount == nil {
            closeSessionWindow()
        } else if onStage {
            closeStageSoon()
        } else if !byHand, let counted = countedSession {
            notifications.postSessionCounted(title: "\(counted.title) finished",
                                             body: "\(counted.amountText) counted.",
                                             eventID: counted.eventID)
        }
        recomputeDecision()
    }

    private func showCounted(_ event: BreakEvent, clock: SeatedClock?) {
        countedSession = CountedSession(eventID: event.id, title: event.displayTitle,
                                        activity: state.settings.activity(event.exerciseID),
                                        minutes: event.minutes, amount: event.amount,
                                        countedAt: Date(), endedAt: event.endedAt, clock: clock)
    }

    /// − and + on the counted card.
    func adjustCounted(by steps: Int) {
        guard var counted = countedSession, let activity = counted.activity,
              let amount = counted.amount else { return }
        let most = Int((Double(activity.fullAmount) * Activity.maxCredit).rounded(.up))
        let next = max(1, min(max(most, amount), amount + steps * counted.amountStep))
        guard next != amount else { return }
        updateActivity(id: counted.eventID) { event in
            if activity.measure == .reps { event.amount = next } else { event.minutes = next }
        }
        counted.amount = next
        if activity.measure == .minutes { counted.minutes = next }
        countedSession = counted
        if stageShowing { closeStageSoon() }
    }

    /// Undo on the counted card, or Don't Count on its notification. The
    /// timer goes back to where it was, with a quarter of an hour to breathe.
    func uncountSession(eventID: String? = nil) {
        guard let id = eventID ?? countedSession?.eventID,
              let index = state.breaks.firstIndex(where: { $0.id == id }),
              state.breaks[index].outcome == .done else { return }
        let counted = countedSession?.eventID == id ? countedSession : nil
        let event = state.breaks[index]
        if event.isManual {
            // Time away was never a session. There is nothing to keep.
            state.breaks.remove(at: index)
        } else {
            state.breaks[index].outcome = .skipped
            state.breaks[index].skipReason = .unconfirmed
            state.breaks[index].verifiedBy = nil
            state.breaks[index].minutes = 0
            state.breaks[index].amount = nil
            state.breaks[index].credit = nil
        }
        if counted != nil { countedSession = nil }
        if event.dayKey == todayKey(), var day = today, let clock = counted?.clock,
           day.lastBreakEnd == counted?.endedAt {
            day.seatedClock = clock
            day.clearSnooze()
            day.nextBreakDue = max(clock.nextBreakDue ?? now, now.adding(minutes: 15))
            updateDay(day)
        }
        notifications.clearNotifications(prefix: "counted-")
        activitiesChanged(on: event.dayKey)
        closeSessionWindow()
        toast = "\(event.displayTitle) not counted."
    }

    func dismissCounted() {
        countedSession = nil
        closeSessionWindow()
    }

    /// A session whose end Dayline was not running to see. Whether it went on
    /// to the end is not something it can know, so it asks.
    private func askAboutEnd(of active: BreakSession) {
        session = nil
        syncLiveSession()
        sessionSecondsRemaining = 0
        let endedAt = active.effectiveEnd
        let minutes = max(1, SessionTiming.confirmedMinutes(startedAt: active.startedAt, endedAt: endedAt,
                                                            pausedSeconds: active.pausedSeconds))
        if let idx = state.breaks.firstIndex(where: { $0.id == active.eventID }) {
            state.breaks[idx].endedAt = endedAt
            state.breaks[idx].minutes = minutes
            state.breaks[idx].needsConfirmation = true
            state.breaks[idx].pausedSeconds = active.pausedSeconds
        }
        dirty = true
        restorePendingConfirmation()
    }

    /// The amount a session waiting for its answer starts from: the minutes
    /// it ran, or the planned reps.
    private func logStart(exerciseID: String, minutes: Int) -> (activity: Activity, amount: Int)? {
        guard let activity = state.settings.activity(exerciseID) else { return nil }
        switch activity.measure {
        case .minutes: return (activity, max(1, minutes))
        case .reps: return (activity, activity.fullAmount)
        }
    }

    /// Changes what the log card will store, before it is logged.
    func adjustPendingAmount(by steps: Int) {
        guard var pending = pendingConfirmation, let activity = pending.activity,
              let amount = pending.amount else { return }
        let most = Int((Double(activity.fullAmount) * Activity.maxCredit).rounded(.up))
        pending.amount = max(1, min(max(most, amount), amount + steps * pending.amountStep))
        pendingConfirmation = pending
    }

    /// Done, or "I'm sitting down": counts the time or the reps so far.
    func endSession() {
        finishSession(byHand: true)
    }

    /// Moves on to the next step, set or rest. Reps not done are not logged.
    func skipStep() {
        guard var active = session, let script = active.script else { return }
        let elapsed = active.guideSeconds(at: Date())
        guard let moment = script.moment(at: elapsed) else { return }
        if moment.segment.logsReps { active.skippedReps += moment.segment.reps - moment.reps }
        active.endsAt = active.endsAt.addingTimeInterval(-max(0, moment.segment.end - max(0, elapsed)))
        session = active
        syncLiveSession()
        dirty = true
        updateSession()
    }

    /// A deliberate no-credit end, distinct from ending early and counting.
    func abandonSession(reason: SkipReason = .notFeelingIt) {
        guard let active = session else { return }
        session = nil
        syncLiveSession()
        sessionSecondsRemaining = 0
        pendingConfirmation = nil
        updateSessionTicker()
        resolveBreak(eventID: active.eventID, outcome: .skipped, verifiedBy: nil,
                     minutes: 0, kind: active.kind, skipReason: reason,
                     endedAt: now)
        // Snapshot the resolved event, not the `.planned` one, so undo restores
        // an activity that can actually be confirmed.
        if let resolved = state.breaks.first(where: { $0.id == active.eventID }) {
            armUndo(UndoState(kind: .discarded(resolved), event: resolved))
        }
        toast = "Session stopped. Nothing counted."
        notifications.clearSessionNotifications()
        closeSessionWindow()
        recomputeDecision()
    }

    /// The meeting on the calendar right now, if the user could end it early.
    var endableMeeting: CalendarEvent? {
        guard today?.start != nil, today?.end == nil else { return nil }
        return todayPlan?.currentMeeting(at: now)
    }

    /// True when the running session was started for the current meeting.
    var sessionBelongsToCurrentMeeting: Bool {
        guard let active = session, let meeting = endableMeeting else { return false }
        return state.breaks.first { $0.id == active.eventID }?.sourceEventID == meeting.id
    }

    /// "Meeting ended": the meeting finished before the calendar said so. The
    /// event is cut at this moment, so breaks stop waiting for it, and a
    /// standing or walking session started for that call ends with it,
    /// counting the time so far.
    func endMeetingNow() {
        guard let meeting = endableMeeting else {
            toast = "No meeting is running."
            return
        }
        let endsSession = sessionBelongsToCurrentMeeting
        state.endMeeting(meeting.id, at: now)
        invalidateMetricsCache()
        notifications.clearStandingNotification(eventID: meeting.id)
        if endsSession {
            endSession()
            if let counted = countedSession {
                toast = "Meeting ended. \(counted.title) · \(counted.amountText) counted."
            }
        } else {
            toast = "Meeting ended. \(max(0, TimeRange.minutesBetween(now, meeting.end))) min given back."
        }
        save()
        recomputeDecision()
    }

    func pauseSession() {
        guard var active = session else { return }
        // The wall clock, not the ten-second tick: a stale pause moment would
        // pull the breathing square and the countdown backwards.
        let moment = Date()
        let transition = SessionReducer.reduce(active.snapshot, .pause, now: moment)
        guard transition.outcome == .paused else { return }
        active.pausedAt = moment
        session = active
        syncLiveSession()
        sessionSecondsRemaining = active.secondsRemaining(at: moment)
        toast = "Paused. The clock is stopped."
    }

    func resumeSession() {
        guard var active = session, active.pausedAt != nil else { return }
        // Route through the same state machine the checks exercise, so the
        // pause is credited once and the transition is not a no-op.
        let moment = Date()
        let transition = SessionReducer.reduce(active.snapshot, .resume, now: moment)
        guard transition.outcome == .resumed else { return }
        active.pausedSeconds = transition.snapshot.pausedSeconds
        active.pausedAt = nil
        session = active
        syncLiveSession()
        sessionSecondsRemaining = active.secondsRemaining(at: moment)
        toast = "Resumed."
    }

    /// "+5 min" moves the end and keeps the same session.
    func extendSession(minutes: Int = 5) {
        guard let active = session else { return }
        guard active.script == nil else {
            toast = "This one ends by itself, with the last step."
            return
        }
        let transition = SessionReducer.reduce(active.snapshot, .extend(minutes: minutes), now: now)
        guard transition.outcome == .extended, let endsAt = transition.snapshot.endsAt else { return }
        var extended = active
        extended.endsAt = endsAt
        session = extended
        syncLiveSession()
        sessionSecondsRemaining = extended.secondsRemaining(at: now)
        if let idx = state.breaks.firstIndex(where: { $0.id == active.eventID }) {
            state.breaks[idx].minutes += max(1, minutes)
        }
        dirty = true
        toast = "Added \(minutes) min."
    }

    func confirmPending(done: Bool, reason: SkipReason = .notFeelingIt) {
        guard let pending = pendingConfirmation else {
            restorePendingConfirmation()
            return
        }
        pendingConfirmation = nil
        confirmationsDeferredUntil = nil
        if done {
            completeBreak(eventID: pending.eventID, outcome: .done, verifiedBy: .confirm,
                          minutes: pending.minutes, kind: pending.kind,
                          endedAt: pending.endedAt, amount: pending.amount)
            toast = "\(pending.title) · \(pending.amountText ?? "\(pending.minutes) min") logged."
        } else if let event = state.breaks.first(where: { $0.id == pending.eventID }),
                  event.askedAfterCall {
            dropCallQuestion(event)
        } else {
            if let event = state.breaks.first(where: { $0.id == pending.eventID }) {
                armUndo(UndoState(kind: .discarded(event), event: event))
            }
            resolveBreak(eventID: pending.eventID, outcome: .skipped,
                         verifiedBy: nil, minutes: 0, kind: pending.kind,
                         skipReason: reason, endedAt: pending.endedAt)
            toast = "Not counted."
        }
        notifications.clearSessionNotifications()
        closeSessionWindow()
        save()
        restorePendingConfirmation()
        recomputeDecision()
    }

    /// Resolve one ending from the confirmation inbox, on the day it happened.
    func confirmUnresolved(eventID: String, done: Bool) {
        guard let event = state.breaks.first(where: { $0.id == eventID }),
              let endedAt = event.endedAt else { return }
        if pendingConfirmation?.eventID == eventID {
            pendingConfirmation = nil
        }
        if done {
            completeBreak(eventID: eventID, outcome: .done, verifiedBy: .confirm,
                          minutes: event.minutes, kind: event.kind, endedAt: endedAt,
                          pausedSeconds: event.pausedSeconds ?? 0)
            toast = "\(event.displayTitle) · \(event.minutes) min counted."
        } else if event.askedAfterCall {
            dropCallQuestion(event)
        } else {
            resolveBreak(eventID: eventID, outcome: .skipped, verifiedBy: nil,
                         minutes: 0, kind: event.kind, skipReason: .unconfirmed,
                         endedAt: endedAt)
            toast = "Not counted."
        }
        notifications.clearSessionNotifications()
        save()
        restorePendingConfirmation()
        recomputeDecision()
    }

    private func endPrompt(kind: BreakKind, at date: Date) -> String {
        kind.confirmationPrompt(at: date)
    }

    /// Pair an Undo offer with the toast that is set immediately after it.
    private func armUndo(_ state: UndoState) {
        undo = state
        undoGeneration = toastGeneration + 1
    }

    /// Undo the last skip or discard. The event's counters are restored, and a
    /// discarded session becomes a confirmation again instead of disappearing.
    func undoLast() {
        guard let undo else { return }
        self.undo = nil
        let event = undo.event
        switch undo.kind {
        case .skipped:
            state.breaks.removeAll { $0.id == event.id }
            // The skip used up its plan item; undoing it offers the item again.
            if let itemID = event.planItemID {
                state.breakPlans[event.dayKey]?.usedItemIDs.removeAll { $0 == itemID }
            }
            if var day = state.day(event.dayKey) {
                BreakAccount.rebuild(day: &day, breaks: state.breaks(on: event.dayKey))
                if event.dayKey == todayKey() {
                    // Skipping also suppressed the next prompt for 15–20 min
                    // and handled the long block. Undo has to put that back.
                    day.nextBreakDue = now
                    day.longBlockHandledAt = nil
                }
                // "Ate at desk" is derived from the remaining skipped events,
                // not a flag that stays set after its event is undone.
                let remaining = state.breaks(on: event.dayKey)
                day.lunchSkipped = remaining.contains {
                    $0.outcome == .skipped && $0.skipReason == .ateAtDesk
                }
                updateDay(day, markDirty: true)
            }
            toast = "Skip undone."
        case .discarded, .deleted:
            if event.askedAfterCall, let call = event.sourceEventID {
                // The "no" also marked the call as taken sitting.
                state.dismissedStandingEventIDs.removeAll { $0 == call }
                cachedMeetingContext = nil
            }
            if let idx = state.breaks.firstIndex(where: { $0.id == event.id }) {
                state.breaks[idx] = event
            } else {
                state.breaks.append(event)
            }
            if var day = state.day(event.dayKey) {
                BreakAccount.rebuild(day: &day, breaks: state.breaks(on: event.dayKey))
                updateDay(day, markDirty: true)
            }
            if event.startedAt != nil, event.endedAt != nil {
                pendingConfirmation = nil
                restorePendingConfirmation()
            }
            toast = "Restored. Confirm it if it counted."
        }
        save()
        invalidateMetricsCache()
        recomputeDecision()
    }

    private func completeBreak(eventID: String, outcome: BreakOutcome, verifiedBy: VerifiedBy,
                               minutes: Int, kind: BreakKind, endedAt: Date? = nil,
                               pausedSeconds: TimeInterval = 0, amount: Int? = nil) {
        resolveBreak(eventID: eventID, outcome: outcome, verifiedBy: verifiedBy,
                     minutes: minutes, kind: kind, skipReason: nil, endedAt: endedAt,
                     pausedSeconds: pausedSeconds, amount: amount)
    }

    /// Resolve the event on the day it belongs to, not on whatever day is open
    /// now. A session that started before midnight still credits its own day.
    private func resolveBreak(eventID: String, outcome: BreakOutcome, verifiedBy: VerifiedBy?,
                              minutes: Int, kind: BreakKind, skipReason: SkipReason?,
                              endedAt: Date? = nil, pausedSeconds: TimeInterval = 0,
                              amount: Int? = nil) {
        let resolvedAt = endedAt ?? now
        guard let idx = state.breaks.firstIndex(where: { $0.id == eventID }) else { return }
        let eventKey = state.breaks[idx].dayKey
        let eventKind = state.breaks[idx].kind
        state.breaks[idx].endedAt = resolvedAt
        state.breaks[idx].outcome = outcome
        state.breaks[idx].verifiedBy = verifiedBy
        state.breaks[idx].minutes = minutes
        state.breaks[idx].needsConfirmation = false
        state.breaks[idx].skipReason = skipReason
        state.breaks[idx].pausedSeconds = pausedSeconds
        if outcome == .done {
            // The log stores the amount and the credit.
            if let amount { state.breaks[idx].amount = amount }
            applyCredit(to: &state.breaks[idx], amountChanged: amount != nil)
        }

        var day = state.day(eventKey) ?? WorkDay(dayKey: eventKey,
                                                 date: DayKey.date(from: eventKey) ?? resolvedAt,
                                                 targets: state.settings.targets)

        if outcome == .done {
            // Totals always come from the activity list, so an edit or a
            // deleted session can never leave stale minutes behind.
            BreakAccount.rebuild(day: &day, breaks: state.breaks(on: eventKey))
            day.lastExerciseID = state.breaks.first { $0.id == eventID }?.exerciseID
            if eventKey == todayKey() {
                day.seatedMinutes = 0
                day.seatedSince = now
                seatedRemainder = 0
                day.lastBreakEnd = resolvedAt
                day.lastBreakKind = eventKind
                day.longBlockHandledAt = now
                day.clearSnooze()
                day.nextBreakDue = now.adding(minutes: nextBreakInterval())
            }
            updateDay(day, markDirty: true)
            if eventKind == .lunch && eventKey == todayKey()
                && state.settings.checkInAfterLunch
                && state.checkIns(on: todayKey()).count < 2
                && now.hour >= 12 {
                openCheckIn(source: .afterLunch)
            }
        } else if outcome == .skipped {
            if eventKey == todayKey() {
                day.longBlockHandledAt = now
                day.nextBreakDue = now.adding(minutes: 15)
                day.clearSnooze()
            }
            updateDay(day, markDirty: true)
        } else {
            updateDay(day, markDirty: true)
        }
        save()
        invalidateMetricsCache()
        lastPromptedDue = nil
        lastOverlayDue = nil
    }

    // MARK: Activities

    /// Every exercise that can be logged by hand, including ones the engine
    /// would not suggest right now.
    var loggableExercises: [ExerciseDef] {
        ExerciseLibrary.everything(settings: state.settings)
    }

    /// Activities in the picker's order: blocks first, then short breaks.
    /// Customizations are applied here so a tuned rhythm or length is what the
    /// session actually uses.
    var activityChoices: [ExerciseDef] {
        let priority: [BreakKind] = [.standingBlock, .walkingPad, .outdoorWalk, .lunch,
                                     .boxBreathing, .squats, .standUpStretch, .matMobility,
                                     .balanceBoard, .gripSets, .eyeRest, .water, .custom]
        return loggableExercises
            .map { state.settings.resolved($0) }
            .sorted { lhs, rhs in
                let left = priority.firstIndex(of: lhs.kind) ?? priority.count
                let right = priority.firstIndex(of: rhs.kind) ?? priority.count
                if left != right { return left < right }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    /// Sets what a finished session counts for toward its activity's count.
    /// Minutes are their own amount; reps keep what was logged, or a full
    /// session when nothing was. A changed minute amount is the time credited.
    private func applyCredit(to event: inout BreakEvent, amountChanged: Bool = false) {
        guard event.outcome == .done, let activity = state.settings.activity(event.exerciseID) else {
            event.amount = nil
            event.credit = nil
            return
        }
        switch activity.measure {
        case .minutes:
            if amountChanged, let amount = event.amount { event.minutes = max(1, amount) }
            event.amount = event.minutes
        case .reps:
            if event.amount == nil { event.amount = activity.fullAmount }
        }
        event.credit = activity.credit(for: event.amount ?? activity.fullAmount)
    }

    private func customCountsAsStanding(exerciseID: String) -> Bool? {
        state.settings.activity(exerciseID).map { $0.resolvedMoving == .full }
    }

    /// Finished and skipped activities for a day, oldest first.
    func activities(on dayKey: String) -> [BreakEvent] {
        state.breaks(on: dayKey)
            .filter { $0.outcome == .done || $0.outcome == .skipped }
            .sorted { ($0.startedAt ?? $0.plannedAt) < ($1.startedAt ?? $1.plannedAt) }
    }

    /// Logs an activity after the fact. It is marked manual, confirmed, and
    /// credited to the chosen day exactly once.
    func addActivity(dayKey: String, exerciseID: String, start: Date, minutes: Int) {
        guard let exercise = ExerciseLibrary.find(exerciseID, settings: state.settings) else { return }
        let length = max(1, minutes)
        var event = BreakEvent(dayKey: dayKey, exerciseID: exercise.id, kind: exercise.kind,
                               plannedAt: start, startedAt: start,
                               endedAt: start.adding(minutes: length),
                               outcome: .done, verifiedBy: .confirm, minutes: length,
                               needsConfirmation: false, isManual: true,
                               title: exercise.kind == .custom ? exercise.name : nil,
                               countsAsStanding: customCountsAsStanding(exerciseID: exercise.id))
        event.id = IDGen.make("manual")
        applyCredit(to: &event)
        state.breaks.append(event)
        activitiesChanged(on: dayKey)
        toast = "Added \(exercise.displayTitle) · \(length) min."
    }

    /// Applies an edit to one logged activity. The session in progress cannot be edited.
    func updateActivity(id: String, _ change: (inout BreakEvent) -> Void) {
        guard id != session?.eventID,
              let index = state.breaks.firstIndex(where: { $0.id == id }) else { return }
        let original = state.breaks[index]
        var item = original
        change(&item)
        // Nothing changed: leave the day's totals and the file alone.
        guard item != original else { return }
        item.minutes = max(0, item.minutes)
        if item.outcome == .done {
            // A counted break is at least a minute; a zero would show as taken
            // while adding nothing to the day's totals.
            item.minutes = max(1, item.minutes)
            item.skipReason = nil
            if item.verifiedBy == nil { item.verifiedBy = .confirm }
            if item.startedAt == nil { item.startedAt = item.plannedAt }
        } else {
            item.verifiedBy = nil
        }
        if let start = item.startedAt {
            item.endedAt = start.adding(minutes: item.minutes)
        }
        item.needsConfirmation = false
        if item.exerciseID != original.exerciseID { item.amount = nil }
        applyCredit(to: &item)
        state.breaks[index] = item
        activitiesChanged(on: item.dayKey)
    }

    /// Changes which exercise an activity was.
    func setActivityExercise(id: String, exerciseID: String) {
        guard let exercise = ExerciseLibrary.find(exerciseID, settings: state.settings) else { return }
        let standing = customCountsAsStanding(exerciseID: exercise.id)
        updateActivity(id: id) { item in
            item.exerciseID = exercise.id
            item.kind = exercise.kind
            item.title = exercise.kind == .custom ? exercise.name : nil
            item.countsAsStanding = standing
        }
    }

    func deleteActivity(id: String) {
        guard id != session?.eventID,
              let item = state.breaks.first(where: { $0.id == id }) else { return }
        state.breaks.removeAll { $0.id == id }
        if pendingConfirmation?.eventID == id { pendingConfirmation = nil }
        armUndo(UndoState(kind: .deleted(item), event: item))
        activitiesChanged(on: item.dayKey)
        toast = "Session deleted."
    }

    func confirmDeleteActivity(id: String) {
        guard let item = state.breaks.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete \(item.displayTitle)?"
        alert.informativeText = "It is removed from this day's totals and goals. You can undo it from the popover."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            deleteActivity(id: id)
        }
    }

    /// Re-derives the day's totals from its activities and saves.
    private func activitiesChanged(on dayKey: String) {
        var day = state.day(dayKey) ?? WorkDay(dayKey: dayKey,
                                              date: DayKey.date(from: dayKey) ?? now,
                                              targets: state.settings.targets)
        BreakAccount.rebuild(day: &day, breaks: state.breaks(on: dayKey))
        updateDay(day, markDirty: true)
        save()
        invalidateMetricsCache()
        recomputeDecision()
        onDecisionChanged?()
    }

    // MARK: Manual sessions (kind-based callers)

    func addManualBreak(dayKey: String, kind: BreakKind, startedAt: Date, minutes: Int) {
        guard kind != .custom,
              let exercise = ExerciseLibrary.forKind(kind, settings: state.settings).first else {
            toast = "That activity needs a name. Add it in Activities."
            return
        }
        addActivity(dayKey: dayKey, exerciseID: exercise.id, start: startedAt, minutes: minutes)
    }

    func deleteBreak(id: String) {
        deleteActivity(id: id)
    }

    func updateBreak(id: String, minutes: Int) {
        updateActivity(id: id) { $0.minutes = max(1, minutes) }
    }

    func dismissBreakPrompt() {
        dismissOverlay()
    }
}

// MARK: - Equipment

extension AppModel {
    // MARK: Built-in equipment switch

    private nonisolated static let parkedEquipmentKey = "dayline.parkedBuiltInEquipment"

    /// False while "Use built-in equipment" is off. The switch is not a
    /// stored setting: off means every built-in item is disabled in settings,
    /// with the ticks it had kept in the app's preferences so they come back.
    /// Nothing in `state.json` or the engine knows about it.
    var usesBuiltInEquipment: Bool {
        UserDefaults.standard.object(forKey: Self.parkedEquipmentKey) == nil
            || settings.equipment.contains(where: \.enabled)
    }

    /// The built-in items that were ticked when the switch went off.
    var parkedEquipment: [EquipmentKind] {
        guard !usesBuiltInEquipment else { return [] }
        return (UserDefaults.standard.stringArray(forKey: Self.parkedEquipmentKey) ?? [])
            .compactMap(EquipmentKind.init(rawValue:))
    }

    func setUsesBuiltInEquipment(_ on: Bool) {
        guard on != usesBuiltInEquipment else { return }
        if on {
            let parked = parkedEquipment
            UserDefaults.standard.removeObject(forKey: Self.parkedEquipmentKey)
            objectWillChange.send()
            updateSettings { settings in
                for kind in parked where settings.equipment.contains(where: { $0.id == kind }) {
                    settings.setEquipment(kind, enabled: true)
                }
            }
        } else {
            let ticked = settings.equipment.filter(\.enabled).map(\.id.rawValue)
            UserDefaults.standard.set(ticked, forKey: Self.parkedEquipmentKey)
            objectWillChange.send()
            updateSettings { settings in
                for item in settings.equipment {
                    settings.setEquipment(item.id, enabled: false)
                }
            }
        }
    }

    /// Adds something I own, by name. What it is used for is set up after:
    /// proposed by the model, or added by hand.
    @discardableResult
    func addCustomEquipment(name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item = CustomEquipment(name: trimmed)
        updateSettings { $0.customEquipment.append(item) }
        return item.id
    }

    /// True when a model is set up to ask.
    var canSuggestActivities: Bool {
        let ai = state.settings.ai
        return ai.provider == .custom || !(AIClient().apiKey(for: ai.provider) ?? "").isEmpty
    }

    /// Asks the model how a piece of equipment could be used. Only its name
    /// and the names of my activities and equipment are sent. The answer is
    /// shown for me to accept; nothing is added by itself.
    func suggestActivities(equipmentID: String, name: String) {
        guard !proposalBusy else { return }
        guard canSuggestActivities else {
            proposalError = "Add an API key in Settings › AI to get suggestions, or add an activity by hand."
            proposalEquipmentID = equipmentID
            return
        }
        proposalBusy = true
        proposalError = nil
        proposalEquipmentID = equipmentID
        activityProposals = []
        let client = AIClient()
        let snapshot = state.settings
        Task {
            let result: Result<[ActivityProposal], Error>
            do {
                result = .success(try await client.proposeActivities(equipmentName: name, equipmentID: equipmentID,
                                                                     settings: snapshot))
            } catch {
                result = .failure(error)
            }
            await MainActor.run {
                proposalBusy = false
                guard proposalEquipmentID == equipmentID else { return }
                switch result {
                case .success(let proposals):
                    activityProposals = proposals
                case .failure(let error):
                    proposalError = "No suggestions: "
                        + ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                }
            }
        }
    }

    /// Adds the proposals I accepted: one, or all that are left.
    func acceptProposals(_ ids: [String]? = nil) {
        let accepted = activityProposals.filter { ids?.contains($0.id) ?? true }
        guard !accepted.isEmpty else { return }
        updateSettings { ActivityAdvisor.apply(accepted, to: &$0) }
        activityProposals.removeAll { proposal in accepted.contains { $0.id == proposal.id } }
        if activityProposals.isEmpty { proposalEquipmentID = nil }
        toast = accepted.count == 1 ? "\(accepted[0].activity.name) added." : "\(accepted.count) activities added."
    }

    func dismissProposals() {
        activityProposals = []
        proposalEquipmentID = nil
        proposalError = nil
    }

    /// Adds an activity for a piece of equipment by hand and returns its id.
    @discardableResult
    func addOwnActivity(forEquipment equipmentID: String, name: String) -> String? {
        guard let id = addOwnActivity(name: name) else { return nil }
        editActivity(id) { $0.equipment = equipmentID }
        return id
    }

    func updateCustomEquipment(id: String, _ change: (inout CustomEquipment) -> Void) {
        updateSettings { settings in
            guard let index = settings.customEquipment.firstIndex(where: { $0.id == id }) else { return }
            change(&settings.customEquipment[index])
        }
    }

    /// Removing equipment keeps the sessions already logged with it.
    func removeCustomEquipment(id: String) {
        updateSettings { $0.removeCustomEquipment(id) }
    }

    // MARK: Activities I define

    func editActivity(_ id: String, _ change: (inout Activity) -> Void) {
        updateSettings { $0.setActivity(id, change) }
    }

    /// Adds an activity of my own and returns its id, so the list can select it.
    @discardableResult
    func addOwnActivity(name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let activity = Activity.custom(name: trimmed)
        updateSettings { $0.addActivity(activity) }
        return activity.id
    }

    /// Removing an activity keeps the sessions already logged with it.
    func removeOwnActivity(_ id: String) {
        updateSettings { $0.removeActivity(id) }
    }
}

// MARK: - Session window plumbing

extension AppModel {
    /// Steps, reps and breathing are done away from the keyboard, so they
    /// take the whole screen. Never in a call or while the screen is shared.
    private var canUseStage: Bool {
        guard state.settings.fullScreenSessions, let active = session, !isInCall,
              !DisplayMirroring.isActive else { return false }
        switch active.exercise.guidance {
        case .breathingSquare, .intervalTimer: return true
        default: return active.script != nil
        }
    }

    /// The voice, unless someone else would hear it.
    var canSpeak: Bool {
        state.settings.sounds && state.settings.voiceCues && !isInCall
    }

    private var isInCall: Bool {
        if media.isBlocking || media.callDetected || session?.meetingTitle != nil { return true }
        return todayPlan?.currentMeeting(at: now).map(Meetings.isMeetingCandidate) ?? false
    }

    /// The tone at each corner of the breathing square, when no voice says it.
    var breathTones: Bool {
        state.settings.sounds && state.settings.breathingSound && !canSpeak
    }

    func toggleVoice() {
        updateSettings { $0.voiceCues.toggle() }
        if !state.settings.voiceCues { coach.quiet() }
    }

    func showStage() {
        stageCloseTask?.cancel()
        guard !stageShowing else { return }
        stageShowing = true
        onStageChanged?(true)
    }

    func closeStage() {
        stageCloseTask?.cancel()
        stageShowing = false
        onStageChanged?(false)
    }

    /// Esc. A running session goes on in its window.
    func leaveStage() {
        closeStage()
        if session != nil { requestWindow?(.session) }
    }

    /// Nobody has to walk back to the Mac to close it.
    private func closeStageSoon() {
        stageCloseTask?.cancel()
        stageCloseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled else { return }
            self?.closeStage()
        }
    }

    /// Says or ticks what has come due since the last look.
    private func coachTick() {
        guard let active = session, active.pausedAt == nil else { return }
        let elapsed = active.guideSeconds(at: Date())
        let total = active.endsAt.timeIntervalSince(active.startedAt)
        if coachSessionID != active.id {
            coachSessionID = active.id
            // A session picked up again after a relaunch goes on from here.
            coachedUntil = elapsed > 3 ? elapsed : -1
            coachTotal = nil
        }
        if coachTotal != total {
            coachTotal = total
            coachCues = SessionCue.cues(for: active.exercise, script: active.script, total: total)
        }
        let due = SessionCue.due(coachCues, after: coachedUntil, upTo: elapsed)
        coachedUntil = max(coachedUntil, elapsed)
        guard !due.isEmpty else { return }
        let words = due.compactMap(\.say)
        if canSpeak, !words.isEmpty {
            coach.say(words.joined(separator: " "))
        } else if !isInCall, due.contains(where: \.tick) {
            SoundPlayer.tick(enabled: state.settings.sounds)
        }
    }

    func closeSessionWindow() {
        if stageShowing { closeStage() }
        NSApp.windows.first { $0.identifier?.rawValue == "dayline.session" }?.close()
    }

    func showOverlay() {
        // One alarm, no matter how many screens the overlay covers, and no
        // repeated sound when the tick reasserts the same overlay.
        guard !overlayShowing else { return }
        overlayShowing = true
        SoundPlayer.breakAlarm(enabled: state.settings.sounds)
        NotificationCenter.default.post(name: .daylineShowOverlay, object: nil)
    }

    /// Always closes the windows, whatever the flag says. They can be up
    /// without it (the DAYLINE_SHOW route), and a close that does nothing
    /// leaves the user stuck behind a full-screen window.
    func dismissOverlay() {
        overlayShowing = false
        NotificationCenter.default.post(name: .daylineHideOverlay, object: nil)
    }
}

extension Notification.Name {
    static let daylineShowOverlay = Notification.Name("dayline.showOverlay")
    static let daylineHideOverlay = Notification.Name("dayline.hideOverlay")
}

// MARK: - Check-ins and journal

extension AppModel {
    func saveCheckIn(_ selection: MoodSelection, note: String, source: CheckInSource) {
        let checkIn = CheckIn(at: now, energy: selection.energy, mood: selection.mood,
                              words: selection.words, note: note, drivers: selection.drivers,
                              source: source)
        state.checkIns.append(checkIn)
        // Check-ins feed the day's mood, goals and streaks.
        invalidateMetricsCache()
        save()
    }

    func latestCheckIn(dayKey: String? = nil) -> CheckIn? {
        state.checkIns(on: dayKey ?? todayKey()).last
    }

    /// The check-in a new one is judged against, and how to name it. For a
    /// reflection that is the day's own last check-in. For a check-in right
    /// now it is the most recent one of the past week, so the morning has
    /// yesterday evening to compare with.
    func checkInReference(reflectingOn dayKey: String? = nil) -> (checkIn: CheckIn, caption: String)? {
        let time: (CheckIn) -> String = { Fmt.time.string(from: $0.at) }
        if let dayKey {
            guard let last = state.checkIns(on: dayKey).last else { return nil }
            return (last, "Earlier check-in, \(time(last))")
        }
        let today = todayKey()
        guard let last = state.checkIns.filter({ $0.at <= now }).max(by: { $0.at < $1.at }),
              now.timeIntervalSince(last.at) <= 7 * 86_400 else { return nil }
        if last.dayKey == today { return (last, "Last check-in, today \(time(last))") }
        if last.dayKey == DayKey.make(now.adding(days: -1)) {
            return (last, "Last check-in, yesterday \(time(last))")
        }
        return (last, "Last check-in, \(Fmt.weekdayLong.string(from: last.at)) \(time(last))")
    }

    func addJournalEntry(text: String, tags: [String], at date: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let entry = JournalEntry(at: date, kind: .free, text: trimmed,
                                 context: entryContext(at: date), tags: tags)
        state.journal.append(entry)
        // The journal feeds the reflection goal and streak.
        invalidateMetricsCache()
        save()
        toast = "Saved."
    }

    func deleteJournalEntry(id: String) {
        state.journal.removeAll { $0.id == id }
        invalidateMetricsCache()
        save()
    }

    /// Asks first: a deleted journal entry cannot be brought back.
    func confirmDeleteJournalEntry(id: String) {
        guard let entry = state.journal.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = entry.kind == .reflection ? "Delete this reflection?" : "Delete this entry?"
        alert.informativeText = "It is removed from the journal and from this day's summary. This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            deleteJournalEntry(id: id)
        }
    }

    /// Puts an entry's words on the clipboard: the text, or each prompt with
    /// its answer.
    func copyJournalEntry(id: String) {
        guard let entry = state.journal.first(where: { $0.id == id }) else { return }
        let text = entry.promptAnswers.isEmpty
            ? entry.text
            : entry.promptAnswers.map { "\($0.prompt)\n\($0.answer)" }.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        toast = "Entry copied."
    }

    func entryContext(at date: Date) -> EntryContext {
        let key = DayKey.make(date)
        let metrics = Summarizer.metrics(dayKey: key, state: state)
        let events = state.calendarSnapshots[key] ?? []
        let last = events.filter { $0.end <= date }.max { $0.end < $1.end }
        let next = events.filter { $0.start > date }.min { $0.start < $1.start }
        // A live sample only describes today. A reflection for an older day
        // must use that day's metrics, not today's current stress reading.
        let sample = key == todayKey() ? state.latestHealthSample() : nil
        return EntryContext(stress: sample?.stress ?? metrics.stressAverage,
                            bodyBattery: sample?.bodyBattery ?? metrics.bodyBatteryEnd,
                            breaksToday: metrics.breaksTaken,
                            standingMinutes: metrics.movedMinutes,
                            meetingHours: metrics.meetingHours,
                            lastMeetingTitle: last?.title,
                            lastMeetingMinutes: last?.minutes,
                            nextMeetingTitle: next?.title,
                            nextMeetingMinutes: next?.minutes)
    }

    func saveReflection(dayKey: String, selection: MoodSelection, answers: [PromptAnswer],
                        addToJournal: Bool) {
        let at = dayKey == todayKey() ? now : (DayKey.date(from: dayKey) ?? now).adding(minutes: 17 * 60)
        // The reflection belongs to the day it is about, whatever zone the
        // Mac is in when it is written.
        let checkIn = CheckIn(at: at, energy: selection.energy, mood: selection.mood,
                              words: selection.words, drivers: selection.drivers,
                              source: .reflection, dayKey: dayKey)
        state.checkIns.append(checkIn)
        let text = answers.map { $0.answer.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        let kept = answers.filter { !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var reflectionEntryID: String?
        if addToJournal {
            let entry = JournalEntry(at: at, kind: .reflection, text: text,
                                     promptAnswers: kept, checkInID: checkIn.id,
                                     context: entryContext(at: at), dayKey: dayKey)
            state.journal.append(entry)
            reflectionEntryID = entry.id
        }
        if dayKey == todayKey(), var day = state.day(dayKey), day.end == nil {
            day.end = now
            day.endSource = .manual
            day.windDownPromptedAt = now
            updateDay(day)
        }
        if pendingWrapUpDay == dayKey { pendingWrapUpDay = nil }
        invalidateMetricsCache()
        save()
        toast = "Reflection saved."
        if let reflectionEntryID {
            writeReflectionParagraph(entryID: reflectionEntryID, dayKey: dayKey)
        }
    }

    /// The optional paragraph that reads the day back. It belongs to the
    /// journal entry, so a reflection kept out of the journal gets none. It has
    /// its own busy flag: a slow or failed paragraph never blocks an insight,
    /// and a failure is only a toast because the reflection itself is saved.
    func writeReflectionParagraph(entryID: String, dayKey: String, manual: Bool = false) {
        guard manual || state.settings.ai.reflectionParagraph else { return }
        guard !state.settings.showDemoData, reflectionParagraphEntryID == nil else { return }
        let client = AIClient()
        let ai = state.settings.ai
        if ai.provider != .custom, (client.apiKey(for: ai.provider) ?? "").isEmpty {
            if manual { toast = "Add an API key in Settings → AI." }
            return
        }
        reflectionParagraphEntryID = entryID
        let snapshot = state
        let epoch = planEpoch
        Task {
            let result: Result<String, Error>
            do {
                result = .success(try await client.reflectionParagraph(state: snapshot, dayKey: dayKey))
            } catch {
                result = .failure(error)
            }
            await MainActor.run {
                reflectionParagraphEntryID = nil
                // The state was replaced (restore, sample data) while waiting.
                guard epoch == planEpoch else { return }
                switch result {
                case .success(let paragraph):
                    guard let index = state.journal.firstIndex(where: { $0.id == entryID }) else { return }
                    state.journal[index].aiParagraph = paragraph
                    save()
                    toast = "A reflection paragraph was added to the journal."
                case .failure(let error):
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    toast = "No reflection paragraph: \(message)"
                }
            }
        }
    }

    func removeReflectionParagraph(entryID: String) {
        guard let index = state.journal.firstIndex(where: { $0.id == entryID }) else { return }
        state.journal[index].aiParagraph = nil
        save()
    }

    func reflectionPrompts(dayKey: String) -> [String] {
        let pool = state.settings.prompts
        guard !pool.isEmpty else { return [] }
        let metrics = Summarizer.metrics(dayKey: dayKey, state: state)
        var picks: [String] = []
        // A stable hash keeps the same prompts for a day across launches;
        // String.hashValue is seeded per process.
        let seed = dayKey.utf8.reduce(UInt32(5381)) { ($0 &* 33) &+ UInt32($1) }
        for i in 0..<3 {
            picks.append(pool[(Int(seed) + i * 3) % pool.count])
        }
        if !metrics.moodWords.isEmpty {
            picks[0] = "You felt \(MoodVocabulary.phrase(metrics.moodWords)) today. What shaped that?"
        } else if let word = metrics.moodWord, !word.isEmpty {
            picks[0] = "You felt \(word.lowercased()) today. What shaped that?"
        }
        var unique: [String] = []
        for p in picks where !unique.contains(p) { unique.append(p) }
        return unique
    }

    func openReflection(dayKey: String? = nil) {
        reflectionDayKey = dayKey ?? pendingWrapUpDay ?? todayKey()
        requestWindow?(.reflection)
    }

    func openCheckIn(source: CheckInSource = .manual) {
        checkInSource = source
        requestWindow?(.checkIn)
    }

    func openJournal() {
        requestWindow?(.journal)
    }

    func openSummaries(tab: SummaryTab = .day) {
        summaryTab = tab
        requestWindow?(.summaries)
    }

    /// Opens Settings on a pane, or on the last one used when none is named.
    func openSettings(tab: SettingsTab? = nil) {
        if let tab { settingsTab = tab }
        requestWindow?(.settings)
    }

    /// macOS remembers a no to calendar access and never asks again, so the
    /// way back is its Privacy pane.
    func openCalendarPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else { return }
        NSWorkspace.shared.open(url)
    }

    func openPlan() {
        requestWindow?(.plan)
    }

    func openCoach() {
        closePopover?()
        mainSection = .coach
        requestWindow?(.main)
    }
}

// MARK: - Automation

extension AppModel {
    /// Carries out a `dayline://` link. Every case goes through the same
    /// function a button would call, so the same guards and toasts apply.
    func perform(_ command: DaylineCommand) {
        switch command {
        case .startBreak(let kind, let minutes):
            guard session == nil else {
                toast = "A session is already running."
                return
            }
            if let kind {
                guard let exercise = activityChoices.first(where: { $0.kind == kind }) else {
                    toast = "\(kind.title) is not available. Check Settings → Equipment."
                    return
                }
                if let minutes {
                    startActivity(id: exercise.id, minutes: minutes)
                } else {
                    startBreak(kind: kind)
                }
            } else {
                startBreakNow()
            }
        case .snooze:
            snoozeBreak()
        case .skip(let reason):
            skipBreak(reason: reason)
        case .startLunch:
            guard session == nil else {
                toast = "A session is already running."
                return
            }
            startLunchNow()
        case .focus(let minutes):
            setFocus(minutes: minutes)
        case .endFocus:
            clearFocus()
        case .startDay:
            if today?.start == nil || today?.end != nil { startDay() }
        case .endDay:
            if today?.start != nil, today?.end == nil { endDay() }
        case .journal(let text):
            if let text {
                addJournalEntry(text: text, tags: ["shortcut"])
                toast = "Journal entry saved."
            } else {
                openJournal()
            }
        case .checkIn:
            openCheckIn()
        case .reflect:
            openReflection()
        case .open(let destination):
            switch destination {
            case .overview: mainSection = .overview; requestWindow?(.main)
            case .plan: openPlan()
            case .coach: openCoach()
            case .activities: mainSection = .activities; requestWindow?(.main)
            case .journal: openJournal()
            case .summaries: openSummaries()
            case .patterns: openSummaries(tab: .patterns)
            case .meetings: requestWindow?(.meetings)
            case .settings: openSettings()
            case .calendarSettings: openSettings(tab: .calendar)
            }
        }
    }
}

// MARK: - Focus

extension AppModel {
    func setFocus(minutes: Int) {
        guard var day = today else {
            toast = "Start the day first."
            return
        }
        let length = max(1, minutes)
        day.focusUntil = now.adding(minutes: length)
        day.focusMinutes = length
        updateDay(day)
        save()
        toast = "Focus for \(length) min. No overlays."
        recomputeDecision()
    }

    func clearFocus() {
        guard var day = today else { return }
        day.focusUntil = nil
        day.focusMinutes = nil
        updateDay(day)
        save()
        recomputeDecision()
    }

    /// "Off" and the configured lengths. The popover and Day › Focus share it.
    var focusOptions: [FocusOptions.Option] {
        FocusOptions.options(lengths: settings.focusLengths)
    }

    /// The option that is current, 0 for off.
    var focusSelection: Int {
        FocusOptions.selection(
            active: isFocusActive,
            storedMinutes: today?.focusMinutes,
            remainingMinutes: decision.focusUntil.map { Int($0.timeIntervalSince(now) / 60) },
            options: focusOptions)
    }
}

// MARK: - Calendar

extension AppModel {
    func requestCalendarIfNeeded() {
        guard !state.settings.calendarAccessRequested else { return }
        state.settings.calendarAccessRequested = true
        save()
        Task { await calendarService.requestAccess(); await MainActor.run { refreshCalendar(force: true) } }
    }

    func requestCalendarAccess() {
        Task {
            await calendarService.requestAccess()
            await MainActor.run { refreshCalendar(force: true) }
        }
    }

    /// Keeps one "Lunch" event a day in the chosen calendar, when the user
    /// switched that on. Runs after every calendar read; `LunchHold.changes`
    /// returns nothing once the calendar matches, so the store-change
    /// notification from our own write does not start a loop.
    private func syncLunchHolds(knownThrough: Date) {
        let settings = state.settings
        guard calendarService.authorized, !settings.showDemoData else { return }
        guard settings.lunchHoldEnabled, !settings.lunchHoldCalendarID.isEmpty else {
            lunchHoldCount = 0
            return
        }
        let today = DayKey.startOfDay(now)
        let horizon = today.adding(days: LunchHold.horizonDays)
        let existing = calendarService.lunchHolds(from: today, to: horizon)
        let changes = LunchHold.changes(eventsByDay: state.calendarSnapshots, existing: existing,
                                        settings: settings,
                                        offDays: Set(state.offDays).union(settings.offDays),
                                        now: now, knownThrough: knownThrough)
        guard !changes.isEmpty else {
            lunchHoldCount = existing.count
            lunchHoldError = nil
            return
        }
        lunchHoldError = calendarService.apply(changes, calendarID: settings.lunchHoldCalendarID)
        lunchHoldCount = calendarService.lunchHolds(from: today, to: horizon).count
        DaylineLog.app.info("Lunch holds: applied \(changes.count) change(s)")
    }

    /// Removes the holds still ahead. Past ones stay as a record of the day.
    private func removeLunchHolds() {
        guard calendarService.authorized else { return }
        let today = DayKey.startOfDay(now)
        let existing = calendarService.lunchHolds(from: today,
                                                  to: today.adding(days: LunchHold.horizonDays + 14))
        let changes = LunchHold.changes(eventsByDay: [:], existing: existing, settings: state.settings,
                                        offDays: [], now: now, enabled: false)
        lunchHoldError = calendarService.apply(changes, calendarID: state.settings.lunchHoldCalendarID)
        lunchHoldCount = 0
    }

    func refreshCalendar(force: Bool) {
        calendarService.refreshStatus()
        guard calendarService.authorized else { return }
        // Sample data is a complete year of its own; merging the real calendar
        // would mix real event titles into the samples.
        guard !state.settings.showDemoData else { return }
        if !force && now.timeIntervalSince(lastCalendarRefresh) < Tuning.calendarStaleSeconds { return }
        // A fetch may already be reading the old selection. Finish it, then
        // run once more so the new selection is not delayed until the timer.
        guard !calendarBusy else {
            if force { calendarRefreshPending = true }
            return
        }
        lastCalendarRefresh = now
        calendarBusy = true

        // The meeting analysis needs last week for the like-for-like comparison
        // and next week for the forecast, so the everyday window is wider than
        // the day plan's yesterday/today/tomorrow.
        let thisMonday = DayKey.monday(of: now)
        let start = thisMonday.adding(days: -7)
        let end = thisMonday.adding(days: 14)
        let selected = state.settings.selectedCalendarIDs
        let needsHistory = state.meetingHistoryBackfilledAt == nil
        let historyStart = thisMonday.adding(days: -7 * 52)
        let historyEnd = thisMonday

        Task {
            let events = await CalendarService.fetchOffMain(from: start, to: end,
                                                           selectedIDs: selected)
            let history = needsHistory && historyStart < historyEnd
                ? await CalendarService.fetchOffMain(from: historyStart, to: historyEnd,
                                                     selectedIDs: selected)
                : nil
            await MainActor.run {
                self.calendarBusy = false
                // Sample data may have been loaded while this fetch was in
                // flight. Its year must not gain real event titles.
                guard !self.state.settings.showDemoData else { return }
                // A failed read is not "the calendars are empty". Merging it
                // would erase the stored snapshots that the plan, the meeting
                // metrics and the history all depend on.
                if let events {
                    self.mergeCalendarEvents(events, clearingFrom: start, to: end)
                    self.lastCalendarMerge = self.now
                }
                if let history {
                    // Add new history without rewriting days: an empty or
                    // failed EventKit result must not erase a year of meetings.
                    self.mergeCalendarEvents(history, clearingFrom: nil, to: historyEnd)
                    // Drop events from calendars that were deleted or are no
                    // longer selected, so they stop skewing the meeting load.
                    self.pruneCalendarSnapshots(from: historyStart, to: historyEnd)
                    self.state.meetingHistoryBackfilledAt = self.now
                    self.dirty = true
                }

                if Meetings.freezeCompletedWeeks(in: &self.state, now: self.now) {
                    self.dirty = true
                }
                // Calendar snapshots feed meeting minutes, the plan and the
                // week summaries, so any merge invalidates derived caches.
                self.invalidateMetricsCache()

                let todayKey = self.todayKey()
                let dayEvents = self.state.events(on: todayKey)
                if var current = self.today, current.start != nil {
                    let plan = Planner.plan(events: dayEvents, date: self.now, settings: self.state.settings)
                    let meetings = plan?.meetingMinutes ?? 0
                    let longest = plan?.longestBackToBackMinutes ?? 0
                    if current.meetingMinutes != meetings || current.longestBackToBackMinutes != longest {
                        current.meetingMinutes = meetings
                        current.longestBackToBackMinutes = longest
                        self.updateDay(current)
                    }
                }
                self.recomputeDecision()
                self.rebuildMeetingAnalysis()
                if events != nil { self.syncLunchHolds(knownThrough: end) }
                if self.calendarRefreshPending {
                    self.calendarRefreshPending = false
                    self.refreshCalendar(force: true)
                }
            }
        }
    }

    /// Groups fetched events by start day. When `clearingFrom` is set every
    /// day in the window is written, including empty ones, so a deleted event
    /// does not linger. A backfill without a window only adds days with events.
    private func mergeCalendarEvents(_ events: [CalendarEvent], clearingFrom: Date?, to end: Date) {
        var grouped: [String: [CalendarEvent]] = [:]
        for event in events {
            let key = DayKey.make(event.start)
            grouped[key, default: []].append(event)
        }

        if let start = clearingFrom {
            var day = DayKey.startOfDay(start)
            let last = DayKey.startOfDay(end)
            while day <= last {
                let key = DayKey.make(day)
                let list = (grouped[key] ?? []).sorted { $0.start < $1.start }
                if state.calendarSnapshots[key] != list {
                    state.setPlanEvents(list, for: key)
                    dirty = true
                }
                day = day.adding(days: 1)
            }
        } else {
            for (key, list) in grouped {
                let sorted = list.sorted { $0.start < $1.start }
                if state.calendarSnapshots[key] != sorted {
                    state.setPlanEvents(sorted, for: key)
                    dirty = true
                }
            }
        }
    }

    /// Removes stored history events that belong to a calendar the user has
    /// deleted or deselected. The known list comes from EventKit; when it is
    /// empty (a failed load) nothing is pruned, because "no calendars" must
    /// not look like "the user deleted everything".
    private func pruneCalendarSnapshots(from start: Date, to end: Date) {
        let known = calendarService.calendars.map(\.id)
        guard !known.isEmpty else { return }
        let selected = state.settings.selectedCalendarIDs
        let allowed: Set<String>
        if state.settings.hasNoCalendars {
            // An explicit "none" (as opposed to an empty list, which means
            // "all") must also drop history, or old events keep skewing the
            // meeting load while the settings say no calendar is included.
            allowed = []
        } else if selected.isEmpty {
            allowed = Set(known)
        } else {
            let chosen = Set(known).intersection(selected)
            // A stale selection that matches nothing is more likely a bad
            // load than an instruction to erase the whole history.
            guard !chosen.isEmpty else { return }
            allowed = chosen
        }
        var day = DayKey.startOfDay(start)
        let last = DayKey.startOfDay(end)
        while day < last {
            let key = DayKey.make(day)
            if let list = state.calendarSnapshots[key] {
                let kept = list.filter { allowed.contains($0.calendarID) }
                if kept.count != list.count {
                    state.setPlanEvents(kept, for: key)
                    dirty = true
                }
            }
            day = day.adding(days: 1)
        }
    }
}

// MARK: - Meetings

extension AppModel {
    func rebuildMeetingAnalysis() {
        let analysis = Meetings.analyze(state: state, now: now)
        meetingAnalysis = analysis
        meetingWarning = analysis.warning
        onMeetingLoadChanged?()
        // Sample data is a preview, not the user's calendar, so never notify
        // about it and never mark a real week as already warned.
        guard !state.settings.showDemoData else { return }
        guard let warning = analysis.warning else { return }
        guard state.meetingWarningNotifiedWeek != warning.weekKey else { return }
        state.meetingWarningNotifiedWeek = warning.weekKey
        dirty = true
        notifications.postMeetingLoadWarning(
            body: "Next week has \(String(format: "%.1f", warning.occupiedHours)) h of meetings. "
                + "That is \(Int(warning.loadPercent.rounded()))% of a 40-hour week.")
    }
}

// MARK: - Garmin

extension AppModel {
    var garminClient: GarminClient? {
        GarminClient.locate(storeDirectory: store.directory)
    }

    func syncGarminIfPossible(force: Bool) {
        guard state.settings.garmin.connected else { return }
        // Sample data is already a complete year; never overwrite it with a sync.
        guard !state.settings.showDemoData else { return }
        guard !garminBusy else { return }
        // Stamp the attempt before the cheap failure paths. Otherwise a missing
        // helper or token makes `locate` and the Keychain read run on every tick.
        if !force && now.timeIntervalSince(lastGarminSync) < TimeInterval(max(5, state.settings.garmin.syncMinutes) * 60) { return }
        lastGarminSync = now
        guard let client = garminClient else {
            let message = "The Garmin helper is missing. Reinstall Dayline or run scripts/setup-garmin.sh."
            if state.settings.garmin.lastError != message {
                state.settings.garmin.lastError = message
                dirty = true
            }
            return
        }
        let tokens: String
        switch Keychain.read(Keychain.garminTokensAccount) {
        case .value(let stored):
            tokens = stored
        case .missing:
            // Only a genuinely absent item means the user has to sign in.
            state.settings.garmin.connected = false
            state.settings.garmin.lastError = "Not signed in. Sign in again in Settings → Garmin."
            dirty = true
            return
        case .failed(let status):
            // Keep the connection. A denied read is a permissions problem that
            // a rebuild or a Keychain unlock can fix, and signing the user out
            // loses the only copy of the token's owner.
            let message = "macOS would not let Dayline read the Garmin token (Keychain \(status)). "
                + "Unlock the login keychain or sign in again in Settings → Garmin."
            if state.settings.garmin.lastError != message {
                state.settings.garmin.lastError = message
                toast = message
                dirty = true
            }
            return
        }
        // Backfill from the last synced day, minus one. The old 0 meant every
        // sync after the first asked only for today, so days the Mac was off
        // and late data from yesterday were never fetched.
        let daysBack: Int = {
            guard let last = state.lastGarminSync else {
                return state.healthSamples.isEmpty ? 7 : 1
            }
            let elapsed = max(0, now.timeIntervalSince(last))
            return min(Tuning.garminMaxDays, max(1, Int(elapsed / 86_400) + 1))
        }()
        garminBusy = true
        let epoch = garminEpoch
        Task {
            do {
                let result = try await client.sync(tokens: tokens, daysBack: daysBack)
                await MainActor.run {
                    guard self.garminEpoch == epoch else {
                        self.garminBusy = false
                        return
                    }
                    self.apply(result)
                }
            } catch {
                await MainActor.run {
                    guard self.garminEpoch == epoch else {
                        self.garminBusy = false
                        return
                    }
                    // Login errors can carry the account email. Keep them out
                    // of the public system log.
                    DaylineLog.garmin.error("Sync failed: \(error.localizedDescription, privacy: .private)")
                    if let garmin = error as? GarminError, case .notSignedIn = garmin {
                        // Retrying every interval cannot fix a rejected token;
                        // stop claiming a connection the helper does not have.
                        state.settings.garmin.connected = false
                        state.settings.garmin.lastError = "Not signed in to Garmin. Sign in again in Settings → Garmin."
                    } else {
                        state.settings.garmin.lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    }
                    garminBusy = false
                    health.isOffline = true
                    dirty = true
                }
            }
        }
    }

    func apply(_ sync: GarminSync) {
        // A sync that started before the sample year was loaded must not merge
        // real health into it. Keep the refreshed token and stop there.
        if state.settings.showDemoData {
            garminBusy = false
            if let tokens = sync.tokens { _ = Keychain.set(tokens, account: Keychain.garminTokensAccount) }
            return
        }
        DaylineLog.garmin.info("Sync applied: \(sync.samples.count) samples, \(sync.daily.count) daily, \(sync.warnings.count) warnings")
        garminBusy = false
        state.settings.garmin.lastError = nil
        if let tokens = sync.tokens, !Keychain.set(tokens, account: Keychain.garminTokensAccount) {
            state.settings.garmin.lastError = "Synced, but the refreshed Garmin token could not be saved to the Keychain."
        }
        for var sample in sync.samples {
            if let idx = state.healthSamples.firstIndex(where: { abs($0.at.timeIntervalSince(sample.at)) < 60 }) {
                sample.id = state.healthSamples[idx].id
                state.healthSamples[idx] = sample
            } else {
                state.healthSamples.append(sample)
            }
        }
        for var daily in sync.daily {
            if let idx = state.healthDaily.firstIndex(where: { $0.dayKey == daily.dayKey }) {
                daily.id = state.healthDaily[idx].id
                state.healthDaily[idx] = daily
            } else {
                state.healthDaily.append(daily)
            }
        }
        let cutoff = DayKey.make(now.adding(days: -Tuning.healthHistoryDays))
        state.healthSamples.removeAll { DayKey.make($0.at) < cutoff }
        state.healthDaily.removeAll { $0.dayKey < cutoff }
        state.healthSamples.sort { $0.at < $1.at }
        state.healthDaily.sort { $0.dayKey < $1.dayKey }
        state.lastGarminSync = sync.fetchedAt
        state.lastDeviceSync = sync.lastDeviceSync
        state.lastGarminWarnings = sync.warnings
        invalidateMetricsCache()
        health = snapshotHealth()
        health.isOffline = false
        lastSyncedText = relativeSyncText()
        lastGarminSync = now
        if let warning = sync.warnings.first {
            toast = "Garmin: \(warning)"
        }
        save()
        recomputeDecision()
    }

    func connectGarmin(email: String, password: String, mfa: String? = nil, clientState: String? = nil) {
        guard let client = garminClient else {
            garminError = "Garmin helper not found. Reinstall the app or run scripts/setup-garmin.sh."
            return
        }
        garminBusy = true
        garminError = nil
        garminEpoch += 1
        let epoch = garminEpoch
        Task {
            do {
                let result = try await client.login(email: email, password: password,
                                                   mfa: mfa, clientState: clientState)
                await MainActor.run {
                    garminBusy = false
                    guard self.garminEpoch == epoch else { return }
                    guard Keychain.set(result.tokens, account: Keychain.garminTokensAccount) else {
                        // Never claim to be connected when the token did not
                        // reach the Keychain: the next sync would fail anyway.
                        state.settings.garmin.connected = false
                        garminError = "Garmin signed in, but macOS refused to save the token in the Keychain."
                        state.settings.garmin.lastError = garminError
                        dirty = true
                        return
                    }
                    state.settings.garmin.email = email
                    state.settings.garmin.connected = true
                    state.settings.garmin.lastLoginAt = now
                    state.settings.garmin.lastError = nil
                    garminMFA = nil
                    save()
                    syncGarminIfPossible(force: true)
                }
            } catch GarminError.needsMFA(let stateToken) {
                await MainActor.run {
                    garminBusy = false
                    guard self.garminEpoch == epoch else { return }
                    garminMFA = GarminMFARequest(clientState: stateToken)
                }
            } catch {
                await MainActor.run {
                    garminBusy = false
                    guard self.garminEpoch == epoch else { return }
                    garminError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    state.settings.garmin.lastError = garminError
                    dirty = true
                }
            }
        }
    }

    func submitGarminMFA(code: String, email: String, password: String) {
        guard let request = garminMFA else { return }
        connectGarmin(email: email, password: password, mfa: code, clientState: request.clientState)
    }

    func disconnectGarmin() {
        // Retire any sync/login that is already in flight, so its refreshed
        // token cannot recreate the Keychain item the user just deleted.
        garminEpoch += 1
        garminBusy = false
        garminMFA = nil
        // A failed read is not proof that the token is gone. Only delete
        // success, or a confirmed absence, counts as signed out.
        let account = Keychain.garminTokensAccount
        let removed = Keychain.delete(account)
            || Keychain.read(account) == .missing
        state.settings.garmin.connected = false
        state.settings.garmin.lastLoginAt = nil
        state.settings.garmin.lastError = removed
            ? nil
            : "Signed out, but macOS refused to remove the saved token from the Keychain."
        if !removed {
            // Keep the stored token from being silently re-attached to a
            // different account; tell the user what remains.
            toast = state.settings.garmin.lastError
        }
        save()
    }

    func updateHealthSnapshot() {
        let next = snapshotHealth()
        if next != health { health = next }
    }

    private func snapshotHealth() -> HealthSnapshot {
        let key = todayKey()
        let daily = state.dailyHealth(key)
        let samples = state.healthSamples.filter { DayKey.make($0.at) == key }
        let latest = samples.max { $0.at < $1.at } ?? state.latestHealthSample()
        let recent = samples.filter { $0.at > now.adding(minutes: -45) }
        let stress = recent.compactMap(\.stress).last ?? latest?.stress ?? daily?.stressAverage
        let battery = recent.compactMap(\.bodyBattery).last ?? latest?.bodyBattery ?? daily?.bodyBatteryEnd
        return HealthSnapshot(stress: stress, bodyBattery: battery,
                              steps: daily?.steps ?? latest?.steps,
                              heartRate: latest?.heartRate,
                              sleepScore: daily?.sleepScore,
                              sleepMinutes: daily?.sleepMinutes,
                              hrvStatus: daily?.hrvStatus,
                              bodyBatteryWake: daily?.bodyBatteryWake,
                              lastSyncedAt: state.lastGarminSync,
                              lastDeviceSync: state.lastDeviceSync,
                              warnings: state.lastGarminWarnings,
                              isOffline: state.settings.garmin.connected == false || state.lastGarminSync == nil)
    }

    func relativeSyncText() -> String {
        guard let last = state.lastGarminSync else { return "Garmin offline" }
        let minutes = Int(now.timeIntervalSince(last) / 60)
        if minutes < 2 { return "Synced just now" }
        if minutes < 60 { return "Synced \(minutes) min ago" }
        let hours = minutes / 60
        return "Synced \(hours) h ago"
    }
}

// MARK: - AI

extension AppModel {
    func runInsights(period: InsightPeriod, question: String? = nil, automatic: Bool = false) {
        // One paid request at a time: a double click used to start two.
        guard !aiBusy else { return }
        let client = AIClient()
        let key = client.apiKey(for: state.settings.ai.provider) ?? ""
        if state.settings.ai.provider != .custom || !state.settings.ai.baseURL.isEmpty {
            if key.isEmpty && state.settings.ai.provider != .custom {
                aiError = "Add an API key in Settings → AI."
                return
            }
        }
        aiBusy = true
        aiError = nil
        var period = period
        if let question, !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            period.question = question
        }
        let snapshot = state
        Task {
            do {
                let insight = try await client.insights(state: snapshot, period: period)
                await MainActor.run {
                    state.insights.append(insight)
                    aiBusy = false
                    if period.label.hasPrefix("Week") {
                        state.lastWeeklyInsightAt = now
                        // A manual insight for a week that is still in progress
                        // must not suppress the automatic end-of-week summary.
                        // Once the week is due, any insight for it counts.
                        if automatic || InsightPeriod.due(state: state, now: now) != nil {
                            state.lastWeeklyInsightWeek = DayKey.make(period.start)
                        }
                    }
                    // The week summary lists the week's insights.
                    invalidateMetricsCache()
                    save()
                }
            } catch {
                await MainActor.run {
                    aiBusy = false
                    aiError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    func testAIConnection(completion: @escaping (String?) -> Void) {
        let client = AIClient()
        let key = client.apiKey(for: state.settings.ai.provider) ?? ""
        aiBusy = true
        aiError = nil
        let settingsCopy = state.settings.ai
        Task {
            do {
                let text = try await client.testConnection(settings: settingsCopy, apiKey: key)
                await MainActor.run {
                    aiBusy = false
                    completion(text.isEmpty ? "Connected." : "Connected: \(text.prefix(80))")
                }
            } catch {
                await MainActor.run {
                    aiBusy = false
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    aiError = message
                    completion(nil)
                }
            }
        }
    }

    @discardableResult
    func saveAPIKey(_ key: String) -> Bool {
        let account = state.settings.ai.provider.keychainAccount
        let stored: Bool
        if key.trimmingCharacters(in: .whitespaces).isEmpty {
            stored = Keychain.delete(account) || Keychain.get(account) == nil
        } else {
            stored = Keychain.set(key, account: account)
        }
        if !stored {
            aiError = "macOS refused to save the API key in the Keychain."
        }
        return stored
    }

    func storedAPIKey() -> String {
        Keychain.get(state.settings.ai.provider.keychainAccount) ?? ""
    }

    func weeklyInsightIfNeeded() {
        guard state.settings.ai.weeklyInsights else { return }
        // Wait for the last configured workday instead of assuming Friday:
        // a Tuesday–Saturday week is ready on Saturday, and a Sunday workday
        // still belongs to the week that started on Monday.
        guard let week = InsightPeriod.due(state: state, now: now) else { return }
        let label = DayKey.make(week.start)
        guard state.lastWeeklyInsightWeek != label else { return }
        guard state.journal.count >= 3, !aiBusy else { return }
        // The week is only recorded when the request succeeds. Retry a
        // transient failure, but not on every tick.
        if let attempt = lastWeeklyInsightAttemptAt,
           now.timeIntervalSince(attempt) < 3 * 3600 { return }
        lastWeeklyInsightAttemptAt = now
        runInsights(period: week, automatic: true)
    }

    func latestInsight(period: InsightPeriod) -> Insight? {
        state.insights.filter { $0.periodStart == period.start }.max { $0.createdAt < $1.createdAt }
    }
}

// MARK: - Coach chat

extension AppModel {
    /// The one way the coach writes to the state, so `CoachController` needs
    /// no private access.
    func updateDayChat(_ dayKey: String, _ change: (inout DayChat) -> Void) {
        var chat = state.dayChats[dayKey] ?? DayChat(dayKey: dayKey)
        change(&chat)
        state.dayChats[dayKey] = chat
        save()
    }
}

// MARK: - Break planning

extension AppModel {
    /// The morning trigger. One automatic request per workday, after the first
    /// calendar refresh and, if Garmin is connected, its first sync, with a
    /// ten-minute grace period so a failed sync never blocks the plan.
    private func checkBreakPlan() {
        guard !planBusy else { return }
        guard let start = today?.start else { return }
        let garminReady = BreakPlanScheduler.garminReady(state: state, dayStart: start)
        // Without calendar access there is nothing to wait for. With it, wait
        // for events to land, not for the fetch to start.
        let calendarReady = !calendarService.authorized || lastCalendarMerge >= start
        guard BreakPlanScheduler.shouldAttempt(state: state, now: now,
                                               calendarReady: calendarReady,
                                               garminReady: garminReady) else { return }
        runBreakPlan()
    }

    /// The automatic request. Failures are silent: they are recorded for
    /// Settings and the rules keep choosing breaks.
    func runBreakPlan() {
        guard !planBusy, state.settings.ai.breakPlanning, !state.settings.showDemoData else { return }
        guard let dayPlan = todayPlan else { return }
        let snapshot = state
        let moment = now
        let healthCopy = health
        let epoch = planEpoch
        planBusy = true
        let client = AIClient()
        Task {
            do {
                let plan = try await client.planBreaks(state: snapshot, now: moment,
                                                       plan: dayPlan, health: healthCopy)
                await MainActor.run { [weak self] in
                    guard let self, epoch == self.planEpoch else { return }
                    self.planBusy = false
                    guard self.state.settings.ai.breakPlanning else { return }
                    if plan.items.isEmpty {
                        BreakPlanScheduler.record(outcome: .empty, at: moment, in: &self.state)
                    } else {
                        self.state.breakPlans[plan.dayKey] = plan
                        BreakPlanScheduler.record(outcome: .stored, at: moment, in: &self.state)
                        self.announcePlan(plan)
                        // A fresh plan replaces an older on-demand answer.
                        self.breakAdvice = nil
                    }
                    self.dirty = true
                    self.save()
                    self.recomputeDecision()
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, epoch == self.planEpoch else { return }
                    self.planBusy = false
                    guard self.state.settings.ai.breakPlanning else { return }
                    let message = AppModel.planFailureMessage(error)
                    BreakPlanScheduler.record(outcome: .failed(message), at: moment, in: &self.state)
                    self.dirty = true
                    self.save()
                }
            }
        }
    }

    /// The floating card that says the plan has arrived. Without it a plan
    /// only ever showed up on a screen nobody had a reason to open.
    private func announcePlan(_ plan: BreakPlan) {
        guard plan.dayKey == todayKey() else { return }
        let ordered = plan.items.sorted { ($0.gapStart, $0.order) < ($1.gapStart, $1.order) }
        let upcoming = ordered.first { $0.gapEnd > now } ?? ordered.first
        planReadyNotice = PlanReadyNotice(
            dayKey: plan.dayKey,
            breakCount: plan.items.count,
            note: plan.note.flatMap { $0.isEmpty ? nil : $0 },
            firstExercise: upcoming.map {
                ExerciseLibrary.find($0.exerciseID, settings: state.settings)?.name ?? $0.exerciseID
            },
            firstAt: upcoming.map { max($0.gapStart, now) })
    }

    static func planFailureMessage(_ error: Error) -> String {
        if let aiError = error as? AIError, case .missingKey = aiError { return "No key set" }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// "What should I do now": one answer per gap, cached so tapping twice
    /// does not bill twice. `excluding` names exercises the user turned down;
    /// they are left out of the request and never served from the cache.
    /// `quietWhenLimited` is for a caller that already put an alternative on
    /// the card, where the rate limit is not an error worth showing.
    func askForBreakAdvice(excluding: [String] = [], quietWhenLimited: Bool = false) {
        guard state.settings.ai.breakPlanning, state.settings.ai.onDemandBreakAdvice,
              !state.settings.showDemoData else { return }
        guard today?.start != nil, today?.end == nil,
              session == nil, pendingConfirmation == nil else { return }
        guard let plan = todayPlan, let gap = plan.gap(at: now), gap.end > now else {
            breakAdviceError = "No free gap right now."
            return
        }
        breakAdviceError = nil
        // The model is not offered what the engine is holding back: turned
        // down today, or a walk after the moved goal is met.
        let excluding = Array(Set(excluding)).sorted()
        if let cached = cachedAdvice(gap: gap), !excluding.contains(cached.exerciseID),
           let exercise = availableExercise(cached.exerciseID) {
            breakAdvice = BreakAdvice(exercise: exercise, why: cached.why,
                                      gapStart: gap.start, gapEnd: gap.end,
                                      requestedWhileDue: decision.isDue)
            recomputeDecision()
            return
        }
        guard !planBusy else { return }
        guard BreakAdviceUsage.allows(state.breakAdviceUsage, now: now) else {
            if !quietWhenLimited {
                breakAdviceError = "One fresh suggestion every 5 minutes, 10 a day."
            }
            return
        }
        let dayKey = todayKey()
        let lastExerciseID = today?.lastExerciseID ?? ""
        let whileDue = decision.isDue
        let snapshot = state
        let moment = now
        let healthCopy = health
        let epoch = planEpoch
        planBusy = true
        state.breakAdviceUsage = BreakAdviceUsage.recording(state.breakAdviceUsage, at: moment)
        dirty = true
        let client = AIClient()
        Task {
            do {
                let item = try await client.adviseBreak(state: snapshot, now: moment, plan: plan,
                                                        health: healthCopy,
                                                        excluding: excluding)
                await MainActor.run { [weak self] in
                    guard let self, epoch == self.planEpoch else { return }
                    self.planBusy = false
                    // A break started while the request was in flight. The
                    // answer is for a card that no longer exists, so drop it
                    // rather than let it land after the session ends.
                    guard self.session == nil, self.pendingConfirmation == nil else { return }
                    guard self.todayKey() == dayKey, self.state.settings.ai.breakPlanning,
                          let exercise = self.availableExercise(item.exerciseID) else {
                        return
                    }
                    self.breakAdvice = BreakAdvice(exercise: exercise, why: item.why,
                                                   gapStart: item.gapStart, gapEnd: item.gapEnd,
                                                   requestedWhileDue: whileDue)
                    self.adviceCache[AdviceCacheKey(dayKey: dayKey, gapStart: item.gapStart,
                                                    gapEnd: item.gapEnd,
                                                    lastExerciseID: lastExerciseID)] = item
                    self.recomputeDecision()
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, epoch == self.planEpoch else { return }
                    self.planBusy = false
                    guard self.todayKey() == dayKey else { return }
                    guard self.session == nil, self.pendingConfirmation == nil else { return }
                    self.breakAdviceError = (error as? LocalizedError)?.errorDescription
                        ?? error.localizedDescription
                }
            }
        }
    }

    /// "Pick something else": the ladder's next pick, excluding the current
    /// exercise, appears at once. The model's answer replaces it when it lands.
    func pickSomethingElse() {
        // The menu already holds the alternatives.
        showSomethingElse()
    }

    private func cachedAdvice(gap: TimeRange) -> BreakPlanItem? {
        adviceCache[AdviceCacheKey(dayKey: todayKey(), gapStart: gap.start, gapEnd: gap.end,
                                   lastExerciseID: today?.lastExerciseID ?? "")]
    }

    /// The exercise as the engine would offer it: available, and with the
    /// user's own minutes, reps and timings applied.
    private func availableExercise(_ id: String) -> ExerciseDef? {
        ExerciseLibrary.available(settings: state.settings).first { $0.id == id }
    }

    /// Shadow week: the plan is stored but not applied. When the rules pick a
    /// break and the plan also had an item for this moment, count whether the
    /// two agree.
    private func recordShadowComparison(started exercise: ExerciseDef) {
        guard !state.settings.ai.applyBreakPlan else { return }
        let key = todayKey()
        guard var stored = state.breakPlans[key],
              BreakPlanBuilder.isCurrent(stored, settings: state.settings, now: now),
              let item = BreakPlanBuilder.item(for: now, plan: stored,
                                               gaps: todayPlan?.freeGaps ?? [],
                                               settings: state.settings, now: now) else { return }
        stored.shadowPicks += 1
        if item.exerciseID == exercise.id {
            stored.shadowMatches += 1
            // The plan's item was done, so the next comparison in this gap
            // is against the next item.
            stored.usedItemIDs.append(item.id)
        }
        state.breakPlans[key] = stored
        dirty = true
    }

    private func markPlanItemUsed(_ itemID: String) {
        let key = todayKey()
        guard var plan = state.breakPlans[key], !plan.usedItemIDs.contains(itemID) else { return }
        plan.usedItemIDs.append(itemID)
        state.breakPlans[key] = plan
        dirty = true
    }

    /// The Settings status line under the morning-plan toggle.
    var breakPlanStatusText: String {
        guard state.settings.ai.breakPlanning else {
            return "Off. The rules choose every break."
        }
        let key = todayKey()
        if let plan = state.breakPlans[key], !plan.items.isEmpty {
            guard BreakPlanBuilder.isCurrent(plan, settings: state.settings, now: now) else {
                return "Using rules. The plan no longer matches your equipment or work hours."
            }
            let gaps = Set(plan.items.map(\.gapStart)).count
            let total = max(gaps, todayPlan?.freeGaps.count ?? gaps)
            var text = "Last plan: today, \(gaps) of \(total) gaps, \(plan.rejectedCount) suggestions dropped."
            let stale = BreakPlanBuilder.staleItemCount(plan: plan,
                                                        gaps: todayPlan?.freeGaps ?? [],
                                                        settings: state.settings)
            if stale > 0 {
                text += " \(stale) no longer \(stale == 1 ? "fits" : "fit") the calendar."
            }
            if state.settings.ai.applyBreakPlan {
                if !plan.usedItemIDs.isEmpty {
                    text += " \(Fmt.count(plan.usedItemIDs.count, "suggestion")) used."
                }
            } else {
                text += " Shadow mode: the rules still choose."
                if plan.shadowPicks > 0 {
                    text += " They agreed with the plan on \(plan.shadowMatches) of \(Fmt.count(plan.shadowPicks, "break"))."
                }
            }
            return text
        }
        // Yesterday's attempt says nothing about today.
        guard let attempt = state.lastBreakPlanAttempt, attempt.dayKey == key else {
            return "Using rules. No plan yet today."
        }
        switch attempt.outcome {
        case .stored:
            return "Using rules. No plan yet today."
        case .empty:
            return "Using rules. No usable suggestions today."
        case .failed(let message):
            if message.isEmpty { return "Using rules. The provider was unreachable." }
            if message == "No key set" { return "Using rules. No key set." }
            return "Using rules. \(message) at \(Fmt.time.string(from: attempt.attemptedAt))."
        }
    }
}

// MARK: - Settings helpers

extension AppModel {
    /// Stop treating this app's open microphone as a call.
    func ignoreMicrophoneApp(_ bundleID: String) {
        updateSettings { settings in
            if !settings.micIgnoreBundleIDs.contains(bundleID) {
                settings.micIgnoreBundleIDs.append(bundleID)
            }
        }
    }

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        let previous = state.settings
        mutate(&state.settings)
        // A number field can hold a negative or inverted value while the user
        // is still typing. Clamp the stored copy so a stray keypress cannot
        // schedule a break in the past.
        state.settings = state.settings.clamped()
        // Bound text fields call this on every keystroke; a no-op must not
        // write the file or re-run the planner.
        guard previous != state.settings else { return }
        // Turning break planning (or its on-demand button) off must not leave
        // a model suggestion on the card until the next recompute.
        if (previous.ai.breakPlanning && !state.settings.ai.breakPlanning)
            || (previous.ai.onDemandBreakAdvice && !state.settings.ai.onDemandBreakAdvice) {
            breakAdvice = nil
            breakAdviceError = nil
        }
        if previous.selectedCalendarIDs != state.settings.selectedCalendarIDs {
            state.meetingHistoryBackfilledAt = nil
            // Frozen weeks were computed from the old selection. Clearing them
            // makes the refetched history rebuild the numbers instead of
            // keeping meeting hours from a calendar that is now excluded.
            state.meetingWeeks.removeAll()
            // Apply the new selection now instead of waiting for the tick.
            refreshCalendar(force: true)
        }
        if previous.lunchHoldEnabled != state.settings.lunchHoldEnabled
            || previous.lunchHoldCalendarID != state.settings.lunchHoldCalendarID {
            // Holds in the old calendar go first, so switching calendars or
            // switching off never leaves a stray "Lunch" behind.
            if previous.lunchHoldEnabled {
                removeLunchHolds()
            }
            refreshCalendar(force: true)
        }
        if previous.appearance != state.settings.appearance {
            onAppearanceChanged?()
        }
        if previous.micIgnoreBundleIDs != state.settings.micIgnoreBundleIDs {
            SettingsRef.ignoreBundleIDs = state.settings.micIgnoreBundleIDs
        }
        // Moving the targets updates today's goals at once; past days keep the
        // targets they were lived with.
        if previous.targets != state.settings.targets,
           var day = state.days.first(where: { $0.dayKey == todayKey() }) {
            day.targets = state.settings.targets
            updateDay(day, markDirty: true)
        }
        if previous.snoozeMinutes != state.settings.snoozeMinutes {
            notifications.configure(snoozeMinutes: state.settings.snoozeMinutes)
        }
        if previous.breakHotkey != state.settings.breakHotkey,
           !breakHotKeys.register(state.settings.breakHotkey) {
            // Keep the shortcut that still works instead of silently losing it.
            state.settings.breakHotkey = previous.breakHotkey
            _ = breakHotKeys.register(previous.breakHotkey)
            toast = "That shortcut is already taken. Kept \(previous.breakHotkey.display)."
        }
        invalidateMetricsCache()
        dirty = true
        scheduleSettingsSave()
        scheduleSettingsRecompute()
    }

    /// A settings field calls `updateSettings` on every keystroke. Encoding the
    /// whole state each time is wasteful, so wait for a pause before writing.
    private func scheduleSettingsSave() {
        settingsSaveTask?.cancel()
        settingsSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled, self.dirty else { return }
            self.saveSoon()
        }
    }

    /// Coalesces the expensive derived work while a field is being typed into.
    private func scheduleSettingsRecompute() {
        settingsRecomputeTask?.cancel()
        settingsRecomputeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled else { return }
            self.recomputeDecision()
            self.rebuildMeetingAnalysis()
            self.onDecisionChanged?()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        // Persist what the system actually accepted, not what was asked for.
        if let error = LaunchAtLogin.set(enabled) {
            toast = error
            return
        }
        updateSettings { $0.launchAtLogin = enabled }
        if enabled, LaunchAtLogin.isPendingApproval {
            toast = "Approve Dayline in System Settings → General → Login Items."
        }
    }

    func registerHotKey() {
        hotKeys.onPress = { [weak self] in
            self?.openJournal()
        }
        if !hotKeys.register(state.settings.hotkey) {
            toast = "\(state.settings.hotkey.display) is already taken, so the journal hotkey is off."
        }
        breakHotKeys.onPress = { [weak self] in
            self?.startBreakNow()
        }
        if !breakHotKeys.register(state.settings.breakHotkey) {
            toast = "\(state.settings.breakHotkey.display) is already taken, so the break hotkey is off."
        }
    }

    func exportJournal() {
        guard !state.settings.showDemoData else {
            toast = "Clear the sample data before exporting your journal."
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export here"
        panel.message = "One Markdown file per day plus a JSON dump."
        if panel.runModal() == .OK, let url = panel.url {
            guard let count = store.exportJournal(state, to: url) else {
                toast = store.lastSaveError ?? "The journal could not be exported."
                return
            }
            updateSettings { $0.lastExportFolder = url.path }
            toast = "Exported \(count) day\(count == 1 ? "" : "s") to \(url.lastPathComponent)."
        }
    }

    /// Drop the runtime objects that pointed at the old state's activities.
    /// Called whenever `state` is replaced wholesale (samples, clear, restore).
    private func resetRuntimeAfterStateReplacement(restoreLive: Bool) {
        session = nil
        pendingConfirmation = nil
        undo = nil
        sessionSecondsRemaining = 0
        planEpoch += 1
        planBusy = false
        breakAdvice = nil
        breakAdviceError = nil
        adviceCache.removeAll()
        closeSessionWindow()
        // Restored or cleared settings may have the display on or off.
        applyDeviceSettings()
        if restoreLive {
            restoreLiveSession()
        } else {
            state.liveSession = nil
        }
    }

    func seedDemoData() {
        // Park real data the first time samples are loaded. Re-loading the
        // sample year replaces the samples instead of appending a second copy.
        if !state.settings.showDemoData {
            guard store.saveDemoBackup(state) else {
                toast = store.lastSaveError ?? "Could not save a copy of your data first."
                return
            }
        }
        var demo = AppState()
        demo.settings = state.settings
        DemoData.seed(into: &demo)
        demo.settings.showDemoData = true
        state = demo
        resetRuntimeAfterStateReplacement(restoreLive: false)
        _ = Meetings.freezeCompletedWeeks(in: &state, now: now)
        invalidateMetricsCache()
        health = snapshotHealth()
        lastSyncedText = relativeSyncText()
        save()
        recomputeDecision()
        rebuildMeetingAnalysis()
        onDecisionChanged?()
        toast = "Sample year loaded. Your real data is kept until you clear the samples."
    }

    func clearData() {
        guard state.settings.showDemoData else {
            toast = "No sample data is loaded, so there is nothing to clear."
            return
        }
        // Only the parked real state can be restored. Without it, clearing
        // would wipe whatever is in the file, which may include real days.
        guard let restored = store.loadDemoBackup() else {
            toast = "The pre-demo backup is missing. Sample data was not cleared, so real data cannot be lost."
            return
        }
        state = restored
        state.settings.showDemoData = false
        resetRuntimeAfterStateReplacement(restoreLive: true)
        invalidateMetricsCache()
        health = snapshotHealth()
        lastSyncedText = relativeSyncText()
        // Keep the parked copy until the restored state is safely on disk, so
        // this one save must complete before deciding.
        let written = saveNow()
        if written {
            store.removeDemoBackup()
            toast = "Sample data cleared. Your own data is back."
        } else {
            toast = "Your data is loaded, but the file could not be written. The pre-demo backup was kept."
        }
        SettingsRef.ignoreBundleIDs = state.settings.micIgnoreBundleIDs
        recomputeDecision()
        rebuildMeetingAnalysis()
        onDecisionChanged?()
    }

    func save() {
        lastSaved = now
        settingsSaveTask?.cancel()
        settingsSaveTask = nil
        // Queue the backup before the save, on the same write queue, so the
        // backup lands first. Never rotate the real backup onto sample data.
        // This runs at most once a day and does not encode on the main thread.
        if !state.settings.showDemoData, store.backupIfNeeded(state, now: now) {
            state.lastBackupAt = now
        }
        dirty = false
        saveSoon()
    }

    /// A blocking save for the few paths that must know the file landed:
    /// quitting, restoring and clearing sample data.
    @discardableResult
    func saveNow() -> Bool {
        lastSaved = now
        settingsSaveTask?.cancel()
        settingsSaveTask = nil
        if !state.settings.showDemoData, store.backupIfNeeded(state, now: now) {
            state.lastBackupAt = now
        }
        let ok = store.save(state)
        if ok {
            dirty = false
            saveError = nil
            saveErrorShown = false
        } else {
            dirty = true
            saveError = store.lastSaveError
            let message = store.lastSaveError ?? "unknown"
            DaylineLog.store.error("Save failed: \(message, privacy: .public)")
        }
        return ok
    }

    /// Periodic saves only touch the disk when something actually changed.
    func saveIfNeeded() {
        guard dirty else { return }
        saveSoon()
    }

    /// Encode and write off the main thread. Failures surface on the next
    /// tick instead of blocking the menu bar behind disk I/O.
    func saveSoon() {
        dirty = false
        lastSaved = now
        // A successful write clears the error in Store; clearing it here too
        // stops the next tick reporting a failure that has already healed.
        saveError = nil
        saveErrorShown = false
        store.saveSoon(state) { [weak self] in
            guard let self else { return }
            // Keep the state dirty so the next tick or quit retries.
            self.dirty = true
            self.saveError = self.store.lastSaveError
            let message = self.store.lastSaveError ?? "unknown"
            DaylineLog.store.error("Background save failed: \(message, privacy: .public)")
        }
    }

    func flushAndSave() {
        if let active = state.activeTalkSession {
            finishTalkSession(active, refresh: false)
        }
        syncLiveSession()
        settingsSaveTask?.cancel()
        settingsSaveTask = nil
        store.flush()
        // A background save may have failed while the periodic saver had
        // already cleared `dirty`; retrying here is the last chance before quit.
        if dirty || store.lastSaveError != nil { _ = saveNow() }
        store.flush()
    }

    /// Mirrors the in-memory session into the saved state so a quit or crash
    /// can restore it. Called on every session transition.
    private func syncLiveSession() {
        state.liveSession = session?.live
        dirty = true
        updateSessionTicker()
    }

    /// Rebuilds the running session after launch. The event is also checked so
    /// a stale marker cannot resurrect a session whose activity was deleted.
    private func restoreLiveSession() {
        guard session == nil, let live = state.liveSession else { return }
        guard let event = state.breaks.first(where: { $0.id == live.eventID }),
              event.outcome == .planned, event.startedAt != nil,
              let exercise = ExerciseLibrary.find(live.exerciseID, settings: state.settings) else {
            state.liveSession = nil
            dirty = true
            return
        }
        session = BreakSession(id: live.eventID, eventID: live.eventID,
                               exercise: exercise, kind: live.kind,
                               startedAt: live.startedAt, endsAt: live.endsAt,
                               plannedAt: live.plannedAt, meetingTitle: live.meetingTitle,
                               isLunch: live.isLunch, pausedAt: live.pausedAt,
                               pausedSeconds: live.pausedSeconds,
                               script: SessionScript.make(for: exercise,
                                                          seconds: live.endsAt.timeIntervalSince(live.startedAt)))
        if let active = session, !active.isPaused, active.effectiveEnd <= Date() {
            askAboutEnd(of: active)
            return
        }
        sessionSecondsRemaining = session?.secondsRemaining(at: now) ?? 0
        updateSessionTicker()
    }

    func updateDay(_ day: WorkDay) {
        updateDay(day, markDirty: true)
    }

    func updateDay(_ day: WorkDay, markDirty: Bool) {
        if let idx = state.days.firstIndex(where: { $0.dayKey == day.dayKey }) {
            if state.days[idx] == day { return }
            state.days[idx] = day
        } else {
            state.days.append(day)
        }
        state.days.sort { $0.dayKey < $1.dayKey }
        if markDirty { dirty = true }
        invalidateMetricsCache()
    }

    /// Same as `updateDay` but never marks the state dirty for a no-op.
    func updateDayIfChanged(_ day: WorkDay) {
        if let idx = state.days.firstIndex(where: { $0.dayKey == day.dayKey }),
           state.days[idx] == day {
            return
        }
        updateDay(day, markDirty: true)
    }

    func lookupDayCalendarCache(_ signature: String) -> (items: [DayCalendarItem], layout: DayCalendarLayout?)? {
        guard dayCalendarCacheKey == signature, let items = dayCalendarItemsCache else { return nil }
        return (items, dayCalendarLayoutCache)
    }

    func storeDayCalendarCache(_ signature: String,
                               _ snapshot: (items: [DayCalendarItem], layout: DayCalendarLayout?)) {
        dayCalendarCacheKey = signature
        dayCalendarItemsCache = snapshot.items
        dayCalendarLayoutCache = snapshot.layout
    }

    func invalidateMetricsCache() {
        cachedTodayMetrics = nil
        cachedMetricsKey = nil
        cachedStreaks = nil
        cachedWeek = nil
        summaryCacheKey = nil
        cachedPlan = nil
        cachedForecast = nil
        metricsByDay.removeAll(keepingCapacity: true)
        healthSamplesByDay.removeAll(keepingCapacity: true)
        healthSampleSignature = -1
        journalDayKeysCache.removeAll(keepingCapacity: true)
        journalDaySignature = -1
        cachedHabits = nil
        cachedEffects = nil
        cachedFindings = nil
        dayCalendarCacheKey = nil
        dayCalendarItemsCache = nil
        dayCalendarLayoutCache = nil
    }

    // MARK: Learning

    /// What the last four weeks of taken and skipped breaks say. The engine
    /// reads this on every tick, so it is rebuilt only when a break is added
    /// or the day changes.
    var habits: BreakHabits {
        let key = "\(todayKey())|\(state.breaks.count)"
        if let cachedHabits, cachedHabitsKey == key { return cachedHabits }
        let learned = BreakHabits.learn(breaks: state.breaks, now: now)
        cachedHabits = learned
        cachedHabitsKey = key
        return learned
    }

    /// Today's sessions and skips, and when each exercise was last done. Read
    /// fresh: a session resolves in place, so the break count alone does not
    /// say when this changes.
    var exerciseHistory: ExerciseHistory {
        let key = todayKey()
        let cutoff = DayKey.make(DayKey.adding(days: -ExerciseHistory.windowDays, to: now))
        return ExerciseHistory(events: state.breaks.filter { $0.dayKey >= cutoff }, todayKey: key)
    }

    /// Today's break count against the share of the day that has passed.
    var breakPace: BreakPace {
        BreakPace(done: exerciseHistory.breaksToday,
                  target: today?.targets.breaks ?? state.settings.breaksTarget,
                  share: ActivityTargets.dayPace(now: now, settings: state.settings))
    }

    /// Minutes until the next break, with the readings, the habits and the
    /// pace of the day all taken into account.
    func nextBreakInterval() -> Int {
        BreakEngine.interval(state.settings, health: health, habits: habits, at: now,
                             pace: breakPace)
    }

    /// Where each activity stands against its count, for the overview.
    var activityPaces: [ActivityPace] {
        state.activityPaces(now: now)
    }

    private func refreshLearningKey() {
        let key = "\(todayKey())|\(state.breaks.count)|\(state.healthSamples.count)|\(state.checkIns.count)"
        if key != learningCacheKey {
            learningCacheKey = key
            cachedEffects = nil
            cachedFindings = nil
        }
    }

    /// Stress and Body Battery before and after each kind of break.
    var breakEffects: BreakEffectReport {
        refreshLearningKey()
        if let cachedEffects { return cachedEffects }
        let report = BreakEffects.report(state: state, now: now)
        cachedEffects = report
        return report
    }

    /// Day-level patterns across meetings, sleep, breaks, lunch and mood.
    var findings: [Finding] {
        refreshLearningKey()
        if let cachedFindings { return cachedFindings }
        let found = Correlations.findings(state: state, now: now)
        cachedFindings = found
        return found
    }

    /// The intraday health points for one day. Reflection and Summaries both
    /// chart this; filtering the 400-day history inside a view body rescanned
    /// it on every keystroke.
    func healthSamples(on dayKey: String) -> [HealthSample] {
        let signature = state.healthSamples.count ^ (state.healthSamples.last.map {
            Int($0.at.timeIntervalSince1970)
        } ?? 0)
        if signature != healthSampleSignature {
            healthSampleSignature = signature
            healthSamplesByDay.removeAll(keepingCapacity: true)
        }
        if let cached = healthSamplesByDay[dayKey] { return cached }
        let samples = state.healthSamples.filter { DayKey.make($0.at) == dayKey }
        healthSamplesByDay[dayKey] = samples
        return samples
    }

    /// Days that have a journal entry or a check-in, newest first. The sidebar
    /// used to rebuild this set inside `body`, on every keystroke.
    func journalDayKeys() -> [String] {
        let signature = state.journal.count &* 31
            &+ state.checkIns.count &* 17
            &+ Int(state.journal.last?.at.timeIntervalSince1970 ?? 0)
        if signature != journalDaySignature {
            journalDaySignature = signature
            let journalDays = state.journal.map(\.dayKey)
            let checkInDays = state.checkIns.map(\.dayKey)
            journalDayKeysCache = Array(Set(journalDays + checkInDays)).sorted(by: >)
        }
        return journalDayKeysCache
    }

    /// Day metrics are read by several view bodies per render; compute each
    /// day once per mutation instead of once per read.
    func metrics(for dayKey: String) -> DayMetrics {
        if let cached = metricsByDay[dayKey] { return cached }
        let value = Summarizer.metrics(dayKey: dayKey, state: state)
        if metricsByDay.count > Tuning.healthHistoryDays {
            metricsByDay.removeAll(keepingCapacity: true)
        }
        metricsByDay[dayKey] = value
        return value
    }

    /// Cached for view bodies, which read these several times per tick.
    var streaks: [Streak] {
        let key = todayKey()
        if summaryCacheKey == key, let cachedStreaks { return cachedStreaks }
        let value = Summarizer.streaks(state: state, today: now)
        cachedStreaks = value
        summaryCacheKey = key
        return value
    }

    var currentWeek: WeekSummary {
        let key = todayKey()
        if summaryCacheKey == key, let cachedWeek { return cachedWeek }
        let value = Summarizer.week(containing: now, state: state)
        cachedWeek = value
        summaryCacheKey = key
        return value
    }

    func refreshTodayMetricsCache() {
        let key = todayKey()
        // `invalidateMetricsCache` clears this whenever the state changes.
        // Recomputing on every tick defeated the cache and redrew the overview
        // even when the day had not moved.
        guard cachedTodayMetrics == nil || cachedMetricsKey != key else { return }
        cachedTodayMetrics = Summarizer.metrics(dayKey: key, state: state)
        cachedMetricsKey = key
    }

    func dismissToast() {
        toast = nil
    }

    // MARK: Data safety

    func backupNow() {
        // The daily backup belongs to the real state; never overwrite it with
        // the sample year.
        guard !state.settings.showDemoData else {
            toast = "Sample data is not backed up. Clear the samples first."
            return
        }
        if store.backupNow(state) {
            state.lastBackupAt = now
            dirty = true
            toast = "Backup written."
        } else {
            toast = store.lastSaveError ?? "Backup failed."
        }
    }

    func restoreBackup() {
        guard !state.settings.showDemoData else {
            toast = "Clear the sample data first, then restore a backup if you still need to."
            return
        }
        guard store.hasBackup else {
            toast = "No backup to restore yet."
            return
        }
        guard let restored = store.restoreBackup() else {
            toast = store.lastSaveError ?? "The backup could not be restored."
            return
        }
        state = restored
        // Runtime objects must not keep pointing at activities the restored
        // state does not contain.
        resetRuntimeAfterStateReplacement(restoreLive: true)
        invalidateMetricsCache()
        SettingsRef.ignoreBundleIDs = state.settings.micIgnoreBundleIDs
        health = snapshotHealth()
        lastSyncedText = relativeSyncText()
        recomputeDecision()
        rebuildMeetingAnalysis()
        onDecisionChanged?()
        toast = "Backup restored."
    }

    func requestNotificationPermission() {
        notifications.requestPermission()
    }

    func exportDiagnostics() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save here"
        panel.message = "A plain-text diagnostics file. No journal text or calendar titles."
        if panel.runModal() == .OK, let url = panel.url {
            if let file = store.exportDiagnostics(state, to: url) {
                toast = "Diagnostics saved as \(file.lastPathComponent)."
            } else {
                toast = "Could not write diagnostics."
            }
        }
    }

    // MARK: Onboarding

    func advanceOnboarding() {
        guard let step = onboardingStep else { return }
        if step >= 2 {
            completeOnboarding()
        } else {
            onboardingStep = step + 1
        }
    }

    func completeOnboarding() {
        onboardingStep = nil
        state.settings.hasCompletedOnboarding = true
        save()
        // Without this the window would fall back to step 0 (the step is
        // optional) and stay open after the final button. Then land in the
        // main window instead of leaving Dayline with no visible window.
        closeOnboarding?()
        requestWindow?(.main)
        requestCalendarIfNeeded()
        syncGarminIfPossible(force: false)
    }
}

extension AppSettings {
    func schedule(for date: Date) -> DayHoursSetting? { schedule(for: date, calendar: .current) }
}

extension Date {
    var hour: Int { Calendar.current.component(.hour, from: self) }
}
