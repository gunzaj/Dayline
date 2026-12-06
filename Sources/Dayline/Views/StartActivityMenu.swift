import DaylineCore
import SwiftUI

/// Starts any activity on demand, with the length picked up front. The same
/// menu is used on the Overview and in the menu-bar popover; the app menu
/// builds the equivalent submenus in AppKit.
struct StartActivityMenu: View {
    @EnvironmentObject private var model: AppModel

    private var blocks: [ExerciseDef] {
        model.activityChoices.filter(\.isBlock)
    }

    private var breaks: [ExerciseDef] {
        model.activityChoices.filter { !$0.isBlock }
    }

    var body: some View {
        Menu {
            exerciseItems(blocks)
            if !blocks.isEmpty, !breaks.isEmpty {
                Divider()
            }
            exerciseItems(breaks)
        } label: {
            HStack(spacing: Space.xs) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 12, weight: .semibold))
                Text("Start Activity")
                    .font(.dlBody.weight(.semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(DL.muted)
            }
            .foregroundStyle(DL.ink)
            .padding(.horizontal, Space.md)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(DL.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(DL.lineStrong, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityIdentifier("activity.startMenu")
        .accessibilityLabel("Start an activity")
        .help("Start any activity with the length you choose")
    }

    @ViewBuilder
    private func exerciseItems(_ exercises: [ExerciseDef]) -> some View {
        ForEach(exercises) { exercise in
            Menu(exercise.name) {
                ForEach(exercise.durationPresets, id: \.self) { minutes in
                    Button("\(minutes) min") {
                        model.startActivity(id: exercise.id, minutes: minutes)
                    }
                }
                Divider()
                Button("Custom Minutes…") {
                    model.openActivityPicker(exerciseID: exercise.id)
                }
            }
        }
    }
}

/// The custom-length sheet behind "Custom minutes…". Presets cover the usual
/// cases; this is for the meeting that runs longer than any of them.
@MainActor
final class ActivityStartSheetUI: ObservableObject {
    @Published var minutes: Int

    init(minutes: Int) {
        self.minutes = max(1, minutes)
    }
}

struct ActivityStartSheet: View {
    @EnvironmentObject private var model: AppModel
    var draft: ActivityStartDraft
    @StateObject private var ui: ActivityStartSheetUI

    init(draft: ActivityStartDraft) {
        self.draft = draft
        _ui = StateObject(wrappedValue: ActivityStartSheetUI(minutes: draft.minutes))
    }

    private var exercise: ExerciseDef? {
        model.activityChoices.first { $0.id == draft.exerciseID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(exercise?.name ?? "Activity")
                    .font(.dlTitle)
                    .tracking(-0.3)
                    .foregroundStyle(DL.ink)
                Text("The session starts right away and counts toward your day like any other activity.")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let presets = exercise?.durationPresets, !presets.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: Space.xs)],
                          alignment: .leading, spacing: Space.xs) {
                    ForEach(presets, id: \.self) { preset in
                        Button {
                            ui.minutes = preset
                        } label: {
                            Text("\(preset) min")
                        }
                        .buttonStyle(MinutesChipStyle(selected: ui.minutes == preset))
                    }
                }
            }

            HStack(spacing: Space.xs) {
                Text("Minutes")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                TextField("", value: $ui.minutes, format: .number)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Minutes")
                    .multilineTextAlignment(.center)
                    .font(.dlBody.monospacedDigit())
                    .frame(width: 56)
                    .padding(.vertical, Space.xxs)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(DL.line, lineWidth: 1))
                    .accessibilityLabel("Minutes")
                Stepper("", value: $ui.minutes, in: 1...600)
                    .labelsHidden()
                Spacer()
            }

            HStack(spacing: Space.xs) {
                Spacer()
                Button("Cancel") { model.activityDraft = nil }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Start \(max(1, ui.minutes)) min") {
                    model.startActivity(id: draft.exerciseID, minutes: max(1, ui.minutes))
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("activity.custom.start")
            }
        }
        .padding(Space.lg)
        .frame(width: 400)
        .background(DL.window)
        .onChange(of: ui.minutes) { _, value in
            let clamped = max(1, min(600, value))
            if clamped != value { ui.minutes = clamped }
        }
    }
}

private struct MinutesChipStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.dlBody.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? DL.accentInk : DL.ink)
            .padding(.horizontal, Space.xs)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(selected ? DL.calm : (configuration.isPressed ? DL.window : DL.panel)))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(selected ? DL.calmBorder : DL.line, lineWidth: 1))
            .contentShape(Rectangle())
    }
}
