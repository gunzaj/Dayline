import DaylineCore
import SwiftUI

// What a screen shows when the thing it depends on is missing. Each says what
// is wrong in one line and offers the one action that fixes it.

/// For a screen that needs the calendar when Dayline cannot read it. Draws
/// nothing once access is granted, and nothing over the sample data.
struct CalendarAccessState: View {
    @EnvironmentObject private var model: AppModel
    var compact = false

    /// True when there is something to say.
    static func applies(to model: AppModel) -> Bool {
        !model.settings.showDemoData && !model.calendarService.authorized
    }

    var body: some View {
        if !Self.applies(to: model) {
            EmptyView()
        } else if model.calendarService.accessDenied {
            // macOS remembers a no and never asks again.
            EmptyStateView(symbol: "calendar.badge.exclamationmark",
                           title: "Dayline Cannot See Your Calendar",
                           message: "Calendar access was turned down, so meetings are missing and breaks follow your work hours alone.",
                           actionTitle: "Open Privacy Settings…",
                           action: { model.openCalendarPrivacySettings() },
                           compact: compact)
        } else {
            EmptyStateView(symbol: "calendar.badge.plus",
                           title: "Connect Your Calendar",
                           message: "Dayline reads your meetings to find the gaps between them. It never edits an event.",
                           actionTitle: "Allow Calendar Access…",
                           action: { model.requestCalendarAccess() },
                           compact: compact)
        }
    }
}

/// For a chart or table that needs Garmin readings and has none.
struct GarminState: View {
    @EnvironmentObject private var model: AppModel
    /// Finishes "Connect Garmin to …".
    var purpose: String
    var compact = false

    var body: some View {
        if model.settings.garmin.connected {
            EmptyStateView(symbol: "wifi.exclamationmark",
                           title: "No Garmin Readings",
                           message: model.garminError ?? model.settings.garmin.lastError
                                ?? "Nothing has synced for this day yet.",
                           actionTitle: model.garminBusy ? "Syncing…" : "Retry",
                           action: { model.syncGarminIfPossible(force: true) },
                           compact: compact)
        } else {
            EmptyStateView(symbol: "waveform.path.ecg",
                           title: "Garmin Is Not Set Up",
                           message: "Connect Garmin to \(purpose). It is optional and read-only.",
                           actionTitle: "Set Up Garmin…",
                           action: { model.openSettings(tab: .garmin) },
                           compact: compact)
        }
    }
}

/// For anything the AI writes when there is no key to ask with.
struct AIKeyState: View {
    @EnvironmentObject private var model: AppModel
    var compact = false

    static func applies(to model: AppModel) -> Bool {
        model.settings.ai.provider != .custom && model.storedAPIKey().isEmpty
    }

    var body: some View {
        EmptyStateView(symbol: "key",
                       title: "Add an API Key",
                       message: "Insights are written by the AI provider you choose, with your own key. Only daily aggregates and the text you allow leave this Mac.",
                       actionTitle: "Add Key…",
                       action: { model.openSettings(tab: .ai) },
                       compact: compact)
    }
}
