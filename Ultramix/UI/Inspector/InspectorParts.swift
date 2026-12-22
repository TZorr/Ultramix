//
//  InspectorParts.swift
//  Ultramix
//
//  What the two inspectors are laid out with: sections that fold, as in
//  FreeBus, and one-line rows whose controls are all as wide, one column of
//  them down the inspector. In place of a grouped Form, whose boxes and row
//  heights spread a clip's few values over more than a window's height.
//

import SwiftUI
import AppKit

/// The scrolling column both inspectors stand in.
struct InspectorColumn<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 13))
    }
}

/// A part of the inspector under a line: its title, what is worth reading
/// even while it is folded, and the arrow that folds it. Remembered on this
/// Mac, by `key`.
struct InspectorSection<Content: View>: View {
    let title: String
    let subtitle: String
    /// Not above the first one: the card before it is border enough.
    let line: Bool
    @AppStorage private var expanded: Bool
    @ViewBuilder let content: Content

    init(_ title: String, subtitle: String = "", key: String, line: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.line = line
        _expanded = AppStorage(wrappedValue: true, "inspector.\(key)")
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if line { Divider().padding(.bottom, 6) }
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    Text(title).fontWeight(.semibold)
                    Spacer(minLength: 4)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 10)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "expanded" : "collapsed")
            if expanded { content }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }
}

/// One line: a label on the left, and on the right its value and what
/// changes it, in one box as wide as every other.
struct InspectorRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            HStack(spacing: 0) { content }
                .frame(width: 156, height: 28)
                .background(Color.primary.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .frame(height: 34)
    }
}

/// A value that is read, not typed, at the left of its box.
struct InspectorValue: View {
    let text: String

    var body: some View {
        Text(text)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A row with its value between − and +. ⇧ makes a step coarse where the
/// value has a coarse step.
struct InspectorStepper: View {
    let title: String
    let value: String
    var canDecrease = true
    var canIncrease = true
    let decreaseLabel: String
    let increaseLabel: String
    /// Called with −1 or +1, and whether ⇧ was held.
    let step: (_ direction: Int, _ coarse: Bool) -> Void

    var body: some View {
        InspectorRow(title) {
            button("minus", -1, canDecrease, decreaseLabel)
            Text(value)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            button("plus", 1, canIncrease, increaseLabel)
        }
    }

    private func button(_ symbol: String, _ direction: Int, _ enabled: Bool, _ label: String) -> some View {
        Button { step(direction, NSEvent.modifierFlags.contains(.shift)) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 32)
        }
        .buttonStyle(InspectorBoxButtonStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// A button at the end of a row's box, as high as it.
struct InspectorBoxButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .frame(maxHeight: .infinity)
            .foregroundStyle(Color.primary.opacity(enabled ? 1 : 0.35))
            .background(Color.primary.opacity(!enabled ? 0.05 : configuration.isPressed ? 0.2 : hovering ? 0.14 : 0.08))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Lock, Loop and Mute: segments of one bar, each on or off by itself.
struct InspectorSwitchStyle: ToggleStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                // The window's own ground for the words, so an active switch
                // is dark on light in the dark and light on dark in the light.
                .foregroundStyle(configuration.isOn ? Color(nsColor: .windowBackgroundColor) : Color.primary.opacity(0.85))
                .background(Color.primary.opacity(configuration.isOn ? 0.88 : hovering ? 0.08 : 0),
                            in: .rect(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// The one button of the inspector that writes something at once, in the
/// accent colour.
struct InspectorProminentStyle: ButtonStyle {
    @Environment(\.accent) private var accent
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .foregroundStyle(AppAccent.label(on: accent))
            .background(accent, in: .rect(cornerRadius: 10))
            .overlay((configuration.isPressed ? Color.black.opacity(0.18) : Color.white.opacity(hovering ? 0.12 : 0))
                .clipShape(.rect(cornerRadius: 10)).allowsHitTesting(false))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
