import DaylineCore
import Foundation

/// The coach chat: one conversation a day with the AI provider set up in
/// Settings → AI. It sees today as the break planner does, keeps what the
/// person says matters, asks back, and offers plan changes that only happen
/// on a tap.
@MainActor
final class CoachController: ObservableObject {
    static let shared = CoachController()

    @Published var draft = ""
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    /// Bumped by Clear, so an answer to a cleared conversation is dropped.
    private var generation = 0
    private var model: AppModel { AppModel.shared }

    var todayKey: String { model.todayKey() }

    var chat: DayChat {
        model.state.dayChats[todayKey] ?? DayChat(dayKey: todayKey)
    }

    /// A model is set up to answer: a key for a built-in provider, or any
    /// custom endpoint. Cached, because the key lives in the Keychain and a
    /// read on every redraw is slow and can prompt on an ad-hoc build.
    @Published private(set) var isConfigured = false

    func refreshConfiguration() {
        let configured = model.canSuggestActivities
        if configured != isConfigured { isConfigured = configured }
    }

    var isBlockedByDemo: Bool { model.settings.showDemoData }

    var providerName: String { model.settings.ai.provider.shortTitle }

    /// The question of the newest reply, while nobody has answered it.
    var openQuestionMessageID: String? {
        guard let last = chat.visibleMessages.last, last.role == .assistant,
              last.question != nil else { return nil }
        return last.id
    }

    // MARK: Talking

    /// The page opened. On a new day the coach speaks first and asks what
    /// matters, so the person is never facing an empty box.
    func opened() {
        refreshConfiguration()
        guard isConfigured, !isBlockedByDemo, !busy, error == nil,
              chat.messages.isEmpty else { return }
        ask(AIPrompt.chatOpening, hidden: true)
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        draft = ""
        ask(text, hidden: false)
    }

    /// A tap on one of the coach's answer chips.
    func answer(_ choice: String) {
        guard !busy else { return }
        ask(choice, hidden: false)
    }

    /// Asks again for the last line, which is already in the conversation.
    func retry() {
        guard !busy, chat.messages.last?.role == .user else { return }
        error = nil
        request()
    }

    func clearConversation() {
        generation += 1
        busy = false
        error = nil
        model.updateDayChat(todayKey) { $0.messages = [] }
    }

    private func ask(_ text: String, hidden: Bool) {
        refreshConfiguration()
        guard isConfigured else {
            error = AIError.missingKey.errorDescription
            return
        }
        guard !isBlockedByDemo else {
            error = "Sample data is on. The coach only talks about your own days."
            return
        }
        error = nil
        let message = ChatMessage(role: .user, text: text, at: model.now, hidden: hidden)
        model.updateDayChat(todayKey) { $0.messages.append(message) }
        request()
    }

    private func request() {
        let dayKey = todayKey
        let snapshot = coachSnapshot()
        let state = model.state
        let now = model.now
        let plan = model.todayPlan
        let health = model.health
        let history = chat.messages
        let epoch = generation
        busy = true
        Task {
            let result: Result<ChatReply, Error>
            do {
                result = .success(try await AIClient().chat(state: state, now: now, plan: plan,
                                                            health: health, snapshot: snapshot,
                                                            history: history))
            } catch {
                result = .failure(error)
            }
            await MainActor.run { self.finish(result, dayKey: dayKey, epoch: epoch) }
        }
    }

    private func finish(_ result: Result<ChatReply, Error>, dayKey: String, epoch: Int) {
        guard epoch == generation else { return }
        busy = false
        switch result {
        case .success(let reply):
            let message = ChatMessage(role: .assistant, text: reply.text, at: model.now,
                                      question: reply.question, actions: reply.actions)
            model.updateDayChat(dayKey) { chat in
                chat.messages.append(message)
                if let priorities = reply.priorities {
                    chat.setPriorities(priorities, at: self.model.now)
                }
            }
        case .failure(let failure):
            if failure is CancellationError { return }
            error = (failure as? LocalizedError)?.errorDescription ?? failure.localizedDescription
        }
    }

    // MARK: What came out of it

    func removePriority(_ id: String) {
        model.updateDayChat(todayKey) { $0.priorities.removeAll { $0.id == id } }
    }

    func dismiss(_ action: ChatAction, in messageID: String) {
        setStatus(.dismissed, note: nil, for: action.id, in: messageID)
    }

