//
//  ClipSelectionStyle.swift
//  Ultramix
//
//  What the border of a selected clip is drawn in: the accent, its lane's
//  colour, or a colour of its own. The border alone - the clip's fill and
//  waveform say which lane it is on, selected or not. The accent is the
//  default: in the lane's colour the border hardly stood out from the clip.
//

import SwiftUI

enum ClipSelectionStyle: String, CaseIterable, Identifiable {
    case lane, accent, own

    static let standard = ClipSelectionStyle.accent
    static let storageKey = "clipSelectionStyle"
    /// The own colour, as six-digit hex like the accent's.
    static let colorKey = "clipSelectionColor"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lane: "Lane"
        case .accent: "Accent"
        case .own: "Own"
        }
    }

    /// The border's colour; nil is the lane's. While no own colour has been
    /// picked, Own is the accent too.
    func color(own hex: String, accent: Color) -> Color? {
        switch self {
        case .lane: nil
        case .accent: accent
        case .own: AppAccent.components(hex) == nil ? accent : AppAccent.color(hex)
        }
    }
}
