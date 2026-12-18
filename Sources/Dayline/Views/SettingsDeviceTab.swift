import DaylineCore
import SwiftUI

// MARK: - Desk display tab

extension SettingsView {
    @ViewBuilder
    var deviceTab: some View {
        Section {
            Toggle("Use a desk display", isOn: Binding(
                get: { model.settings.device.enabled },
                set: { model.setDeviceEnabled($0) }))
            if model.settings.device.enabled {
                LabeledContent("Status") {
                    Text(model.deviceConnection.label)
                }
                deviceHint
                if model.settings.device.peripheralID != nil {
                    HStack(spacing: Space.xs) {
                        Text(model.settings.device.peripheralName ?? "Dayline display")
                        Spacer()
                        Button("Forget This Display") { model.forgetDevice() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        } header: {
            Text("Connection")
        } footer: {
            Text("Optional. For a Waveshare ESP32-S3-Touch-AMOLED-1.75C running the Dayline firmware (see docs/DEVICE.md). Dayline remembers the first display it finds and talks to no other. Bluetooth is not used while this is off.")
        }

        Section {
            Toggle("Show meeting titles", isOn: bind(\.device.showMeetingTitles))
                .onChange(of: model.settings.device.showMeetingTitles) { _, _ in
                    model.syncDevice(force: true)
                }
        } header: {
            Text("Privacy")
        } footer: {
            Text("The display gets the time, the next break, the current or next meeting, the running session and today's break count, and nothing else. The link is short-range Bluetooth without encryption, so someone nearby with the right tools could read it. Turn titles off to send \"Meeting\" in their place.")
        }

        Section {
            caption("Swipe left or right on the display to move between Now, Next Meeting, Next Break and Actions. A due break, a running session and a finished timer take over the screen on their own, and box breathing shows the same square as the Mac.")
        } header: {
            Text("On the Display")
        }
    }

    @ViewBuilder
    private var deviceHint: some View {
        switch model.deviceConnection {
        case .bluetoothOff:
            caption("Turn Bluetooth on in Control Centre.", color: DL.warn)
        case .notAllowed:
            caption("Allow Dayline under System Settings › Privacy & Security › Bluetooth.", color: DL.warn)
        case .unavailable:
            caption("Run the app built with make build; the bare binary cannot use Bluetooth.", color: DL.warn)
        case .searching:
            caption("Keep the display powered and within a few metres. It shows \"Waiting for Mac\" until Dayline finds it.")
        case .off, .connecting, .connected:
            EmptyView()
        }
    }
}
