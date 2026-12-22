//
//  InspectorParts.swift
//  Ultramix
//
//  What the two inspectors are laid out with: sections that fold, as in
//  FreeBus, and one-line rows. In place of a grouped Form, whose boxes and
//  row heights spread a clip's few values over more than a window's height.
//

import SwiftUI

/// The scrolling column both inspectors stand in.
struct InspectorColumn<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) { content }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .controlSize(.small)
        .font(.callout)
    }
}

/// A part of the inspector under a line: its title, what is worth reading
/// even while it is folded, and the arrow that folds it. Remembered on this
/// Mac, by `key`.
struct InspectorSection<Content: View>: View {
    let title: String
    let subtitle: String
    @AppStorage private var expanded: Bool
    @ViewBuilder let content: Content

    init(_ title: String, subtitle: String = "", key: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        _expanded = AppStorage(wrappedValue: true, "inspector.\(key)")
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider()
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    Text(title).fontWeight(.semibold)
                    Spacer(minLength: 4)
                    Text(subtitle)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 10)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "expanded" : "collapsed")
            if expanded { content }
        }
    }
}

/// One line: a label on the left, its value and controls on the right.
struct InspectorRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            content
        }
        .frame(minHeight: 20)
    }
}
