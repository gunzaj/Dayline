import DaylineCore
import SwiftUI

// MARK: - Garmin tab

extension SettingsView {
    @ViewBuilder
    var garminTab: some View {
        garminConnectionSection
        garminSyncSection
    }

    private var garminConnectionSection: some View {
        Section {
            LabeledContent("Status") {
                Text(model.settings.garmin.connected ? model.relativeSyncText() : "Not connected")
            }
            if model.settings.garmin.connected {
                garminSignedInRows
            } else {
                garminSignInRows
            }
        } header: {
            Text("Connection")
        } footer: {
            Text("Read-only, and optional. Without Garmin the engine still times breaks from the calendar and Mac activity. Garmin only adds stress, Body Battery and sleep context.")
        }
    }

    @ViewBuilder
    private var garminSignedInRows: some View {
        Text(model.settings.garmin.email.isEmpty ? "Signed in." : "Signed in as \(model.settings.garmin.email).")
        HStack(spacing: Space.xs) {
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
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
        }
        if let error = model.garminError ?? model.settings.garmin.lastError {
            // A connected account that stopped syncing says why. Sync Now
            // above is the retry.
            caption(error, color: DL.critText)
        }
    }

    @ViewBuilder
    private var garminSignInRows: some View {
        caption("The password goes straight to Garmin through the bundled helper. Only the session token is kept, in the Keychain.")
        TextField("Garmin email", text: $ui.garminEmail)
        SecureField("Password", text: $ui.garminPassword)
        HStack(spacing: Space.xs) {
            Button(model.garminBusy ? "Signing In…" : "Connect") {
                model.connectGarmin(email: ui.garminEmail, password: ui.garminPassword)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.garminBusy || ui.garminEmail.isEmpty || ui.garminPassword.isEmpty)
            Spacer()
        }
        if model.garminMFA != nil {
            caption("Garmin emailed you a one-time code. Enter it to finish signing in.")
            TextField("Two-factor code", text: $ui.garminMFA, prompt: Text("123456"))
            HStack(spacing: Space.xs) {
                Button("Submit") {
                    model.submitGarminMFA(code: ui.garminMFA, email: ui.garminEmail, password: ui.garminPassword)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.garminBusy
                          || ui.garminEmail.trimmingCharacters(in: .whitespaces).isEmpty
                          || ui.garminMFA.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
            }
        }
        if let error = model.garminError ?? model.settings.garmin.lastError {
            caption(error, color: DL.critText)
        }
    }

    private var garminSyncSection: some View {
        Section("Sync and Thresholds") {
            if let device = model.state.lastDeviceSync {
                FormRow("Last device sync", subtitle: "Reported by the Garmin helper.") {
                    Text(device).monospacedDigit()
                }
            }
            ForEach(Array(model.state.lastGarminWarnings.enumerated()), id: \.offset) { _, warning in
                Label {
                    caption(warning)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(DL.warn)
                }
            }
            FormRow("Sync every", subtitle: "Stress and Body Battery refresh in the background.") {
                HStack(spacing: Space.xs) {
                    numberField(bind(\.garmin.syncMinutes))
                    unitLabel("min")
                }
            }
            FormRow("High stress", subtitle: "At or above this, breathing is offered before movement.") {
                numberField(bind(\.garmin.stressHigh))
            }
            FormRow("Low Body Battery", subtitle: "At or below this, lighter breaks are preferred.") {
                numberField(bind(\.garmin.batteryLow))
            }
            FormSwitch(title: "Use sleep and HRV",
                       subtitle: "A short night lightens the day's first break.",
                       isOn: bind(\.garmin.useSleepAndHRV))
        }
    }
}

// MARK: - AI tab

extension SettingsView {
    @ViewBuilder
    var aiTab: some View {
        aiProviderSection
        aiPlanningSection
        aiSharingSection
        aiWritingSection
    }

