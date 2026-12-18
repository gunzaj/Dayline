import AppKit
import DaylineCore
import SwiftUI

/// Talk to the AI provider about today. It sees the day as Dayline does,
/// keeps what matters, asks back, and offers plan changes that need a tap.
struct CoachView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var coach = CoachController.shared

    private var chat: DayChat { coach.chat }
    private var messages: [ChatMessage] { chat.visibleMessages }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.md) {
                        PageHeader(title: "Coach",
                                   subtitle: "Tell Dayline what matters today. It sees your plan, breaks, health and check-ins, asks when something is unclear, and changes today's plan only when you tap Apply.")
                        if !chat.priorities.isEmpty { prioritiesCard }
                        if !coach.isConfigured {
                            setupCard
                        } else if messages.isEmpty && !coach.busy && coach.error == nil {
                            DlCard {
                                VStack(spacing: 0) {
                                    EmptyStateView(symbol: "bubble.left.and.text.bubble.right",
                                                   title: "Shape Today",
                                                   message: "The coach looks at your day and asks what matters most.",
                                                   actionTitle: coach.isBlockedByDemo ? nil : "Start",
                                                   action: { coach.opened() }, compact: true)
                                    if coach.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        starters.padding(.bottom, Space.md)
                                    }
                                }
                            }
                        }
                        ForEach(messages) { message in
                            MessageRow(message: message,
                                       showChoices: message.id == coach.openQuestionMessageID && !coach.busy)
                        }
                        if coach.busy { thinking }
                        if let error = coach.error { errorRow(error) }
                        Color.clear.frame(height: 1).id(Self.bottomID)
                    }
                    .padding(Space.lg)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onAppear {
                    coach.opened()
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
                .onChange(of: messages.count) {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                }
                .onChange(of: coach.busy) {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                }
            }
            Divider().overlay(DL.line)
            composer
        }
        .background(DL.window)
        .onChange(of: model.settings.ai) { coach.refreshConfiguration() }
        // A key added in Settings lands in the Keychain, not the settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            coach.refreshConfiguration()
        }
    }

    private static let bottomID = "coach-bottom"

    // MARK: Pieces

    private var prioritiesCard: some View {
        DlCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    SectionHeader(text: "What Matters Today")
                    Spacer()
                    Text("The break planner reads this too")
                        .font(.dlCaption)
                        .foregroundStyle(DL.faint)
                }
                ForEach(chat.priorities) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Image(systemName: "smallcircle.filled.circle")
                            .font(.system(size: 8))
                            .foregroundStyle(DL.accentText)
                        Text(item.text)
                            .font(.dlBody)
                            .foregroundStyle(DL.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Space.xs)
                        Button {
                            coach.removePriority(item.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DL.faint)
                        }
                        .buttonStyle(PressableIconStyle())
                        .help("Remove")
                        .accessibilityLabel("Remove \(item.text)")
                    }
                }
            }
        }
    }

    private var setupCard: some View {
        DlCard {
            EmptyStateView(symbol: "sparkles",
                           title: "Connect an AI Provider",
                           message: "The coach uses the provider set up in Settings → AI: Anthropic, OpenAI or your own endpoint.",
                           actionTitle: "Open AI Settings",
                           action: { model.openSettings(tab: .ai) },
                           compact: true)
        }
    }

    /// Three ways to open the conversation with one tap. Each is sent as if
    /// typed. Hidden while a draft is being written, so a tap never replaces
    /// it; off with sample data, as the coach is.
    private static let starterPrompts = ["Lighter afternoon", "Protect deep work", "Low energy today"]

    private var starters: some View {
        HStack(spacing: Space.xs) {
            ForEach(Self.starterPrompts, id: \.self) { prompt in
                CoachChip(text: prompt) {
                    coach.draft = prompt
                    coach.send()
                }
                .disabled(coach.isBlockedByDemo)
                .help(coach.isBlockedByDemo ? "Sample data is on. The coach only talks about your own days."
                      : "Send this to the coach")
            }
        }
    }

    private var thinking: some View {
        HStack(spacing: Space.xs) {
            CoachBadge(thinking: true)
            Text("Thinking…")
                .font(.dlBody)
                .foregroundStyle(DL.muted)
        }
        .padding(.vertical, Space.xxs)
    }

    private func errorRow(_ error: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(DL.critText)
            Text(error)
                .font(.dlBody)
                .foregroundStyle(DL.critText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.xs)
            if chat.messages.last?.role == .user {
                Button("Try Again") { coach.retry() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .bottom, spacing: Space.xs) {
                TextField(placeholder, text: $coach.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.dlBody)
                    .lineLimit(1...6)
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, Space.xs)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(DL.line, lineWidth: 1))
                    .onSubmit { coach.send() }
                    .disabled(!coach.isConfigured)
                Button("Send") { coach.send() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSend)
            }
            HStack(spacing: Space.xs) {
                // Two lines at most. Unbounded wrapping made this line the
                // page's minimum height, 1,325 pt at its narrowest, and the
                // hosting view pinned the window to it.
                Text(privacyLine)
                    .font(.dlCaption)
                    .foregroundStyle(DL.faint)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .help(privacyLine)
                Button("AI Settings") { model.openSettings(tab: .ai) }
                    .buttonStyle(LinkButtonStyle())
                    .font(.dlCaption)
                Spacer()
                if !chat.messages.isEmpty {
                    Button("Clear Conversation") { coach.clearConversation() }
                        .buttonStyle(LinkButtonStyle())
                        .font(.dlCaption)
                        .help("Start over. What matters today stays.")
                }
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .frame(maxWidth: 760 + 2 * Space.lg)
        .frame(maxWidth: .infinity)
        .background(DL.window)
    }

    private var placeholder: String {
        messages.isEmpty ? "What matters to you today?" : "Reply, or tell the coach how you want today to go"
    }

    private var canSend: Bool {
        coach.isConfigured && !coach.busy
            && !coach.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var privacyLine: String {
        let ai = model.settings.ai
        var shared = "Sends today's plan, health and check-ins and the last 7 days to \(coach.providerName)."
        switch (ai.shareJournalText, ai.shareCalendarTitles) {
        case (true, true): shared += " Journal text and meeting titles too."
        case (true, false): shared += " Journal text too, not meeting titles."
        case (false, true): shared += " Meeting titles too, not journal text."
        case (false, false): shared += " Not journal text or meeting titles."
        }
        return shared
    }
}

