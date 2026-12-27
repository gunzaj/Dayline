import AppKit
import DaylineCore
import SwiftUI

/// The floating card in the top-right corner: "Has your workday started?",
/// "Welcome back" and "Today's plan is ready". It is Dayline's own window, so it needs no
/// notification permission and a Focus mode cannot swallow it.
struct NoticeCardView: View {
    @EnvironmentObject private var model: AppModel

    static let width: CGFloat = 340

    var body: some View {
        Group {
            if let question = model.dayStartQuestion {
                dayStart(question)
            } else if let question = model.awayQuestion {
                welcomeBack(question)
            } else if let notice = model.planReadyNotice {
                planReady(notice)
            }
        }
        .padding(Space.md)
        .frame(width: Self.width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.overlayCard, style: .continuous)
            .fill(Color.bgCard))
        .overlay(RoundedRectangle(cornerRadius: Radius.overlayCard, style: .continuous)
            .strokeBorder(DL.lineStrong, lineWidth: 1))
        .foregroundStyle(DL.ink)
    }

    private func dayStart(_ question: DayStartQuestion) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Chip(text: "Dayline", style: .accent, symbol: "sunrise")
            Text("Has your workday started?")
                .font(.dlHeadline)
            Text("You have been active since \(Fmt.time.string(from: question.activeSince)). The day will start from then.")
                .font(.dlBody)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                Button("Start Day") { model.confirmDayStart() }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Not Yet") { model.snoozeDayStart() }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Asks again in 30 minutes.")
                Spacer(minLength: 0)
                Button("Day Off") { model.declineDayStart() }
                    .buttonStyle(LinkButtonStyle())
                    .help("No prompts today.")
            }
            .padding(.top, Space.xxs)
        }
    }

    private func welcomeBack(_ question: AwayQuestion) -> some View {
        let lunch = question.credit == .lunch
        let range = "\(Fmt.time.string(from: question.absence.start)) to \(Fmt.time.string(from: question.absence.end))"
        return VStack(alignment: .leading, spacing: Space.xs) {
            Chip(text: "Welcome Back", style: .calm, symbol: lunch ? "fork.knife" : "figure.walk")
            Text(lunch ? "Was that lunch?" : "You were away for \(question.absence.minutes) min")
                .font(.dlHeadline)
            Text(lunch
                 ? "\(range), \(question.minutes) min. The sitting timer has restarted."
                 : "\(range). The sitting timer has restarted. Did you move?")
                .font(.dlBody)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                Button("Count It") { model.countAway() }
                    .buttonStyle(PrimaryButtonStyle())
                    .help(lunch ? "Counts as today's lunch"
                          : "Adds \(question.minutes) min away. Half of it counts as moving.")
                Button("Don't Count") { model.dismissAway() }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("The timer stays restarted")
                Spacer(minLength: 0)
                Button("I Was Here") { model.wasNotAway() }
                    .buttonStyle(LinkButtonStyle())
                    .help("Puts the sitting timer back")
            }
            .padding(.top, Space.xxs)
        }
    }

    private func planReady(_ notice: PlanReadyNotice) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Chip(text: "AI", style: .accent, symbol: "sparkles")
            Text("Today's plan is ready")
                .font(.dlHeadline)
            if let note = notice.note {
                Text(note)
                    .font(.dlBody)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(summary(notice))
                .font(.dlBody)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                Button("Open Plan") { model.openPlanFromNotice() }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Dismiss") { model.planReadyNotice = nil }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, Space.xxs)
        }
    }

    private func summary(_ notice: PlanReadyNotice) -> String {
        var text = Fmt.count(notice.breakCount, "break") + " planned."
        if let name = notice.firstExercise, let at = notice.firstAt {
            text += " Next: \(name), from \(Fmt.time.string(from: at))."
        }
        return text
    }
}

/// A click on the card must press the button under it even though the panel
/// never becomes the active window.
final class NoticeHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
