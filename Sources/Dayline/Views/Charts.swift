import DaylineCore
import SwiftUI

@MainActor
final class DayCurveChartUI: ObservableObject {
    @Published var hoverX: CGFloat?
}

/// Stress and Body Battery across a workday, with breaks marked along the floor.
struct DayCurveChart: View {
    var samples: [HealthSample]
    var breaks: [BreakEvent]
    var start: Date
    var end: Date
    var height: CGFloat = 130
    var showLegend: Bool = true
    @StateObject private var ui = DayCurveChartUI()

    private var summary: String {
        guard samples.count > 1 else { return "No Garmin curve for this day. Connect Garmin in Settings, or pick a synced day." }
        let stress = samples.compactMap(\.stress)
        let battery = samples.compactMap(\.bodyBattery)
        var parts: [String] = []
        if let low = stress.min(), let high = stress.max() {
            parts.append("Stress \(low) to \(high)")
        }
        if let low = battery.min(), let high = battery.max() {
            parts.append("Body Battery \(low) to \(high)")
        }
        parts.append("\(Fmt.count(breaks.count, "break")) marked")
        return parts.joined(separator: ", ")
    }

    private var window: (Date, Date) {
        let fallbackStart = start
        let fallbackEnd = end
        let first = samples.map(\.at).min() ?? fallbackStart
        let last = samples.map(\.at).max() ?? fallbackEnd
        // Keep the workday legible: allow at most an hour of health context on
        // either side instead of stretching to a 3 a.m. or 11 p.m. reading.
        let s = max(min(first, fallbackStart), fallbackStart.adding(minutes: -60))
        let e = min(max(last, fallbackEnd), fallbackEnd.adding(minutes: 60))
        return (s, max(s.adding(minutes: 60), e))
    }

    private let plotInset: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            GeometryReader { proxy in
                let (s, e) = window
                let span = max(1, e.timeIntervalSince(s))
                let w = proxy.size.width
                let h = proxy.size.height
                // One mapping for the gridlines, the curves and the bottom
                // legend, so a point always lines up with its axis line.
                let plotTop: CGFloat = 8
                let plotBottom = h - 14
                let plotLeft = plotInset
                let plotWidth = max(1, w - plotLeft)
                ZStack(alignment: .topLeading) {
                    ForEach([0, 50, 100], id: \.self) { level in
                        let y = plotBottom - CGFloat(level) / 100 * (plotBottom - plotTop)
                        Text("\(level)")
                            .font(.dlCaption)
                            .foregroundStyle(DL.faint)
                            .frame(width: plotLeft - 4, alignment: .trailing)
                            .position(x: (plotLeft - 4) / 2, y: y)
                    }
                    ForEach([0, 25, 50, 75, 100], id: \.self) { level in
                        let y = plotBottom - CGFloat(level) / 100 * (plotBottom - plotTop)
                        Path { p in
                            p.move(to: CGPoint(x: plotLeft, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                        .stroke(DL.line.opacity(level == 0 ? 1 : 0.5), lineWidth: 1)
                    }

                    if samples.count > 1 {
                        area(value: { $0.stress }, color: DL.crit, s: s, span: span,
                             plotLeft: plotLeft, plotWidth: plotWidth, plotTop: plotTop, plotBottom: plotBottom)
                        area(value: { $0.bodyBattery }, color: DL.calm, s: s, span: span,
                             plotLeft: plotLeft, plotWidth: plotWidth, plotTop: plotTop, plotBottom: plotBottom)
                        line(value: { $0.stress }, color: DL.crit, s: s, span: span,
                             plotLeft: plotLeft, plotWidth: plotWidth, plotTop: plotTop, plotBottom: plotBottom)
                        line(value: { $0.bodyBattery }, color: DL.calm, dashed: true, s: s, span: span,
                             plotLeft: plotLeft, plotWidth: plotWidth, plotTop: plotTop, plotBottom: plotBottom)
                    } else {
                        Text("No Garmin curve for this day. Connect Garmin in Settings, or pick a synced day.")
                            .font(.dlCaption)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Space.md)
                            .foregroundStyle(DL.muted)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    ForEach(breaks) { brk in
                        let x = plotLeft + CGFloat(brk.startedAt?.timeIntervalSince(s) ?? brk.plannedAt.timeIntervalSince(s)) / CGFloat(span) * plotWidth
                        if x >= plotLeft && x <= w {
                            Rectangle()
                                .fill(brk.outcome == .done ? DL.accent.opacity(0.7) : DL.muted.opacity(0.3))
                                .frame(width: 1, height: plotBottom - plotTop)
                                .offset(x: x, y: plotTop)
                        }
                    }

                    if let hover = scrub(at: ui.hoverX, s: s, span: span, plotLeft: plotLeft,
                                         plotWidth: plotWidth, plotTop: plotTop, plotBottom: plotBottom, width: w) {
                        scrubber(hover, plotTop: plotTop, plotBottom: plotBottom)
                    }

                    HStack {
                        Text(Fmt.time.string(from: s))
                        Spacer()
                        Text(Fmt.time.string(from: e))
                    }
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                    .padding(.leading, plotLeft)
                    .offset(y: h - 11)
                }
                .clipped()
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): ui.hoverX = location.x
                    case .ended: ui.hoverX = nil
                    }
                }
            }
            .frame(height: height)

