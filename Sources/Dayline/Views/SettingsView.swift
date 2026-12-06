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
    @Published var expandedExerciseID: String?
    @Published var newEquipmentName = ""
    @Published var newEquipmentMinutes = 10
    @Published var newEquipmentStanding = false
    /// The own activity whose steps and intensity are open for editing.
    @Published var expandedEquipmentID: String?
    /// The steps as typed. The stored list drops blank lines, so binding the
    /// editor to it would swallow every Return.
    @Published var equipmentStepsDraft = ""
    @Published var confirmSeedDemo = false
    @Published var confirmClearDemo = false
    @Published var confirmRestoreBackup = false
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var ui = SettingsUI.shared

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 210)
            Divider().overlay(DL.line)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    PageHeader(title: title,
                               subtitle: subtitle)
                    Group {
                        switch model.settingsTab {
                        case .schedule: scheduleTab
                        case .breaks: breaksTab
                        case .equipment: equipmentTab
                        case .calendar: calendarTab
                        case .garmin: garminTab
                        case .journal: journalTab
                        case .ai: aiTab
                        case .general: generalTab
                        }
                    }
                    .id(model.settingsTab)
                    HStack(spacing: Space.xs) {
                        Image(systemName: "lock")
                            .font(.system(size: 10, weight: .semibold))
                        Text(model.settings.lunchHoldEnabled
                             ? "Dayline keeps everything on this Mac. Garmin is read-only. The only thing written to your calendar is the lunch hold you switched on."
                             : "Dayline keeps everything on this Mac. Calendar events and Garmin readings are read-only; nothing is written back.")
                            .font(.dlBody)
                    }
                    .foregroundStyle(DL.muted)
                    .padding(.top, Space.xs)
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.lg)
                .frame(maxWidth: 780, alignment: .leading)
            }
            .background(DL.window)
        }
        .background(DL.window)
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

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Settings")
                .font(.dlCaption.weight(.semibold))
                .foregroundStyle(DL.muted)
                .padding(.horizontal, Space.sm)
                .padding(.top, Space.md)
                .padding(.bottom, Space.xs)
            ForEach(SettingsTab.allCases) { tab in
                sidebarRow(tab)
            }
            Spacer()
            Button {
                model.openPlan()
            } label: {
                HStack(spacing: Space.xs) {
                    Image(systemName: "calendar.day.timeline.left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DL.accentText)
                        .frame(width: 16)
                    Text("Today's Plan")
                        .font(.dlBody)
                        .foregroundStyle(DL.ink)
                    Spacer()
                }
                .padding(.horizontal, Space.sm)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Space.sm)
            .padding(.bottom, Space.sm)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DL.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle().fill(DL.line).frame(width: 1)
        }
    }

    private func sidebarRow(_ tab: SettingsTab) -> some View {
        let active = model.settingsTab == tab
        return Button {
            model.settingsTab = tab
        } label: {
            HStack(spacing: Space.xs) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(active ? DL.accentText : DL.muted)
                    .frame(width: 16)
                Text(tab.rawValue)
                    .font(.dlBody.weight(active ? .semibold : .regular))
                    .foregroundStyle(DL.ink)
                Spacer()
            }
            .padding(.horizontal, Space.sm)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(active ? DL.accentSoft : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(active ? DL.accentBorder : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.sm)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: active)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var title: String {
        switch model.settingsTab {
        case .schedule: return "When the day runs"
        case .breaks: return "How breaks work"
        case .equipment: return "What you have"
        case .calendar: return "Read-only calendar"
        case .garmin: return "Read-only Garmin"
        case .journal: return "Journal and check-ins"
        case .ai: return "AI insights"
        case .general: return "General"
        }
    }

    private var subtitle: String {
        switch model.settingsTab {
        case .schedule: return "Work hours, lunch window and wind-down. Breaks are only planned inside these hours."
        case .breaks: return "Intervals, targets, escalation and how a break is verified."
        case .equipment: return "Only exercises you can do get suggested."
        case .calendar: return "Dayline reads busy blocks to find gaps. It never edits an event."
        case .garmin: return "Stress, Body Battery and sleep set the intensity of the day."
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

    private func timeField(_ keyPath: WritableKeyPath<AppSettings, TimeOfDay>) -> some View {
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
        TextField("", value: value, format: .number)
            .textFieldStyle(.plain)
            .accessibilityLabel("Number")
            .multilineTextAlignment(.center)
            .font(.dlBody.monospacedDigit())
            .frame(width: width)
            .padding(.vertical, Space.xxs)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }


    // MARK: - Schedule

    private var scheduleTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SectionHeader(text: "Work Hours")
                    ForEach(model.settings.dayHours) { day in
                        HStack(spacing: Space.xs) {
                            Toggle("Enable \(day.name)", isOn: Binding(
                                get: { day.enabled },
                                set: { value in
                                    model.updateSettings { settings in
                                        guard let index = settings.dayHours.firstIndex(where: { $0.weekday == day.weekday }) else { return }
                                        settings.dayHours[index].enabled = value
                                    }
                                }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .controlSize(.small)
                            .tint(DL.calm)
                            Text(day.name)
                                .font(.dlBody.weight(day.enabled ? .medium : .regular))
                                .foregroundStyle(day.enabled ? DL.ink : DL.muted)
                                .frame(width: 84, alignment: .leading)
                            hourField(day.weekday, \.start)
                            Text("to").font(.dlCaption).foregroundStyle(DL.muted)
                            hourField(day.weekday, \.end)
                            Spacer()
                            if day.enabled {
                                let hours = max(0, day.end.minutes - day.start.minutes)
                                Text("\(hours / 60) h \(hours % 60) min")
                                    .font(.dlCaption.monospacedDigit())
                                    .foregroundStyle(DL.muted)
                            } else {
                                Chip(text: "Off", style: .plain)
                            }
                        }
                        .padding(.vertical, Space.xxs)
                    }
                }
            }

            NoticeCard(title: "Hours follow this Mac's time zone",
                       message: "Now \(TimeZone.current.identifier.replacingOccurrences(of: "_", with: " ")). When you travel, work hours, lunch and the wind-down move to local time, and Dayline tells you when it notices. Days you have already logged stay on the date you lived them.",
                       tone: .calm)

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Day Boundaries")
                        .padding(.bottom, Space.xxs)
                    SettingRow("Starting the day",
                               subtitle: "Dayline asks once you have been active for five minutes, from two hours before work hours. Start day in the menu bar works at any time.") {
                        EmptyView()
                    }
                    SettingRow("Wind-down", subtitle: "The prompt that offers to wrap up before the end.") {
                        timeField(\.windDown)
                    }
                    ToggleRow(title: "Offer to wrap up yesterday",
                              subtitle: "If yesterday has no reflection, ask once the next morning.",
                              isOn: bind(\.offerWrapUpYesterday))
                }
            }
        }
    }

    // MARK: - Breaks

    private var breaksTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Movement Interval").padding(.bottom, Space.xxs)
                    SettingRow("Move every", subtitle: "A random point inside this range, timed around meetings.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.moveIntervalMin))
                            Text("to").font(.dlCaption).foregroundStyle(DL.muted)
                            numberField(bind(\.moveIntervalMax))
                            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    SettingRow("Longest seated stretch", subtitle: "The engine escalates once this is exceeded.") {
                        HStack(spacing: Space.xs) {
                            Text("\(model.settings.moveIntervalMax + model.settings.escalationOverlayAfter) min")
                                .font(.dlBody.monospacedDigit())
                                .foregroundStyle(DL.muted)
                        }
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Learning").padding(.bottom, Space.xxs)
                    ToggleRow(title: "Adapt to what you take and skip",
                              subtitle: "Exercises you keep turning down are suggested last, and breaks are spaced further apart in hours you usually skip as busy. Uses the last four weeks, on this Mac only.",
                              isOn: bind(\.adaptToHabits))
                    ToggleRow(title: "Catch up on breaks",
                              subtitle: "Behind on the break target for the time of day, the next break comes at the short end of your range. Ahead or done, at the long end. Never outside the range.",
                              isOn: bind(\.paceBreaks))
                    if model.settings.adaptToHabits {
                        let notes = model.habits.notes()
                        if notes.isEmpty {
                            Text("Nothing to adapt yet. Dayline needs at least \(BreakHabits.minimumSamples) answers for an exercise or an hour before it changes anything.")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                                .padding(.top, Space.xxs)
                        } else {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                ForEach(notes, id: \.self) { note in
                                    Text(note)
                                        .font(.dlCaption)
                                        .foregroundStyle(DL.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.top, Space.xxs)
                        }
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Daily Targets").padding(.bottom, Space.xxs)
                    HStack(spacing: Space.xs) {
                        targetBox("Standing / walking", value: bind(\.standingTargetMinutes), unit: "min")
                        targetBox("Breaks", value: bind(\.breaksTarget), unit: "taken")
                        targetBox("Breathing", value: bind(\.breathingTarget), unit: "sessions")
                        targetBox("Lunch", value: bind(\.lunchTargetMinutes), unit: "min")
                    }
                    .padding(.vertical, Space.xxs)
                    SettingRow("Lunch window", subtitle: "No break is booked over this window.") {
                        HStack(spacing: Space.xs) {
                            timeField(\.lunchWindowStart)
                            Text("to").font(.dlCaption).foregroundStyle(DL.muted)
                            timeField(\.lunchWindowEnd)
                        }
                    }
                }
            }

            activityTargetsCard

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Escalation").padding(.bottom, Space.xxs)
                    SettingRow("Notification after", subtitle: "A quiet banner when the break first comes due.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.escalationNotificationAfter))
                            Text("min late").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    SettingRow("Overlay after", subtitle: "A full-screen prompt on every display, every Space.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.escalationOverlayAfter))
                            Text("min late").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    SettingRow("Snoozes", subtitle: "After this many, the only choices are start or skip.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.snoozeLimit))
                            Text("×").font(.dlCaption).foregroundStyle(DL.muted)
                            numberField(bind(\.snoozeMinutes))
                            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    SettingRow("Session confirmation", subtitle: "Every session starts with your Start and ends with your confirmation. Suggested blocks are never counted on their own.") {
                        Chip(text: "Always", style: .calm)
                    }
                    ToggleRow(title: "Pause while media plays",
                              subtitle: "Escalation stops while audio or video is playing. The time still counts.",
                              isOn: bind(\.pauseOnMedia))
                    SettingRow("Ignore microphones", subtitle: "Apps whose open microphone is not a call. Dictation apps are always ignored.") {
                        Menu("\(model.settings.micIgnoreBundleIDs.count) ignored") {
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
                        .font(.dlCaption)
                        .fixedSize()
                    }
                    SettingRow("Open-mic cap", subtitle: "Never escalate to an overlay after this long on a call.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.openMicCapMinutes))
                            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack {
                        SectionHeader(text: "Focus Lengths")
                        Spacer()
                        Text("Shown in the popover")
                            .font(.dlCaption).foregroundStyle(DL.muted)
                    }
                    HStack(spacing: Space.xs) {
                        ForEach(Array(model.settings.focusLengths.enumerated()), id: \.offset) { _, minutes in
                            Chip(text: minutes >= 60 ? "\(minutes / 60) h" : "\(minutes) min", style: .calm)
                        }
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack {
                        SectionHeader(text: "Exercises")
                        Spacer()
                        Text("\(ExerciseLibrary.available(settings: model.settings).count) of \(ExerciseLibrary.everything(settings: model.settings).count) available")
                            .font(.dlCaption).foregroundStyle(DL.muted)
                    }
                    ForEach(ExerciseLibrary.everything(settings: model.settings)) { exercise in
                        exerciseRow(exercise)
                    }
                }
            }

            NoticeCard(title: "Tune any exercise",
                       message: "Lengths and rhythms are yours to adjust. A shorter box-breathing session still follows the same square; only the four phases and the total length change. Reset brings the library default back.")
        }
    }

    private func exerciseRow(_ exercise: ExerciseDef) -> some View {
        let resolved = model.settings.resolved(exercise)
        let expanded = ui.expandedExerciseID == exercise.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.xs) {
                Toggle("Enable \(exercise.name)", isOn: Binding(
                    get: { !model.settings.disabledExerciseIDs.contains(exercise.id) },
                    set: { on in
                        model.updateSettings { settings in
                            if on {
                                settings.disabledExerciseIDs.removeAll { $0 == exercise.id }
                            } else if !settings.disabledExerciseIDs.contains(exercise.id) {
                                settings.disabledExerciseIDs.append(exercise.id)
                            }
                        }
                    }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .tint(DL.calm)
                Text(exercise.name)
                    .font(.dlBody)
                if let equipment = exercise.equipment {
                    Chip(text: equipment.title, style: .plain)
                }
                if exercise.kind == .custom {
                    Chip(text: "Your equipment", style: .plain)
                }
                if model.settings.isCustomized(exercise.id) {
                    Chip(text: "Custom", style: .calm)
                }
                Spacer()
                Text("\(resolved.minutesLow)–\(resolved.minutesHigh) min")
                    .font(.dlCaption.monospacedDigit())
                    .foregroundStyle(DL.muted)
                Button(expanded ? "Done" : "Adjust") {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                        ui.expandedExerciseID = expanded ? nil : exercise.id
                    }
                }
                .buttonStyle(LinkButtonStyle())
                .fixedSize()
            }
            .padding(.vertical, Space.xxs)

            if expanded {
                exerciseEditor(exercise)
                    .padding(.bottom, Space.xxs)
            }
        }
    }

    private func exerciseEditor(_ exercise: ExerciseDef) -> some View {
        let resolved = model.settings.resolved(exercise)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                fieldLabel("Length")
                exerciseDurationField(exercise, low: true)
                Text("to").font(.dlCaption).foregroundStyle(DL.muted)
                exerciseDurationField(exercise, low: false)
                Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                Spacer()
                if model.settings.isCustomized(exercise.id) {
                    Button("Reset") {
                        model.updateSettings {
                            $0.exerciseCustomizations.removeValue(forKey: exercise.id)
                        }
                    }
                    .buttonStyle(LinkButtonStyle())
                    .fixedSize()
                }
            }

            if let breath = resolved.breath {
                HStack(spacing: Space.xs) {
                    fieldLabel("Breath")
                    exerciseParameterField(exercise, \.inhaleSeconds, fallback: breath.inhale)
                    Text("in").font(.dlCaption).foregroundStyle(DL.muted)
                    exerciseParameterField(exercise, \.holdSeconds, fallback: breath.hold)
                    Text("hold").font(.dlCaption).foregroundStyle(DL.muted)
                    exerciseParameterField(exercise, \.exhaleSeconds, fallback: breath.exhale)
                    Text("out").font(.dlCaption).foregroundStyle(DL.muted)
                    exerciseParameterField(exercise, \.holdAfterExhaleSeconds, fallback: breath.holdAfterExhale)
                    Text("hold (s)").font(.dlCaption).foregroundStyle(DL.muted)
                }
            }

            if let target = resolved.targetReps {
                HStack(spacing: Space.xs) {
                    fieldLabel("Reps")
                    exerciseParameterField(exercise, \.targetReps, fallback: target)
                    Text("per set").font(.dlCaption).foregroundStyle(DL.muted)
                }
            }

            if let sets = resolved.sets {
                HStack(spacing: Space.xs) {
                    fieldLabel("Sets")
                    exerciseParameterField(exercise, \.sets, fallback: sets)
                    Text("with").font(.dlCaption).foregroundStyle(DL.muted)
                    exerciseParameterField(exercise, \.restSeconds, fallback: resolved.restSeconds ?? 30,
                                           minimum: 0)
                    Text("s rest").font(.dlCaption).foregroundStyle(DL.muted)
                }
            }

            if let interval = resolved.interval {
                HStack(spacing: Space.xs) {
                    fieldLabel("Rounds")
                    exerciseParameterField(exercise, \.intervalWorkSeconds, fallback: interval.work)
                    Text("s on").font(.dlCaption).foregroundStyle(DL.muted)
                    exerciseParameterField(exercise, \.intervalRestSeconds, fallback: interval.rest)
                    Text("s off").font(.dlCaption).foregroundStyle(DL.muted)
                    exerciseParameterField(exercise, \.intervalRounds, fallback: interval.rounds)
                    Text("rounds").font(.dlCaption).foregroundStyle(DL.muted)
                }
            }
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.dlCaption.weight(.semibold))
            .foregroundStyle(DL.muted)
            .frame(width: 42, alignment: .leading)
    }

    private func exerciseDurationField(_ exercise: ExerciseDef, low: Bool) -> some View {
        numberField(Binding(
            get: {
                let resolved = model.settings.resolved(exercise)
                return low ? resolved.minutesLow : resolved.minutesHigh
            },
            set: { value in
                model.updateSettings { settings in
                    let newValue = max(1, value)
                    let resolved = settings.resolved(exercise)
                    settings.customize(exercise.id) { customization in
                        if low {
                            customization.minutesLow = newValue
                            customization.minutesHigh = max(resolved.minutesHigh, newValue)
                        } else {
                            customization.minutesHigh = newValue
                            customization.minutesLow = min(resolved.minutesLow, newValue)
                        }
                    }
                }
            }
        ), width: 42)
    }

    private func exerciseParameterField(_ exercise: ExerciseDef,
                                        _ keyPath: WritableKeyPath<ExerciseCustomization, Int?>,
                                        fallback: Int,
                                        minimum: Int = 1) -> some View {
        numberField(Binding(
            get: { model.settings.customization(for: exercise.id)[keyPath: keyPath] ?? fallback },
            set: { value in
                model.updateSettings { settings in
                    settings.customize(exercise.id) {
                        $0[keyPath: keyPath] = max(minimum, value)
                    }
                }
            }
        ), width: 42)
    }

    private func targetBox(_ label: String, value: Binding<Int>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).font(.dlCaption).foregroundStyle(DL.muted)
            HStack(spacing: Space.xxs) {
                numberField(value, width: 46)
                Text(unit).font(.dlCaption).foregroundStyle(DL.muted)
            }
        }
        .padding(Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(DL.field))
    }

    // MARK: - Calendar

    /// The checkboxes already show which calendars are on; this line should
    /// say what that selection means, not repeat the rule at every setting.
    private var calendarSelectionHint: String {
        if model.settings.hasNoCalendars { return "No calendars selected" }
        let all = model.calendarService.calendars.count
        let chosen = model.settings.selectedCalendarIDs.filter { !$0.isEmpty }.count
        if chosen == 0 { return all > 0 ? "All calendars included" : "No calendars found" }
        return "\(chosen) of \(all) included"
    }

    private var calendarTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        SectionHeader(text: "Access")
                        Spacer()
                        Chip(text: model.calendarService.authorized
                                ? (model.settings.lunchHoldEnabled ? "Reads, writes lunch only" : "Read-only access")
                                : (model.calendarService.accessDenied ? "Denied" : "Not requested"),
                             style: model.calendarService.authorized ? .calm : (model.calendarService.accessDenied ? .crit : .warn))
                    }
                    Text(model.settings.lunchHoldEnabled
                         ? "Dayline reads event times, titles, attendee counts and your response to find gaps and count meetings. It creates and moves its own Lunch events and never touches anyone else's."
                         : "Dayline reads event times, titles, attendee counts and your response to find gaps and count meetings. It never creates, edits or deletes an event.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Request Access") { model.requestCalendarAccess() }
                            .buttonStyle(PrimaryButtonStyle())
                        Button("Refresh Now") { model.refreshCalendar(force: true) }
                            .buttonStyle(SecondaryButtonStyle())
                        if let error = model.calendarService.lastError {
                            Text(error).font(.dlCaption).foregroundStyle(DL.critText)
                        }
                        Spacer()
                        Text(model.lastSyncedText)
                            .font(.dlCaption).foregroundStyle(DL.muted)
                    }
                }
            }

            if !model.calendarService.calendars.isEmpty {
                DlCard {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        HStack {
                            SectionHeader(text: "Calendars")
                            Spacer()
                            Text(calendarSelectionHint)
                                .font(.dlCaption).foregroundStyle(DL.muted)
                        }
                        ForEach(model.calendarService.calendars, id: \.id) { calendar in
                            HStack(spacing: Space.xs) {
                                Circle()
                                    .fill(Color(nsColor: calendar.color))
                                    .frame(width: 8, height: 8)
                                Text(calendar.title).font(.dlBody)
                                Text(calendar.source)
                                    .font(.dlCaption)
                                    .foregroundStyle(DL.muted)
                                Spacer()
                                Toggle("Show \(calendar.title)", isOn: Binding(
                                    get: {
                                        !model.settings.hasNoCalendars
                                            && (model.settings.selectedCalendarIDs.isEmpty
                                                || model.settings.selectedCalendarIDs.contains(calendar.id))
                                    },
                                    set: { on in
                                        model.updateSettings { settings in
                                            let allIDs = model.calendarService.calendars.map(\.id)
                                            if on {
                                                if settings.hasNoCalendars {
                                                    // Nothing was selected, so turn on
                                                    // just this one.
                                                    settings.selectedCalendarIDs = [calendar.id]
                                                } else if !settings.selectedCalendarIDs.isEmpty,
                                                          !settings.selectedCalendarIDs.contains(calendar.id) {
                                                    settings.selectedCalendarIDs.append(calendar.id)
                                                }
                                                // An empty list already means all.
                                            } else {
                                                // Empty means all, so unchecking one
                                                // has to name every other calendar.
                                                var ids = settings.selectedCalendarIDs.isEmpty
                                                    ? allIDs
                                                    : settings.selectedCalendarIDs
                                                ids.removeAll { $0 == calendar.id || $0.isEmpty }
                                                settings.selectedCalendarIDs = ids.isEmpty
                                                    ? [AppSettings.noCalendarsID]
                                                    : ids
                                            }
                                        }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                .tint(DL.calm)
                                .accessibilityLabel("Include \(calendar.title) from \(calendar.source)")
                            }
                            .padding(.vertical, Space.xxs)
                        }
                    }
                }
            }

            lunchHoldCard

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Meeting Rules").padding(.bottom, Space.xxs)
                    SettingRow("Long meeting", subtitle: "A meeting at least this long asks for a break in the next gap.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.longMeetingMinutes))
                            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    SettingRow("Back-to-back run", subtitle: "A run of meetings at least this long is treated as one block.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.backToBackMinutes))
                            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    ToggleRow(title: "Ignore all-day events",
                              subtitle: "All-day entries do not make the day busy.",
                              isOn: bind(\.ignoreAllDay))
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Meeting Load").padding(.bottom, Space.xxs)
                    Text("Weeks use your workdays from Schedule. Load is measured against a fixed 40-hour week, so weeks stay comparable.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, Space.xxs)
                    SettingRow("Warn about next week above", subtitle: "A warning appears when either limit is crossed.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.meetingWarningHours), width: 44)
                            Text("h").font(.dlCaption).foregroundStyle(DL.muted)
                            Text("or").font(.dlCaption).foregroundStyle(DL.muted)
                            numberField(bind(\.meetingWarningLoadPercent), width: 44)
                            Text("%").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    ToggleRow(title: "Count calls detected from camera or microphone",
                              subtitle: "Only known call apps and browsers. A call must last at least the minimum below.",
                              isOn: bind(\.meetingCountDetectedCalls))
                    SettingRow("Minimum detected call", subtitle: "Shorter signals are treated as noise, not a call.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.meetingMinimumCallMinutes), width: 44)
                            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                }
            }

            standingRulesCard
        }
    }

    /// Resolve a rule by its stable id inside the mutation, so a row whose
    /// index moved cannot edit or delete a different rule.
    /// The one setting that makes Dayline write to a calendar. It says so.
    private var lunchHoldCard: some View {
        let writable = model.calendarService.calendars.filter(\.writable)
        let chosen = writable.first { $0.id == model.settings.lunchHoldCalendarID }
        return DlCard {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(text: "Lunch Hold").padding(.bottom, Space.xxs)
                ToggleRow(title: "Hold lunch in my calendar",
                          subtitle: "Keeps one busy \"Lunch\" event a day for the next two weeks, in the best free slot of your lunch window, so colleagues see the time as taken. It moves when a meeting lands on it and is removed when you switch this off. This is the only thing Dayline ever writes to a calendar.",
                          isOn: bind(\.lunchHoldEnabled))
                    .disabled(!model.calendarService.authorized)
                if model.settings.lunchHoldEnabled {
                    SettingRow("Calendar", subtitle: "Where the Lunch events are created. Pick your work calendar so others can see them.") {
                        Menu(chosen?.title ?? "Choose a calendar") {
                            ForEach(writable) { calendar in
                                Button("\(calendar.title) · \(calendar.source)") {
                                    model.updateSettings { $0.lunchHoldCalendarID = calendar.id }
                                }
                            }
                        }
                        .frame(width: 220)
                    }
                    Text(lunchHoldStatus(chosen: chosen != nil))
                        .font(.dlCaption)
                        .foregroundStyle(model.lunchHoldError == nil ? DL.muted : DL.critText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.xs)
                }
            }
        }
    }

    private func lunchHoldStatus(chosen: Bool) -> String {
        if !model.calendarService.authorized { return "Calendar access is needed first." }
        if !chosen { return "No calendar chosen yet, so nothing is written." }
        if let error = model.lunchHoldError { return "Could not write a lunch hold: \(error)" }
        return model.lunchHoldCount == 0
            ? "No holds yet. They appear after the next calendar refresh, on days with a free \(model.settings.lunchTargetMinutes)-minute slot in the lunch window."
            : "\(Fmt.count(model.lunchHoldCount, "lunch hold")) in the next two weeks."
    }

    private func updateStandingRule(_ id: String, _ mutate: @escaping (inout StandingRule) -> Void) {
        model.updateSettings { settings in
            guard let index = settings.standingRules.firstIndex(where: { $0.id == id }) else { return }
            mutate(&settings.standingRules[index])
        }
    }

    private var standingRulesCard: some View {
        DlCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    SectionHeader(text: "Standing-Call Rules")
                    Spacer()
                    Text("Include and exclude match on title, length, attendees or recurrence.")
                        .font(.dlCaption).foregroundStyle(DL.muted)
                }
                ForEach(model.settings.standingRules) { rule in
                    HStack(spacing: Space.xs) {
                        Toggle("Enable rule \(rule.summary)", isOn: Binding(
                            get: { rule.enabled },
                            set: { value in updateStandingRule(rule.id) { $0.enabled = value } }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.mini)
                        .tint(DL.calm)
                        Toggle("Exclude", isOn: Binding(
                            get: { rule.isExclude },
                            set: { value in updateStandingRule(rule.id) { $0.isExclude = value } }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.dlCaption)
                        .tint(DL.calm)
                        Text(rule.kind.title)
                            .font(.dlCaption)
                            .frame(width: 100, alignment: .leading)
                        if rule.kind == .titleContains {
                            TextField("Title contains", text: Binding(
                                get: { rule.textValue },
                                set: { value in updateStandingRule(rule.id) { $0.textValue = value } }
                            ))
                            .textFieldStyle(.plain)
                            .font(.dlCaption)
                            .padding(.horizontal, Space.xs)
                            .padding(.vertical, Space.xxs)
                            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                            .frame(width: 150)
                        } else if rule.kind == .recurring {
                            Text(rule.numberValue == 0 ? "Any recurrence" : "At least \(rule.numberValue)×")
                                .font(.dlCaption).foregroundStyle(DL.muted)
                        } else {
                            numberField(Binding(
                                get: { rule.numberValue },
                                set: { value in updateStandingRule(rule.id) { $0.numberValue = value } }
                            ), width: 44)
                            Text(rule.kind == .minimumLength ? "min" : "people")
                                .font(.dlCaption).foregroundStyle(DL.muted)
                        }
                        Spacer()
                        Text(rule.summary)
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .lineLimit(1)
                        Button {
                            model.updateSettings { settings in
                                settings.standingRules.removeAll { $0.id == rule.id }
                            }
                        } label: {
                            Image(systemName: "trash").font(.system(size: 9.5))
                        }
                        .buttonStyle(PressableIconStyle())
                        .foregroundStyle(DL.muted)
                        .accessibilityLabel("Delete rule \(rule.summary)")
                    }
                    .padding(.vertical, Space.xxs)
                }
                HStack {
                    Menu("Add Rule") {
                        ForEach(StandingRuleKind.allCases) { kind in
                            Button(kind.title) {
                                model.updateSettings { $0.standingRules.append(StandingRule(kind: kind)) }
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 90)
                    Spacer()
                    Text("\(model.settings.standingRules.filter(\.enabled).count) active")
                        .font(.dlCaption).foregroundStyle(DL.muted)
                }
            }
        }
    }

    // MARK: - Garmin

    private var garminTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        SectionHeader(text: "Connection")
                        Spacer()
                        Chip(text: model.settings.garmin.connected ? model.relativeSyncText() : "Not connected",
                             style: model.settings.garmin.connected ? .accent : .plain)
                    }
                    if model.settings.garmin.connected {
                        Text(model.settings.garmin.email.isEmpty ? "Signed in." : "Signed in as \(model.settings.garmin.email).")
                            .font(.dlBody)
                        HStack {
                            Button(model.garminBusy ? "Syncing…" : "Sync Now") {
                                model.syncGarminIfPossible(force: true)
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(model.garminBusy)
                            Button("Sign Out") { model.disconnectGarmin() }
                                .buttonStyle(SecondaryButtonStyle())
                            Spacer()
                            if let last = model.settings.garmin.lastLoginAt {
                                Text("Since \(Fmt.dayMonthYear.string(from: last))")
                                    .font(.dlCaption).foregroundStyle(DL.muted)
                            }
                        }
                    } else {
                        Text("The password goes straight to Garmin through the bundled helper. Only the session token is kept, in the Keychain.")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: Space.xs) {
                            TextField("Garmin email", text: $ui.garminEmail)
                                .textFieldStyle(.plain)
                                .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                                .frame(width: 210)
                            SecureField("Password", text: $ui.garminPassword)
                                .textFieldStyle(.plain)
                                .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                                .frame(width: 170)
                            Button(model.garminBusy ? "Signing In…" : "Connect") {
                                model.connectGarmin(email: ui.garminEmail, password: ui.garminPassword)
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(model.garminBusy || ui.garminEmail.isEmpty || ui.garminPassword.isEmpty)
                        }
                        if model.garminMFA != nil {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text("Garmin emailed you a one-time code. Enter it to finish signing in.")
                                    .font(.dlCaption)
                                    .foregroundStyle(DL.muted)
                                HStack(spacing: Space.xs) {
                                    Text("Two-factor code").font(.dlBody)
                                    TextField("123456", text: $ui.garminMFA)
                                        .textFieldStyle(.plain)
                                        .frame(width: 90)
                                        .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                                        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                                    Button("Submit") {
                                        model.submitGarminMFA(code: ui.garminMFA, email: ui.garminEmail, password: ui.garminPassword)
                                    }
                                    .buttonStyle(PrimaryButtonStyle())
                                    .disabled(model.garminBusy
                                              || ui.garminEmail.trimmingCharacters(in: .whitespaces).isEmpty
                                              || ui.garminMFA.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                        }
                        if let error = model.garminError ?? model.settings.garmin.lastError {
                            Text(error).font(.dlCaption).foregroundStyle(DL.critText)
                        }
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Sync and Thresholds").padding(.bottom, Space.xxs)
                    if let device = model.state.lastDeviceSync {
                        SettingRow("Last device sync", subtitle: "Reported by the Garmin helper.") {
                            Text(device).font(.dlCaption.monospacedDigit()).foregroundStyle(DL.muted)
                        }
                    }
                    if !model.state.lastGarminWarnings.isEmpty {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            ForEach(Array(model.state.lastGarminWarnings.enumerated()), id: \.offset) { _, warning in
                                HStack(alignment: .top, spacing: Space.xs) {
                                    Image(systemName: "exclamationmark.triangle")
                                        .font(.system(size: 10))
                                        .foregroundStyle(DL.warn)
                                    Text(warning)
                                        .font(.dlCaption)
                                        .foregroundStyle(DL.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(.vertical, Space.xs)
                    }
                    SettingRow("Sync every", subtitle: "Stress and Body Battery refresh in the background.") {
                        HStack(spacing: Space.xs) {
                            numberField(bind(\.garmin.syncMinutes))
                            Text("min").font(.dlCaption).foregroundStyle(DL.muted)
                        }
                    }
                    SettingRow("High stress", subtitle: "At or above this, breathing is offered before movement.") {
                        numberField(bind(\.garmin.stressHigh))
                    }
                    SettingRow("Low Body Battery", subtitle: "At or below this, lighter breaks are preferred.") {
                        numberField(bind(\.garmin.batteryLow))
                    }
                    ToggleRow(title: "Use sleep and HRV",
                              subtitle: "A short night lightens the day's first break.",
                              isOn: bind(\.garmin.useSleepAndHRV))
                }
            }

            NoticeCard(title: "Read-only, and optional",
                       message: "Without Garmin the engine still times breaks from the calendar and Mac activity. Garmin only adds stress, Body Battery and sleep context.")
        }
    }

    // MARK: - Journal

    // MARK: - AI

    private var aiTab: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Provider").padding(.bottom, Space.xxs)
                    SettingRow("Provider", subtitle: "Bring your own key. Nothing routes through a Dayline server.") {
                        SegmentedPicker(options: AIProvider.allCases.map { ($0, $0.shortTitle) },
                                        selection: Binding(
                                            get: { model.settings.ai.provider },
                                            set: { value in
                                                model.updateSettings { settings in
                                                    settings.ai.provider = value
                                                    settings.ai.model = value.defaultModel
                                                }
                                                ui.apiKeyDraft = model.storedAPIKey()
                                                ui.aiTestResult = nil
                                            }
                                        ))
                            .frame(width: 300)
                    }
                    SettingRow("Model", subtitle: "Any model ID the provider accepts.") {
                        TextField("Model", text: bind(\.ai.model))
                            .textFieldStyle(.plain)
                            .font(.dlBody.monospaced())
                            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                            .frame(width: 210)
                    }
                    if model.settings.ai.provider == .custom {
                        SettingRow("Base URL", subtitle: "OpenAI-compatible endpoint, for example http://localhost:11434/v1") {
                            TextField("https://…/v1", text: bind(\.ai.baseURL))
                                .textFieldStyle(.plain)
                                .font(.dlCaption.monospaced())
                                .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                                .frame(width: 240)
                        }
                    }
                    SettingRow("API key", subtitle: "Stored in the macOS Keychain, never in the state file.") {
                        HStack(spacing: Space.xs) {
                            Group {
                                if ui.showKey {
                                    TextField("sk-…", text: $ui.apiKeyDraft)
                                } else {
                                    SecureField("sk-…", text: $ui.apiKeyDraft)
                                }
                            }
                            .textFieldStyle(.plain)
                            .font(.dlCaption.monospaced())
                            .frame(width: 170)
                            Button(ui.showKey ? "Hide" : "Show") { ui.showKey.toggle() }
                                .buttonStyle(.plain)
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                            Button("Save") {
                                if model.saveAPIKey(ui.apiKeyDraft) {
                                    ui.aiTestResult = "Key saved."
                                    ui.aiTestFailed = false
                                } else {
                                    ui.aiTestResult = model.aiError ?? "Could not save the key."
                                    ui.aiTestFailed = true
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.dlCaption.weight(.semibold))
                            .foregroundStyle(DL.accentText)
                            .fixedSize()
                        }
                    }
                    HStack(spacing: Space.xs) {
                        Button(model.aiBusy ? "Testing…" : "Test Connection") {
                            guard model.saveAPIKey(ui.apiKeyDraft) else {
                                ui.aiTestResult = model.aiError ?? "Could not save the key."
                                ui.aiTestFailed = true
                                return
                            }
                            model.testAIConnection { message in
                                ui.aiTestResult = message ?? model.aiError ?? "Failed."
                                ui.aiTestFailed = message == nil
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.aiBusy)
                        if let result = ui.aiTestResult {
                            Text(result)
                                .font(.dlCaption)
                                .foregroundStyle(ui.aiTestFailed ? DL.critText : DL.accentText)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    .padding(.top, Space.xs)
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "Break Planning").padding(.bottom, Space.xxs)
                    ToggleRow(title: "Morning break plan",
                              subtitle: "One request a day. The plan suggests exercises for today's free gaps; the timer and escalation stay local.",
                              isOn: bind(\.ai.breakPlanning))
                    ToggleRow(title: "Ask on demand",
                              subtitle: "A button in the popover for a fresh suggestion when the plan is stale or does not fit.",
                              isOn: bind(\.ai.onDemandBreakAdvice))
                        .disabled(!model.settings.ai.breakPlanning)
                        .opacity(model.settings.ai.breakPlanning ? 1 : 0.5)
                    ToggleRow(title: "Let the plan choose the exercise",
                              subtitle: "Off is shadow mode: the plan is shown but the rules still choose. On, a planned exercise replaces the rules' pick. Lunch, high stress, low Body Battery and poor sleep still decide first.",
                              isOn: bind(\.ai.applyBreakPlan))
                        .disabled(!model.settings.ai.breakPlanning)
                        .opacity(model.settings.ai.breakPlanning ? 1 : 0.5)
                    if model.settings.ai.breakPlanning {
                        Text(ShadowAgreement(plans: Array(model.state.breakPlans.values)).summary)
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, Space.xs)
                    }
                    Text(model.breakPlanStatusText)
                        .font(.dlCaption)
                        .foregroundStyle(model.state.lastBreakPlanAttempt?.outcome.isFailure == true
                                         ? DL.muted : DL.accentText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.xs)
                    if model.planBusy {
                        HStack(spacing: Space.xs) {
                            ProgressView().controlSize(.small)
                            Text("Planning today's breaks…")
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                        }
                        .padding(.top, Space.xxs)
                    }
                }
            }

            DlCard {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(text: "What Leaves This Mac").padding(.bottom, Space.xxs)
                    ToggleRow(title: "Journal text",
                              subtitle: "Include the words you wrote in prompts and entries.",
                              isOn: bind(\.ai.shareJournalText))
                    ToggleRow(title: "Calendar titles",
                              subtitle: "Off by default. Durations and counts are always shared.",
                              isOn: bind(\.ai.shareCalendarTitles))
                    ToggleRow(title: "Weekly insight",
                              subtitle: "One automatic summary at the end of the week.",
                              isOn: bind(\.ai.weeklyInsights))
                    ToggleRow(title: "Reflection paragraph",
                              subtitle: "After you save an end-of-day reflection, one request writes a short paragraph about that day into the journal entry. It sends that day's aggregates, and your words only if Journal text is on.",
                              isOn: bind(\.ai.reflectionParagraph))
                }
            }

            NoticeCard(title: "Never sent",
                       message: "Check-in notes, event attendees, event descriptions, Garmin raw samples and your journal stay local unless the journal toggle says otherwise. With the morning plan on, Dayline sends the same daily aggregates plus today's free gaps, current stress and Body Battery, the mood words and drivers you picked from Dayline's lists (a word you typed yourself stays local), and the names of your available exercises, including custom ones.",
                       tone: .calm)
        }
    }

    // MARK: - General

    // MARK: Health

    var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return version == "dev" ? "dev" : "\(version) (\(build))"
    }

    var healthCheckRows: some View {
        VStack(spacing: 0) {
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
    }

    private func healthRow(_ title: String, value: String, ok: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Circle()
                .fill(ok ? DL.calm : DL.warnFill)
                .frame(width: 6, height: 6)
            Text(title)
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.dlCaption.monospaced())
                .foregroundStyle(ok ? DL.ink : DL.warn)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
        .padding(.vertical, Space.xxs)
        .overlay(alignment: .bottom) { Rectangle().fill(DL.line.opacity(0.6)).frame(height: 1) }
    }

    private func byteLabel(for url: URL) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int else { return "Missing" }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}
