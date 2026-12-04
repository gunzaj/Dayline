import DaylineCore
import SwiftUI

// MARK: - Activity targets

extension SettingsView {
    /// One row per activity the user can do. A row without a target offers to
    /// set one; a row with a target edits it in place.
    var activityTargetsCard: some View {
        let options = ActivityTargets.options(settings: model.settings)
        return DlCard {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Eyebrow(text: "Activity targets")
                    Spacer()
                    Text(model.settings.activityTargets.isEmpty
                         ? "None set"
                         : Fmt.count(model.settings.activityTargets.count, "target"))
                        .font(.system(size: 10.5)).foregroundStyle(DL.muted)
                }
                Text("Say how much of each activity you want. Whatever is behind is suggested first; without a target, every exercise takes turns.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
                if options.isEmpty {
                    Text("Nothing to set a target for. Switch on some equipment or exercises first.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                }
                ForEach(options) { option in
                    activityTargetRow(option)
                }
                Text("Breathing and lunch keep the daily targets above.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DL.muted)
                    .padding(.top, 4)
            }
        }
    }

    private func activityTargetRow(_ option: ActivityOption) -> some View {
        let target = model.settings.activityTarget(for: option.key)
        return HStack(spacing: 8) {
            Image(systemName: option.symbol)
                .font(.system(size: 12))
                .foregroundStyle(target == nil ? DL.muted : DL.accent)
                .frame(width: 18)
            Text(option.title)
                .font(.system(size: 12.5, weight: target == nil ? .regular : .medium))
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
                removeButton("Remove the \(option.title) target") {
                    model.updateSettings { $0.removeActivityTarget(option.key) }
                }
            } else {
                Button("Set target") {
                    model.updateSettings { $0.setActivityTarget(option.suggestedTarget) }
                }
                .buttonStyle(LinkButtonStyle())
                .fixedSize()
                .accessibilityLabel("Set a target for \(option.title)")
            }
        }
        .padding(.vertical, 3)
    }

    private func updateTarget(_ key: String, _ change: (inout ActivityTarget) -> Void) {
        model.updateSettings { settings in
            guard var target = settings.activityTarget(for: key) else { return }
            change(&target)
            settings.setActivityTarget(target)
        }
    }
}
