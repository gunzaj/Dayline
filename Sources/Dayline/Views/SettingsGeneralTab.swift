import DaylineCore
import SwiftUI

// MARK: - General tab

extension SettingsView {
    var generalTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Startup").padding(.bottom, Space.xxs)
                    ToggleRow(title: "Launch at login",
                              subtitle: "Dayline lives in the menu bar and a desktop window.",
                              isOn: Binding(
                                get: { model.settings.launchAtLogin },
                                set: { model.setLaunchAtLogin($0) }
                              ))
                    SettingRow("Menu bar", subtitle: "The icon shows a countdown in the last hour and a small dot when a break is due or running.") {
                        Text("Always running")
                            .font(.dlCaption).foregroundStyle(DL.muted)
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Notifications").padding(.bottom, Space.xxs)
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
                    SectionHeader(text: "Appearance").padding(.bottom, Space.xxs)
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
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SectionHeader(text: "Shortcuts and Automation")
                    Text("Dayline answers dayline:// links. Use them from the Shortcuts app with the Open URLs action, from Raycast, Alfred or a Stream Deck, or from Terminal with open. Click a link to copy it.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(DaylineCommand.examples, id: \.url) { example in
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(example.url, forType: .string)
                            model.toast = "Copied \(example.url)"
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                                Text(example.url)
                                    .font(.dlCaption.monospaced())
                                    .foregroundStyle(DL.accentText)
                                    .lineLimit(1)
                                    .frame(width: 270, alignment: .leading)
                                Text(example.does)
                                    .font(.dlCaption)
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
                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionHeader(text: "Data Safety")
                    Text("state.json is human-readable. A compact backup is written once a day.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                    HStack(spacing: Space.xs) {
                        Button("Back Up Now") { model.backupNow() }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Restore Backup…") { ui.confirmRestoreBackup = true }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Save Diagnostics…") { model.exportDiagnostics() }
                            .buttonStyle(SecondaryButtonStyle())
                        Spacer()
                    }
                    Divider().overlay(DL.line)
                    healthCheckRows
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionHeader(text: "Data")
                    Text("State lives in ~/Library/Application Support/Dayline. Exports are plain Markdown and JSON.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                    HStack(spacing: Space.xs) {
                        Button("Export Journal…") { model.exportJournal() }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Reveal Data Folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([model.store.directory])
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Spacer()
                    }
                    Divider().overlay(DL.line)
                    HStack(spacing: Space.xs) {
                        Button("Load Sample Year") { ui.confirmSeedDemo = true }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Clear Sample Data") { ui.confirmClearDemo = true }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(!model.settings.showDemoData)
                        Spacer()
                        Text("\(Fmt.count(model.state.days.count, "day")) · \(Fmt.count(model.state.journal.count, "entry", "entries")) · \(Fmt.count(model.state.checkIns.count, "check-in"))")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SectionHeader(text: "About")
                    Text("Dayline")
                        .font(.dlHeadline)
                    Text("A workday coach that gets you out of the chair.\nLocal-first. No account. Calendar and Garmin stay read-only.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                    HStack(spacing: Space.xs) {
                        Chip(text: "Version \(appVersion)", style: .plain)
                        Chip(text: "macOS 14+", style: .plain)
                        Chip(text: "Menu bar + desktop", style: .plain)
                    }
                }
            }
        }
    }
}
