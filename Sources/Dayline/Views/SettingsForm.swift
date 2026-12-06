import SwiftUI

// The rows every Settings pane is built from. Each pane is a grouped `Form`,
// so these are thin: the system draws the row, the separator and the control.

/// A switch: turns a whole feature or section on or off.
struct FormSwitch: View {
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            if let subtitle { Text(subtitle) }
        }
        .toggleStyle(.switch)
        .tint(DL.calm)
    }
}

/// A checkbox: picks one item among several in a list.
struct FormCheckbox: View {
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            if let subtitle { Text(subtitle) }
        }
        .toggleStyle(.checkbox)
    }
}

/// A label on the left, its control or value on the right.
struct FormRow<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        LabeledContent {
            trailing
        } label: {
            Text(title)
            if let subtitle { Text(subtitle) }
        }
    }
}

/// A paragraph that explains a pane or a setting that has no control.
struct FormNote: View {
    var title: String?
    var message: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if let title {
                Text(title)
            }
            Text(message)
                .font(.dlCaption)
                .foregroundStyle(DL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
