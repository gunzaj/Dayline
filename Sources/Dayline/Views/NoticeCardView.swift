import AppKit
import DaylineCore
import SwiftUI

/// The floating card in the top-right corner: "Has your workday started?" and
/// "Today's plan is ready". It is Dayline's own window, so it needs no
/// notification permission and a Focus mode cannot swallow it.
struct NoticeCardView: View {
    @EnvironmentObject private var model: AppModel

    static let width: CGFloat = 340

    var body: some View {
        Group {
            if let question = model.dayStartQuestion {
                dayStart(question)
            } else if let notice = model.planReadyNotice {
                planReady(notice)
            }
        }
        .padding(14)
        .frame(width: Self.width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.overlayCard, style: .continuous)
            .fill(Color.bgCard))
        .overlay(RoundedRectangle(cornerRadius: Radius.overlayCard, style: .continuous)
            .strokeBorder(DL.lineStrong, lineWidth: 1))
        .foregroundStyle(DL.ink)
    }

    private func dayStart(_ question: DayStartQuestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Chip(text: "Dayline", style: .accent, symbol: "sunrise")
            Text("Has your workday started?")
                .font(.system(size: 15, weight: .semibold))
            Text("You have been active since \(Fmt.time.string(from: question.activeSince)). The day will start from then.")
                .font(.system(size: 12))
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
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
            .padding(.top, 2)
        }
    }

    private func planReady(_ notice: PlanReadyNotice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Chip(text: "AI", style: .accent, symbol: "sparkles")
            Text("Today's plan is ready")
                .font(.system(size: 15, weight: .semibold))
            if let note = notice.note {
                Text(note)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(summary(notice))
                .font(.system(size: 12))
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Open Plan") { model.openPlanFromNotice() }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Dismiss") { model.planReadyNotice = nil }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 2)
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
