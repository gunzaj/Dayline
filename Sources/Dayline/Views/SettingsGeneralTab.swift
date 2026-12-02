import DaylineCore
import SwiftUI

// MARK: - General tab

extension SettingsView {
    var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "Startup").padding(.bottom, 4)
                    ToggleRow(title: "Launch at login",
                              subtitle: "Dayline lives in the menu bar and a desktop window.",
                              isOn: Binding(
                                get: { model.settings.launchAtLogin },
                                set: { model.setLaunchAtLogin($0) }
                              ))
                    SettingRow("Menu bar", subtitle: "The icon shows a countdown in the last hour and a small dot when a break is due or running.") {
                        Text("Always running")
                            .font(.system(size: 11)).foregroundStyle(DL.muted)
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "Notifications").padding(.bottom, 4)
                    SettingRow("System notifications",
                               subtitle: "Breaks, standing calls, session endings and the wind-down. Only used when Dayline is not in front of you.") {
                        NotificationPermissionControl(notifications: model.notifications) {
                            model.requestNotificationPermission()
                        }
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "Appearance").padding(.bottom, 4)
                    SettingRow("Theme", subtitle: "System follows macOS, including its automatic switch at sunset.") {
                        SegmentedPicker(options: AppearanceMode.allCases.map { ($0, $0.title) },
                                        selection: bind(\.appearance))
                            .frame(width: 240)
                    }
                    ToggleRow(title: "Breathing sound",
                              subtitle: "A soft tone at each phase of box breathing.",
                              isOn: bind(\.breathingSound))
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "Shortcuts and automation")
                    Text("Dayline answers dayline:// links. Use them from the Shortcuts app with the Open URLs action, from Raycast, Alfred or a Stream Deck, or from Terminal with open. Click a link to copy it.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(DaylineCommand.examples, id: \.url) { example in
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(example.url, forType: .string)
                            model.toast = "Copied \(example.url)"
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(example.url)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(DL.accentText)
                                    .lineLimit(1)
                                    .frame(width: 270, alignment: .leading)
                                Text(example.does)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(DL.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Copy link: \(example.does)")
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "Data safety")
                    Text("state.json is human-readable. A compact backup is written once a day.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                    HStack(spacing: 8) {
                        Button("Back up now") { model.backupNow() }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Restore backup…") { ui.confirmRestoreBackup = true }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Save diagnostics…") { model.exportDiagnostics() }
                            .buttonStyle(SecondaryButtonStyle())
                        Spacer()
                    }
                    Divider().overlay(DL.line)
                    healthCheckRows
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "Data")
                    Text("State lives in ~/Library/Application Support/Dayline. Exports are plain Markdown and JSON.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                    HStack(spacing: 8) {
                        Button("Export journal…") { model.exportJournal() }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Reveal data folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([model.store.directory])
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Spacer()
                    }
                    Divider().overlay(DL.line)
                    HStack(spacing: 8) {
                        Button("Load sample year") { ui.confirmSeedDemo = true }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Clear sample data") { ui.confirmClearDemo = true }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(!model.settings.showDemoData)
                        Spacer()
                        Text("\(Fmt.count(model.state.days.count, "day")) · \(Fmt.count(model.state.journal.count, "entry", "entries")) · \(Fmt.count(model.state.checkIns.count, "check-in"))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(DL.muted)
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "About")
                    Text("Dayline")
                        .font(.system(size: 16, weight: .semibold))
                    Text("A workday coach that gets you out of the chair.\nLocal-first. No account. Calendar and Garmin stay read-only.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DL.muted)
                    HStack(spacing: 8) {
                        Chip(text: "Version \(appVersion)", style: .plain)
                        Chip(text: "macOS 14+", style: .plain)
                        Chip(text: "Menu bar + desktop", style: .plain)
                    }
                }
            }
        }
    }
}
