//
//  OverviewWindow.swift
//  Ultramix
//
//  The part of the timeline that is seen, as a frame in the overview: the
//  whole mix across one strip (TimelineOverview). Where the frame lies, and
//  how far the timeline is scrolled and how close it is shown when the frame
//  is dragged. As in FreeBus, so both programs feel the same.
//
//  Offsets here begin at beat 0: the few points the timeline leaves free
//  before it are the view's business.
//

import Foundation

nonisolated struct OverviewWindow: Equatable, Sendable {
    /// How far the timeline is scrolled, how much of it is seen and how wide
    /// all of it is, in points of the timeline.
    var offset: Double
    var view: Double
    var content: Double
    /// How wide the strip is that shows all of it.
    var width: Double

    /// The frame is never drawn narrower: close up in a long mix it could
    /// not be seen or taken hold of.
    static let narrowest: Double = 8

    /// How many beats the strip shows for a mix that ends there: a little
    /// more, so there is room to scroll past the last clip.
    static func span(endBeat: Double) -> Double { max(0, endBeat) + 64 }

    /// Points of the strip per point of the timeline.
    var scale: Double { content > 0 && width > 0 ? width / content : 0 }

    /// Where the frame lies in the strip.
    var frame: ClosedRange<Double> {
        guard scale > 0 else { return 0...max(0, width) }
        let from = min(width, max(0, offset * scale)), to = min(width, max(from, (offset + view) * scale))
        guard to - from < Self.narrowest else { return from...to }
        let left = min(max(0, width - Self.narrowest), max(0, (from + to - Self.narrowest) / 2))
        return left...min(width, left + Self.narrowest)
    }

    /// What of the strip is under the pointer.
    enum Part: Sendable {
        case leading, trailing, inside, beside
    }

    /// The edges of the frame reach a little to either side - on a narrow
    /// one only outwards, so that its middle can still be taken hold of.
    func part(at x: Double) -> Part {
        let frame = self.frame
        let inwards: Double = frame.upperBound - frame.lowerBound < 16 ? 0 : 4
        if x >= frame.lowerBound - 5, x <= frame.lowerBound + inwards { return .leading }
        if x >= frame.upperBound - inwards, x <= frame.upperBound + 5 { return .trailing }
        return frame.contains(x) ? .inside : .beside
    }

    /// The scroll position that brings a place of the strip into the middle
    /// of the view.
    func offset(centredAt x: Double) -> Double {
        let limit = max(0, content - view)
        return min(limit, max(0, scale > 0 ? x / scale - view / 2 : offset))
    }
}

/// A drag in the overview, from what the timeline showed when it began. Every
/// place is worked out from there, not from the last one: nothing adds up.
///
/// The frame goes sideways with the pointer, and down is closer, up further
/// away - what was taken hold of stays under the pointer. An edge of the
/// frame moves alone, and the other one stays.
nonisolated struct OverviewDrag: Equatable, Sendable {
    let part: OverviewWindow.Part
    /// How many beats the strip shows, and how wide it is.
    private let span: Double
    private let width: Double
    /// How much of the timeline is seen, in points.
    private let view: Double
    private let pixelsPerBeat: Double
    private let offset: Double
    /// How close and how far away the timeline can be shown at all.
    private let range: ClosedRange<Double>
    /// Where in what is seen the pointer took hold: 0 at its left, 1 at its
    /// right.
    private let hold: Double
    private let start: Double

    /// So far up or down the pointer goes before the zoom changes: a drag
    /// sideways is never quite level.
    static let slack: Double = 6
    /// So far after that for twice as close, or half.
    static let doubling: Double = 60

    /// Nil where there is nothing to drag yet.
    init?(_ window: OverviewWindow, span: Double, pixelsPerBeat: Double, range: ClosedRange<Double>, at x: Double) {
        guard span > 0, window.width > 0, window.view > 0, pixelsPerBeat > 0 else { return nil }
        part = window.part(at: x)
        self.span = span
        self.range = range
        width = window.width
        view = window.view
        self.pixelsPerBeat = pixelsPerBeat
        // Beside the frame: that place into the middle first.
        offset = part == .beside ? window.offset(centredAt: x) : window.offset
        hold = (x / window.width * span * pixelsPerBeat - offset) / window.view
        start = x
    }

    /// How close the timeline is shown and how far it is scrolled, with the
    /// pointer at `x` and moved up or down by `rise`, down being more.
    func place(at x: Double, down rise: Double) -> (pixelsPerBeat: Double, offset: Double) {
        let moved = (x - start) / width * span
        switch part {
        case .inside, .beside:
            let pull = abs(rise) <= Self.slack ? 0 : rise - (rise < 0 ? -Self.slack : Self.slack)
            // Only pressed: what is shown stays exactly as it is.
            guard moved != 0 || pull != 0 else { return (pixelsPerBeat, offset) }
            let zoom = pull == 0 ? pixelsPerBeat : fitted(pixelsPerBeat * pow(2, pull / Self.doubling))
            return (zoom, scrolled(x / width * span * zoom - hold * view, at: zoom))
        case .leading:
            guard moved != 0 else { return (pixelsPerBeat, offset) }
            let end = min(span, (offset + view) / pixelsPerBeat)
            let zoom = closeness(of: end - max(0, offset / pixelsPerBeat + moved))
            return (zoom, scrolled(end * zoom - view, at: zoom))
        case .trailing:
            guard moved != 0 else { return (pixelsPerBeat, offset) }
            let from = offset / pixelsPerBeat, end = min(span, (offset + view) / pixelsPerBeat)
            let zoom = closeness(of: min(span, end + moved) - from)
            return (zoom, scrolled(from * zoom, at: zoom))
        }
    }

    /// The zoom at which so many beats fill the view.
    private func closeness(of beats: Double) -> Double {
        fitted(view / max(view / range.upperBound, beats))
    }

    /// No further away than until everything is seen - or than it was.
    private func fitted(_ zoom: Double) -> Double {
        let furthest = min(pixelsPerBeat, max(range.lowerBound, view / span))
        return min(range.upperBound, max(furthest, zoom))
    }

    private func scrolled(_ offset: Double, at zoom: Double) -> Double {
        min(max(0, span * zoom - view), max(0, offset))
    }
}