            if showLegend {
                HStack(spacing: Space.sm) {
                    legend(color: DL.crit, label: "Stress")
                    legend(color: DL.calm, label: "Body Battery")
                    HStack(spacing: Space.xxs) {
                        Rectangle().fill(DL.accent.opacity(0.6)).frame(width: 2, height: 9)
                        Text("breaks").font(.dlCaption).foregroundStyle(DL.muted)
                    }
                }
            }
        }
        // The path itself is not readable; give screen readers the range and
        // the markers instead of four unlabelled shapes.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stress and Body Battery")
        .accessibilityValue(summary)
    }

    private func points(value: (HealthSample) -> Int?, s: Date, span: TimeInterval,
                        plotLeft: CGFloat, plotWidth: CGFloat, plotTop: CGFloat, plotBottom: CGFloat) -> [CGPoint] {
        samples.compactMap { sample in
            guard let level = value(sample) else { return nil }
            let x = plotLeft + CGFloat(sample.at.timeIntervalSince(s) / span) * plotWidth
            let y = plotBottom - CGFloat(level) / 100 * (plotBottom - plotTop)
            return CGPoint(x: x, y: y)
        }
    }

    private func area(value: (HealthSample) -> Int?, color: Color, s: Date, span: TimeInterval,
                      plotLeft: CGFloat, plotWidth: CGFloat, plotTop: CGFloat, plotBottom: CGFloat) -> some View {
        let pts = points(value: value, s: s, span: span, plotLeft: plotLeft, plotWidth: plotWidth,
                         plotTop: plotTop, plotBottom: plotBottom)
        return Path { path in
            guard let first = pts.first, let last = pts.last else { return }
            path.move(to: CGPoint(x: first.x, y: plotBottom))
            path.addLine(to: first)
            for point in pts.dropFirst() { path.addLine(to: point) }
            path.addLine(to: CGPoint(x: last.x, y: plotBottom))
            path.closeSubpath()
        }
        .fill(LinearGradient(colors: [color.opacity(0.10), color.opacity(0)],
                             startPoint: .top, endPoint: .bottom))
    }

    /// Body Battery is dashed so the two curves do not rely on hue alone.
    private func line(value: (HealthSample) -> Int?, color: Color, dashed: Bool = false,
                      s: Date, span: TimeInterval, plotLeft: CGFloat, plotWidth: CGFloat,
                      plotTop: CGFloat, plotBottom: CGFloat) -> some View {
        let pts = points(value: value, s: s, span: span, plotLeft: plotLeft, plotWidth: plotWidth,
                         plotTop: plotTop, plotBottom: plotBottom)
        return Path { path in
            guard let first = pts.first else { return }
            path.move(to: first)
            for point in pts.dropFirst() { path.addLine(to: point) }
        }
        .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round,
                                          dash: dashed ? [5, 3] : []))
    }

    private struct Scrub {
        var x: CGFloat
        var stress: CGPoint?
        var battery: CGPoint?
        var label: String
        var pillX: CGFloat
    }

    private func scrub(at hoverX: CGFloat?, s: Date, span: TimeInterval, plotLeft: CGFloat,
                       plotWidth: CGFloat, plotTop: CGFloat, plotBottom: CGFloat, width: CGFloat) -> Scrub? {
        guard let hoverX, samples.count > 1 else { return nil }
        let clamped = min(width, max(plotLeft, hoverX))
        let moment = s.addingTimeInterval(Double((clamped - plotLeft) / plotWidth) * span)
        let nearest = samples.min { abs($0.at.timeIntervalSince(moment)) < abs($1.at.timeIntervalSince(moment)) }
        guard let nearest else { return nil }
        func point(_ level: Int?) -> CGPoint? {
            guard let level else { return nil }
            let x = plotLeft + CGFloat(nearest.at.timeIntervalSince(s) / span) * plotWidth
            let y = plotBottom - CGFloat(level) / 100 * (plotBottom - plotTop)
            return CGPoint(x: x, y: y)
        }
        let stress = nearest.stress
        let battery = nearest.bodyBattery
        var parts = [Fmt.time.string(from: nearest.at)]
        if let stress { parts.append("Stress \(stress)") }
        if let battery { parts.append("Body Battery \(battery)") }
        let label = parts.joined(separator: " · ")
        let pillWidth: CGFloat = 180
        let pillX = min(width - pillWidth / 2 - 4, max(plotLeft + pillWidth / 2, point(stress)?.x ?? clamped))
        return Scrub(x: point(stress)?.x ?? point(battery)?.x ?? clamped,
                     stress: point(stress), battery: point(battery), label: label, pillX: pillX)
    }

    private func scrubber(_ scrub: Scrub, plotTop: CGFloat, plotBottom: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(DL.muted.opacity(0.7))
                .frame(width: 1, height: max(1, plotBottom - plotTop))
                .position(x: scrub.x, y: (plotTop + plotBottom) / 2)
            if let stress = scrub.stress {
                Circle().fill(DL.crit).frame(width: 6, height: 6).position(stress)
            }
            if let battery = scrub.battery {
                Circle().fill(DL.calm).frame(width: 6, height: 6).position(battery)
            }
            Text(scrub.label)
                .font(.dlCaption.monospacedDigit())
                .foregroundStyle(DL.ink)
                .lineLimit(1)
                .padding(.horizontal, Space.xs)
                .padding(.vertical, 2)
                .background(Capsule().fill(DL.panel))
                .overlay(Capsule().strokeBorder(DL.line, lineWidth: 1))
                .position(x: scrub.pillX, y: 16)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func legend(color: Color, label: String) -> some View {
        HStack(spacing: Space.xxs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.dlCaption).foregroundStyle(DL.muted)
        }
    }
}

