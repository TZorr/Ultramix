//
//  LaneGeometry.swift
//  Ultramix
//
//  How high the timeline's lanes are, how an expanded lane is shared among
//  its rows - the clip's own on top, then one per stem -, and how far the
//  lanes scroll.
//
//  Every lane has a height of its own, set by dragging the lower edge of its
//  header, whatever the window's: the lanes begin at the top, what they leave
//  stays free, and what does not fit is scrolled to. An expanded lane keeps
//  the clip's row as high as it was and gets a row half as high per stem.
//
//  The timeline and the lane headers both work their rows out from these
//  heights, so they cannot drift apart - and the headers are never given
//  heights measured from the timeline (see LaneHeaders).
//

import Foundation

nonisolated enum LaneGeometry {
    /// An expanded lane against its own row: one for the clip, a half for
    /// each stem.
    static let expandedWeight = 3.0
    static let minimumLane = 44.0
    static let maximumLane = 480.0
    /// A lane nobody has given a height.
    static let standardLane = 150.0
    /// A stem row is never thinner than this; the clip's row gets what the
    /// four leave, and never less than a collapsed lane's minimum.
    static let minimumStemRow = 18.0

    /// A lane's own row within what it may be.
    static func held(_ own: Double) -> Double {
        own.isFinite ? min(max(own, minimumLane), maximumLane) : standardLane
    }

    /// How high a lane is drawn, with its own row as high as `own`.
    static func height(own: Double, expanded: Bool) -> Double {
        held(own) * (expanded ? expandedWeight : 1)
    }

    /// The other way round: the own row of a lane dragged to `height`.
    static func own(height: Double, expanded: Bool) -> Double {
        held(height / (expanded ? expandedWeight : 1))
    }

    /// An expanded lane of `height`: the clip's row and each stem row's,
    /// adding up to `height`. A third for the clip, a sixth each for the
    /// stems; where a third is under a lane's minimum, the clip's row keeps
    /// the minimum and the stems share the rest.
    static func rows(laneHeight height: Double) -> (clip: Double, stem: Double) {
        let stems = Double(Stem.allCases.count)
        var stem = height * 0.5 / expandedWeight
        if height - stems * stem < minimumLane { stem = max(minimumStemRow, (height - minimumLane) / stems) }
        return (height - stems * stem, stem)
    }

    // MARK: - Scrolling

    /// A scroll position the lanes can have: never past the last of them.
    static func scroll(_ offset: Double, content: Double, view: Double) -> Double {
        min(max(0, content - view), max(0, offset))
    }

    /// The scroll position nearest to `offset` that has a lane in sight; its
    /// top, where it is higher than the view.
    static func scroll(_ offset: Double, showing top: Double, height: Double, content: Double, view: Double) -> Double {
        let wanted = min(top, max(offset, top + height - view))
        return scroll(wanted, content: content, view: view)
    }

    /// How far the lanes scroll with each step of a clip dragged out of them
    /// at the top or the bottom - faster the further out; 0 inside.
    static func edgeStep(y: Double, top: Double, bottom: Double) -> Double {
        let out = y < top ? y - top : y > bottom ? y - bottom : 0
        return out == 0 ? 0 : (out < 0 ? -1 : 1) * min(14, 2 + abs(out) / 5)
    }
}
