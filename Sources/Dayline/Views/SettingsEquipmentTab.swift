import AppKit
import DaylineCore
import SwiftUI

// MARK: - Equipment tab

extension SettingsView {
    /// What I own. Every piece is the same kind of thing: a name and a tick.
    @ViewBuilder
    var equipmentTab: some View {
        equipmentListSection
        proposalSection
    }

    /// What the model proposed for one piece of equipment. Nothing is added
    /// until I accept it, and every field can be edited afterwards.
    @ViewBuilder
    private var proposalSection: some View {
        if let equipmentID = model.proposalEquipmentID {
            let name = model.settings.equipmentName(for: Activity(id: "", name: "", equipment: equipmentID)) ?? "it"
            Section {
                if model.proposalBusy {
                    HStack(spacing: Space.xs) {
                        ProgressView().controlSize(.small)
                        Text("Asking how \(name) could be used…").foregroundStyle(DL.muted)
                    }
                }
                if let error = model.proposalError {
                    caption(error, color: DL.critText)
                }
                ForEach(model.activityProposals) { proposal in
                    HStack(alignment: .top, spacing: Space.xs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(proposal.activity.name).font(.dlBody.weight(.semibold))
                            Text("\(proposal.placement) · \(proposal.activity.optionSentence)")
                                .font(.dlCaption).foregroundStyle(DL.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            if !proposal.why.isEmpty {
                                Text(proposal.why).font(.dlCaption).foregroundStyle(DL.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: Space.xs)
                        Button("Add") { model.acceptProposals([proposal.id]) }
                    }
                    .padding(.vertical, Space.xxs)
                }
                HStack(spacing: Space.xs) {
                    if model.activityProposals.count > 1 {
                        Button("Add All") { model.acceptProposals() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    Button(model.activityProposals.isEmpty ? "Close" : "Dismiss") { model.dismissProposals() }
                    Spacer()
                }
            } header: {
                Text("Suggested for \(name)")
            } footer: {
                Text("Proposed by the model you set up under AI, from the equipment's name and the names of your activities. Nothing is added until you say so, and everything can be changed under Activities.")
            }
        }
    }

    /// Activities… for equipment that has some; Suggest and Add for one that
    /// has none yet.
    @ViewBuilder
    private func pairingButtons(equipmentID: String, name: String) -> some View {
        let used = model.settings.activities.contains { $0.equipment == equipmentID }
        Button(model.proposalBusy && model.proposalEquipmentID == equipmentID ? "Asking…" : "Suggest Activities") {
            model.suggestActivities(equipmentID: equipmentID, name: name)
        }
        .disabled(model.proposalBusy)
        .help("Ask the model how \(name) could be used. You choose what to add.")
        if used {
            Button("Activities…") { showActivities(for: equipmentID) }
                .help("Set one session, how often and when for \(name)")
        } else {
            Button("Add Activity…") {
                if let id = model.addOwnActivity(forEquipment: equipmentID, name: name) {
                    ui.activityStepsDraft = ""
                    ui.selectedActivityID = id
                    model.settingsTab = .activities
                }
            }
            .help("Set up an activity for \(name) by hand")
        }
    }

    /// The activities a piece of equipment is linked to, by name.
    private func activityNames(for equipment: String) -> String {
        let names = model.settings.activities.filter { $0.equipment == equipment }.map(\.name)
        return names.isEmpty ? "No activity uses it yet" : "For " + Fmt.list(names)
    }

    /// Opens Settings › Activities on the first activity that uses this.
    private func showActivities(for equipment: String) {
        let first = model.settings.activities.first { $0.equipment == equipment }
        ui.activityStepsDraft = first?.steps.joined(separator: "\n") ?? ""
        ui.selectedActivityID = first?.id
        model.settingsTab = .activities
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
            Text("What you own. Add anything by name; Suggest Activities proposes how to use it. Unticking a piece of equipment hides its activities from the menu and the forecast, and keeps what you set for them and their history.")
        }
    }

    private var addEquipmentControl: some View {
        HStack(spacing: Space.xs) {
            Button("Add Equipment…") { addNewEquipment() }
                .buttonStyle(SecondaryButtonStyle())
                .help("Add anything you own, by name")
            Spacer()
        }
    }

    /// The new row's name field takes the cursor so it can be named straight
    /// away. What it is used for comes after.
    func addNewEquipment() {
        if let added = model.addCustomEquipment(name: "New Equipment") {
            // The row has to exist before its name field can take focus.
            DispatchQueue.main.async { focusedEquipmentID = added }
        }
    }

    func removeCustomEquipment(_ item: CustomEquipment) {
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

    /// Built-in equipment, edited like your own: its name in the row, and
    /// Activities… for what is done with it.
    func builtInEquipmentRow(_ item: Equipment) -> some View {
        let kind = item.id
        let title = item.displayName
        let remove = {
            model.updateSettings { $0.removeEquipment(kind) }
        }
        return HStack(spacing: Space.xs) {
            Toggle("Use \(title)", isOn: Binding(
                get: { item.enabled },
                set: { value in model.updateSettings { $0.setEquipment(kind, enabled: value) } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                // Blank shows the built-in title as the placeholder, and
                // brings it back.
                TextField("Name", text: Binding(
                    get: { item.name ?? "" },
                    set: { value in model.updateSettings { $0.renameEquipment(kind, to: value) } }
                ), prompt: Text(kind.title))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .frame(maxWidth: 220)
                .accessibilityLabel("Name of \(kind.title)")
                Text(activityNames(for: kind.rawValue))
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            Spacer(minLength: Space.xs)
            pairingButtons(equipmentID: kind.rawValue, name: title)
            // Removing works with the switch off too: the row is dimmed, not
            // locked. Add Equipment brings a removed piece back.
            removeButton("Remove \(title)", action: remove)
        }
        .padding(.vertical, Space.xxs)
        .contextMenu { Button("Remove \(title)", action: remove) }
    }

    /// Equipment of your own: its name is edited right in the row.
    func customEquipmentRow(_ item: CustomEquipment) -> some View {
        let title = item.name.isEmpty ? "Unnamed" : item.name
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
                Text(activityNames(for: item.id))
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            Spacer(minLength: Space.xs)
            pairingButtons(equipmentID: item.id, name: title)
            removeButton("Remove \(title)") { removeCustomEquipment(item) }
        }
        .padding(.vertical, Space.xxs)
        .contextMenu { Button("Remove \(title)") { removeCustomEquipment(item) } }
    }
}
