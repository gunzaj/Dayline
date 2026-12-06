import DaylineCore
import SwiftUI

// MARK: - Journal tab

extension SettingsView {
    var journalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "Check-ins").padding(.bottom, 4)
                    ToggleRow(title: "Morning", subtitle: "One tap on the 4×4 grid when the day starts.", isOn: bind(\.checkInMorning))
                    ToggleRow(title: "After lunch", subtitle: "A ten-second read on the afternoon.", isOn: bind(\.checkInAfterLunch))
                    ToggleRow(title: "End of day", subtitle: "Part of the reflection.", isOn: bind(\.checkInEndOfDay))
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Eyebrow(text: "Reflection prompts")
                        Spacer()
                        Text("One answer is enough to save.")
                            .font(.system(size: 10)).foregroundStyle(DL.muted)
                    }
                    ForEach(Array(model.settings.prompts.enumerated()), id: \.offset) { index, prompt in
                        HStack(spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(DL.muted)
                                .frame(width: 16, height: 16)
                                .background(Circle().stroke(DL.line, lineWidth: 1))
                            TextField("Prompt", text: Binding(
                                get: { prompt },
                                set: { value in
                                    model.updateSettings { settings in
                                        // Resolve the row by value so a list
                                        // that changed after this closure was
                                        // built cannot edit the wrong prompt.
                                        if settings.prompts.indices.contains(index),
                                           settings.prompts[index] == prompt {
                                            settings.prompts[index] = value
                                        } else if let live = settings.prompts.firstIndex(of: prompt) {
                                            settings.prompts[live] = value
                                        }
                                    }
                                }
                            ))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.field))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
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
                                Image(systemName: "trash").font(.system(size: 9.5))
                            }
                            .buttonStyle(PressableIconStyle())
                            .foregroundStyle(DL.muted)
                            .accessibilityLabel("Delete prompt")
                        }
                    }
                    HStack(spacing: 6) {
                        TextField("New prompt", text: $ui.newPrompt)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.field))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                            .frame(width: 260)
                        Button("Add") {
                            let trimmed = ui.newPrompt.trimmingCharacters(in: .whitespaces)
                            guard !trimmed.isEmpty else { return }
                            model.updateSettings {
                                // Two identical prompts cannot be told apart
                                // when answering, so do not add a second copy.
                                if !$0.prompts.contains(trimmed) { $0.prompts.append(trimmed) }
                            }
                            ui.newPrompt = ""
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Spacer()
                        Button("Restore defaults") {
                            model.updateSettings { $0.prompts = AppSettings.defaultPrompts }
                        }
                        .buttonStyle(LinkButtonStyle())
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "Capture").padding(.bottom, 4)
                    SettingRow("Journal hotkey", subtitle: "Opens a new journal entry from any app.") {
                        Chip(text: model.settings.hotkey.display, style: .plain)
                    }
                    SettingRow("Break hotkey", subtitle: "Starts a break from any app.") {
                        Chip(text: model.settings.breakHotkey.display, style: .plain)
                    }
                    SettingRow("Export", subtitle: "One Markdown file per day plus a JSON dump.") {
                        Button("Export…") { model.exportJournal() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    ToggleRow(title: "Sounds", subtitle: "A quiet cue when a break starts and ends.", isOn: bind(\.sounds))
                }
            }
        }
    }
}
