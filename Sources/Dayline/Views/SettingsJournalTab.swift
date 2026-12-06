import DaylineCore
import SwiftUI

// MARK: - Journal tab

extension SettingsView {
    @ViewBuilder
    var journalTab: some View {
        // Which check-ins to be asked for is a pick from a list: checkboxes.
        Section("Check-ins") {
            FormCheckbox(title: "Morning", subtitle: "One tap on the 4×4 grid when the day starts.", isOn: bind(\.checkInMorning))
            FormCheckbox(title: "After lunch", subtitle: "A ten-second read on the afternoon.", isOn: bind(\.checkInAfterLunch))
            FormCheckbox(title: "End of day", subtitle: "Part of the reflection.", isOn: bind(\.checkInEndOfDay))
        }

        promptsSection

        Section("Capture") {
            FormRow("Journal hotkey", subtitle: "Opens a new journal entry from any app.") {
                Text(model.settings.hotkey.display)
            }
            FormRow("Break hotkey", subtitle: "Starts a break from any app.") {
                Text(model.settings.breakHotkey.display)
            }
            FormRow("Export", subtitle: "One Markdown file per day plus a JSON dump.") {
                Button("Export…") { model.exportJournal() }
                    .buttonStyle(SecondaryButtonStyle())
            }
            FormSwitch(title: "Sounds", subtitle: "A quiet cue when a break starts and ends.", isOn: bind(\.sounds))
        }
    }

    private var promptsSection: some View {
        Section {
            ForEach(Array(model.settings.prompts.enumerated()), id: \.offset) { index, prompt in
                promptRow(index: index, prompt: prompt)
            }
            HStack(spacing: Space.xs) {
                TextField("New prompt", text: $ui.newPrompt)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addPrompt() }
                Button("Add") { addPrompt() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(ui.newPrompt.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Restore Defaults") {
                    model.updateSettings { $0.prompts = AppSettings.defaultPrompts }
                }
                .buttonStyle(LinkButtonStyle())
                .fixedSize()
            }
        } header: {
            Text("Reflection Prompts")
        } footer: {
            Text("One answer is enough to save.")
        }
    }

    private func addPrompt() {
        let trimmed = ui.newPrompt.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        model.updateSettings {
            // Two identical prompts cannot be told apart when answering, so
            // do not add a second copy.
            if !$0.prompts.contains(trimmed) { $0.prompts.append(trimmed) }
        }
        ui.newPrompt = ""
    }

    private func promptRow(index: Int, prompt: String) -> some View {
        HStack(spacing: Space.xs) {
            Text("\(index + 1).")
                .font(.dlBody.monospacedDigit())
                .foregroundStyle(DL.muted)
                .accessibilityHidden(true)
            TextField("Prompt \(index + 1)", text: Binding(
                get: { prompt },
                set: { value in
                    model.updateSettings { settings in
                        // Resolve the row by value so a list that changed
                        // after this closure was built cannot edit the wrong
                        // prompt.
                        if settings.prompts.indices.contains(index),
                           settings.prompts[index] == prompt {
                            settings.prompts[index] = value
                        } else if let live = settings.prompts.firstIndex(of: prompt) {
                            settings.prompts[live] = value
                        }
                    }
                }
            ))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            Button {
                model.updateSettings { settings in
                    if settings.prompts.indices.contains(index),
                       settings.prompts[index] == prompt {
                        settings.prompts.remove(at: index)
                    } else if let live = settings.prompts.firstIndex(of: prompt) {
                        settings.prompts.remove(at: live)
                    }
                }
            } label: {
                Image(systemName: "trash").font(.system(size: 11))
            }
            .buttonStyle(PressableIconStyle())
            .foregroundStyle(DL.muted)
            .accessibilityLabel("Delete prompt \(index + 1)")
            .help("Delete this prompt")
        }
    }
}
