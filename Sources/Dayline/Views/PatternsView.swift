import DaylineCore
import SwiftUI

/// What the records say when they are read together: which breaks move the
/// Garmin readings, and which kinds of day go with which mood. Everything here
/// is computed on the Mac; no model call is involved.
struct PatternsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let report = model.breakEffects
        let findings = model.findings
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("What works for you")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                Text("Last 90 days · computed on this Mac, nothing is sent anywhere")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DL.muted)
            }

            effectsCard(report)
            findingsCard(findings)

            if model.settings.adaptToHabits {
                let notes = model.habits.notes()
                if !notes.isEmpty {
                    DlCard {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Eyebrow(text: "What the break engine changed")
                                Spacer()
                                Button("Settings") { model.openSettings(tab: .breaks) }
                                    .buttonStyle(LinkButtonStyle())
                            }
                            ForEach(notes, id: \.self) { note in
                                Text(note)
                                    .font(.system(size: 12))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Break effects

    private func effectsCard(_ report: BreakEffectReport) -> some View {
        DlCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Eyebrow(text: "Stress before and after a break")
                    Spacer()
                    Text("Garmin · 25 min before, 5–35 min after")
                        .font(.system(size: 10))
                        .foregroundStyle(DL.muted)
                }
                if report.isEmpty {
                    EmptyStateView(
                        symbol: "waveform.path.ecg",
                        title: model.settings.garmin.connected ? "Not enough sessions yet" : "Needs Garmin",
                        message: model.settings.garmin.connected
                            ? "An exercise appears here after \(BreakEffects.minimumSessions) confirmed sessions with a stress reading on both sides."
                            : "Connect Garmin in Settings and Dayline compares your stress before and after each kind of break.")
                } else {
                    if let headline = report.headline {
                        Text(headline)
                            .font(.system(size: 13, weight: .medium))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 2)
                    }
                    ForEach(report.effects) { effect in
                        effectRow(effect, isControl: false)
                    }
                    if let skipped = report.skipped {
                        effectRow(skipped, isControl: true)
                    }
                    Text("Stress tends to fall on its own after a peak, so compare each row with the skipped one. A break that only matches it is not doing much.")
                        .font(.system(size: 11))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
        }
    }

    private func effectRow(_ effect: BreakEffect, isControl: Bool) -> some View {
        let delta = Int(effect.stressDelta.rounded())
        let style: ChipStyle = isControl ? .plain : (delta < 0 ? .calm : (delta > 0 ? .warn : .plain))
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(effect.title)
                    .font(.system(size: 12.5, weight: isControl ? .regular : .medium))
                    .foregroundStyle(isControl ? DL.muted : DL.ink)
                Text(Fmt.count(effect.sessions, isControl ? "skip" : "session"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            Text("\(Int(effect.stressBefore.rounded())) → \(Int(effect.stressAfter.rounded()))")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(DL.muted)
            Chip(text: "stress \(BreakEffects.signed(effect.stressDelta))", style: style)
            if let battery = effect.batteryDelta {
                Text("battery \(BreakEffects.signed(battery))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(DL.muted)
                    .frame(width: 78, alignment: .trailing)
            }
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(DL.line).frame(height: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(effect.title), \(Fmt.count(effect.sessions, isControl ? "skip" : "session")), stress from \(Int(effect.stressBefore.rounded())) to \(Int(effect.stressAfter.rounded()))")
    }

    // MARK: Day patterns

    private func findingsCard(_ findings: [Finding]) -> some View {
        DlCard {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Patterns across days")
                if findings.isEmpty {
                    EmptyStateView(
                        symbol: "chart.dots.scatter",
                        title: "No clear pattern yet",
                        message: "A pattern needs at least \(Correlations.minimumDays) days on each side, for example five heavy meeting days and five light ones, and a real gap between them.")
                } else {
                    ForEach(Array(findings.enumerated()), id: \.element.id) { index, finding in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(DL.accentInk)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(DL.accentAction))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(finding.text)
                                    .font(.system(size: 12.5))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("\(finding.daysA) days against \(finding.daysB)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DL.muted)
                            }
                        }
                    }
                    Text("These describe your own days. They show what goes together, not what causes what.")
                        .font(.system(size: 11))
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
        }
    }
}
