import AppKit
import DaylineCore
import SwiftUI

@MainActor
final class SettingsUI: ObservableObject {
    /// Outlives the window so a pending Garmin MFA code and the typed password
    /// survive closing and reopening Settings.
    static let shared = SettingsUI()

    @Published var garminEmail = ""
    @Published var garminPassword = ""
    @Published var garminMFA = ""
    @Published var apiKeyDraft = ""
    @Published var aiTestResult: String?
    @Published var aiTestFailed = false
    @Published var newPrompt = ""
    @Published var showKey = false
    /// The activity whose details are open under the Activities list.
    @Published var selectedActivityID: String?
    /// Its steps as typed. The stored list drops blank lines, so binding the
    /// editor to it would swallow every Return.
    @Published var activityStepsDraft = ""
    @Published var confirmSeedDemo = false
    @Published var confirmClearDemo = false
    @Published var confirmRestoreBackup = false
}

/// The Settings window: a sidebar of panes, each a grouped form, as in System
/// Settings. The toolbar carries the pane's name.
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @ObservedObject var ui = SettingsUI.shared
    /// The equipment of your own whose name field has the cursor.
    @FocusState var focusedEquipmentID: String?

    private var selection: Binding<SettingsTab?> {
        Binding(get: { model.settingsTab },
                set: { if let tab = $0 { model.settingsTab = tab } })
    }

    var body: some View {
        // A settings sidebar does not collapse: there is nothing to see
        // without it.
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: selection) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.symbol)
                        .tag(tab)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Form {
                paneIntro
                switch model.settingsTab {
                case .general: generalTab
                case .schedule: scheduleTab
                case .breaks: breaksTab
                case .activities: activitiesTab
                case .equipment: equipmentTab
                case .calendar: calendarTab
                case .garmin: garminTab
                case .device: deviceTab
                case .journal: journalTab
                case .ai: aiTab
                }
                Section {
                    Label((model.settings.lunchHoldEnabled
                           ? "Dayline keeps everything on this Mac. Garmin is read-only. The only thing written to your calendar is the lunch hold you switched on."
                           : "Dayline keeps everything on this Mac. Calendar events and Garmin readings are read-only; nothing is written back.")
                          + (model.settings.device.enabled
                             ? " The desk display you switched on gets the next break and meeting over Bluetooth."
                             : ""),
                          systemImage: "lock")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
            }
            .formStyle(.grouped)
            // A new pane starts at its top, not where the last one was left.
            .id(model.settingsTab)
        }
        .navigationTitle(model.settingsTab.rawValue)
        .onAppear {
            // The drafts outlive the window, so seed them only when they are
            // empty. Re-seeding on every appearance threw away an email or key
            // typed before the Garmin sign-in or the AI test was submitted.
            if ui.garminEmail.isEmpty { ui.garminEmail = model.settings.garmin.email }
            if ui.apiKeyDraft.isEmpty { ui.apiKeyDraft = model.storedAPIKey() }
        }
        .onChange(of: model.settings.garmin.connected) { _, connected in
            if connected { ui.garminPassword = ""; ui.garminMFA = "" }
        }
        .onDisappear {
            // `SettingsUI.shared` outlives the window. A password and an API key
            // should not outlive it too.
            ui.garminPassword = ""
            ui.garminMFA = ""
            ui.apiKeyDraft = ""
        }
        .alert("Load the sample year?", isPresented: $ui.confirmSeedDemo) {
            Button("Cancel", role: .cancel) {}
            Button("Load Sample Year") { model.seedDemoData() }
        } message: {
            Text("Your own data is saved first and comes back when you clear the samples. The app will show sample data until then.")
        }
        .alert("Clear sample data?", isPresented: $ui.confirmClearDemo) {
            Button("Cancel", role: .cancel) {}
            Button("Clear Samples", role: .destructive) { model.clearData() }
        } message: {
            Text("Your own data, parked when the samples were loaded, is restored. If that backup is missing, Dayline leaves everything in place rather than risk deleting real records.")
        }
        .alert("Restore the last backup?", isPresented: $ui.confirmRestoreBackup) {
            Button("Cancel", role: .cancel) {}
            Button("Restore Backup", role: .destructive) { model.restoreBackup() }
        } message: {
            Text("This replaces everything currently in Dayline with the most recent daily backup. It cannot be undone.")
        }
    }

    // MARK: - Pane introduction

    /// What the pane is for, in the first cell, as System Settings does it.
    private var paneIntro: some View {
        Section {
            HStack(alignment: .top, spacing: Space.sm) {
                Image(systemName: model.settingsTab.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(DL.accentText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title)
                        .font(.dlHeadline)
                    Text(subtitle)
                        .font(.dlBody)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, Space.xxs)
            .accessibilityElement(children: .combine)
        }
    }

    private var title: String {
        switch model.settingsTab {
        case .schedule: return "When the day runs"
        case .breaks: return "How breaks work"
        case .activities: return "What you want to do"
        case .equipment: return "What you have"
        case .calendar: return "Read-only calendar"
        case .garmin: return "Read-only Garmin"
        case .device: return "Desk display"
        case .journal: return "Journal and check-ins"
        case .ai: return "AI insights"
        case .general: return "General"
        }
    }

    private var subtitle: String {
        switch model.settingsTab {
        case .schedule: return "Work hours, lunch window and wind-down. Breaks are only planned inside these hours."
        case .breaks: return "Intervals, targets, escalation and how a break is verified."
        case .activities: return "One list for everything a break can offer: what one session is, how often you want it, and when it can happen."
        case .equipment: return "Only exercises you can do get suggested."
        case .calendar: return "Dayline reads busy blocks to find gaps. It never edits an event."
        case .garmin: return "Stress, Body Battery and sleep set the intensity of the day."
        case .device: return "A small round screen that shows what is next and starts, snoozes or ends a break."
        case .journal: return "Private notes, the 4×4 mood grid and the guided prompts."
        case .ai: return "Only the aggregates you allow leave this Mac. Keys live in the Keychain."
        case .general: return "Startup, sounds, backups and data."
        }
    }

    // MARK: - Bindings

    func bind<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { value in model.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }

    func timeField(_ keyPath: WritableKeyPath<AppSettings, TimeOfDay>) -> some View {
        TimeField(value: model.settings[keyPath: keyPath].display) { parsed in
            model.updateSettings { $0[keyPath: keyPath] = parsed }
        }
    }

    private func hourField(_ weekday: Int,
                           _ keyPath: WritableKeyPath<DayHoursSetting, TimeOfDay>) -> some View {
        let current = model.settings.dayHours.first { $0.weekday == weekday }
        return TimeField(value: current?[keyPath: keyPath].display ?? "") { parsed in
            model.updateSettings { settings in
                guard let index = settings.dayHours.firstIndex(where: { $0.weekday == weekday }) else { return }
                settings.dayHours[index][keyPath: keyPath] = parsed
            }
        }
    }

    func numberField(_ value: Binding<Int>, width: CGFloat = 52) -> some View {
        TextField("Number", value: value, format: .number)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .font(.dlBody.monospacedDigit())
            .frame(width: width)
            .accessibilityLabel("Number")
    }

    /// The word after a field: "min", "to", "h".
    func unitLabel(_ text: String) -> some View {
        Text(text)
            .font(.dlCaption)
            .foregroundStyle(DL.muted)
    }

    /// A line of supporting text inside a section.
    func caption(_ text: String, color: Color = DL.muted) -> some View {
        Text(text)
            .font(.dlCaption)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Schedule

    @ViewBuilder
    private var scheduleTab: some View {
        Section {
            ForEach(model.settings.dayHours) { day in
                workDayRow(day)
            }
        } header: {
            Text("Work Hours")
        } footer: {
            Text("Hours follow this Mac's time zone, now \(TimeZone.current.identifier.replacingOccurrences(of: "_", with: " ")). When you travel, work hours, lunch and the wind-down move to local time, and Dayline tells you when it notices. Days you have already logged stay on the date you lived them.")
        }

        Section("Day Boundaries") {
            FormNote(title: "Starting the day",
                     message: "Dayline asks once you have been active for five minutes, from two hours before work hours. Start Day in the menu bar works at any time.")
            FormRow("Wind-down", subtitle: "The prompt that offers to wrap up before the end.") {
                timeField(\.windDown)
            }
            FormSwitch(title: "Offer to wrap up yesterday",
                       subtitle: "If yesterday has no reflection, ask once the next morning.",
                       isOn: bind(\.offerWrapUpYesterday))
        }
    }

    /// One weekday: a checkbox, because the days are items in a list.
    private func workDayRow(_ day: DayHoursSetting) -> some View {
        let minutes = max(0, day.end.minutes - day.start.minutes)
        return HStack(spacing: Space.xs) {
            Toggle(day.name, isOn: Binding(
                get: { day.enabled },
                set: { value in
                    model.updateSettings { settings in
                        guard let index = settings.dayHours.firstIndex(where: { $0.weekday == day.weekday }) else { return }
                        settings.dayHours[index].enabled = value
                    }
                }
            ))
            .toggleStyle(.checkbox)
            Spacer(minLength: Space.sm)
            hourField(day.weekday, \.start)
            unitLabel("to")
            hourField(day.weekday, \.end)
            Text(day.enabled ? "\(minutes / 60) h \(minutes % 60) min" : "Off")
                .font(.dlCaption.monospacedDigit())
                .foregroundStyle(DL.muted)
                .frame(minWidth: 72, alignment: .trailing)
        }
    }

    // MARK: - Breaks

    @ViewBuilder
    private var breaksTab: some View {
        movementSection
        learningSection
        dailyTargetsSection
        escalationSection
        callsSection
    }

    private var movementSection: some View {
        Section("Movement Interval") {
            FormRow("Move every", subtitle: "A random point inside this range, timed around meetings.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.moveIntervalMin))
                    unitLabel("to")
                    numberField(bind(\.moveIntervalMax))
                    unitLabel("min")
                }
            }
            FormRow("Longest seated stretch", subtitle: "The engine escalates once this is exceeded.") {
                Text("\(model.settings.moveIntervalMax + model.settings.escalationOverlayAfter) min")
                    .monospacedDigit()
            }
        }
    }

    private var learningSection: some View {
        Section("Learning") {
            FormSwitch(title: "Adapt to what you take and skip",
                       subtitle: "What you start when it is shown scores higher in the menu, and breaks are spaced further apart in hours you usually skip as busy. Uses the last four weeks, on this Mac only.",
                       isOn: bind(\.adaptToHabits))
            FormSwitch(title: "Catch up on breaks",
                       subtitle: "Behind on the break target for the time of day, the next break comes at the short end of your range. Ahead or done, at the long end. Never outside the range.",
                       isOn: bind(\.paceBreaks))
            if model.settings.adaptToHabits {
                let notes = model.habits.notes()
                if notes.isEmpty {
                    caption("No busy hours yet. An hour needs at least \(BreakHabits.minimumSamples) answers before breaks are spaced out in it. What you take is shown per activity, under Activities.")
                } else {
                    ForEach(notes, id: \.self) { note in
                        caption(note, color: DL.ink)
                    }
                }
            }
        }
    }

    private var dailyTargetsSection: some View {
        Section("Daily Targets") {
            targetRow("Standing / walking", value: bind(\.standingTargetMinutes), unit: "min")
            targetRow("Breaks", value: bind(\.breaksTarget), unit: "taken")
            targetRow("Lunch", value: bind(\.lunchTargetMinutes), unit: "min")
            FormRow("Lunch window", subtitle: "No break is booked over this window.") {
                HStack(spacing: Space.xs) {
                    timeField(\.lunchWindowStart)
                    unitLabel("to")
                    timeField(\.lunchWindowEnd)
                }
            }
        }
    }

    private func targetRow(_ label: String, value: Binding<Int>, unit: String) -> some View {
        FormRow(label) {
            HStack(spacing: Space.xs) {
                numberField(value)
                unitLabel(unit)
            }
        }
    }

    private var escalationSection: some View {
        Section("Escalation") {
            FormRow("Notification after", subtitle: "A quiet banner when the break first comes due.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.escalationNotificationAfter))
                    unitLabel("min late")
                }
            }
            FormRow("Overlay after", subtitle: "A full-screen prompt on every display, every Space.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.escalationOverlayAfter))
                    unitLabel("min late")
                }
            }
            FormRow("Heads-up before a break",
                    subtitle: "A small pill at the top of the screen, so the break is expected. Click it to start, point at it to snooze.") {
                Picker("Heads-up before a break", selection: bind(\.headsUpMinutes)) {
                    ForEach(BreakHeadsUp.leadChoices, id: \.self) { minutes in
                        Text(minutes == 0 ? "Off" : "\(minutes) \(minutes == 1 ? "minute" : "minutes")").tag(minutes)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            FormRow("Snoozes", subtitle: "After this many, the only choices are start or skip.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.snoozeLimit))
                    unitLabel("×")
                    numberField(bind(\.snoozeMinutes))
                    unitLabel("min")
                }
            }
            FormRow("Counting", subtitle: "A session you start counts when it ends, and you can change or undo it for half an hour. Time away and calls are only counted when you say so.") {
                Text("Sessions You Start")
            }
            FormRow("Focus lengths", subtitle: "Offered in the popover and in Day > Focus.") {
                Text(model.settings.focusLengths
                    .map { $0 >= 60 ? "\($0 / 60) h" : "\($0) min" }
                    .joined(separator: ", "))
            }
        }
    }

    private var callsSection: some View {
        Section("Calls and Media") {
            FormSwitch(title: "Pause while media plays",
                       subtitle: "Escalation stops while audio or video is playing. The time still counts.",
                       isOn: bind(\.pauseOnMedia))
            FormRow("Ignore microphones", subtitle: "Apps whose open microphone is not a call. Dictation apps are always ignored.") {
                Menu("\(model.settings.micIgnoreBundleIDs.count) Ignored") {
                    if let app = model.media.ignorableMicrophoneApp {
                        Button("Ignore \(app.name)") { model.ignoreMicrophoneApp(app.bundleID) }
                        Divider()
                    }
                    ForEach(model.settings.micIgnoreBundleIDs, id: \.self) { id in
                        Button("Stop Ignoring \(MeetingDetection.appName(for: id) ?? id)") {
                            model.updateSettings { $0.micIgnoreBundleIDs.removeAll { $0 == id } }
                        }
                    }
                }
                .fixedSize()
            }
            FormRow("Open-mic cap", subtitle: "Never escalate to an overlay after this long on a call.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.openMicCapMinutes))
                    unitLabel("min")
                }
            }
        }
    }

    func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.dlCaption.weight(.semibold))
            .foregroundStyle(DL.muted)
    }

    // MARK: - Health

    var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return version == "dev" ? "dev" : "\(version) (\(build))"
    }

    @ViewBuilder
    var healthCheckRows: some View {
        healthRow("State file",
                  value: byteLabel(for: model.store.stateURL),
                  ok: FileManager.default.fileExists(atPath: model.store.stateURL.path))
        healthRow("Last backup",
                  value: model.state.lastBackupAt.map { Fmt.dayMonth.string(from: $0) + " " + Fmt.time.string(from: $0) } ?? "Never",
                  ok: FileManager.default.fileExists(atPath: model.store.backupURL.path))
        healthRow("Last save error",
                  value: model.store.lastSaveError ?? "None",
                  ok: model.store.lastSaveError == nil)
        healthRow("Calendar",
                  value: model.calendarService.authorized ? "Read-only access" : "Not connected",
                  ok: model.calendarService.authorized)
        healthRow("Garmin",
                  value: model.settings.garmin.connected
                    ? (model.state.lastGarminSync.map { "Last sync " + Fmt.time.string(from: $0) } ?? "Connected")
                    : "Optional, not connected",
                  ok: true)
        healthRow("Data",
                  value: "\(Fmt.count(model.state.days.count, "day")) · \(Fmt.count(model.state.breaks.count, "session")) · \(Fmt.count(model.state.journal.count, "entry", "entries"))",
                  ok: true)
    }

    private func healthRow(_ title: String, value: String, ok: Bool) -> some View {
        LabeledContent {
            Text(value)
                .font(.dlCaption.monospaced())
                .foregroundStyle(ok ? DL.ink : DL.warn)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(value)
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? DL.calm : DL.warn)
            }
        }
    }

    private func byteLabel(for url: URL) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int else { return "Missing" }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}