/// Standing minutes per workday with the target line, for the weekly summary.
struct WeekBars: View {
    var days: [DayMetrics]
    var target: Int
    var height: CGFloat = 110
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let maxValue = max(target, days.map(\.movedMinutes).max() ?? target, 1)
            let barWidth = (proxy.size.width - CGFloat(max(1, days.count - 1)) * 8) / CGFloat(max(1, days.count))
            // Reserve the weekday label and value label around the bar.
            let barArea = max(1, proxy.size.height - 38)
            ZStack(alignment: .bottomLeading) {
                let targetY = proxy.size.height - 14 - CGFloat(target) / CGFloat(maxValue) * barArea
                Path { p in
                    p.move(to: CGPoint(x: 0, y: targetY))
                    p.addLine(to: CGPoint(x: proxy.size.width, y: targetY))
                }
                .stroke(DL.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                HStack(alignment: .bottom, spacing: Space.xs) {
                    ForEach(days) { day in
                        let today = DayKey.make(day.date) == DayKey.make(Date())
                        VStack(spacing: Space.xxs) {
                            Text("\(day.movedMinutes)")
                                .font(.dlCaption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(today ? DL.ink : DL.muted)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(day.movedMinutes >= target ? DL.calm : DL.accent.opacity(0.55))
                                .frame(width: barWidth * 0.62,
                                       height: max(2, CGFloat(day.movedMinutes) / CGFloat(maxValue) * barArea))
                                .frame(maxWidth: .infinity)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.4),
                                           value: day.movedMinutes)
                            Text(Fmt.weekdayShort.string(from: day.date))
                                .font(today ? .dlCaption.weight(.semibold) : .dlCaption)
                                .foregroundStyle(today ? DL.ink : DL.muted)
                            Circle()
                                .fill(today ? DL.accent : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                        .help("\(Fmt.weekdayLong.string(from: day.date)): \(day.movedMinutes) min, target \(target)\(day.movedMinutes >= target ? ", on target" : ", under the target")")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Fmt.weekdayLong.string(from: day.date))
                        .accessibilityValue("\(day.movedMinutes) minutes, target \(target)")
                    }
                }
            }
        }
        .frame(height: height)
    }
}

/// Occupied meeting hours per week with the next-week warning line.
struct MeetingWeekBars: View {
    var weeks: [MeetingWeekStats]
    var limitMinutes: Int
    var height: CGFloat = 150

