import AppKit
import DaylineCore
import SwiftUI

@MainActor
final class TimeFieldUI: ObservableObject {
    @Published var text = ""
    @Published var showsPicker = false
    @Published var pickerMinutes = 0
    /// The last time this field handed to the model, so one edit is not
    /// committed twice when the text is normalised and the view re-renders.
    var lastCommitted: String?
}

/// A compact 24-hour field for entering a time by keyboard or mouse.
///
/// Typing four digits inserts the colon on its own ("0900" becomes "09:00"),
/// and "930", "9" or "09:30" are accepted when the field is left. The clock
/// button opens a clock-face picker for the mouse.
struct TimeField: View {
    var value: String
    var onCommit: (TimeOfDay) -> Void

    @StateObject private var ui = TimeFieldUI()
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField("09:00", text: $ui.text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 12.5, design: .monospaced))
                .focused($focused)
                .frame(width: 42)
            Button {
                ui.pickerMinutes = currentMinutes
                ui.showsPicker = true
            } label: {
                Image(systemName: "clock")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ui.showsPicker ? DL.accent : DL.muted)
                    .frame(width: 16, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose time")
            .help("Choose a time")
            .popover(isPresented: $ui.showsPicker, arrowEdge: .bottom) {
                picker
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .frame(width: 74)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DL.field))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DL.line, lineWidth: 1))
        .help("Type a time like 0930, or click the clock to pick one")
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

    private var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "Set time")
                Spacer()
                Button("Now") {
                    apply(TimeOfDay.now())
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(DL.accent)
            }
            ClockFacePicker(minutes: Binding(
                get: { ui.pickerMinutes },
                set: { minutes in
                    ui.pickerMinutes = minutes
                    apply(TimeOfDay(minutes))
                }
            ))
            .frame(height: 160)
            HStack {
                Text(TimeOfDay(ui.pickerMinutes).display)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                Spacer()
                Button("Done") { ui.showsPicker = false }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(14)
        .frame(width: 216)
    }

    private func apply(_ time: TimeOfDay) {
        ui.pickerMinutes = time.minutes
        accept(time)
    }
}

/// A native clock face, so a time can be set with the mouse instead of typed.
private struct ClockFacePicker: NSViewRepresentable {
    @Binding var minutes: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .clockAndCalendar
        picker.datePickerElements = .hourMinute
        picker.datePickerMode = .single
        picker.isBezeled = false
        picker.drawsBackground = false
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        picker.dateValue = date(for: minutes)
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.parent = self
        let next = date(for: minutes)
        if abs(picker.dateValue.timeIntervalSince(next)) >= 30 {
            picker.dateValue = next
        }
    }

    private func date(for minutes: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: minutes, to: start) ?? start
    }

    final class Coordinator: NSObject {
        var parent: ClockFacePicker

        init(_ parent: ClockFacePicker) {
            self.parent = parent
        }

        @objc func changed(_ sender: NSDatePicker) {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: sender.dateValue)
            let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            guard minutes != parent.minutes else { return }
            parent.minutes = minutes
        }
    }
}
