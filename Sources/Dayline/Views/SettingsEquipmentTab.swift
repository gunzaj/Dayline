import AppKit
import DaylineCore
import SwiftUI

// MARK: - Equipment tab

extension SettingsView {
    /// The switch turns the whole built-in list on or off; each item in the
    /// list is a checkbox. Switching off dims the list and keeps its ticks.
    @ViewBuilder
    var equipmentTab: some View {
        Section {
            FormSwitch(title: "Use built-in equipment",
                       subtitle: "Dayline suggests exercises for the equipment you own. Off, it keeps to bodyweight breaks, breathing and equipment you added yourself.",
                       isOn: Binding(
                        get: { model.usesBuiltInEquipment },
                        set: { model.setUsesBuiltInEquipment($0) }
                       ))
        }
        equipmentListSection
        if let item = selectedCustomEquipment {
            customEquipmentDetails(item)
        }
    }

    private var selectedCustomEquipment: CustomEquipment? {
        model.settings.customEquipment.first { $0.id == ui.selectedEquipmentID }
    }

    private var equipmentListSection: some View {
        Section {
            if model.settings.equipment.isEmpty && model.settings.customEquipment.isEmpty {
                caption("No equipment. Bodyweight breaks and breathing are still suggested.")
            }
            ForEach(model.settings.equipment) { item in
                builtInEquipmentRow(item)
            }
            ForEach(model.settings.customEquipment) { item in
                customEquipmentRow(item)
            }
            addEquipmentControl
        } header: {
            Text("Your Equipment")
        } footer: {
            Text("Unticking or removing a piece of equipment takes every exercise that needs it out of the picker. Activities you already logged stay in your history. Bodyweight breaks and breathing stay available.")
        }
    }

    /// With every built-in piece already in the list, a menu would hold one
    /// item, so Add Equipment… goes straight to equipment of your own. Once a
    /// built-in piece has been removed, the menu offers it back first.
    @ViewBuilder
    private var addEquipmentControl: some View {
        let missing = model.settings.missingBuiltInEquipment
        HStack(spacing: Space.xs) {
            if missing.isEmpty {
                Button("Add Equipment…") { addNewEquipment() }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Add something of your own and set up its activity")
            } else {
                Menu("Add Equipment") {
                    Section("Built-in") {
                        ForEach(missing) { kind in
                            Button(kind.title) {
                                model.updateSettings { $0.addEquipment(kind) }
                            }
                            .disabled(!model.usesBuiltInEquipment)
                        }
                    }
                    Divider()
                    Button("Your Own Equipment…") { addNewEquipment() }
                }
                .fixedSize()
            }
            Spacer()
        }
    }

    /// Something of the user's own: it gets a timed activity, and the new
    /// row's name field takes the cursor so it can be named straight away.
    func addNewEquipment() {
        let before = Set(model.settings.customEquipment.map(\.id))
        model.addCustomEquipment(name: "New Equipment", minutes: 10, countsAsStanding: false)
        if let added = model.settings.customEquipment.first(where: { !before.contains($0.id) }) {
            // The row has to exist before its name field can take focus.
            DispatchQueue.main.async { focusedEquipmentID = added.id }
        }
    }