    /// Re-checks the action against the plan as it is now, then does it
    /// through the same call the Plan view's menu would make.
    func apply(_ action: ChatAction, in messageID: String) {
        let snapshot = coachSnapshot()
        let checked = snapshot.resolve(action)
        guard checked.status == .proposed else {
            setStatus(.unavailable, note: checked.note, for: action.id, in: messageID)
            return
        }
        let done = perform(checked, snapshot: snapshot)
        if done {
            setStatus(.applied, note: nil, for: action.id, in: messageID)
        } else {
            setStatus(.unavailable, note: "Today's plan changed. It no longer fits.", for: action.id, in: messageID)
        }
    }

    private func perform(_ action: ChatAction, snapshot: ChatPlanSnapshot) -> Bool {
        func near(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 60 }
        let slots = model.todayPlan.map(BreakForecast.slots(in:)) ?? []
        func slot(_ hhmm: String?) -> PlanItem? {
            guard let date = snapshot.date(hhmm) else { return nil }
            return slots.first { near($0.start, date) }
        }
        switch action.kind {
        case .addBreak:
            guard let date = snapshot.date(action.at),
                  let time = model.addBreakTimes.first(where: { near($0, date) }) else { return false }
            model.addBreak(at: time)
        case .moveBreak:
            guard let slot = slot(action.at), let date = snapshot.date(action.to),
                  let time = model.moveTimes(for: slot).first(where: { near($0, date) }) else { return false }
            model.moveBreak(slot, to: time)
        case .skipBreak:
            guard let slot = slot(action.at), model.canSkipAhead(slot) else { return false }
            model.skipPlannedBreak(slot, reason: .busy)
        case .restoreBreak:
            guard let slot = slot(action.at), model.breakSkip(for: slot) != nil else { return false }
            model.restorePlannedBreak(slot)
        case .focus:
            guard let minutes = action.minutes else { return false }
            model.setFocus(minutes: minutes)
        case .startActivity:
            guard let id = action.exerciseID, let minutes = action.minutes else { return false }
            model.startActivity(id: id, minutes: minutes)
        }
        return true
    }

    private func setStatus(_ status: ChatActionStatus, note: String?, for actionID: String,
                           in messageID: String) {
        model.updateDayChat(todayKey) { chat in
            guard let m = chat.messages.firstIndex(where: { $0.id == messageID }),
                  let a = chat.messages[m].actions.firstIndex(where: { $0.id == actionID }) else { return }
            chat.messages[m].actions[a].status = status
            chat.messages[m].actions[a].note = note
        }
    }

    // MARK: The plan as the coach may change it

    func coachSnapshot() -> ChatPlanSnapshot {
        let key = todayKey
        let now = model.now
        let status: String
        var running = false
        if model.state.isOffDay(key) {
            status = "day off"
        } else if let day = model.today, let start = day.start {
            if let end = day.end {
                status = "ended at \(Fmt.time24.string(from: end))"
            } else {
                status = "running since \(Fmt.time24.string(from: start))"
                running = true
            }
        } else {
            status = "not started yet"
        }

        var slots: [ChatPlanSnapshot.Slot] = []
        if let plan = model.todayPlan {
            let events = model.state.breaks(on: key)
            for slot in BreakForecast.slots(in: plan) where (slot.until ?? slot.end) > now {
                let skip = model.breakSkip(for: slot)
                let taken = BreakForecast.record(for: slot, events: events) != nil
                let state: ChatPlanSnapshot.SlotState
                if taken { state = .taken }
                else if skip != nil { state = .skipped }
                else if BreakAddition.isAdded(slot) { state = .added }
                else if model.breakMove(for: slot) != nil { state = .moved }
                else { state = .planned }
                let pick = model.slotPick(slot)
                slots.append(.init(start: slot.start, state: state,
                                   likely: pick.map { "\($0.exercise.displayTitle) \($0.minutes) min" },
                                   canSkip: model.canSkipAhead(slot),
                                   canRestore: (skip?.until ?? .distantPast) > now,
                                   moveTimes: model.moveTimes(for: slot)))
            }
        }
        let activities = model.activityChoices.map {
            ChatPlanSnapshot.ActivityChoice(id: $0.id, name: $0.displayTitle,
                                            minutesLow: $0.minutesLow, minutesHigh: $0.minutesHigh)
        }
        return ChatPlanSnapshot(day: DayKey.startOfDay(now), dayStatus: status, dayRunning: running,
                                slots: slots, addTimes: model.addBreakTimes,
                                focusUntil: model.today?.focusUntil, activities: activities)
    }
}
