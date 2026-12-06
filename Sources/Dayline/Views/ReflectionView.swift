import AppKit
import DaylineCore
import SwiftUI

@MainActor
final class ReflectionUI: ObservableObject {
    static let shared = ReflectionUI()

    @Published var selection: MoodSelection?
    @Published var prompts: [String] = []
    @Published var answers: [String] = []
    @Published var addToJournal = true
    @Published var saved = false
    /// Which day the current prompts belong to.
    @Published var loadedDayKey: String?
}

struct ReflectionView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var ui = ReflectionUI.shared

    private var dayKey: String { model.reflectionDayKey }
    private var date: Date { DayKey.date(from: dayKey) ?? model.now }
    private var metrics: DayMetrics { model.metrics(for: dayKey) }
    private var day: WorkDay? { model.state.day(dayKey) }
    private var entries: [JournalEntry] { model.state.journal(on: dayKey) }
    private var breaks: [BreakEvent] { model.state.breaks(on: dayKey) }
    private var targets: DayTargets { day?.targets ?? model.settings.targets }

    private var canSave: Bool {
        guard ui.selection != nil else { return false }
        // With every prompt deleted, a mood is the whole reflection.
        if ui.prompts.isEmpty { return true }
        return ui.answers.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    header
                    if metrics.isOff {
                        NoticeCard(title: "Day off", message: "This day is marked off. A reflection still saves, and streaks stay paused.", tone: .calm)
                    }
                    summaryGrid
                    chartsRow
                    goalsAndBreaks
                    moodCard
                    promptsCard
                    if !entries.filter({ $0.kind == .reflection }).isEmpty {
                        Text("A reflection already exists for this day. Saving adds another entry.")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                    }
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.lg)
            }
            Divider().overlay(DL.line)
            footer
        }
        .background(DL.window)
        .onAppear { loadPromptsIfNeeded() }
        .onChange(of: dayKey) { _, _ in loadPromptsIfNeeded() }
    }

    /// Rebuild the draft when the target day changes, including while the
    /// window stays open or after it was reopened.
    private func loadPromptsIfNeeded() {
        guard ui.loadedDayKey != dayKey else { return }
        ui.loadedDayKey = dayKey
        ui.prompts = model.reflectionPrompts(dayKey: dayKey)
        ui.answers = Array(repeating: "", count: ui.prompts.count)
        ui.selection = nil
        ui.saved = false
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(Fmt.weekdayLong.string(from: date)), \(Fmt.dayMonthYear.string(from: date))")
                    .font(.dlTitle)
                    .tracking(-0.4)
                Text(dayKey == DayKey.make(model.now)
                     ? "Still at the desk. Two minutes to close the loop."
                     : "The day is over. What stayed with you?")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            CloseButton { close() }
        }
    }

    private var summaryGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 3), spacing: Space.xs) {
            StatCard(value: Fmt.compactDuration(metrics.movedMinutes),
                     label: "standing / walking · target \(Fmt.compactDuration(targets.standingMinutes))",
                     tint: metrics.standingGoalHit ? DL.calm : Color.textPrimary)
            StatCard(value: "\(metrics.breaksTaken)", label: "breaks · \(metrics.breaksSkipped) skipped · \(metrics.snoozes) snoozed")
            StatCard(value: "\(metrics.lunchMinutes) min", label: metrics.lunchMinutes >= targets.lunchMinutes ? "lunch away · protected" : "lunch · under target")
            StatCard(value: Fmt.compactDuration(metrics.longestSeatedMinutes), label: "longest seated stretch")
            StatCard(value: String(format: "%.1f h", metrics.meetingHours), label: "meetings · longest run \(Fmt.compactDuration(metrics.longestBackToBackMinutes))")
            StatCard(value: "\(metrics.goalsHit)/\(GoalKind.allCases.count)", label: "daily goals hit")
        }
    }

    private var chartsRow: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    SectionHeader(text: "Stress and Body Battery")
                    Spacer()
                    if let stress = metrics.stressAverage {
                        Chip(text: "stress avg \(stress)", style: stress >= model.settings.garmin.stressHigh ? .warn : .plain)
                    }
                    if let end = metrics.bodyBatteryEnd {
                        Chip(text: "battery \(end)", style: .calm)
                    }
                }
                DayCurveChart(samples: model.healthSamples(on: dayKey),
                              breaks: breaks,
                              start: day?.start ?? (DayKey.date(from: dayKey) ?? model.now).adding(minutes: 9 * 60),
                              end: day?.end ?? (DayKey.date(from: dayKey) ?? model.now).adding(minutes: 17 * 60 + 30))
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: Space.xs) {
                SectionHeader(text: "Goals")
                GoalRows(metrics: metrics, targets: targets)
                Spacer(minLength: 0)
            }
            .padding(Space.sm)
            .frame(width: 240, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        }
    }

    private var goalsAndBreaks: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                SectionHeader(text: "Breaks")
                if breaks.isEmpty {
                    Text("No breaks recorded.").font(.dlCaption).foregroundStyle(DL.muted)
                } else {
                    ForEach(breaks.filter { $0.outcome != .planned }) { brk in
                        HStack(spacing: Space.xs) {
                            Image(systemName: brk.outcome == .done ? "checkmark" : (brk.outcome == .skipped ? "arrow.right" : "zzz"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(brk.outcome == .done ? DL.calm : DL.muted)
                            Text(Fmt.time.string(from: brk.startedAt ?? brk.plannedAt))
                                .font(.dlCaption.monospacedDigit())
                                .foregroundStyle(DL.muted)
                            Text("\(brk.displayTitle) · \(brk.minutes) min")
                                .font(.dlCaption)
                            Spacer()
                            if let reason = brk.skipReason {
                                Chip(text: reason.label, style: .warn)
                            }
                            if brk.outcome == .snoozed {
                                Chip(text: "Snoozed", style: .plain)
                            }
                        }
                    }
                }
                if let reason = mostCommonSkip {
                    Text("Most common skip reason: \(reason).")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: Space.xxs) {
                SectionHeader(text: "Meetings")
                if let events = model.state.planEvents(for: dayKey), !events.isEmpty {
                    ForEach(events.filter(\.blocksTime)) { event in
                        HStack(spacing: Space.xs) {
                            Text(Fmt.time.string(from: event.start))
                                .font(.dlCaption.monospacedDigit())
                                .foregroundStyle(DL.muted)
                            Text(event.title)
                                .font(.dlCaption)
                                .lineLimit(1)
                            Spacer()
                            Text("\(event.minutes)m")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                    }
                } else {
                    Text("No calendar snapshots for this day.").font(.dlCaption).foregroundStyle(DL.muted)
                }
            }
            .padding(Space.sm)
            .frame(width: 300, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        }
    }

    private var mostCommonSkip: String? {
        let reasons = breaks.compactMap(\.skipReason)
        guard !reasons.isEmpty else { return nil }
        return reasons.max { a, b in
            reasons.filter { $0 == a }.count < reasons.filter { $0 == b }.count
        }?.label
    }

    private var moodCard: some View {
        DlCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    SectionHeader(text: "Mood and Energy")
                    Spacer()
                    Text("No default. Pick a side on both axes.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                MoodGridView(selection: $ui.selection,
                             history: model.state.checkIns,
                             previous: model.checkInReference(reflectingOn: dayKey)?.checkIn,
                             previousCaption: model.checkInReference(reflectingOn: dayKey)?.caption)
            }
        }
    }

    private var promptsCard: some View {
        DlCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    SectionHeader(text: "Guided Prompts")
                    Spacer()
                    Text("Answer what matters. One is enough.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                ForEach(Array(ui.prompts.enumerated()), id: \.offset) { index, prompt in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(prompt)
                            .font(.dlBody.weight(.semibold))
                        TextEditor(text: bindingFor(index))
                            .font(.dlBody)
                            .scrollContentBackground(.hidden)
                            .padding(Space.xs)
                            .frame(minHeight: 52, maxHeight: 110)
                            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                    }
                }
            }
        }
    }

    private func bindingFor(_ index: Int) -> Binding<String> {
        Binding(
            get: { ui.answers.indices.contains(index) ? ui.answers[index] : "" },
            set: { value in
                while ui.answers.count <= index { ui.answers.append("") }
                ui.answers[index] = value
            }
        )
    }

    private var footer: some View {
        HStack {
            if let selection = ui.selection {
                HStack(spacing: Space.xxs) {
                    QuadrantDot(quadrant: selection.quadrant)
                    Text(selection.title)
                        .lineLimit(1)
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
            } else {
                HStack(spacing: Space.xs) {
                    Circle().fill(DL.warnFill).frame(width: 7, height: 7)
                    Text("Pick a square to save. Words are optional.")
                        .font(.dlBody.weight(.semibold))
                        .foregroundStyle(DL.warn)
                }
            }
            Spacer()
            Toggle("Add prompts to journal", isOn: $ui.addToJournal)
                .toggleStyle(.checkbox)
                .font(.dlCaption)
            Button("Later") { close() }
                .buttonStyle(SecondaryButtonStyle())
            Button("Save Reflection") {
                guard let selection = ui.selection else { return }
                let promptAnswers = zip(ui.prompts, ui.answers).map { PromptAnswer(prompt: $0.0, answer: $0.1) }
                model.saveReflection(dayKey: dayKey, selection: selection,
                                     answers: promptAnswers, addToJournal: ui.addToJournal)
                ui.saved = true
                // A saved reflection is final here; reopening the window should
                // start a fresh draft instead of offering to save it twice.
                ui.loadedDayKey = nil
                close()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canSave)
        }
        .padding(.horizontal, Space.lg)
        .frame(height: 64)
        .background(DL.titlebar)
    }

    private func close() {
        NSApp.windows.first { $0.identifier?.rawValue == "dayline.reflection" }?.close()
    }
}

struct CloseButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DL.muted)
                .padding(Space.xs)
                .background(Circle().fill(DL.field))
                .overlay(Circle().strokeBorder(DL.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
        .help("Close")
    }
}
