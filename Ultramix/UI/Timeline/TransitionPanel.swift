//
//  TransitionPanel.swift
//  Ultramix
//
//  The panel of a transition bar, at its ⌄ button and on a right-click: every
//  style in sight, by what it moves, the bar's own in the accent colour. It
//  stays open after a choice, so one style can be heard after the other while
//  the mix plays. Every choice goes the way the inspector's does.
//

import SwiftUI

struct TransitionPanel: View {
    let session: MixSession
    let ref: MarkRef
    let close: () -> Void

    var body: some View {
        ChoicePanelBody {
            if let mark = session.outline.placedMarks(session.grids).first(where: { $0.ref == ref }) {
                if mark.locked {
                    Label("Its clip is locked: unlock it to change the transition.", systemImage: "lock.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Group {
                    ForEach(StyleFamily.allCases, id: \.self) { family in
                        ChoiceRow(family.title) {
                            ChoiceButtons(values: TransitionStyle.allCases.filter { StyleFamily($0) == family },
                                          title: { $0.title }, help: { $0.summary },
                                          chosen: { mark.choice == .preset($0) },
                                          choose: { apply(.preset($0)) })
                        }
                    }
                    ChoiceRow("Other") { other(mark) }
                    Divider()
                    ChoiceRow("Transition") {
                        ChoiceButton("Delete Transition",
                                     help: "Removes the bar, and every volume, pan, low-pass and high-pass point inside its range on every lane (⌫). The curves either side stay.") {
                            pick()
                            session.removeSelectedMark()
                            close()
                        }
                    }
                }
                .disabled(mark.locked)
            }
        }
    }

    /// What is no style: the handover a beatmix wrote - shown, but only a
    /// beatmix can write it - and moves of the bar's own.
    private func other(_ mark: PlacedMark) -> some View {
        HStack(spacing: ChoicePanel.gap) {
            ChoiceButton("Beatmix Handover", on: mark.choice == nil,
                         help: mark.choice == nil
                             ? "The beatmix's own handover: the outgoing record fades and is cut where the bar ends."
                             : "Only a beatmix writes its handover. Undo (⌘Z) brings back one that a style has replaced.") {}
                .disabled(mark.choice != nil)
            ChoiceButton("Custom", on: mark.custom != nil,
                         help: "Moves of the bar's own, chosen one by one in the inspector. They start from the style it has now.") {
                guard mark.custom == nil else { return }
                apply(.custom(mark.choice?.moves ?? TransitionStyle.crossfade.moves))
            }
        }
    }

    private func pick() {
        session.selection = []
        session.selectedMark = ref
    }

    private func apply(_ choice: TransitionChoice) {
        pick()
        session.applyToSelectedMark(choice)
    }
}

/// The rows of the panel: the styles by what they are heard to do.
private enum StyleFamily: CaseIterable {
    case fade, filter, stereo

    init(_ style: TransitionStyle) {
        switch style {
        case .crossfade, .soft, .tape, .air: self = .fade
        case .underwater, .telephone, .filterReveal: self = .filter
        case .stereoDrift, .stereoHandoff: self = .stereo
        }
    }

    var title: String {
        switch self {
        case .fade: "Fade"
        case .filter: "Filter"
        case .stereo: "Stereo"
        }
    }
}
