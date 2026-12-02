//
//  LibraryText.swift
//  Ultramix
//
//  How large the library writes its songs, the Apple Music list included:
//  the system's size, or smaller - more rows in sight, and long titles in
//  full more often.
//

import SwiftUI

enum LibraryText: String, CaseIterable, Identifiable {
    case standard, small

    static let storageKey = "libraryText"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .small: "Smaller"
        }
    }

    /// nil leaves the table's own font alone.
    var row: Font? { self == .small ? .system(size: 11) : nil }
    var artist: Font { self == .small ? .system(size: 9) : .caption }
    /// Between a title and its artist.
    var spacing: CGFloat { self == .small ? 0 : 1 }
}