    var body: some View {
        GeometryReader { proxy in
            let values = weeks.map(\.occupiedMinutes)
            let maxValue = max(limitMinutes, values.max() ?? limitMinutes, 60)
            let count = max(1, weeks.count)
            let barWidth = (proxy.size.width - CGFloat(count - 1) * 6) / CGFloat(count)
            let barArea = max(1, proxy.size.height - 34)
            let limitY = proxy.size.height - 15 - CGFloat(limitMinutes) / CGFloat(maxValue) * barArea
            ZStack(alignment: .bottomLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: limitY))
                    p.addLine(to: CGPoint(x: proxy.size.width, y: limitY))
                }
                .stroke(DL.warn.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

                HStack(alignment: .bottom, spacing: Space.xs) {
                    ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                        MeetingWeekColumn(
                            week: week,
                            index: index,
                            count: count,
                            barWidth: barWidth,
                            barArea: barArea,
                            maxValue: maxValue,
                            limitMinutes: limitMinutes
                        )
                    }
                }
            }
        }
        .frame(height: height)
    }
}

/// One week in `MeetingWeekBars`. Split into small typed pieces because Swift
/// 6.3 could not type-check the whole column and its accessibility text as one
/// expression.
private struct MeetingWeekColumn: View {
    let week: MeetingWeekStats
    let index: Int
    let count: Int
    let barWidth: CGFloat
    let barArea: CGFloat
    let maxValue: Int
    let limitMinutes: Int

    private var overLimit: Bool {
        week.occupiedMinutes > limitMinutes
    }

    private var showsValueLabel: Bool {
        count <= 26
    }

    private var showsDateLabel: Bool {
        count <= 26 || index % 4 == 3 || index == count - 1
    }

    private var valueText: String {
        week.occupiedMinutes > 0 ? String(format: "%.1f", week.occupiedHours) : "—"
    }

    private var dateText: String {
        Fmt.dayMonth.string(from: week.weekStart)
    }

    private var helpText: String {
        let hours = String(format: "%.1f", week.occupiedHours)
        let conflicts = week.conflictCount == 1 ? "conflict" : "conflicts"
        return "\(Fmt.dayMonthYear.string(from: week.weekStart)): \(hours) h occupied, "
            + "\(week.meetingCount) scheduled, \(week.conflictCount) \(conflicts)"
    }

    private var accessibilityText: String {
        let hours = String(format: "%.1f", week.occupiedHours)
        return "\(hours) hours occupied, "
            + "\(Fmt.count(week.meetingCount, "meeting")), "
            + "\(Fmt.count(week.conflictCount, "conflict"))"
    }

    private var valueLabel: some View {
        Text(valueText)
            .font(.dlCaption.weight(.semibold).monospacedDigit())
            .foregroundStyle(overLimit ? DL.warn : DL.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var bar: some View {
        let height = max(2, CGFloat(week.occupiedMinutes) / CGFloat(maxValue) * barArea)
        return RoundedRectangle(cornerRadius: 3)
            .fill(overLimit ? DL.warn : DL.accent.opacity(0.62))
            .frame(width: barWidth * 0.62, height: height)
            .frame(maxWidth: .infinity)
    }

    private var dateLabel: some View {
        Text(showsDateLabel ? dateText : " ")
            .font(.dlCaption)
            .foregroundStyle(DL.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    var body: some View {
        VStack(spacing: Space.xxs) {
            if showsValueLabel {
                valueLabel
            }
            bar
            dateLabel
        }
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fmt.dayMonthYear.string(from: week.weekStart))
        .accessibilityValue(accessibilityText)
    }
}
struct GoalDots: View {
    var metrics: DayMetrics

    var body: some View {
        HStack(spacing: Space.xxs) {
            ForEach(metrics.goals) { goal in
                Circle()
                    .fill(goal.hit ? DL.calm : DL.line)
                    .frame(width: 7, height: 7)
                    .help("\(goal.goal.title): \(goal.hit ? "hit" : "missed")")
                    .accessibilityLabel(goal.goal.title)
                    .accessibilityValue(goal.hit ? "Hit" : "Missed")
            }
        }
    }
}

/// Small horizontal goal progress list.
struct GoalRows: View {
    var metrics: DayMetrics
    var targets: DayTargets
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 4 : 7) {
            ForEach(metrics.goals) { goal in
                HStack(spacing: Space.xs) {
                    Image(systemName: goal.hit ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 10))
                        .foregroundStyle(goal.hit ? DL.calm : DL.muted.opacity(0.6))
                    Text(goal.goal.shortTitle)
                        .font(.system(size: compact ? 10.5 : 11.5))
                        .foregroundStyle(DL.ink)
                    Spacer()
                    Text(goal.goal.targetLabel(targets))
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                    Meter(progress: goal.progress, tint: goal.hit ? DL.calm : DL.accent, height: 4)
                        .frame(width: compact ? 42 : 64)
                }
            }
        }
    }
}
