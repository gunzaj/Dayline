import DaylineCore
import SwiftUI

// MARK: - Activity targets

extension SettingsView {
    /// One row per activity the user can do. A row without a target offers to
    /// set one; a row with a target edits it in place.
    var activityTargetsCard: some View {
        let options = ActivityTargets.options(settings: model.settings)
        return Section {
            if options.isEmpty {
                caption("Nothing to set a target for. Tick some equipment or exercises first.")
            }
            ForEach(options) { option in
                activityTargetRow(option)
            }
        } header: {
            Text("Activity Targets")
        } footer: {
            Text("\(model.settings.activityTargets.isEmpty ? "None set" : Fmt.count(model.settings.activityTargets.count, "target")). Say how much of each activity you want. Whatever is behind is suggested first; without a target, every exercise takes turns. Breathing and lunch keep the daily targets above.")
        }
    }

    private func activityTargetRow(_ option: ActivityOption) -> some View {
        let target = model.settings.activityTarget(for: option.key)
        return HStack(spacing: Space.xs) {
            Image(systemName: option.symbol)
                .font(.system(size: 12))
                .foregroundStyle(target == nil ? DL.muted : DL.accent)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(option.title)
            if !option.isAvailable {
                Chip(text: "Switched off", style: .plain)
            }
            Spacer()
            if let target {
                numberField(Binding(
                    get: { target.amount },
                    set: { value in updateTarget(option.key) { $0.amount = value } }
                ), width: 46)
                .accessibilityLabel("\(option.title) target amount")
                Picker("Unit", selection: Binding(
                    get: { target.unit },
                    set: { value in
                        updateTarget(option.key) { target in
                            guard target.unit != value else { return }
                            target.unit = value
                            target.amount = value == .minutes
                                ? max(5, option.blockMinutes) * (target.period == .week ? 3 : 1)
                                : (target.period == .week ? 3 : 1)
                        }
                    }
                )) {
                    ForEach(TargetUnit.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("\(option.title) target unit")
                Picker("Period", selection: Binding(
                    get: { target.period },
                    set: { value in updateTarget(option.key) { $0.period = value } }
                )) {
                    ForEach(TargetPeriod.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("\(option.title) target period")
                removeButton("Remove the \(option.title) Target") {
                    model.updateSettings { $0.removeActivityTarget(option.key) }
                }
            } else {
                Button("Set Target") {
                    model.updateSettings { $0.setActivityTarget(option.suggestedTarget) }
                }
                .buttonStyle(LinkButtonStyle())
                .fixedSize()
                .accessibilityLabel("Set a target for \(option.title)")
            }
        }
    }

    private func updateTarget(_ key: String, _ change: (inout ActivityTarget) -> Void) {
        model.updateSettings { settings in
            guard var target = settings.activityTarget(for: key) else { return }
            change(&target)
            settings.setActivityTarget(target)
        }
    }
}
