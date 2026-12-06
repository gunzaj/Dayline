import DaylineCore
import SwiftUI

// MARK: - Journal tab

extension SettingsView {
    var journalTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Check-ins").padding(.bottom, Space.xxs)
                    ToggleRow(title: "Morning", subtitle: "One tap on the 4×4 grid when the day starts.", isOn: bind(\.checkInMorning))
                    ToggleRow(title: "After lunch", subtitle: "A ten-second read on the afternoon.", isOn: bind(\.checkInAfterLunch))
                    ToggleRow(title: "End of day", subtitle: "Part of the reflection.", isOn: bind(\.checkInEndOfDay))
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        SectionHeader(text: "Reflection Prompts")
                        Spacer()
                        Text("One answer is enough to save.")
                            .font(.dlCaption).foregroundStyle(DL.muted)
                    }
                    ForEach(Array(model.settings.prompts.enumerated()), id: \.offset) { index, prompt in
                        HStack(spacing: Space.xs) {
                            Text("\(index + 1)")
                                .font(.dlCaption.weight(.semibold))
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
                            .font(.dlBody)
                            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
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
                    HStack(spacing: Space.xs) {
                        TextField("New prompt", text: $ui.newPrompt)
                            .textFieldStyle(.plain)
                            .font(.dlBody)
                            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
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
                        Button("Restore Defaults") {
                            model.updateSettings { $0.prompts = AppSettings.defaultPrompts }
                        }
                        .buttonStyle(LinkButtonStyle())
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Capture").padding(.bottom, Space.xxs)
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
