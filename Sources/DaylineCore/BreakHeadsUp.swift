import CoreGraphics
import Foundation

// The heads-up pill before a break (docs/SPEC-NOTCH-PILL.md). When it shows
// is a pure function of the engine's decision, the plan and the setting, so
// the checks can prove it without a window. It does not change when a break
// comes due, or the escalation after it.

/// A heads-up that a break is about to come due.
public struct BreakHeadsUp: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The next break.
        case upcoming
        /// A snoozed break coming back.
        case snoozeReturn
    }

    public var kind: Kind
    public var dueAt: Date
    /// The exercise the break will most likely be, when the engine knows it.
    public var exerciseTitle: String?

    public init(kind: Kind, dueAt: Date, exerciseTitle: String?) {
        self.kind = kind
        self.dueAt = dueAt
        self.exerciseTitle = exerciseTitle
    }

    /// The choices in Settings › Breaks › Escalation, in minutes. 0 is Off.
    public static let leadChoices = [0, 1, 2, 5]
    public static let defaultLead = 2
    /// How long the pill shows in full before it shrinks to a countdown.
    public static let introSeconds: TimeInterval = 6

    /// Whole minutes until the break, rounded up: "in 2 min" until it is due.
    public func minutesLeft(now: Date) -> Int {
        max(1, Int(ceil(dueAt.timeIntervalSince(now) / 60)))
    }

    /// "Break in 2 min · Box Breathing", or "Break back in 2 min · …".
    public func title(now: Date) -> String {
        let lead = kind == .snoozeReturn ? "Break back in" : "Break in"
        let base = "\(lead) \(minutesLeft(now: now)) min"
        return exerciseTitle.map { "\(base) · \($0)" } ?? base
    }

    /// The countdown the pill shrinks to: "1:43".
    public func countdown(now: Date) -> String {
        let seconds = max(0, Int(ceil(dueAt.timeIntervalSince(now))))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// What VoiceOver says, once: "Break in 2 minutes, Box Breathing".
    public func announcement(now: Date) -> String {
        let minutes = minutesLeft(now: now)
        let lead = kind == .snoozeReturn ? "Break back in" : "Break in"
        let base = "\(lead) \(minutes) \(minutes == 1 ? "minute" : "minutes")"
        return exerciseTitle.map { "\(base), \($0)" } ?? base
    }

    /// The heads-up to show now, or nil.
    ///
    /// It stays away for a meeting, a detected call or media that holds back
    /// the overlay, screen sharing, a Focus block, a day that is off or has
    /// ended, and a break that is running. A snoozed break gets the pill too,
    /// unless the snooze is no longer than the heads-up.
    ///
    /// - Parameters:
    ///   - plan: today's plan, so a break that will come due inside a meeting
    ///     (and wait for the gap) gets no pill.
    ///   - likely: the forecast's exercise for the break, used when the engine
    ///     has not named one yet (it names only a pinned or planned one early).
    ///   - mirroring: a display is mirrored.
    public static func make(decision: BreakDecision, plan: DayPlan?, settings: AppSettings,
                            now: Date, likely: String? = nil, mirroring: Bool = false) -> BreakHeadsUp? {
        let lead = settings.headsUpMinutes
        // Lunch is called before this break would be, so there is nothing to
        // warn about yet.
        guard lead > 0, decision.phase == .active, !decision.isDue, decision.lunchFirstAt == nil,
              let dueAt = decision.dueAt, dueAt > now,
              dueAt.timeIntervalSince(now) <= TimeInterval(lead * 60) else { return nil }
        // The same holds as the overlay's: a call, a calendar block, media.
        guard decision.waitingForMeeting == nil, !decision.isPausedByMedia,
              !decision.media.callDetected, !decision.media.screenSharing, !mirroring else { return nil }
        if plan?.currentMeeting(at: dueAt) != nil { return nil }
        if let focus = decision.focusUntil, focus > now { return nil }

        var kind = Kind.upcoming
        if let snoozed = decision.snoozedUntil, snoozed > now,
           abs(snoozed.timeIntervalSince(dueAt)) < 1 {
            guard settings.snoozeMinutes > lead else { return nil }
            kind = .snoozeReturn
        }
        return BreakHeadsUp(kind: kind, dueAt: dueAt, exerciseTitle: decision.exercise?.displayTitle ?? likely)
    }
}