    private var aiProviderSection: some View {
        Section("Provider") {
            Picker(selection: Binding(
                get: { model.settings.ai.provider },
                set: { value in
                    model.updateSettings { settings in
                        settings.ai.provider = value
                        settings.ai.model = value.defaultModel
                    }
                    ui.apiKeyDraft = model.storedAPIKey()
                    ui.aiTestResult = nil
                }
            )) {
                ForEach(AIProvider.allCases) { provider in
                    Text(provider.shortTitle).tag(provider)
                }
            } label: {
                Text("Provider")
                Text("Bring your own key. Nothing routes through a Dayline server.")
            }
            .pickerStyle(.segmented)

            FormRow("Model", subtitle: "Any model ID the provider accepts.") {
                TextField("Model", text: bind(\.ai.model))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.dlBody.monospaced())
                    .frame(minWidth: 140, maxWidth: 240)
            }
            if model.settings.ai.provider == .custom {
                FormRow("Base URL", subtitle: "OpenAI-compatible endpoint, for example http://localhost:11434/v1") {
                    TextField("Base URL", text: bind(\.ai.baseURL), prompt: Text("https://…/v1"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .font(.dlCaption.monospaced())
                        .frame(minWidth: 140, maxWidth: 260)
                }
            }
            FormRow("API key", subtitle: "Stored in the macOS Keychain, never in the state file.") {
                HStack(spacing: Space.xs) {
                    Group {
                        if ui.showKey {
                            TextField("API key", text: $ui.apiKeyDraft, prompt: Text("sk-…"))
                        } else {
                            SecureField("API key", text: $ui.apiKeyDraft, prompt: Text("sk-…"))
                        }
                    }
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.dlCaption.monospaced())
                    .frame(minWidth: 120, maxWidth: 200)
                    Button(ui.showKey ? "Hide" : "Show") { ui.showKey.toggle() }
                        .buttonStyle(LinkButtonStyle())
                        .fixedSize()
                    Button("Save") {
                        if model.saveAPIKey(ui.apiKeyDraft) {
                            ui.aiTestResult = "Key saved."
                            ui.aiTestFailed = false
                        } else {
                            ui.aiTestResult = model.aiError ?? "Could not save the key."
                            ui.aiTestFailed = true
                        }
                    }
                    .buttonStyle(LinkButtonStyle())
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
        }
    }

    /// The switch turns planning on; the two checkboxes under it pick how the
    /// plan is used, and are dimmed while it is off.
    private var aiPlanningSection: some View {
        Section("Break Planning") {
            FormSwitch(title: "Morning break plan",
                       subtitle: "One request a day. The plan suggests exercises for today's free gaps; the timer and escalation stay local.",
                       isOn: bind(\.ai.breakPlanning))
            FormCheckbox(title: "Ask on demand",
                         subtitle: "A button in the popover for a fresh suggestion when the plan is stale or does not fit.",
                         isOn: bind(\.ai.onDemandBreakAdvice))
                .disabled(!model.settings.ai.breakPlanning)
            FormCheckbox(title: "Let the plan choose the exercise",
                         subtitle: "Off is shadow mode: the plan is shown but the rules still choose. On, a planned exercise replaces the rules' pick. Lunch, high stress, low Body Battery and poor sleep still decide first.",
                         isOn: bind(\.ai.applyBreakPlan))
                .disabled(!model.settings.ai.breakPlanning)
            if model.settings.ai.breakPlanning {
                caption(ShadowAgreement(plans: Array(model.state.breakPlans.values)).summary)
            }
            caption(model.breakPlanStatusText,
                    color: model.state.lastBreakPlanAttempt?.outcome.isFailure == true ? DL.muted : DL.accentText)
            if model.planBusy {
                HStack(spacing: Space.xs) {
                    ProgressView().controlSize(.small)
                    caption("Planning today's breaks…")
                }
            }
        }
    }

    /// What is sent is a pick from a list, so these are checkboxes.
    private var aiSharingSection: some View {
        Section {
            FormCheckbox(title: "Journal text",
                         subtitle: "Include the words you wrote in prompts and entries.",
                         isOn: bind(\.ai.shareJournalText))
            FormCheckbox(title: "Calendar titles",
                         subtitle: "Off by default. Durations and counts are always shared.",
                         isOn: bind(\.ai.shareCalendarTitles))
        } header: {
            Text("What Leaves This Mac")
        } footer: {
            Text("Never sent: check-in notes, event attendees, event descriptions, Garmin raw samples and your journal, unless Journal text is ticked. With the morning plan on, Dayline sends the same daily aggregates plus today's free gaps, current stress and Body Battery, the mood words and drivers you picked from Dayline's lists (a word you typed yourself stays local), and the names of your available exercises, including custom ones.")
        }
    }

    private var aiWritingSection: some View {
        Section("Written for You") {
            FormSwitch(title: "Weekly insight",
                       subtitle: "One automatic summary at the end of the week.",
                       isOn: bind(\.ai.weeklyInsights))
            FormSwitch(title: "Reflection paragraph",
                       subtitle: "After you save an end-of-day reflection, one request writes a short paragraph about that day into the journal entry. It sends that day's aggregates, and your words only if Journal text is on.",
                       isOn: bind(\.ai.reflectionParagraph))
        }
    }
}
