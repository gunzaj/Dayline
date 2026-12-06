import AppKit
import DaylineCore
import SwiftUI

// MARK: - Equipment tab

extension SettingsView {
    // MARK: - Equipment

    var equipmentTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionHeader(text: "At Your Desk")
                    if model.settings.equipment.isEmpty && model.settings.customEquipment.isEmpty {
                        Text("No equipment. Bodyweight breaks and breathing are still suggested.")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                    }
                    ForEach(model.settings.equipment) { item in
                        builtInEquipmentRow(item)
                    }
                    ForEach(model.settings.customEquipment) { item in
                        customEquipmentRow(item)
                    }
                }
            }
            DlCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    SectionHeader(text: "Add Equipment")
                    if !model.settings.missingBuiltInEquipment.isEmpty {
                        HStack(spacing: Space.xs) {
                            ForEach(model.settings.missingBuiltInEquipment) { kind in
                                Button {
                                    model.updateSettings { $0.addEquipment(kind) }
                                } label: {
                                    Label(kind.title, systemImage: "plus")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                            Spacer()
                        }
                    }
                    Text("Something else? Give it a name and a session length. It gets a timed activity of its own.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Space.xs) {
                        TextField("Name, for example Pull-up bar", text: $ui.newEquipmentName)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                            .frame(width: 230)
                            .onSubmit { addNewEquipment() }
                        numberField($ui.newEquipmentMinutes, width: 46)
                        Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        Toggle("Counts as movement", isOn: $ui.newEquipmentStanding)
                            .toggleStyle(.checkbox)
                            .font(.dlCaption)
                        Spacer()
                        Button("Add") { addNewEquipment() }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(ui.newEquipmentName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            NoticeCard(title: "Why this matters",
                       message: "Switching off or removing a piece of equipment takes every exercise that needs it out of the picker. Activities you already logged stay in your history. Bodyweight breaks and breathing stay available.")
        }
    }

    func addNewEquipment() {
        model.addCustomEquipment(name: ui.newEquipmentName,
                                 minutes: max(1, min(240, ui.newEquipmentMinutes)),
                                 countsAsStanding: ui.newEquipmentStanding)
        ui.newEquipmentName = ""
        ui.newEquipmentMinutes = 10
        ui.newEquipmentStanding = false
    }

    func removeButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "trash").font(.system(size: 11))
        }
        .buttonStyle(PressableIconStyle())
        .foregroundStyle(DL.muted)
        .accessibilityLabel(label)
        .help(label)
    }

    func builtInEquipmentRow(_ item: Equipment) -> some View {
        let kind = item.id
        return HStack(alignment: .top, spacing: Space.xs) {
            Toggle(kind.title, isOn: Binding(
                get: { model.settings.isEquipmentEnabled(kind) },
                set: { value in model.updateSettings { $0.setEquipment(kind, enabled: value) } }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
            .tint(DL.calm)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.dlBody.weight(.semibold))
                Text(kind.defaultNote)
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            if item.enabled {
                CategoryPill(title: kind.breakKind.shortTitle)
            } else {
                Chip(text: "Off", style: .plain)
            }
            removeButton("Remove \(kind.title)") {
                model.updateSettings { $0.removeEquipment(kind) }
            }
        }
        .padding(.vertical, Space.xxs)
    }

    func customEquipmentRow(_ item: CustomEquipment) -> some View {
        let expanded = ui.expandedEquipmentID == item.id
        return VStack(alignment: .leading, spacing: 0) {
            customEquipmentHeader(item, expanded: expanded)
            if expanded {
                customEquipmentDetails(item)
                    .padding(.top, Space.xxs)
                    .padding(.bottom, Space.xxs)
            }
        }
    }

    /// Intensity and steps for an activity the user added. Steps turn a short
    /// activity into cards; a strong one is held back on a low-energy day.
    private func customEquipmentDetails(_ item: CustomEquipment) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Text("Intensity")
                    .font(.dlCaption.weight(.semibold))
                    .foregroundStyle(DL.muted)
                    .frame(width: 60, alignment: .leading)
                SegmentedPicker(options: [(1, "Light"), (2, "Moderate"), (3, "Strong")],
                                selection: Binding(
                                    get: { item.intensity },
                                    set: { value in
                                        model.updateCustomEquipment(id: item.id) { $0.intensity = value }
                                    }))
                    .frame(width: 250)
                Spacer()
            }
            HStack(alignment: .top, spacing: Space.xs) {
                Text("Steps")
                    .font(.dlCaption.weight(.semibold))
                    .foregroundStyle(DL.muted)
                    .frame(width: 60, alignment: .leading)
                    .padding(.top, Space.xxs)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    TextEditor(text: Binding(
                        get: { ui.equipmentStepsDraft },
                        set: { value in
                            ui.equipmentStepsDraft = value
                            model.updateCustomEquipment(id: item.id) {
                                $0.steps = CustomEquipment.steps(fromText: value)
                            }
                        }))
                        .font(.dlBody)
                        .scrollContentBackground(.hidden)
                        .padding(Space.xxs)
                        .frame(height: 84)
                        .background(RoundedRectangle(cornerRadius: Radius.inner(outer: Radius.card, padding: Space.md), style: .continuous).fill(DL.panel))
                        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .strokeBorder(DL.line, lineWidth: 1))
                        .accessibilityLabel("Steps for \(item.name), one per line")
                    Text(item.minutes >= CustomEquipment.blockMinutes
                         ? "One step per line. From \(CustomEquipment.blockMinutes) minutes on, the session stays a countdown and lists the steps beside it."
                         : "One step per line. The session shows them as cards and moves you on.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func customEquipmentHeader(_ item: CustomEquipment, expanded: Bool) -> some View {
        HStack(alignment: .center, spacing: Space.xs) {
            Toggle(item.name, isOn: Binding(
                get: { item.enabled },
                set: { value in model.updateCustomEquipment(id: item.id) { $0.enabled = value } }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
            .tint(DL.calm)
            TextField("Name", text: Binding(
                get: { item.name },
                set: { value in model.updateCustomEquipment(id: item.id) { $0.name = value } }
            ))
            .textFieldStyle(.plain)
            .font(.dlBody.weight(.semibold))
            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            .frame(width: 200)
            numberField(Binding(
                get: { item.minutes },
                set: { value in model.updateCustomEquipment(id: item.id) { $0.minutes = value } }
            ), width: 46)
            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
            Toggle("Counts as movement", isOn: Binding(
                get: { item.countsAsStanding },
                set: { value in model.updateCustomEquipment(id: item.id) { $0.countsAsStanding = value } }
            ))
            .toggleStyle(.checkbox)
            .font(.dlCaption)
            Spacer()
            if !item.enabled {
                Chip(text: "Off", style: .plain)
            }
            Button(expanded ? "Done" : (item.steps.isEmpty ? "Steps" : Fmt.count(item.steps.count, "step"))) {
                ui.equipmentStepsDraft = item.stepsText
                ui.expandedEquipmentID = expanded ? nil : item.id
            }
            .buttonStyle(LinkButtonStyle())
            .fixedSize()
            .accessibilityLabel(expanded ? "Close the details for \(item.name)"
                                : "Edit steps and intensity for \(item.name)")
            removeButton("Remove \(item.name)") {
                model.removeCustomEquipment(id: item.id)
            }
        }
        .padding(.vertical, Space.xxs)
    }
}
