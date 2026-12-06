import DaylineCore
import SwiftUI

/// The one place the notification permission is asked for, shown as
/// Connected once macOS remembers a yes, and as a link to System Settings once
/// it remembers a no. A failed request always leaves a visible explanation.
struct NotificationPermissionControl: View {
    @ObservedObject var notifications: NotificationService
    var request: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: Space.xxs) {
            if notifications.authorized {
                Text("Connected")
                    .font(.dlBody.weight(.semibold))
                    .foregroundStyle(DL.faint)
            } else if notifications.denied {
                Button("Open Settings") {
                    notifications.openSettings()
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                Button("Allow Notifications", action: request)
                    .buttonStyle(SecondaryButtonStyle())
            }
            if let message = message {
                Text(message)
                    .font(.dlCaption)
                    .foregroundStyle(DL.warn)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 230, alignment: .trailing)
            }
        }
        .onAppear { notifications.refreshStatus() }
    }

    private var message: String? {
        if notifications.authorized { return nil }
        if let error = notifications.lastError { return error }
        if notifications.denied {
            return "macOS remembers a no for Dayline. Turn notifications on in System Settings."
        }
        return nil
    }
}
