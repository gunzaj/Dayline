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
        return VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("What works for you")
                    .font(.dlTitle)
                Text("Last 90 days · computed on this Mac, nothing is sent anywhere")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }

            effectsCard(report)
            findingsCard(findings)

            if model.settings.adaptToHabits {
                let notes = model.habits.notes()
                if !notes.isEmpty {
                    DlCard {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            HStack {
                                SectionHeader(text: "What the Break Engine Changed")
                                Spacer()
                                Button("Settings") { model.openSettings(tab: .breaks) }
                                    .buttonStyle(LinkButtonStyle())
                            }
                            ForEach(notes, id: \.self) { note in
                                Text(note)
                                    .font(.dlBody)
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
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    SectionHeader(text: "Stress Before and After a Break")
                    Spacer()
                    Text("Garmin · 25 min before, 5–35 min after")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                if report.isEmpty {
                    if model.settings.garmin.connected {
                        EmptyStateView(
                            symbol: "waveform.path.ecg",
                            title: "Not Enough Sessions Yet",
                            message: "An exercise appears here after \(BreakEffects.minimumSessions) confirmed sessions with a stress reading on both sides.")
                    } else {
                        GarminState(purpose: "compare your stress before and after each kind of break")
                    }
                } else {
                    if let headline = report.headline {
                        Text(headline)
                            .font(.dlBody.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, Space.xxs)
                    }
                    ForEach(report.effects) { effect in
                        effectRow(effect, isControl: false)
                    }
                    if let skipped = report.skipped {
                        effectRow(skipped, isControl: true)
                    }
                    Text("Stress tends to fall on its own after a peak, so compare each row with the skipped one. A break that only matches it is not doing much.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.xxs)
                }
            }
        }
    }

    private func effectRow(_ effect: BreakEffect, isControl: Bool) -> some View {
        let delta = Int(effect.stressDelta.rounded())
        let style: ChipStyle = isControl ? .plain : (delta < 0 ? .calm : (delta > 0 ? .warn : .plain))
        return HStack(spacing: Space.xs) {
            VStack(alignment: .leading, spacing: 1) {
                Text(effect.title)
                    .font(.dlBody.weight(isControl ? .regular : .medium))
                    .foregroundStyle(isControl ? DL.muted : DL.ink)
                Text(Fmt.count(effect.sessions, isControl ? "skip" : "session"))
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            Text("\(Int(effect.stressBefore.rounded())) → \(Int(effect.stressAfter.rounded()))")
                .font(.dlBody.monospacedDigit())
                .foregroundStyle(DL.muted)
            Chip(text: "stress \(BreakEffects.signed(effect.stressDelta))", style: style)
            if let battery = effect.batteryDelta {
                Text("battery \(BreakEffects.signed(battery))")
                    .font(.dlCaption.monospacedDigit())
                    .foregroundStyle(DL.muted)
                    .fixedSize()
                    .frame(minWidth: 78, alignment: .trailing)
            }
        }
        .padding(.vertical, Space.xxs)
        .overlay(alignment: .top) { Rectangle().fill(DL.line).frame(height: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(effect.title), \(Fmt.count(effect.sessions, isControl ? "skip" : "session")), stress from \(Int(effect.stressBefore.rounded())) to \(Int(effect.stressAfter.rounded()))")
    }

    // MARK: Day patterns

    private func findingsCard(_ findings: [Finding]) -> some View {
        DlCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                SectionHeader(text: "Patterns Across Days")
                if findings.isEmpty {
                    EmptyStateView(
                        symbol: "chart.dots.scatter",
                        title: "No clear pattern yet",
                        message: "A pattern needs at least \(Correlations.minimumDays) days on each side, for example five heavy meeting days and five light ones, and a real gap between them.")
                } else {
                    ForEach(Array(findings.enumerated()), id: \.element.id) { index, finding in
                        HStack(alignment: .top, spacing: Space.xs) {
                            Text("\(index + 1)")
                                .font(.dlCaption.weight(.semibold))
                                .foregroundStyle(DL.accentInk)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(DL.accentAction))
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(finding.text)
                                    .font(.dlBody)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("\(finding.daysA) days against \(finding.daysB)")
                                    .font(.dlCaption)
                                    .foregroundStyle(DL.muted)
                            }
                        }
                    }
                    Text("These describe your own days. They show what goes together, not what causes what.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.xxs)
                }
            }
        }
    }
}
