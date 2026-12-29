//
//  TimelineScrollbar.swift
//  Ultramix
//
//  The scroll bars of the timeline, always there: one under it, one at the
//  right of its lanes. The ScrollView's own scroller follows the system's
//  "Show scroll bars" setting, which by default is an overlay that appears
//  only while scrolling - with a mouse that has no horizontal wheel, that is
//  no scroll bar at all, and `.scrollIndicators(.visible)` does not change it
//  on macOS. The lanes have no ScrollView at all: they are drawn further up
//  (TimelineLayout.scrollY).
//
//  Drawn in a Canvas, which has no minimum size of its own, so no thumb
//  position or width can feed back into the window's layout. One gesture
//  covers the whole bar: grabbing the thumb drags it, clicking the track
//  beside it jumps there with the thumb centred on the pointer.
//

import SwiftUI

struct TimelineScrollbar: View {
    /// How thick a bar is.
    static let height: CGFloat = 14
    static let minimumThumb: CGFloat = 32

    var axis: Axis = .horizontal
    let offset: CGFloat
    /// How long all of it is, and how much of that is seen.
    let content: CGFloat
    let viewport: CGFloat
    let scroll: (CGFloat) -> Void

    /// Where in the thumb the pointer took hold, while dragging.
    @State private var grab: CGFloat?
    /// The bar's own length, as last drawn - the gesture needs it.
    @State private var track: CGFloat = 0

    private var vertical: Bool { axis == .vertical }
    private func along(_ point: CGPoint) -> CGFloat { vertical ? point.y : point.x }

    var body: some View {
        let dragging = grab != nil
        Canvas { context, size in
            let metrics = Self.metrics(track: vertical ? size.height : size.width, offset: offset,
                                       content: content, viewport: viewport)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.primary.opacity(0.05)))
            let thumb = vertical ? CGRect(x: (size.width - 8) / 2, y: metrics.place, width: 8, height: metrics.thumb)
                                 : CGRect(x: metrics.place, y: (size.height - 8) / 2, width: metrics.thumb, height: 8)
            context.fill(Path(roundedRect: thumb, cornerRadius: 4),
                         with: .color(Color.primary.opacity(dragging ? 0.5 : 0.32)))
        }
        .frame(width: vertical ? Self.height : nil, height: vertical ? nil : Self.height)
        .onGeometryChange(for: CGFloat.self, of: { vertical ? $0.size.height : $0.size.width }) { length in
            track = length
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let metrics = Self.metrics(track: track, offset: offset, content: content, viewport: viewport)
                    if grab == nil {
                        let start = along(value.startLocation)
                        let onThumb = start >= metrics.place && start <= metrics.place + metrics.thumb
                        grab = onThumb ? start - metrics.place : metrics.thumb / 2
                    }
                    let place = min(max(along(value.location) - (grab ?? 0), 0), metrics.travel)
                    scroll(metrics.travel > 0 ? place / metrics.travel * metrics.maxScroll : 0)
                }
                .onEnded { _ in grab = nil }
        )
    }

    /// Thumb length, how far it can travel, where it is, and the scroll
    /// distance that travel stands for - for a bar `track` points long.
    static func metrics(track: CGFloat, offset: CGFloat, content: CGFloat, viewport: CGFloat)
        -> (thumb: CGFloat, travel: CGFloat, place: CGFloat, maxScroll: CGFloat)
    {
        let maxScroll = max(0, content - viewport)
        let thumb = maxScroll > 0 ? min(track, max(minimumThumb, track * viewport / content)) : track
        let travel = max(0, track - thumb)
        let place = maxScroll > 0 ? min(max(offset / maxScroll, 0), 1) * travel : 0
        return (thumb, travel, place, maxScroll)
    }
}
