import AppKit
import DaylineCore
import SwiftUI

@MainActor
final class JournalUI: ObservableObject {
    static let shared = JournalUI()

    @Published var selectedDay: String = DayKey.make(Date())
    @Published var draft = ""
    @Published var tags = ""
    @Published var search = ""
    @Published var justSaved = false
    /// Set on the first open so a later reopen keeps the chosen day.
    var hasLoadedSelection = false
}

struct JournalView: View {
    @EnvironmentObject private var model: AppModel
    /// The clock publishes separately so this screen redraws every second
    /// only when it shows live time, not on the model's 10-second tick.
    @ObservedObject private var clock = AppModel.shared.clock
    @ObservedObject private var ui = JournalUI.shared

    private var dayEntries: [JournalEntry] {
        model.state.journal(on: ui.selectedDay).reversed()
    }

    private var dayCheckIns: [CheckIn] {
        model.state.checkIns(on: ui.selectedDay)
    }

    private var searchResults: [JournalEntry] {
        guard !ui.search.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let needle = ui.search.lowercased()
        return model.state.journal
            .filter { $0.text.lowercased().contains(needle) || $0.tags.joined(separator: " ").lowercased().contains(needle) || $0.promptAnswers.contains { $0.answer.lowercased().contains(needle) } }
            .sorted { $0.at > $1.at }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(DL.line)
            if !ui.search.trimmingCharacters(in: .whitespaces).isEmpty {
                searchList
            } else {
                HStack(spacing: 0) {
                    sidebar
                        .frame(width: 220)
                    Divider().overlay(DL.line)
                    detail
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .background(DL.window)
        .onAppear {
            // Choose today on the first open; later opens restore the chosen day.
            guard !ui.hasLoadedSelection else { return }
            ui.hasLoadedSelection = true
            ui.selectedDay = DayKey.make(model.now)
        }
        .onChange(of: DayKey.make(model.now)) { _, newDay in
            // The composer belongs to today. A draft typed before midnight
            // must not silently reappear under the new day's date.
            ui.draft = ""
            ui.tags = ""
            if ui.selectedDay < newDay { ui.selectedDay = newDay }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("How the work felt")
                    .font(.dlTitle)
                    .tracking(-0.4)
                    .foregroundStyle(DL.ink)
                Text("Entries keep the day's context: meetings, stress, Body Battery, breaks.")
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
            }
            Spacer()
            HStack(spacing: Space.xs) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(DL.muted)
                TextField("Search", text: $ui.search)
                    .textFieldStyle(.plain)
                    .font(.dlBody)
                    .frame(width: 130)
            }
            .padding(.horizontal, Space.xs)
            .padding(.vertical, Space.xxs)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            if !model.state.settings.lastExportFolder.isEmpty {
                Text(model.state.settings.lastExportFolder.split(separator: "/").last.map(String.init) ?? "Exported")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            Button("Export") { model.exportJournal() }
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
        .background(DL.titlebar)
    }

    private var sidebar: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.xxs) {
                Button("New Entry") {
                    ui.selectedDay = DayKey.make(model.now)
                }
                .buttonStyle(LinkButtonStyle())
                .padding(.bottom, Space.xxs)
                ForEach(model.journalDayKeys(), id: \.self) { dayKey in
                    let date = DayKey.date(from: dayKey) ?? model.now
                    let entries = model.state.journal(on: dayKey)
                    let metrics = model.metrics(for: dayKey)
                    Button {
                        ui.selectedDay = dayKey
                    } label: {
                        HStack(spacing: Space.xs) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Fmt.dayMonth.string(from: date))
                                    .font(.dlBody.weight(ui.selectedDay == dayKey ? .semibold : .regular))
                                    .foregroundStyle(DL.ink)
                                Text("\(Fmt.weekdayShort.string(from: date)) · \(entries.count) \(entries.count == 1 ? "entry" : "entries")")
                                    .font(.dlCaption)
                                    .foregroundStyle(DL.muted)
                            }
                            Spacer()
                            if let q = metrics.quadrant {
                                QuadrantDot(quadrant: q)
                            }
                        }
                        .padding(.horizontal, Space.xs)
                        .padding(.vertical, Space.xxs)
                        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .fill(ui.selectedDay == dayKey ? DL.accentSoft : .clear))
                        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .strokeBorder(ui.selectedDay == dayKey ? DL.accentBorder : .clear, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if model.journalDayKeys().isEmpty {
                    Text("No entries yet. The hotkey ⌥⌘J opens this window from anywhere.")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                        .padding(.top, Space.sm)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DL.sidebar)
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                dayHeader
                if ui.selectedDay == DayKey.make(model.now) {
                    composer
                }
                if dayEntries.isEmpty && dayCheckIns.isEmpty {
                    EmptyStateView(symbol: "book.closed", title: "Nothing here yet",
                                   message: "Add a free entry, or wait for the end-of-day reflection to land.")
                } else {
                    ForEach(Array(dayCheckIns.enumerated()), id: \.element.id) { _, checkIn in
                        checkInCard(checkIn)
                    }
                    ForEach(dayEntries) { entry in
                        entryCard(entry)
                    }
                }
            }
            .padding(Space.md)
        }
    }

    private var dayHeader: some View {
        let date = DayKey.date(from: ui.selectedDay) ?? model.now
        let metrics = model.metrics(for: ui.selectedDay)
        return VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.weekdayLong.string(from: date))
                    .font(.dlHeadline)
                Text(Fmt.dayMonthYear.string(from: date))
                    .font(.dlBody)
                    .foregroundStyle(DL.muted)
                Spacer()
                if metrics.isOff {
                    Chip(text: "Day off", style: .calm)
                } else if metrics.hasReflection {
                    Chip(text: "Reflected", style: .calm, symbol: "checkmark")
                }
            }
            HStack(spacing: Space.xs) {
                Chip(text: Fmt.count(metrics.breaksTaken, "break"), style: .plain)
                Chip(text: "\(Fmt.compactDuration(metrics.movedMinutes)) moving", style: .plain)
                Chip(text: "\(String(format: "%.1f", metrics.meetingHours)) h calls", style: .plain)
                if let stress = metrics.stressAverage { Chip(text: "stress \(stress)", style: .plain) }
                if let word = metrics.moodWord { Chip(text: word, style: .plain) }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                SectionHeader(text: ui.justSaved ? "Saved" : "New Entry")
                Spacer()
                Text("\(ui.draft.split(separator: " ").count) words")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
            TextEditor(text: $ui.draft)
                .font(.dlBody)
                .scrollContentBackground(.hidden)
                .padding(Space.xs)
                .frame(minHeight: 90, maxHeight: 180)
                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
            HStack {
                TextField("Tags, comma separated", text: $ui.tags)
                    .textFieldStyle(.plain)
                    .font(.dlCaption)
                    .frame(width: 200)
                    .padding(.horizontal, Space.xs)
                    .padding(.vertical, Space.xxs)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                Spacer()
                Button("Discard") {
                    ui.draft = ""
                    ui.tags = ""
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(ui.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Save Entry") {
                    let tagList = ui.tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    model.addJournalEntry(text: ui.draft, tags: tagList, at: model.now)
                    ui.draft = ""
                    ui.tags = ""
                    ui.justSaved = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ui.justSaved = false }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(ui.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Space.md)
        .daylineCard()
    }

    private func entryCard(_ entry: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Image(systemName: entry.kind == .reflection ? "moon.stars" : "pencil.line")
                    .font(.system(size: 10))
                    .foregroundStyle(DL.muted)
                Text(entry.kind == .reflection ? "Reflection" : "Note")
                    .font(.dlCaption.weight(.semibold))
                Text(Fmt.time.string(from: entry.at))
                    .font(.dlCaption.monospacedDigit())
                    .foregroundStyle(DL.muted)
                Spacer()
                if !entry.tags.isEmpty {
                    ForEach(entry.tags, id: \.self) { tag in
                        Chip(text: tag, style: .plain)
                    }
                }
                Button {
                    model.confirmDeleteJournalEntry(id: entry.id)
                } label: {
                    Image(systemName: "trash").font(.system(size: 9.5))
                }
                .buttonStyle(PressableIconStyle())
                .foregroundStyle(DL.muted)
                .help("Delete entry")
                .accessibilityLabel("Delete this journal entry")
            }
            if entry.promptAnswers.isEmpty {
                Text(entry.text)
                    .font(.dlBody)
                    .foregroundStyle(DL.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(entry.promptAnswers) { answer in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(answer.prompt)
                            .font(.dlCaption.weight(.semibold))
                            .foregroundStyle(DL.muted)
                        Text(answer.answer)
                            .font(.dlBody)
                            .foregroundStyle(DL.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, Space.sm)
                    .padding([.vertical, .trailing], Space.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .fill(Color.bgSidebar))
                }
            }
            if entry.kind == .reflection {
                reflectionParagraph(entry)
            }
            contextLine(entry.context)
        }
        .padding(Space.md)
        .daylineCard()
        .contextMenu {
            Button("Copy") { model.copyJournalEntry(id: entry.id) }
            Divider()
            Button("Delete", role: .destructive) { model.confirmDeleteJournalEntry(id: entry.id) }
        }
    }

    /// The model's paragraph, visibly separate from the person's own words.
    @ViewBuilder
    private func reflectionParagraph(_ entry: JournalEntry) -> some View {
        if let paragraph = entry.aiParagraph, !paragraph.isEmpty {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xxs) {
                    Image(systemName: "sparkles").font(.system(size: 9.5, weight: .semibold))
                    Text("AI reflection").font(.dlCaption.weight(.semibold))
                    Spacer()
                    Button("Remove") { model.removeReflectionParagraph(entryID: entry.id) }
                        .buttonStyle(.plain)
                        .font(.dlCaption)
                        .foregroundStyle(DL.accentText)
                }
                .foregroundStyle(DL.accentText)
                Text(paragraph)
                    .font(.dlBody)
                    .foregroundStyle(DL.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.inner(outer: Radius.card, padding: Space.md), style: .continuous).fill(DL.accentSoft))
        } else if model.reflectionParagraphEntryID == entry.id {
            HStack(spacing: Space.xs) {
                ProgressView().controlSize(.small)
                Text("Writing a reflection paragraph…")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
            }
        } else if model.settings.ai.reflectionParagraph, model.reflectionParagraphEntryID == nil {
            Button("Write an AI Reflection for This Day") {
                model.writeReflectionParagraph(entryID: entry.id, dayKey: entry.dayKey,
                                               manual: true)
            }
            .buttonStyle(LinkButtonStyle())
        }
    }

    private func checkInCard(_ checkIn: CheckIn) -> some View {
        HStack(spacing: Space.xs) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(DL.quadrantSoft(checkIn.quadrant))
                    .frame(width: 34, height: 34)
                Text(String(checkIn.label.prefix(1)))
                    .font(.dlHeadline)
                    .foregroundStyle(DL.quadrant(checkIn.quadrant))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(checkIn.title)
                    .font(.dlBody.weight(.semibold))
                Text("\(Fmt.time.string(from: checkIn.at)) · energy \(checkIn.energy) of 4, pleasantness \(checkIn.mood) of 4")
                    .font(.dlCaption)
                    .foregroundStyle(DL.muted)
                if !checkIn.drivers.isEmpty {
                    Text("Driven by \(checkIn.drivers.map(\.label).joined(separator: ", ").lowercased())")
                        .font(.dlCaption)
                        .foregroundStyle(DL.muted)
                }
                if !checkIn.note.isEmpty {
                    Text(checkIn.note)
                        .font(.dlCaption)
                        .foregroundStyle(DL.ink)
                }
            }
            Spacer()
        }
        .padding(Space.sm)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.quadrantSoft(checkIn.quadrant).opacity(0.6)))
    }

    private func contextLine(_ context: EntryContext) -> some View {
        var parts: [String] = []
        if let stress = context.stress { parts.append("stress \(stress)") }
        if let battery = context.bodyBattery { parts.append("battery \(battery)") }
        parts.append(Fmt.count(context.breaksToday, "break"))
        parts.append("\(context.standingMinutes) min moving")
        if context.meetingHours > 0 { parts.append(String(format: "%.1f h calls", context.meetingHours)) }
        if let last = context.lastMeetingTitle { parts.append("after \(last)") }
        return HStack(spacing: Space.xxs) {
            Image(systemName: "waveform.path.ecg").font(.system(size: 9.5))
            Text(parts.joined(separator: " · "))
                .font(.dlCaption)
                .lineLimit(2)
        }
        .foregroundStyle(DL.muted)
    }

    private var searchList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.sm) {
                Text("\(searchResults.count) result\(searchResults.count == 1 ? "" : "s") for “\(ui.search)”")
                    .font(.dlBody.weight(.semibold))
                ForEach(searchResults) { entry in
                    Button {
                        ui.selectedDay = entry.dayKey
                        ui.search = ""
                    } label: {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(Fmt.dayMonthYear.string(from: entry.at))
                                .font(.dlCaption)
                                .foregroundStyle(DL.muted)
                            Text(entry.text)
                                .font(.dlBody)
                                .foregroundStyle(DL.ink)
                                .lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.sm)
                        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(DL.panel))
                        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if searchResults.isEmpty {
                    EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Try a word you remember writing.")
                }
            }
            .padding(Space.md)
        }
    }
}
