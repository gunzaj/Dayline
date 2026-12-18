import AppKit
import DaylineCore
import SwiftUI

// MARK: - Calendar tab

extension SettingsView {
    @ViewBuilder
    var calendarTab: some View {
        calendarAccessSection
        if !model.calendarService.calendars.isEmpty {
            calendarListSection
        }
        lunchHoldCard
        meetingRulesSection
        meetingLoadSection
        standingRulesCard
    }

    private var calendarStatus: String {
        if model.calendarService.authorized {
            return model.settings.lunchHoldEnabled ? "Reads, writes lunch only" : "Read-only access"
        }
        return model.calendarService.accessDenied ? "Denied" : "Not requested"
    }

    private var calendarAccessSection: some View {
        Section {
            LabeledContent("Status") {
                Text(calendarStatus)
                    .foregroundStyle(model.calendarService.accessDenied ? DL.critText : DL.muted)
            }
            HStack(spacing: Space.xs) {
                if model.calendarService.accessDenied {
                    // macOS remembers a no and never asks again: the only way
                    // back is the Privacy pane.
                    Button("Open Privacy Settings…") { model.openCalendarPrivacySettings() }
                        .buttonStyle(PrimaryButtonStyle())
                } else if !model.calendarService.authorized {
                    Button("Request Access") { model.requestCalendarAccess() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                Button("Refresh Now") { model.refreshCalendar(force: true) }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Text(model.lastSyncedText)
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            if let error = model.calendarService.lastError {
                caption(error, color: DL.critText)
            }
        } header: {
            Text("Access")
        } footer: {
            Text(model.settings.lunchHoldEnabled
                 ? "Dayline reads event times, titles, attendee counts and your response to find gaps and count meetings. It creates and moves its own Lunch events and never touches anyone else's."
                 : "Dayline reads event times, titles, attendee counts and your response to find gaps and count meetings. It never creates, edits or deletes an event.")
        }
    }

    /// The checkboxes already show which calendars are on; this line should
    /// say what that selection means, not repeat the rule at every setting.
    private var calendarSelectionHint: String {
        if model.settings.hasNoCalendars { return "No calendars selected" }
        let all = model.calendarService.calendars.count
        let chosen = model.settings.selectedCalendarIDs.filter { !$0.isEmpty }.count
        if chosen == 0 { return all > 0 ? "All calendars included" : "No calendars found" }
        return "\(chosen) of \(all) included"
    }

    private var calendarListSection: some View {
        Section {
            ForEach(model.calendarService.calendars, id: \.id) { calendar in
                Toggle(isOn: calendarIncluded(calendar)) {
                    HStack(spacing: Space.xs) {
                        Circle()
                            .fill(Color(nsColor: calendar.color))
                            .frame(width: 8, height: 8)
                        Text(calendar.title)
                        Text(calendar.source)
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                    }
                }
                .toggleStyle(.checkbox)
                .accessibilityLabel("Include \(calendar.title) from \(calendar.source)")
            }
        } header: {
            Text("Calendars")
        } footer: {
            Text(calendarSelectionHint)
        }
    }

    private func calendarIncluded(_ calendar: CalendarInfo) -> Binding<Bool> {
        Binding(
            get: {
                !model.settings.hasNoCalendars
                    && (model.settings.selectedCalendarIDs.isEmpty
                        || model.settings.selectedCalendarIDs.contains(calendar.id))
            },
            set: { on in
                let allIDs = model.calendarService.calendars.map(\.id)
                model.updateSettings { settings in
                    if on {
                        if settings.hasNoCalendars {
                            // Nothing was selected, so turn on just this one.
                            settings.selectedCalendarIDs = [calendar.id]
                        } else if !settings.selectedCalendarIDs.isEmpty,
                                  !settings.selectedCalendarIDs.contains(calendar.id) {
                            settings.selectedCalendarIDs.append(calendar.id)
                        }
                        // An empty list already means all.
                    } else {
                        // Empty means all, so unchecking one has to name
                        // every other calendar.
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
        )
    }

    /// The one setting that makes Dayline write to a calendar. It says so.
    private var lunchHoldCard: some View {
        let writable = model.calendarService.calendars.filter(\.writable)
        let chosen = writable.first { $0.id == model.settings.lunchHoldCalendarID }
        return Section("Lunch Hold") {
            FormSwitch(title: "Hold lunch in my calendar",
                       subtitle: "Keeps one busy \"Lunch\" event a day for the next two weeks, in the best free slot of your lunch window, so colleagues see the time as taken. It moves when a meeting lands on it and is removed when you switch this off. This is the only thing Dayline ever writes to a calendar.",
                       isOn: bind(\.lunchHoldEnabled))
                .disabled(!model.calendarService.authorized)
            if model.settings.lunchHoldEnabled {
                FormRow("Calendar", subtitle: "Where the Lunch events are created. Pick your work calendar so others can see them.") {
                    Menu(chosen?.title ?? "Choose a Calendar") {
                        ForEach(writable) { calendar in
                            Button("\(calendar.title) · \(calendar.source)") {
                                model.updateSettings { $0.lunchHoldCalendarID = calendar.id }
                            }
                        }
                    }
                    .fixedSize()
                }
                caption(lunchHoldStatus(chosen: chosen != nil),
                        color: model.lunchHoldError == nil ? DL.muted : DL.critText)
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

    private var meetingRulesSection: some View {
        Section("Meeting Rules") {
            FormRow("Long meeting", subtitle: "A meeting at least this long asks for a break in the next gap.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.longMeetingMinutes))
                    unitLabel("min")
                }
            }
            FormRow("Back-to-back run", subtitle: "A run of meetings at least this long is treated as one block.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.backToBackMinutes))
                    unitLabel("min")
                }
            }
            FormSwitch(title: "Ignore all-day events",
                       subtitle: "All-day entries do not make the day busy.",
                       isOn: bind(\.ignoreAllDay))
        }
    }

    private var meetingLoadSection: some View {
        Section {
            FormRow("Warn about next week above", subtitle: "A warning appears when either limit is crossed.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.meetingWarningHours), width: 44)
                    unitLabel("h or")
                    numberField(bind(\.meetingWarningLoadPercent), width: 44)
                    unitLabel("%")
                }
            }
            FormSwitch(title: "Count calls detected from camera or microphone",
                       subtitle: "Only known call apps and browsers. A call must last at least the minimum below.",
                       isOn: bind(\.meetingCountDetectedCalls))
            FormRow("Minimum detected call", subtitle: "Shorter signals are treated as noise, not a call.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.meetingMinimumCallMinutes), width: 44)
                    unitLabel("min")
                }
            }
        } header: {
            Text("Meeting Load")
        } footer: {
            Text("Weeks use your workdays from Schedule. Load is measured against a fixed 40-hour week, so weeks stay comparable.")
        }
    }

    // MARK: Standing-call rules

    /// Resolve a rule by its stable id inside the mutation, so a row whose
    /// index moved cannot edit or delete a different rule.
    private func updateStandingRule(_ id: String, _ mutate: @escaping (inout StandingRule) -> Void) {
        model.updateSettings { settings in
            guard let index = settings.standingRules.firstIndex(where: { $0.id == id }) else { return }
            mutate(&settings.standingRules[index])
        }
    }

    private var standingRulesCard: some View {
        Section {
            Toggle(isOn: Binding(get: { model.settings.moveDuringCalls },
                                 set: { value in model.updateSettings { $0.moveDuringCalls = value } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Suggest moving in every call")
                    Text("Each call gets the walking pad or the standing desk. Dayline learns which from what you do in each meeting. Exclude rules still win.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
            }
            ForEach(model.settings.standingRules) { rule in
                standingRuleRow(rule)
            }
            HStack {
                Menu("Add Rule") {
                    ForEach(StandingRuleKind.allCases) { kind in
                        Button(kind.title) {
                            model.updateSettings { $0.standingRules.append(StandingRule(kind: kind)) }
                        }
                    }
                }
                .fixedSize()
                Spacer()
                Text("\(model.settings.standingRules.filter(\.enabled).count) active")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
        } header: {
            Text("Standing-Call Rules")
        } footer: {
            Text("A ticked rule is in use. Include and exclude match on title, length, attendees or recurrence.")
        }
    }

    /// A rule is an item in a list, so it is ticked, not switched. Include or
    /// exclude is a choice of two, so it is a pop-up.
    private func standingRuleRow(_ rule: StandingRule) -> some View {
        HStack(spacing: Space.xs) {
            Toggle("Use rule \(rule.summary)", isOn: Binding(
                get: { rule.enabled },
                set: { value in updateStandingRule(rule.id) { $0.enabled = value } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            Picker("Match", selection: Binding(
                get: { rule.isExclude },
                set: { value in updateStandingRule(rule.id) { $0.isExclude = value } }
            )) {
                Text("Include").tag(false)
                Text("Exclude").tag(true)
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel("Include or exclude matching calls")
            Text(rule.kind.title)
                .font(.dlBody)
                .lineLimit(1)
            if rule.kind == .titleContains {
                TextField("Title contains", text: Binding(
                    get: { rule.textValue },
                    set: { value in updateStandingRule(rule.id) { $0.textValue = value } }
                ))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 90, maxWidth: 170)
            } else if rule.kind == .recurring {
                unitLabel(rule.numberValue == 0 ? "Any recurrence" : "At least \(rule.numberValue)×")
            } else {
                numberField(Binding(
                    get: { rule.numberValue },
                    set: { value in updateStandingRule(rule.id) { $0.numberValue = value } }
                ), width: 44)
                unitLabel(rule.kind == .minimumLength ? "min" : "people")
            }
            Spacer(minLength: Space.xs)
            Button {
                model.updateSettings { settings in
                    settings.standingRules.removeAll { $0.id == rule.id }
                }
            } label: {
                Image(systemName: "trash").font(.system(size: 11))
            }
            .buttonStyle(PressableIconStyle())
            .foregroundStyle(DL.muted)
            .accessibilityLabel("Delete rule \(rule.summary)")
            .help("Delete this rule")
        }
        .help(rule.summary)
    }
}
