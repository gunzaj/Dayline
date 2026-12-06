import AppKit
import DaylineCore
import SwiftUI

/// The row being composed by "Add activity". Nothing is logged until it is
/// confirmed, so a half-filled activity never lands in the day.
@MainActor
private final class ActivitiesUI: ObservableObject {
    /// Survives leaving the Activities section so a half-filled row is not lost.
    static let shared = ActivitiesUI()

    @Published var draft: ActivityDraft?
}

/// A day's logged activities, editable: change the time, the exercise, the
/// length or the outcome, remove one, or add one that was never logged.
struct ActivitiesView: View {
    @EnvironmentObject private var model: AppModel
    /// The clock publishes separately so this screen redraws every second
    /// only when it shows live time, not on the model's 10-second tick.
    @ObservedObject private var clock = AppModel.shared.clock
    @ObservedObject private var ui = ActivitiesUI.shared

    private var dayKey: String { model.activitiesDayKey }
    private var date: Date { DayKey.date(from: dayKey) ?? model.now }
    private var isToday: Bool { dayKey == model.todayKey() }

    var body: some View {
        let items = model.activities(on: dayKey)
        let metrics = model.metrics(for: dayKey)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    PageHeader(eyebrow: "Activities",
                               title: "\(Fmt.weekdayLong.string(from: date)), \(Fmt.dayMonthYear.string(from: date))",
                               subtitle: "Fix what was logged wrong, or add what was missed. Totals and goals follow.")
                    dayStepper
                }
                HStack(spacing: 12) {
                    StatCard(value: "\(metrics.breaksTaken)", label: "breaks done")
                    StatCard(value: "\(metrics.movedMinutes) min", label: "moved")
                    StatCard(value: "\(metrics.lunchMinutes) min", label: "lunch away")
                    StatCard(value: "\(metrics.goalsHit)/\(metrics.goalsTotal)", label: "goals hit")
                }
                DlCard {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Eyebrow(text: "Logged")
                            Spacer()
                            if ui.draft == nil {
                                Button {
                                    beginAdd()
                                } label: {
                                    Label("Add activity", systemImage: "plus")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                        }
                        .padding(.bottom, 6)
                        if let draft = ui.draft {
                            draftEditor(draft)
                        }
                        if items.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Nothing logged on this day.")
                                    .font(.system(size: 12)).foregroundStyle(DL.muted)
                                Text("Add an activity above and it will appear here.")
                                    .font(.system(size: 11)).foregroundStyle(DL.faint)
                            }
                            .padding(.vertical, 8)
                        } else {
                            columnTitles
                            ForEach(items) { item in
                                row(item)
                                Divider().overlay(DL.line)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: 1040, alignment: .leading)
        }
        .background(DL.window)
        .onChange(of: dayKey) { _, _ in
            // A half-filled row belongs to the day it was started on.
            ui.draft = nil
        }
    }

    private var dayStepper: some View {
        HStack(spacing: 6) {
            Button {
                shiftDay(-1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityLabel("Previous day")
            Button("Today") { model.activitiesDayKey = model.todayKey() }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(isToday)
            Button {
                shiftDay(1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(isToday)
            .accessibilityLabel("Next day")
        }
    }

    private var columnTitles: some View {
        HStack(spacing: 10) {
            Text("Start").frame(width: 74, alignment: .leading)
            Text("Activity").frame(maxWidth: .infinity, alignment: .leading)
            Text("Minutes").frame(width: 62, alignment: .leading)
            Text("Outcome").frame(width: 150, alignment: .leading)
            Color.clear.frame(width: 20, height: 1)
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(DL.muted)
        .padding(.bottom, 2)
    }

    private func row(_ item: BreakEvent) -> some View {
        let start = item.startedAt ?? item.plannedAt
        let isRunning = item.id == model.session?.eventID
        return HStack(spacing: 10) {
            TimeField(value: TimeOfDay.now(start).display) { parsed in
                // The field reports its initial text too; only a different time is an edit.
                guard parsed.display != TimeOfDay.now(start).display else { return }
                let moved = parsed.date(on: date)
                model.updateActivity(id: item.id) {
                    $0.plannedAt = moved
                    $0.startedAt = moved
                }
            }
            Menu {
                ForEach(model.loggableExercises) { exercise in
                    Button(exercise.name) {
                        model.setActivityExercise(id: item.id, exerciseID: exercise.id)
                    }
                }
            } label: {
                Text(exerciseName(item))
                    .font(.system(size: 12.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Activity")
            minutesField(Binding(
                get: { item.minutes },
                set: { value in model.updateActivity(id: item.id) { $0.minutes = max(0, min(600, value)) } }
            ))
            SegmentedPicker(options: [(BreakOutcome.done, "Done"), (BreakOutcome.skipped, "Skipped")],
                            selection: Binding(
                                get: { item.outcome },
                                set: { value in model.updateActivity(id: item.id) { $0.outcome = value } }
                            ))
                .frame(width: 150)
            Button {
                model.confirmDeleteActivity(id: item.id)
            } label: {
                Image(systemName: "trash").font(.system(size: 11))
            }
            .buttonStyle(PressableIconStyle())
            .foregroundStyle(DL.muted)
            .frame(width: 20)
            .accessibilityLabel("Delete \(item.displayTitle)")
            .help("Delete")
        }
        .padding(.vertical, 5)
        .disabled(isRunning)
        .opacity(isRunning ? 0.5 : 1)
        .help(isRunning ? "This session is still running." : "")
    }

    /// The exercise's own name where it is still known, else what was recorded.
    private func exerciseName(_ item: BreakEvent) -> String {
        if item.kind == .custom { return item.displayTitle }
        return ExerciseLibrary.find(item.exerciseID, settings: model.settings)?.name ?? item.displayTitle
    }

    private func minutesField(_ value: Binding<Int>) -> some View {
        TextField("", value: value, format: .number)
            .textFieldStyle(.plain)
            .accessibilityLabel("Minutes")
            .multilineTextAlignment(.center)
            .font(.system(size: 12.5, design: .monospaced))
            .frame(width: 62)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.field))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            .accessibilityLabel("Minutes")
    }

    /// The open draft row: choose the time, activity and length, then confirm
    /// with "Add activity" or throw it away with "Cancel".
    private func draftEditor(_ draft: ActivityDraft) -> some View {
        HStack(spacing: 10) {
            TimeField(value: draft.time.display) { parsed in
                ui.draft?.time = parsed
            }
            Menu {
                ForEach(model.loggableExercises) { exercise in
                    Button(exercise.name) {
                        ui.draft?.exerciseID = exercise.id
                        ui.draft?.minutes = exercise.minutesLow
                    }
                }
            } label: {
                Text(draftExerciseName(draft))
                    .font(.system(size: 12.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Activity")
            minutesField(Binding(
                get: { draft.minutes },
                set: { value in ui.draft?.minutes = max(0, min(600, value)) }
            ))
            Spacer(minLength: 8)
            Button("Cancel") { ui.draft = nil }
                .buttonStyle(SecondaryButtonStyle())
            Button {
                commitDraft()
            } label: {
                Label("Add activity", systemImage: "checkmark")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.field))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(DL.accentBorder, lineWidth: 1))
        .padding(.bottom, 6)
    }

    private func draftExerciseName(_ draft: ActivityDraft) -> String {
        ExerciseLibrary.find(draft.exerciseID, settings: model.settings)?.name ?? "Activity"
    }

    private func shiftDay(_ offset: Int) {
        let moved = DayKey.adding(days: offset, to: date)
        guard moved <= DayKey.startOfDay(model.now) else { return }
        model.activitiesDayKey = DayKey.make(moved)
    }

    /// Opens a draft row at the current time today, or at noon on a past day.
    private func beginAdd() {
        guard let exercise = model.loggableExercises.first(where: { $0.kind != .lunch })
                ?? model.loggableExercises.first else { return }
        let start = isToday ? model.now : TimeOfDay(hour: 12).date(on: date)
        ui.draft = ActivityDraft(time: TimeOfDay.now(start),
                                 exerciseID: exercise.id,
                                 minutes: exercise.minutesLow)
    }

    /// Logs the draft and closes it. Only this confirmation writes the activity.
    private func commitDraft() {
        guard let draft = ui.draft else { return }
        model.addActivity(dayKey: dayKey, exerciseID: draft.exerciseID,
                          start: draft.time.date(on: date), minutes: draft.minutes)
        ui.draft = nil
    }
}

private struct ActivityDraft {
    var time: TimeOfDay
    var exerciseID: String
    var minutes: Int
}