// MARK: - Where the pill sits

/// The pill's frame on a screen, in AppKit screen coordinates (origin at the
/// bottom left). On a Mac with a notch it drops from under the notch, the
/// notch's width at rest; elsewhere it sits at the top centre, in the menu
/// bar's band at rest, and opens down from there to just under the menu bar.
/// Open, it always covers where it rested, so pointing at it never makes it
/// shrink out from under the pointer.
public enum HeadsUpLayout {
    public enum Size: Sendable {
        /// The small countdown it shrinks to.
        case compact
        /// The title, for the first few seconds.
        case intro
        /// Pointed at: the title and two buttons.
        case expanded
    }

    public struct Screen: Equatable, Sendable {
        public var frame: CGRect
        public var visibleFrame: CGRect
        /// The notch, from the screen's safe area. Nil on a screen without one.
        public var notch: CGRect?

        public init(frame: CGRect, visibleFrame: CGRect, notch: CGRect?) {
            self.frame = frame
            self.visibleFrame = visibleFrame
            self.notch = notch
        }

        /// The menu bar's height on this screen. A hidden menu bar leaves no
        /// gap at the top of the visible frame; the usual height is assumed.
        public var menuBarHeight: CGFloat {
            let gap = frame.maxY - visibleFrame.maxY
            if let notch { return max(gap, notch.height) }
            return gap >= 1 ? gap : 24
        }
    }

    public static let openWidth: CGFloat = 320
    public static let introHeight: CGFloat = 32
    public static let expandedHeight: CGFloat = 70
    public static let compactWidth: CGFloat = 92
    /// Below the notch, the compact pill shows one line of countdown.
    public static let underNotch: CGFloat = 22
    /// The notch from a screen's safe area: the strip between the two areas
    /// either side of it (`auxiliaryTopLeftArea` and `auxiliaryTopRightArea`).
    /// Nil when the screen has no notch.
    public static func notch(frame: CGRect, safeTop: CGFloat, leftWidth: CGFloat?,
                             rightWidth: CGFloat?) -> CGRect? {
        guard safeTop > 0, let leftWidth, let rightWidth else { return nil }
        let width = frame.width - leftWidth - rightWidth
        guard width > 0 else { return nil }
        return CGRect(x: frame.minX + leftWidth, y: frame.maxY - safeTop, width: width, height: safeTop)
    }

    public static func frame(_ size: Size, on screen: Screen) -> CGRect {
        if let notch = screen.notch {
            // Joined to the notch: the top edge is the top of the screen.
            let width: CGFloat
            let below: CGFloat
            switch size {
            case .compact: width = notch.width; below = underNotch
            case .intro: width = max(notch.width, openWidth); below = introHeight
            case .expanded: width = max(notch.width, openWidth); below = expandedHeight
            }
            let height = notch.height + below
            return CGRect(x: (notch.midX - width / 2).rounded(), y: screen.frame.maxY - height,
                          width: width, height: height)
        }
        let menuBar = screen.menuBarHeight
        let restHeight = max(16, min(22, menuBar - 2))
        let top = (screen.frame.maxY - menuBar / 2 + restHeight / 2).rounded()
        switch size {
        case .compact:
            return CGRect(x: (screen.frame.midX - compactWidth / 2).rounded(), y: top - restHeight,
                          width: compactWidth, height: restHeight)
        case .intro, .expanded:
            // At least to just under the menu bar.
            let below = size == .intro ? introHeight : expandedHeight
            let height = max(below, top - (screen.frame.maxY - menuBar) + below / 2)
            return CGRect(x: (screen.frame.midX - openWidth / 2).rounded(), y: top - height,
                          width: openWidth, height: height)
        }
    }
}
