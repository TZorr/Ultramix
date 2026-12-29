//
//  TransitionTags.swift
//  Ultramix
//
//  A transition bar is as wide as its time, and a few bars of music far
//  zoomed out are no wider than a finger. Such a bar shrinks to a line that
//  still says exactly where the transition is, and what the bar has no room
//  for - the picture of its fade, its name, the ⌄ - hangs under it on a tag
//  as wide as it needs. This decides which bars get one and how much is on
//  it; the timeline draws it (TimelineLayout.boxes).
//
//  A tag is centred on its bar and keeps to its own side of the middle
//  between it and the next. That goes by the zoom alone, never by where the
//  timeline is scrolled to, so nothing changes shape while it scrolls.
//

import Foundation

nonisolated enum TransitionTags {
    /// What a bar or its tag shows, the least first.
    enum Content: Int, Comparable, Sendable {
        case nothing, picture, button, pictureAndButton, all

        static func < (a: Content, b: Content) -> Bool { a.rawValue < b.rawValue }
    }

    /// One bar: where it is, in points, and how wide its name is.
    struct Bar: Sendable {
        var start: Double
        var end: Double
        var title: Double

        var width: Double { end - start }
        var middle: Double { (start + end) / 2 }
    }

    /// Room at either end of a bar, for the grips, and between two things on it.
    static let barMargin = 7.0
    static let gap = 7.0
    static let barPicture = 34.0
    static let barButton = 22.0
    static let narrowestButton = 14.0

    static let tagMargin = 4.0
    static let tagGap = 5.0
    static let tagPicture = 26.0
    static let tagButton = 18.0
    /// Free between two tags.
    static let between = 4.0

    /// What fits on the bar itself.
    static func onBar(_ bar: Bar) -> Content {
        let picture = barMargin + 2 + barPicture + gap + barButton + barMargin
        if bar.width >= picture + gap + bar.title { return .all }
        if bar.width >= picture { return .pictureAndButton }
        return bar.width >= narrowestButton + 2 * barMargin ? .button : .nothing
    }

    /// How wide a tag with this on it is; nil for what no tag is made of.
    static func width(_ content: Content, title: Double) -> Double? {
        switch content {
        case .all: 2 * tagMargin + tagPicture + tagGap + title + tagGap + tagButton
        case .pictureAndButton: 2 * tagMargin + tagPicture + tagGap + tagButton
        case .picture: 2 * tagMargin + tagPicture
        case .button, .nothing: nil
        }
    }

    /// The tag of each bar; nil where the bar shows as much without one, or
    /// where its neighbours leave no room - then it stays the plain bar.
    static func tags(_ bars: [Bar]) -> [Content?] {
        let onBars = bars.map(onBar)
        return bars.indices.map { i in
            let bar = bars[i]
            guard onBars[i] < .all else { return nil }
            var room = Double.infinity
            for j in bars.indices where j != i {
                let other = bars[j]
                // One with everything on it keeps its full height; any other
                // may have a tag as well, and the two share what is between.
                let free = onBars[j] == .all
                    ? max(other.start - bar.middle, bar.middle - other.end) - between
                    : min(abs(other.middle - bar.middle) / 2 - between / 2,
                          max(other.start - bar.middle, bar.middle - other.end) - between)
                room = min(room, free)
            }
            return [Content.all, .pictureAndButton, .picture].first { content in
                content > onBars[i] && (width(content, title: bar.title) ?? .infinity) / 2 <= room
            }
        }
    }
}

/// Zooming in on one transition and out again.
nonisolated enum TransitionZoom {
    /// The part of the view the transition fills.
    static let share = 0.5

    static func pixelsPerBeat(beats: Double, viewport: Double, range: ClosedRange<Double>) -> Double {
        guard beats > 0, viewport > 0 else { return range.lowerBound }
        return min(max(viewport * share / beats, range.lowerBound), range.upperBound)
    }
}
