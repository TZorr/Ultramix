//
//  TimelineOverview.swift
//  Ultramix
//
//  The overview: the whole mix in a strip above the ruler, with a frame
//  around what the timeline shows - FreeBus's, so both feel the same.
//  Dragging the frame scrolls and zooms, a click beside it goes there, a
//  double-click shows all of it. Hidden in the View menu, with ⌥⌘O, or by a
//  right-click on it.
//
//  Three layers, so that nothing is drawn more often than it changes: the
//  clips with the mix, the frame with the scrolling, the playhead thirty
//  times a second.
//

import SwiftUI

struct TimelineOverview: View {
    static let height: CGFloat = 28

    let session: MixSession
    /// How far the timeline is scrolled, how wide it is and how close it is
    /// shown.
    let scrollX: CGFloat
    let viewport: CGFloat
    let pixelsPerBeat: Double
    /// Shows the timeline this close, scrolled so far from beat 0.
    let go: (_ pixelsPerBeat: Double, _ offset: Double) -> Void
    /// The drag is over.
    let letGo: () -> Void
    /// A double-click: the whole mix, or back.
    let toggleWhole: () -> Void

    var body: some View {
        let span = OverviewWindow.span(endBeat: session.endBeat)
        ZStack(alignment: .topLeading) {
            OverviewClips(session: session, span: span)
            OverviewFrame(span: span, scrollX: scrollX, viewport: viewport, pixelsPerBeat: pixelsPerBeat,
                          go: go, letGo: letGo, toggleWhole: toggleWhole)
            OverviewPlayhead(session: session, span: span)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .clipped()
    }
}

/// The clips, a thin row per lane in its colour, top to bottom as below.
private struct OverviewClips: View {
    let session: MixSession
    let span: Double

    private struct Item {
        let row: Int
        let start: Double
        let end: Double
        let color: Color
        let silent: Bool
    }

    var body: some View {
        // Read here, not in the Canvas: what the body reads draws it again.
        let document = session.outline
        let grids = session.grids
        let order = session.laneOrder
        let mask = session.laneMask
        let items = document.clips.compactMap { clip -> Item? in
            guard let grid = grids(clip.trackID), let row = order.firstIndex(of: clip.lane) else { return nil }
            let geometry = ClipGeometry(clip: clip, grid: grid)
            return Item(row: row, start: geometry.start, end: geometry.end, color: LaneStyle.color(clip.lane, document),
                        silent: clip.muted || mask & (1 << clip.lane) == 0)
        }
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.primary.opacity(0.05)))
            guard span > 0, !order.isEmpty else { return }
            let perBeat = Double(size.width) / span
            let row = min(9, (size.height - 6) / CGFloat(order.count))
            for item in items {
                let left = CGFloat(item.start * perBeat)
                // A sliver short, so clips end to end can be told apart.
                let rect = CGRect(x: left, y: 3 + CGFloat(item.row) * row,
                                  width: max(1, CGFloat((item.end - item.start) * perBeat) - 0.5), height: max(1, row - 1))
                context.fill(Path(rect), with: .color(item.color.opacity(item.silent ? 0.3 : 0.85)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The frame around what the timeline shows, what is out of sight darker.
/// All of the strip is dragged through it (OverviewDrag).
private struct OverviewFrame: View {
    let span: Double
    let scrollX: CGFloat
    let viewport: CGFloat
    let pixelsPerBeat: Double
    let go: (Double, Double) -> Void
    let letGo: () -> Void
    let toggleWhole: () -> Void

    /// The drag that is under way, with what was shown when it began.
    @State private var drag: OverviewDrag?
    /// What the pointer is over.
    @State private var part = OverviewWindow.Part.inside
    /// Goes back by itself also when a drag is called off.
    @GestureState private var held = false

    private var pointer: PointerStyle {
        switch drag?.part ?? part {
        case .leading, .trailing: .columnResize
        case .inside, .beside: drag == nil ? .grabIdle : .grabActive
        }
    }

    private func end() {
        guard drag != nil else { return }
        drag = nil
        letGo()
    }

    var body: some View {
        GeometryReader { geometry in
            let window = OverviewWindow(offset: Double(max(0, scrollX - TimelineLayout.leadingPad)), view: Double(viewport),
                                        content: span * pixelsPerBeat, width: Double(geometry.size.width))
            let from = CGFloat(window.frame.lowerBound), to = CGFloat(window.frame.upperBound)
            Canvas { context, size in
                for rect in [CGRect(x: 0, y: 0, width: from, height: size.height),
                             CGRect(x: to, y: 0, width: max(0, size.width - to), height: size.height)] {
                    context.fill(Path(rect), with: .color(.black.opacity(context.environment.colorScheme == .dark ? 0.4 : 0.18)))
                }
                let frame = CGRect(x: from, y: 0, width: to - from, height: size.height).insetBy(dx: 0.75, dy: 0.75)
                context.stroke(Path(roundedRect: frame, cornerRadius: 3),
                               with: .color(Color.primary.opacity(drag == nil ? 0.7 : 1)), lineWidth: 1.5)
            }
            .contentShape(Rectangle())
            .pointerStyle(pointer)
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard case .active(let point) = phase else { return }
                let over = window.part(at: Double(point.x))
                if over != part { part = over }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .updating($held) { _, held, _ in held = true }
                .onChanged { value in
                    // The press that opens the menu reaches the gesture too.
                    if drag == nil, TimelinePanel.opensMenu(NSApp.currentEvent) { return }
                    let going = drag ?? OverviewDrag(window, span: span, pixelsPerBeat: pixelsPerBeat, range: TimelineZoom.range,
                                                     at: Double(value.startLocation.x))
                    guard let going else { return }
                    if drag == nil { drag = going }
                    let place = going.place(at: Double(value.location.x), down: Double(value.translation.height))
                    go(place.pixelsPerBeat, place.offset)
                }
                .onEnded { _ in end() })
            .simultaneousGesture(TapGesture(count: 2).onEnded { toggleWhole() })
            .onChange(of: held) { if !held { end() } }
            .onDisappear { end() }
        }
        .help("The whole mix. Drag the frame to scroll, down and up to zoom in and out, or one of its edges; click beside it to go there. Double-click for the whole mix and back; right-click to hide the overview")
        .accessibilityLabel("Overview")
    }
}

private struct OverviewPlayhead: View {
    let session: MixSession
    let span: Double

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 1, height: geometry.size.height)
                    .offset(x: CGFloat(max(0, session.playheadBeat()) / span) * geometry.size.width)
            }
        }
        .allowsHitTesting(false)
    }
}