// MARK: - A message

private struct MessageRow: View {
    var message: ChatMessage
    var showChoices: Bool
    @ObservedObject private var coach = CoachController.shared

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 80)
                Text(message.text)
                    .font(.dlBody)
                    .foregroundStyle(DL.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, Space.xs)
                    .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.accentSoft))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(DL.accentBorder, lineWidth: 1))
            }
        } else {
            HStack(alignment: .top, spacing: Space.xs) {
                CoachBadge()
                VStack(alignment: .leading, spacing: Space.sm) {
                    if !message.text.isEmpty {
                        Text(inlineMarkdown: message.text)
                            .font(.dlBody)
                            .foregroundStyle(DL.ink)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let question = message.question { questionView(question) }
                    if !message.actions.isEmpty {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(message.actions) { action in
                                ActionRow(action: action, messageID: message.id)
                            }
                        }
                    }
                }
                .padding(Space.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .daylineCard()
                Spacer(minLength: 80)
            }
        }
    }

    private func questionView(_ question: ChatQuestion) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(question.text)
                .font(.dlBody.weight(.semibold))
                .foregroundStyle(DL.ink)
                .fixedSize(horizontal: false, vertical: true)
            if showChoices, !question.choices.isEmpty {
                FlowLayout(spacing: Space.xs) {
                    ForEach(question.choices, id: \.self) { choice in
                        CoachChip(text: choice) { coach.answer(choice) }
                    }
                }
            }
        }
    }
}

/// The coach's mark beside each of its turns, so its words never read as
/// mine. While it is thinking, the sparkles pulse, as they do for an insight.
private struct CoachBadge: View {
    var thinking = false

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(DL.accentText)
            .symbolPulse(while: thinking)
            .frame(width: 24, height: 24)
            .background(Circle().fill(DL.accentSoft))
            .overlay(Circle().strokeBorder(DL.accentBorder, lineWidth: 1))
            .accessibilityLabel("Coach")
    }
}

/// A short answer or starter to tap instead of typing.
private struct CoachChip: View {
    var text: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.dlBody)
                .foregroundStyle(DL.accentText)
                .padding(.horizontal, Space.sm)
                .padding(.vertical, Space.xxs + 2)
                .background(Capsule().fill(DL.accentSoft))
                .overlay(Capsule().strokeBorder(DL.accentBorder, lineWidth: 1))
        }
        .buttonStyle(PressableIconStyle())
    }
}

private struct ActionRow: View {
    var action: ChatAction
    var messageID: String
    @ObservedObject private var coach = CoachController.shared

    var body: some View {
        HStack(alignment: .center, spacing: Space.xs) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(action.status == .proposed ? DL.accentText : DL.faint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(action.label)
                    .font(.dlBody.weight(.semibold))
                    .foregroundStyle(action.status == .proposed ? DL.ink : DL.muted)
                if let note = action.note {
                    Text(note)
                        .font(.dlCaption)
                        .foregroundStyle(DL.faint)
                }
            }
            Spacer(minLength: Space.xs)
            switch action.status {
            case .proposed:
                Button("Not Now") { coach.dismiss(action, in: messageID) }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Apply") { coach.apply(action, in: messageID) }
                    .buttonStyle(PrimaryButtonStyle())
            case .applied:
                Chip(text: "Applied", style: .calm, symbol: "checkmark")
            case .dismissed:
                Chip(text: "Not now", style: .plain)
            case .unavailable:
                Chip(text: "Can't apply", style: .warn)
            }
        }
        .padding(Space.xs)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.window))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .strokeBorder(DL.line, lineWidth: 1))
    }

    private var symbol: String {
        switch action.kind {
        case .addBreak: return "plus.circle"
        case .moveBreak: return "arrow.left.arrow.right"
        case .skipBreak: return "forward.end"
        case .restoreBreak: return "arrow.uturn.backward"
        case .focus: return "moon"
        case .startActivity: return "figure.walk"
        }
    }
}
