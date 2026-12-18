import AppKit
import DaylineCore
import SwiftUI

// MARK: - Activities tab

// One list for everything I want of an activity: what one session is, how
// often, and when it can happen. It replaces the activity targets, the
// per-exercise tweaks and the activity half of the Equipment tab.

extension SettingsView {
    @ViewBuilder
    var activitiesTab: some View {
        activityListSection
    }

    func activityBinding<T>(_ id: String, _ keyPath: WritableKeyPath<Activity, T>,
                            fallback: T) -> Binding<T> {
        Binding(get: { model.settings.activity(id)?[keyPath: keyPath] ?? fallback },
                set: { value in model.editActivity(id) { $0[keyPath: keyPath] = value } })
    }

    // MARK: The list

    private var activityListSection: some View {
        let paces = Dictionary(model.activityPaces.map { ($0.activity.group, $0) },
                               uniquingKeysWith: { first, _ in first })
        return Section {
            // An activity is what I want to do. Its options are the ways of
            // doing it: they share how often, and either one counts.
            ForEach(model.settings.activityGroups, id: \.id) { group in
                let grouped = group.options.count > 1
                if grouped {
                    groupRow(id: group.id, options: group.options, pace: paces[group.id])
                }
                ForEach(group.options) { activity in
                    activityRow(activity, pace: grouped ? nil : paces[group.id], isOption: grouped)
                    // The editor opens right under its row, in the list.
                    if ui.selectedActivityID == activity.id {
                        activitySessionSection(activity)
                        activityWhenSection(activity)
                        activityGuidanceSection(activity)
                    }
                }
            }
            HStack(spacing: Space.xs) {
                let removed = model.settings.starterActivities
                if removed.isEmpty {
                    Button("Add Activity…") { addNewActivity() }
                        .buttonStyle(SecondaryButtonStyle())
                        .help("Add an activity of your own")
                } else {
                    Menu("Add Activity") {
                        Button("New Activity…") { addNewActivity() }
                        Divider()
                        Section("From the Starter Set") {
                            ForEach(removed) { activity in
                                Button(activity.name) {
                                    model.updateSettings { $0.addStarterActivity(activity.id) }
                                }
                            }
                        }
                    }
                    .fixedSize()
                }
                Spacer()
            }
        } header: {
            Text("Your Activities")
        } footer: {
            Text("An activity can have several ways of doing it: standing at the desk or on the balance board, arm strength with push-ups or the hand grips. They share how often, either one counts, and a break offers whichever fits the moment. Use \"Part of\" in an option's editor to put it under another activity. A break offers the three activities that fit the moment best, picked from what is switched on here. Off keeps an activity startable by hand, and it is never suggested. Every activity can be edited or removed; the ones that came with Dayline can be brought back from Add Activity. Lunch keeps its own rule, under Breaks.")
        }
    }