    func removeCustomEquipment(_ item: CustomEquipment) {
        if ui.selectedEquipmentID == item.id { ui.selectedEquipmentID = nil }
        model.removeCustomEquipment(id: item.id)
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

    /// "30 min" or "5–10 min": the lengths of the exercises this needs.
    private func builtInLength(_ kind: EquipmentKind) -> String {
        let exercises = ExerciseLibrary.everything(settings: model.settings)
            .filter { $0.equipment == kind }
            .map { model.settings.resolved($0) }
        guard let low = exercises.map(\.minutesLow).min(),
              let high = exercises.map(\.minutesHigh).max() else { return "" }
        return low == high ? "\(low) min" : "\(low)–\(high) min"
    }

    func builtInEquipmentRow(_ item: Equipment) -> some View {
        let kind = item.id
        let inUse = model.usesBuiltInEquipment
        // While the switch is off the list shows the ticks it will come back
        // with.
        let ticked = inUse ? item.enabled : model.parkedEquipment.contains(kind)
        let remove = { model.updateSettings { $0.removeEquipment(kind) } }
        return HStack(spacing: Space.xs) {
            Toggle(isOn: Binding(
                get: { ticked },
                set: { value in model.updateSettings { $0.setEquipment(kind, enabled: value) } }
            )) {
                Text(kind.title)
                Text(kind.defaultNote)
            }
            .toggleStyle(.checkbox)
            .disabled(!inUse)
            Spacer(minLength: Space.xs)
            Text(builtInLength(kind))
                .font(.dlCaption.monospacedDigit())
                .foregroundStyle(DL.muted)
                .help("Set the length of each exercise in Breaks")
                .disabled(!inUse)
            // Removing works with the switch off too: the row is dimmed, not
            // locked. Add Equipment brings a removed piece back.
            removeButton("Remove \(kind.title)", action: remove)
        }
        .padding(.vertical, Space.xxs)
        .contextMenu { Button("Remove \(kind.title)", action: remove) }
    }

    /// The usual session lengths, plus whatever this item is set to.
    private func lengthChoices(including current: Int) -> [Int] {
        Array(Set([5, 10, 15, 20, 30, 45, 60, 90, current])).sorted()
    }

    /// Equipment of your own: its name is edited right in the row, and
    /// Details opens the length, intensity and steps below the list.
    func customEquipmentRow(_ item: CustomEquipment) -> some View {
        let title = item.name.isEmpty ? "Unnamed" : item.name
        let open = ui.selectedEquipmentID == item.id
        let toggleDetails = {
            if open {
                ui.selectedEquipmentID = nil
            } else {
                ui.equipmentStepsDraft = item.stepsText
                ui.selectedEquipmentID = item.id
            }
        }
        return HStack(spacing: Space.xs) {
            Toggle("Use \(title)", isOn: Binding(
                get: { item.enabled },
                set: { value in model.updateCustomEquipment(id: item.id) { $0.enabled = value } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: Binding(
                    get: { item.name },
                    set: { value in model.updateCustomEquipment(id: item.id) { $0.name = value } }
                ), prompt: Text("Name"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .focused($focusedEquipmentID, equals: item.id)
                .frame(maxWidth: 220)
                .accessibilityLabel("Name of your equipment")
                Text(item.countsAsStanding ? "Your equipment, counts as movement" : "Your equipment")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            Spacer(minLength: Space.xs)
            Picker("Length of \(title)", selection: Binding(
                get: { item.minutes },
                set: { value in model.updateCustomEquipment(id: item.id) { $0.minutes = value } }
            )) {
                ForEach(lengthChoices(including: item.minutes), id: \.self) { minutes in
                    Text("\(minutes) min").tag(minutes)
                }
            }
            .labelsHidden()
            .fixedSize()
            Button(open ? "Hide Details" : "Details…", action: toggleDetails)
                .help(open ? "Hide the length, intensity and steps" : "Set the length, intensity and steps")
            removeButton("Remove \(title)") { removeCustomEquipment(item) }
        }
        .padding(.vertical, Space.xxs)
        .contextMenu { Button("Remove \(title)") { removeCustomEquipment(item) } }
    }

    /// Length, intensity and steps for the item whose details are open. Steps
    /// turn a short activity into cards; a strong one is held back on a
    /// low-energy day.
    private func customEquipmentDetails(_ item: CustomEquipment) -> some View {
        Section("\(item.name.isEmpty ? "Unnamed" : item.name): Details") {
            FormRow("Length", subtitle: "One session, from 1 to 240 minutes.") {
                HStack(spacing: Space.xs) {
                    numberField(Binding(
                        get: { item.minutes },
                        set: { value in model.updateCustomEquipment(id: item.id) { $0.minutes = value } }
                    ))
                    .accessibilityLabel("Length of \(item.name) in minutes")
                    unitLabel("min")
                }
            }
            FormCheckbox(title: "Counts as movement",
                         subtitle: "A session counts in full toward the standing and walking goal.",
                         isOn: Binding(
                            get: { item.countsAsStanding },
                            set: { value in model.updateCustomEquipment(id: item.id) { $0.countsAsStanding = value } }
                         ))
            Picker(selection: Binding(
                get: { item.intensity },
                set: { value in model.updateCustomEquipment(id: item.id) { $0.intensity = value } }
            )) {
                Text("Light").tag(1)
                Text("Moderate").tag(2)
                Text("Strong").tag(3)
            } label: {
                Text("Intensity")
                Text("A strong activity is held back on a low-energy day.")
            }
            .pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Steps")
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
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(DL.line, lineWidth: 1))
                    .accessibilityLabel("Steps for \(item.name), one per line")
                caption(item.minutes >= CustomEquipment.blockMinutes
                        ? "One step per line. From \(CustomEquipment.blockMinutes) minutes on, the session stays a countdown and lists the steps beside it."
                        : "One step per line. The session shows them as cards and moves you on.")
            }
        }
    }
}
