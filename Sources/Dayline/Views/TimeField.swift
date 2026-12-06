import AppKit
import DaylineCore
import SwiftUI

@MainActor
final class TimeFieldUI: ObservableObject {
    @Published var text = ""
    @Published var showsPicker = false
    @Published var query = ""
    @Published var hoveredSlot: Int?
    /// The last time this field handed to the model, so one edit is not
    /// committed twice when the text is normalised and the view re-renders.
    var lastCommitted: String?
}

/// A compact 24-hour field for entering a time by keyboard or mouse.
///
/// Typing four digits inserts the colon on its own ("0900" becomes "09:00"),
/// and "930", "9" or "09:30" are accepted when the field is left. The clock
/// button opens a list of quarter-hour slots, with a filter for anything else.
struct TimeField: View {
    var value: String
    var onCommit: (TimeOfDay) -> Void

    @StateObject private var ui = TimeFieldUI()
    @FocusState private var focused: Bool
    @FocusState private var filterFocused: Bool

    var body: some View {
        HStack(spacing: Space.xxs) {
            // Inside a grouped Form a text field draws its title as a label
            // beside it, which squeezed the time onto two lines. The title
            // stays for VoiceOver; "09:00" is only the placeholder.
            TextField("Time", text: $ui.text, prompt: Text("09:00"))
                .labelsHidden()
                .lineLimit(1)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.dlBody.monospacedDigit())
                .focused($focused)
                .frame(width: 42)
            Button {
                commitTypedOrRevert()
                ui.showsPicker = true
            } label: {
                Image(systemName: "clock")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ui.showsPicker ? DL.accentText : DL.muted)
                    .frame(width: 16, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableIconStyle())
            .accessibilityLabel("Choose time")
            .help("Choose a time")
            .popover(isPresented: $ui.showsPicker, arrowEdge: .bottom) {
                picker
            }
        }
        .padding(.horizontal, Space.xxs)
        .padding(.vertical, Space.xxs)
        .frame(width: 74)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        .help("Type a time like 0930, or click the clock for quick times")
        .onAppear {
            ui.text = value
            ui.lastCommitted = value
        }
        .onChange(of: value) { _, next in
            ui.lastCommitted = next
            guard !focused, next != ui.text else { return }
            ui.text = next
        }
        .onChange(of: ui.text) { _, next in
            normalize(next)
        }
        .onChange(of: focused) { _, isFocused in
            if isFocused {
                selectCurrentText()
            } else {
                commitTypedOrRevert()
            }
        }
        .onSubmit { commitTypedOrRevert() }
    }

    /// Selecting the whole time on focus means four fresh digits replace it
    /// instead of being appended to the old value.
    private func selectCurrentText() {
        DispatchQueue.main.async {
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
            editor.selectAll(nil)
        }
    }

    // MARK: - Typing

    private var currentMinutes: Int {
        TimeOfDay(typed: ui.text)?.minutes
            ?? TimeOfDay(value)?.minutes
            ?? TimeOfDay.now().minutes
    }

    /// Four bare digits gain their colon while typing, so "0900" becomes
    /// "09:00" without the user hunting for the colon key. Everything else is
    /// left alone until the field is submitted or loses focus; committing a
    /// half-typed "09:3" as 09:03 would fight the next keystroke.
    private func normalize(_ next: String) {
        let digits = next.filter { $0.isASCII && $0.isNumber }
        if !next.contains(":"), digits.count >= 4, digits.count == next.count {
            ui.text = String(digits.prefix(2)) + ":" + String(digits.dropFirst(2).prefix(2))
        }
    }

    private func commitTypedOrRevert() {
        if let parsed = TimeOfDay(typed: ui.text) {
            accept(parsed)
        } else {
            ui.text = value
        }
    }

    private func accept(_ parsed: TimeOfDay) {
        let display = parsed.display
        if ui.text != display { ui.text = display }
        guard display != value, display != ui.lastCommitted else { return }
        ui.lastCommitted = display
        onCommit(parsed)
    }

    // MARK: - Picker

    /// Quarter-hour slots, because those are the times a workday is actually
    /// made of. The filter covers everything in between.
    private var quarterSlots: [Int] {
        Array(stride(from: 0, to: 24 * 60, by: 15))
    }

    private var nearestSlot: Int {
        min((currentMinutes / 15) * 15, 24 * 60 - 15)
    }

    private var trimmedQuery: String {
        ui.query.trimmingCharacters(in: .whitespaces)
    }

    /// A typed time that is not on a quarter hour ("0910"), offered above the
    /// list so an exact minute is still one click away.
    private var exactMatch: Int? {
        let query = trimmedQuery
        let isFourDigits = query.count == 4 && query.allSatisfy { $0.isASCII && $0.isNumber }
        guard query.contains(":") || isFourDigits,
              let parsed = TimeOfDay(typed: query),
              parsed.minutes % 15 != 0 else { return nil }
        return parsed.minutes
    }

    private var filteredSlots: [Int] {
        let query = trimmedQuery.lowercased()
        guard !query.isEmpty else { return quarterSlots }
        let digits = query.filter { $0.isNumber }
        return quarterSlots.filter { slot in
            let compact = TimeOfDay(slot).display.replacingOccurrences(of: ":", with: "")
            if compact.contains(query) { return true }
            guard !digits.isEmpty else { return false }
            return compact.contains(digits)
                || String(Int(compact) ?? 0).contains(digits)
        }
    }

    /// The visible rows. An off-grid current time is kept in the list where it
    /// belongs, so the popover always shows what the field actually holds.
    private var listSlots: [Int] {
        var slots = filteredSlots
        if trimmedQuery.isEmpty,
           currentMinutes % 15 != 0,
           !slots.contains(currentMinutes) {
            slots.append(currentMinutes)
            slots.sort()
        }
        return slots
    }

    private var scrollTarget: Int {
        if trimmedQuery.isEmpty { return currentMinutes }
        if let exact = exactMatch { return exact }
        return filteredSlots.first ?? nearestSlot
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                SectionHeader(text: "Pick a Time")
                Spacer()
                Button("Now") {
                    choose(TimeOfDay.now())
                }
                .buttonStyle(.plain)
                .font(.dlCaption.weight(.semibold))
                .foregroundStyle(DL.accentText)
            }
            filterField
            timeList
            Text("15-minute steps. Type an exact time, like 0910.")
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.sm)
        .frame(width: 228)
        .onAppear {
            ui.query = ""
            ui.hoveredSlot = nil
            DispatchQueue.main.async { filterFocused = true }
        }
    }

    private var filterField: some View {
        HStack(spacing: Space.xxs) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(DL.muted)
            TextField("Type a time", text: $ui.query)
                .textFieldStyle(.plain)
                .font(.dlCaption)
                .focused($filterFocused)
                .accessibilityLabel("Filter times")
                .onSubmit { chooseFirstMatch() }
            if !ui.query.isEmpty {
                Button {
                    ui.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(DL.muted)
                }
                .buttonStyle(PressableIconStyle())
                .accessibilityLabel("Clear filter")
                .help("Clear the filter")
            }
        }
        .padding(.horizontal, Space.xs)
        .padding(.vertical, Space.xxs)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(DL.field))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .strokeBorder(filterFocused ? DL.accentBorder : DL.line, lineWidth: 1))
    }

    private var timeList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    if let exact = exactMatch {
                        timeRow(minutes: exact, label: "exact")
                            .id(exact)
                    }
                    ForEach(listSlots, id: \.self) { slot in
                        timeRow(minutes: slot)
                    }
                    if listSlots.isEmpty && exactMatch == nil {
                        Text("No times match.")
                            .font(.dlCaption)
                            .foregroundStyle(DL.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Space.xs)
                            .padding(.vertical, Space.xs)
                    }
                }
                .padding(.vertical, Space.xxs)
            }
            .frame(height: 244)
            .onAppear {
                let target = scrollTarget
                DispatchQueue.main.async {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
    }

    private func timeRow(minutes: Int, label: String? = nil) -> some View {
        let selected = minutes == currentMinutes
        return Button {
            choose(TimeOfDay(minutes))
        } label: {
            HStack(spacing: Space.xs) {
                Text(TimeOfDay(minutes).display)
                    .font(.dlBody.monospacedDigit())
                    .foregroundStyle(DL.ink)
                if let label {
                    Text(label)
                        .font(.dlCaption.weight(.semibold))
                        .foregroundStyle(DL.muted)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(DL.accentText)
                }
            }
            .padding(.horizontal, Space.xs)
            .padding(.vertical, Space.xxs)
            .background(RoundedRectangle(cornerRadius: Radius.inner(outer: Radius.control, padding: Space.xxs), style: .continuous)
                .fill(rowFill(minutes)))
            .overlay(RoundedRectangle(cornerRadius: Radius.inner(outer: Radius.control, padding: Space.xxs), style: .continuous)
                .strokeBorder(selected ? DL.accentBorder : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                ui.hoveredSlot = minutes
            } else if ui.hoveredSlot == minutes {
                ui.hoveredSlot = nil
            }
        }
        .accessibilityLabel("Set time to \(TimeOfDay(minutes).display)")
    }

    private func rowFill(_ minutes: Int) -> Color {
        if minutes == currentMinutes { return DL.accentSoft }
        if minutes == ui.hoveredSlot { return DL.field }
        return .clear
    }

    private func chooseFirstMatch() {
        guard !trimmedQuery.isEmpty else { return }
        if let exact = exactMatch {
            choose(TimeOfDay(exact))
        } else if let first = filteredSlots.first {
            choose(TimeOfDay(first))
        }
    }

    private func choose(_ time: TimeOfDay) {
        accept(time)
        ui.showsPicker = false
    }
}
