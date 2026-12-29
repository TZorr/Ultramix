//
//  ChoicePanel.swift
//  Ultramix
//
//  Panels of buttons in place of menus, as in FreeBus: what can be chosen
//  stands in rows, all of it in sight, the chosen one in the accent colour; a
//  click chooses and the panel stays open for the next one. Here the pieces;
//  the panel of a transition bar is TransitionPanel.swift.
//

import SwiftUI

enum ChoicePanel {
    static let width: CGFloat = 396
    static let labelWidth: CGFloat = 66
    static let buttonHeight: CGFloat = 24
    static let gap: CGFloat = 6
}

/// The panel itself: its rows, one below the other.
struct ChoicePanelBody<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(14)
            .frame(width: ChoicePanel.width)
    }
}

/// What is chosen, at the left, level with the first of its rows of buttons.
struct ChoiceRow<Content: View>: View {
    let title: String
    let content: () -> Content

    init(_ title: String, @ViewBuilder _ content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: ChoicePanel.labelWidth, height: ChoicePanel.buttonHeight, alignment: .leading)
            VStack(spacing: ChoicePanel.gap) { content() }
        }
    }
}

struct ChoiceButton: View {
    let title: String
    let on: Bool
    let help: String
    let action: () -> Void

    init(_ title: String, on: Bool = false, help: String = "", action: @escaping () -> Void) {
        self.title = title
        self.on = on
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(ChoiceButtonStyle(on: on))
            .help(help)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Buttons side by side, as wide as each other.
struct ChoiceButtons<Value: Hashable>: View {
    let values: [Value]
    let title: (Value) -> String
    var help: (Value) -> String = { _ in "" }
    let chosen: (Value) -> Bool
    let choose: (Value) -> Void

    var body: some View {
        HStack(spacing: ChoicePanel.gap) {
            ForEach(values, id: \.self) { value in
                ChoiceButton(title(value), on: chosen(value), help: help(value)) { choose(value) }
            }
        }
    }
}

/// A button of a panel: all in a row as wide, the chosen one in the accent
/// colour, a little lighter under the pointer.
struct ChoiceButtonStyle: ButtonStyle {
    var on = false
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accent) private var accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: on ? .semibold : .regular))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(on ? AppAccent.label(on: accent) : Color.primary.opacity(0.9))
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .frame(height: ChoicePanel.buttonHeight)
            .background(on ? accent : Color.primary.opacity(hovering && enabled ? 0.17 : 0.10),
                        in: RoundedRectangle(cornerRadius: 5))
            .brightness(configuration.isPressed ? 0.12 : 0)
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