    /// An activity with several options: its name, how often, and where it
    /// stands. The options follow, indented.
    private func groupRow(id group: String, options: [Activity], pace: ActivityPace?) -> some View {
        let lead = options[0]
        return HStack(spacing: Space.xs) {
            Image(systemName: "square.stack.3d.up")
                .frame(width: 18)
                .foregroundStyle(DL.accentText)
                .accessibilityHidden(true)
            TextField("Activity", text: activityBinding(lead.id, \.groupName, fallback: nil).nonNil,
                      prompt: Text("Activity"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .font(.dlBody.weight(.semibold))
                .frame(maxWidth: 170)
                .accessibilityLabel("Name of the activity")
            numberField(activityBinding(lead.id, \.count, fallback: 1), width: 40)
                .accessibilityLabel("How often")
            Picker("Per", selection: activityBinding(lead.id, \.period, fallback: .day)) {
                Text("per day").tag(TargetPeriod.day)
                Text("per week").tag(TargetPeriod.week)
            }
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: Space.xs)
            if let pace {
                Chip(text: pace.summary, style: pace.isMet ? .calm : (pace.isDue ? .warn : .plain))
            } else {
                Chip(text: "Off", style: .plain)
            }
            Button("Add Option…") {
                guard let id = model.addOwnActivity(name: "New Option") else { return }
                model.updateSettings { $0.moveActivity(id, toGroup: group) }
                ui.activityStepsDraft = ""
                ui.selectedActivityID = id
            }
            .help("Add another way of doing \(lead.activityName)")
        }
        .padding(.vertical, Space.xxs)
    }

    private func activityRow(_ activity: Activity, pace: ActivityPace?, isOption: Bool = false) -> some View {
        let available = model.settings.isAvailable(activity)
        let open = ui.selectedActivityID == activity.id
        return HStack(spacing: Space.xs) {
            if isOption { Spacer().frame(width: 22) }
            Toggle("Suggest \(activity.name)", isOn: activityBinding(activity.id, \.isOn, fallback: false))
                .toggleStyle(.checkbox)
                .labelsHidden()
            Image(systemName: activity.symbol)
                .frame(width: 18)
                .foregroundStyle(DL.muted)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.name.isEmpty ? "Unnamed" : activity.name)
                    .font(.dlBody.weight(.semibold))
                Text(available ? (isOption ? activity.optionSentence : activity.sentence)
                     : "Needs \(model.settings.equipmentName(for: activity) ?? "its equipment"), which is switched off under Equipment")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.xs)
            if !available {
                // Not the activity that is off: the thing it needs is.
                Chip(text: "Equipment off", style: .warn)
                Button("Turn On") { turnOnEquipment(for: activity) }
                    .help("Switch \(model.settings.equipmentName(for: activity) ?? "its equipment") back on")
            } else if isOption {
                if !activity.isOn { Chip(text: "Off", style: .plain) }
            } else if available, activity.isOn, let pace {
                Chip(text: pace.summary, style: pace.isMet ? .calm : (pace.isDue ? .warn : .plain))
            } else {
                Chip(text: "Off", style: .plain)
            }
            Button(open ? "Done" : "Edit…") {
                if open {
                    ui.selectedActivityID = nil
                } else {
                    ui.activityStepsDraft = activity.steps.joined(separator: "\n")
                    ui.selectedActivityID = activity.id
                }
            }
            .help(open ? "Hide the details of \(activity.name)" : "Set one session, how often and when")
        }
        .padding(.vertical, Space.xxs)
    }

    /// Switches the equipment an activity needs back on.
    private func turnOnEquipment(for activity: Activity) {
        guard let equipment = activity.equipment else { return }
        if let kind = EquipmentKind(rawValue: equipment) {
            if !model.usesBuiltInEquipment { model.setUsesBuiltInEquipment(true) }
            model.updateSettings {
                $0.addEquipment(kind)
                $0.setEquipment(kind, enabled: true)
            }
        } else {
            model.updateCustomEquipment(id: equipment) { $0.enabled = true }
        }
    }

    private func addNewActivity() {
        guard let id = model.addOwnActivity(name: "New Activity") else { return }
        ui.activityStepsDraft = ""
        ui.selectedActivityID = id
    }

    // MARK: One session

    private func editorHeader(_ text: String) -> some View {
        Text(text)
            .font(.dlCaption.weight(.semibold))
            .foregroundStyle(DL.accentText)
            .padding(.top, Space.xxs)
    }

    @ViewBuilder
    private func activitySessionSection(_ activity: Activity) -> some View {
        let id = activity.id
        Group {
            editorHeader("One session")
            FormRow("Name") {
                TextField("Name", text: activityBinding(id, \.name, fallback: ""), prompt: Text("Name"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .frame(maxWidth: 220)
            }
            Picker(selection: activityBinding(id, \.measure, fallback: .minutes)) {
                ForEach(ActivityMeasure.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Measured in")
                if activity.isBuiltIn {
                    Text("Reps use the rep counter. Minutes use the steps, or the guidance it came with.")
                }
            }
            .pickerStyle(.segmented)
            switch activity.measure {
            case .reps:
                Stepper(value: activityBinding(id, \.sets, fallback: 1), in: 1...10) {
                    LabeledContent("Sets", value: "\(activity.sets)")
                }
                Stepper(value: activityBinding(id, \.reps, fallback: 10), in: 1...200) {
                    LabeledContent("Reps per set", value: "\(activity.reps)")
                }
                if activity.sets > 1 {
                    FormRow("Rest between sets") {
                        HStack(spacing: Space.xs) {
                            numberField(Binding(
                                get: { activity.restSeconds ?? 30 },
                                set: { value in model.editActivity(id) { $0.restSeconds = value } }))
                            unitLabel("s")
                        }
                    }
                }
            case .minutes:
                FormRow("Minutes") {
                    HStack(spacing: Space.xs) {
                        numberField(activityBinding(id, \.minutes, fallback: 5))
                            .accessibilityLabel("Minutes of one session of \(activity.name)")
                        unitLabel("min")
                    }
                }
            }
            FormRow("One session", subtitle: "The amount the menu offers and the log starts from.") {
                Text(activity.measure == .reps ? "\(activity.dose) · about \(activity.sessionMinutes) min"
                     : activity.dose)
                    .monospacedDigit()
            }
            Picker(selection: Binding(
                get: { activity.group },
                set: { value in model.updateSettings { $0.moveActivity(id, toGroup: value) } })) {
                Text("An activity of its own")
                    .tag(model.settings.options(of: activity.group).count > 1
                         ? (id == activity.group ? "solo-" + id : id) : activity.group)
                ForEach(model.settings.activityGroups.filter { group in
                    group.id != id && !(group.id == activity.group && group.options.count == 1)
                }, id: \.id) { group in
                    Text("One way of doing: \(group.name)").tag(group.id)
                }
            } label: {
                Text("Part of")
                Text("Options of one activity share how often, and either one counts toward it.")
            }
            .fixedSize()
            FormRow(model.settings.options(of: activity.group).count > 1
                    ? "How often (\(activity.activityName))" : "How often",
                    subtitle: activity.isOn ? nil : "Off: startable by hand, never suggested.") {
                HStack(spacing: Space.xs) {
                    numberField(activityBinding(id, \.count, fallback: 1))
                        .accessibilityLabel("How often")
                        .disabled(!activity.isOn)
                    Picker("Per", selection: activityBinding(id, \.period, fallback: .day)) {
                        Text("per day").tag(TargetPeriod.day)
                        Text("per week").tag(TargetPeriod.week)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!activity.isOn)
                    Toggle("On", isOn: activityBinding(id, \.isOn, fallback: true))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(DL.calm)
                        .accessibilityLabel("Suggest \(activity.name)")
                }
            }
        }
    }

    // MARK: When it can happen

    @ViewBuilder
    private func activityWhenSection(_ activity: Activity) -> some View {
        let id = activity.id
        Group {
            editorHeader("When it can happen")
            Picker(selection: activityBinding(id, \.bestTime, fallback: .any)) {
                ForEach(BestTime.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Best time")
                Text("A preference. It moves the score, it does not block.")
            }
            .pickerStyle(.segmented)
            Picker(selection: activityBinding(id, \.place, fallback: .desk)) {
                ForEach(ActivityPlace.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Where")
                Text("Floor and away never show in a call.")
            }
            .pickerStyle(.segmented)
            Picker(selection: activityBinding(id, \.calls, fallback: .no)) {
                ForEach(CallFit.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("In calls")
                Text("1:1s and small calls count as camera on, large meetings as camera off.")
            }
            .pickerStyle(.segmented)
            .disabled(activity.place != .desk)
            Picker(selection: activityBinding(id, \.effort, fallback: .moderate)) {
                ForEach(Effort.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Effort")
                Text("Hard is held back on a low-energy day or under high stress.")
            }
            .pickerStyle(.segmented)
            Picker(selection: Binding(
                get: { activity.equipment ?? "" },
                set: { value in model.editActivity(id) { $0.equipment = value.isEmpty ? nil : value } })) {
                Text("None").tag("")
                ForEach(model.settings.equipment) { Text($0.displayName).tag($0.id.rawValue) }
                ForEach(model.settings.customEquipment) { Text($0.name).tag($0.id) }
            } label: {
                Text("Equipment")
                Text("Equipment you switch off hides its activities and keeps their history.")
            }
            .fixedSize()
            Picker(selection: Binding(
                get: { activity.resolvedMoving },
                set: { value in model.editActivity(id) { $0.moving = value } })) {
                ForEach(MovingCredit.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Counts as moving")
                Text("How much of a session counts toward the standing and walking goal.")
            }
            .pickerStyle(.segmented)
            Picker(selection: Binding(
                get: { activity.resolvedPosture },
                set: { value in model.editActivity(id) { $0.posture = value } })) {
                ForEach(Posture.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("In a call it is")
                Text("\"Move during calls\" offers the options that are standing or walking.")
            }
            .pickerStyle(.segmented)
            takeItRow(activity)
        }
    }

    /// What was learned from the breaks this activity was shown in.
    private func takeItRow(_ activity: Activity) -> some View {
        let rates = model.takeRates
        func part(_ morning: Bool) -> String {
            let tally = rates.tally(activity.id, morning: morning)
            let label = morning ? "before noon" : "after noon"
            guard tally.shows >= TakeRates.minimumShows else {
                return "\(label): shown \(tally.shows) of \(TakeRates.minimumShows) times, counts as 50%"
            }
            return "\(label): \(Int((rates.rate(activity.id, morning: morning) * 100).rounded()))% of \(tally.shows)"
        }
        return FormRow("You take it",
                       subtitle: model.settings.adaptToHabits
                        ? "How often you start it when it is shown, over the last four weeks."
                        : "\"Adapt to what you take and skip\" is off, so everything counts as 50%.") {
            VStack(alignment: .trailing, spacing: 2) {
                Text(part(true))
                Text(part(false))
            }
            .font(.dlCaption.monospacedDigit())
            .foregroundStyle(DL.muted)
        }
    }

    // MARK: Guidance

    @ViewBuilder
    private func activityGuidanceSection(_ activity: Activity) -> some View {
        let id = activity.id
        let library = ExerciseLibrary.find(id)
        Group {
            editorHeader("Guidance")
            if activity.measure == .minutes {
                Picker(selection: Binding(
                    get: { activity.exercise.guidance },
                    set: { value in model.editActivity(id) { $0.guidance = value } })) {
                    Text("Countdown").tag(GuidanceType.countdown)
                    Text("Step cards").tag(GuidanceType.stepCards)
                    Text("Breathing square").tag(GuidanceType.breathingSquare)
                    if !Activity.minuteGuidance.contains(activity.exercise.guidance) {
                        Text("As it came").tag(activity.exercise.guidance)
                    }
                } label: {
                    Text("Guided by")
                    Text("Reps always use the rep counter.")
                }
                .fixedSize()
            }
            if activity.measure == .minutes, activity.exercise.guidance == .breathingSquare {
                let breath = activity.breath ?? .box
                FormRow("Breathing rhythm", subtitle: "Seconds to inhale, hold, exhale and hold.") {
                    HStack(spacing: Space.xxs) {
                        breathField(id, breath, \.inhale, "Inhale")
                        breathField(id, breath, \.hold, "Hold")
                        breathField(id, breath, \.exhale, "Exhale")
                        breathField(id, breath, \.holdAfterExhale, "Hold after exhale")
                        unitLabel("s")
                    }
                }
            }
            if activity.kind == .balanceBoard, activity.measure == .minutes {
                FormRow("Intervals", subtitle: "Seconds of work, then rest. The rounds fill the session.") {
                    HStack(spacing: Space.xs) {
                        numberField(Binding(
                            get: { activity.intervalWork ?? IntervalPattern.balance.work },
                            set: { value in model.editActivity(id) { $0.intervalWork = value } }))
                        unitLabel("on")
                        numberField(Binding(
                            get: { activity.intervalRest ?? IntervalPattern.balance.rest },
                            set: { value in model.editActivity(id) { $0.intervalRest = value } }))
                        unitLabel("off")
                    }
                }
            }
            stepsEditor(
                text: Binding(
                    get: { ui.activityStepsDraft },
                    set: { value in
                        ui.activityStepsDraft = value
                        model.editActivity(id) { $0.steps = CustomEquipment.steps(fromText: value) }
                    }),
                label: "Steps for \(activity.name), one per line",
                caption: activity.isBuiltIn
                    ? "One step per line. Leave it empty for the built-in steps."
                    : "One step per line. A short session shows them as cards and moves you on.")
            HStack(spacing: Space.xs) {
                Button("Done") { ui.selectedActivityID = nil }
                    .buttonStyle(SecondaryButtonStyle())
                if let library {
                    Button("Reset to Default") {
                        let fresh = Activity.builtIn(library)
                        ui.activityStepsDraft = fresh.steps.joined(separator: "\n")
                        model.editActivity(id) { current in
                            var reset = fresh
                            // How often is mine to keep. Reset is about the session.
                            reset.count = current.count
                            reset.period = current.period
                            reset.isOn = current.isOn
                            current = reset
                        }
                    }
                    .help("Bring the session, rhythm and steps back as they came")
                }
                Spacer()
                Button("Remove Activity", role: .destructive) {
                    ui.selectedActivityID = nil
                    model.removeOwnActivity(id)
                }
                .help(library == nil ? "Sessions you already logged stay in your history"
                      : "Sessions you already logged stay in your history. Add Activity brings it back.")
            }
            .padding(.bottom, Space.xs)
        }
    }

    private func breathField(_ id: String, _ breath: BreathPattern,
                             _ keyPath: WritableKeyPath<BreathPattern, Int>, _ label: String) -> some View {
        numberField(Binding(
            get: { breath[keyPath: keyPath] },
            set: { value in
                model.editActivity(id) { activity in
                    var pattern = activity.breath ?? .box
                    pattern[keyPath: keyPath] = max(1, value)
                    activity.breath = pattern
                }
            }), width: 40)
        .accessibilityLabel(label)
        .help(label)
    }

    /// One step per line, kept as typed so Return makes a new line.
    func stepsEditor(text: Binding<String>, label: String, caption captionText: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Steps")
            TextEditor(text: text)
                .font(.dlBody)
                .scrollContentBackground(.hidden)
                .padding(Space.xxs)
                .frame(height: 84)
                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(DL.line, lineWidth: 1))
                .accessibilityLabel(label)
            caption(captionText)
        }
    }
}

private extension Binding where Value == String? {
    /// A text field over an optional name: empty is none.
    var nonNil: Binding<String> {
        Binding<String>(get: { wrappedValue ?? "" },
                        set: { wrappedValue = $0.isEmpty ? nil : $0 })
    }
}
