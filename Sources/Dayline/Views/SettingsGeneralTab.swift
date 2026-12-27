import AppKit
import DaylineCore
import SwiftUI

// MARK: - General tab

extension SettingsView {
    @ViewBuilder
    var generalTab: some View {
        Section("Startup") {
            FormSwitch(title: "Launch at login",
                       subtitle: "Dayline lives in the menu bar and a desktop window.",
                       isOn: Binding(
                        get: { model.settings.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                       ))
            FormRow("Menu bar", subtitle: "The icon shows a countdown in the last hour and takes a colour when a break is due.") {
                Text("Always running")
            }
        }

        Section("Notifications") {
            FormRow("System notifications",
                    subtitle: "Breaks, standing calls, session endings and the wind-down. Only used when Dayline is not in front of you.") {
                NotificationPermissionControl(notifications: model.notifications) {
                    model.requestNotificationPermission()
                }
            }
        }

        Section("Appearance") {
            Picker(selection: bind(\.appearance)) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                Text("Theme")
                Text("System follows macOS, including its automatic switch at sunset.")
            }
            .pickerStyle(.segmented)
        }

        Section("Guided Sessions") {
            FormSwitch(title: "Voice",
                       subtitle: "Says each step, counts the reps and calls the rests. Never during a call.",
                       isOn: bind(\.voiceCues))
            FormSwitch(title: "Full screen",
                       subtitle: "Steps, reps and breathing fill the main screen, so you can read them from the mat.",
                       isOn: bind(\.fullScreenSessions))
            FormSwitch(title: "Breathing sound",
                       subtitle: "A soft tone at each phase of box breathing, when the voice is off.",
                       isOn: bind(\.breathingSound))
        }

        shortcutsSection
        dataSafetySection
        dataSection

        Section("About") {
            FormRow("Dayline", subtitle: "A workday coach that gets you out of the chair. Local-first. No account. Calendar and Garmin stay read-only.") {
                Text("Version \(appVersion)")
            }
        }
    }

    private var shortcutsSection: some View {
        Section {
            ForEach(DaylineCommand.examples, id: \.url) { example in
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(example.url, forType: .string)
                    model.toast = "Copied \(example.url)"
                } label: {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(example.url)
                            .font(.dlCaption.monospaced())
                            .foregroundStyle(DL.accentText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(example.does)
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copy \(example.url)")
                .accessibilityLabel("Copy link: \(example.does)")
            }
        } header: {
            Text("Shortcuts and Automation")
        } footer: {
            Text("Dayline answers dayline:// links. Use them from the Shortcuts app with the Open URLs action, from Raycast, Alfred or a Stream Deck, or from Terminal with open. Click a link to copy it.")
        }
    }

    private var dataSafetySection: some View {
        Section {
            HStack(spacing: Space.xs) {
                Button("Back Up Now") { model.backupNow() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Restore Backup…") { ui.confirmRestoreBackup = true }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Save Diagnostics…") { model.exportDiagnostics() }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
            }
            healthCheckRows
        } header: {
            Text("Data Safety")
        } footer: {
            Text("state.json is human-readable. A compact backup is written once a day.")
        }
    }

    private var dataSection: some View {
        Section {
            HStack(spacing: Space.xs) {
                Button("Export Journal…") { model.exportJournal() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Reveal Data Folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.store.directory])
                }
                .buttonStyle(SecondaryButtonStyle())
                Spacer()
            }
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
        } header: {
            Text("Data")
        } footer: {
            Text("State lives in ~/Library/Application Support/Dayline. Exports are plain Markdown and JSON.")
        }
    }
}
