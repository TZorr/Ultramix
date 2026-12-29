//
//  TimelineLayout.swift
//  Ultramix
//
//  Where things are on the timeline: beats to pixels and back, which lane a
//  point is in, where an automation value sits in its lane. One struct for the
//  drawing and the hit-testing both, so what is drawn at a place is what a
//  click at that place finds.
//

import SwiftUI

enum TimelineTool: String, CaseIterable, Identifiable {
    case clips, volume, pan, lowPass, highPass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clips: "Clips"
        case .volume: "Volume"
        case .pan: "Pan"
        case .lowPass: "LPF"
        case .highPass: "HPF"
        }
    }

    var kind: AutomationKind? {
        switch self {
        case .clips: nil
        case .volume: .volume
        case .pan: .pan
        case .lowPass: .lowPass
        case .highPass: .highPass
        }
    }
}

enum DrawStyle: String, CaseIterable, Identifiable {
    case nodes, step, sine, triangle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nodes: "Nodes"
        case .step: "Step"
        case .sine: "Sine"
        case .triangle: "Triangle"
        }
    }

    var shape: GestureShape? {
        switch self {
        case .nodes: nil
        case .step: .step
        case .sine: .sine
        case .triangle: .triangle
        }
    }
}

enum LaneStyle {
    /// A lane by its number, from 1 - as the user counts them.
    static func number(_ lane: Int) -> String { "\(lane + 1)" }

    /// The colour a lane draws in: the one chosen in the mix, or its
    /// palette's. Every place that colours something by its lane asks here,
    /// so a chosen colour reaches all of them at once.
    static func color(_ lane: Int, _ document: MixDocument) -> Color {
        color(hex: document.laneColor(lane))
    }

    static func color(hex: String) -> Color {
        guard let rgb = HexColor.components(hex) else { return .gray }
        return Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

/// A transition bar as the strip shows it: the bar, or - too narrow for its
/// picture, name and ⌄ - a line where the bar would be and a tag with them
/// under it. Drawing, clicks and the pointer all go by this.
struct MarkBox {
    static let lineHeight: CGFloat = 6

    let mark: PlacedMark
    /// Exactly as wide as the transition is long.
    let bar: CGRect
    let tag: CGRect?
    /// What is on the tag.
    let content: TransitionTags.Content
    let viewWidth: CGFloat

    private static var widths: [String: CGFloat] = [:]

    /// How wide the name is as the bar writes it; the tag writes it a little
    /// smaller, into the same room. Measured once per name.
    static func titleWidth(_ mark: PlacedMark) -> CGFloat {
        let lock: CGFloat = mark.locked ? 17 : 0
        if let known = widths[mark.title] { return known + lock }
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let width = (mark.title as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        widths[mark.title] = width
        return width + lock
    }

    private func inView(_ rect: CGRect) -> CGRect {
        let left = min(max(rect.minX, 0), viewWidth)
        let right = max(min(rect.maxX, viewWidth), left)
        return CGRect(x: left, y: rect.minY, width: right - left, height: rect.height)
    }

    /// The part of the bar that is in view.
    var visibleBar: CGRect { inView(bar) }

    /// The part in view of what carries the picture and the name.
    var visible: CGRect { inView(tag ?? bar) }

    /// The ⌄ button at the right of the bar, clear of the end that is
    /// dragged, or of the tag. On a bar it stays in view while the bar runs
    /// out of it. Nil where there is no room, which leaves the right-click.
    var menuButton: CGRect? {
        if let tag {
            guard content >= .pictureAndButton else { return nil }
            let width = CGFloat(TransitionTags.tagButton)
            return CGRect(x: tag.maxX - CGFloat(TransitionTags.tagMargin) - width, y: tag.midY - 7.5, width: width, height: 15)
        }
        let margin = CGFloat(TransitionTags.barMargin)
        let shown = visibleBar
        let width = min(CGFloat(TransitionTags.barButton), shown.width - 2 * margin)
        guard width >= CGFloat(TransitionTags.narrowestButton) else { return nil }
        return CGRect(x: shown.maxX - margin - width, y: shown.midY - 9, width: width, height: 18)
    }

    /// How far outside the bar its ends can be taken hold of: a narrow one,
    /// or one that is only a line, keeps its inside for moving the whole.
    private var reach: CGFloat { tag != nil || bar.width < 40 ? 8 : 3 }

    func contains(_ p: CGPoint) -> Bool {
        tag?.contains(p) == true || bar.contains(p)
    }

    /// Whether a press there means this bar, a near miss included.
    func isNear(_ p: CGPoint) -> Bool {
        if tag?.contains(p) == true { return true }
        // Beside the tag the ends reach down to the bottom of the strip.
        let bottom = tag?.maxY ?? bar.maxY
        return p.x >= bar.minX - reach && p.x <= bar.maxX + reach && p.y >= bar.minY - 3 && p.y <= bottom + 3
    }

    /// The end a press there takes hold of; nil for the whole bar.
    func edge(at p: CGPoint) -> ClipEdge? {
        guard tag?.contains(p) != true else { return nil }
        let inside = min(6, bar.width / 4)
        if p.x < bar.minX + inside { return .start }
        return p.x > bar.maxX - inside ? .end : nil
    }
}

struct TimelineLayout: Equatable {
    static let rulerHeight: CGFloat = 26
    /// The strip of transition bars, between the ruler and the tempo lane.
    static let transitionHeight: CGFloat = 36
    /// Free above and below a bar in its strip.
    static let transitionInset: CGFloat = 4
    /// The tempo lane open, and folded down to a strip that still shows
    /// the curve and its points.
    static let tempoOpenHeight: CGFloat = 110
    static let tempoFoldedHeight: CGFloat = 30
    /// Room before beat 0, so the first clip's edge can be grabbed.
    static let leadingPad: CGFloat = 12

    /// The strip across the top of a clip that carries its name.
    static let nameHeight: CGFloat = 16
    /// Free above and below a clip in its lane.
    static let clipInset: CGFloat = 5

    let pixelsPerBeat: Double
    let scrollX: CGFloat
    /// How far the lanes are scrolled up under the strips above them, which
    /// stay where they are. Never further than there are lanes.
    let scrollY: CGFloat
    let size: CGSize
    /// Which lane each row shows, top to bottom. A, B, C in a mix; the live
    /// set reorders them (see LiveSet.compacted). Everything that places a
    /// lane or finds one under the pointer goes through here, so drawing,
    /// hits and drops follow the order together.
    let laneOrder: [Int]
    /// The lanes shown with a row per stem under each clip (LaneGeometry).
    let expanded: Set<Int>
    let tempoHeight: CGFloat
    /// Each row's height, top to bottom (LaneGeometry.height). They do not
    /// depend on the window's: what the lanes leave of it stays free.
    let heights: [CGFloat]

    init(pixelsPerBeat: Double, scrollX: CGFloat, scrollY: CGFloat = 0, size: CGSize, laneOrder: [Int], heights: [CGFloat],
         expanded: Set<Int> = [], tempoHeight: CGFloat = TimelineLayout.tempoOpenHeight) {
        self.pixelsPerBeat = pixelsPerBeat
        self.scrollX = scrollX
        self.scrollY = scrollY
        self.size = size
        self.heights = heights
        self.laneOrder = laneOrder
        self.expanded = expanded
        self.tempoHeight = tempoHeight
    }

    static func lanesTop(tempoHeight: CGFloat) -> CGFloat { rulerHeight + transitionHeight + tempoHeight }

    /// Where the clip lanes begin: a lane scrolled further up is not seen.
    var lanesTop: CGFloat { Self.lanesTop(tempoHeight: tempoHeight) }

    /// What is seen of the lanes, and of the free room under them.
    var lanesRect: CGRect {
        CGRect(x: 0, y: lanesTop, width: size.width, height: max(0, size.height - lanesTop))
    }

    /// The lower edge of the last lane.
    var lanesBottom: CGFloat { heights.reduce(lanesTop - scrollY, +) }

    /// The row under the last lane where "+ Lane" sits in the header.
    static let addLaneHeight: CGFloat = 28

    /// How high everything is that the lanes scroll over.
    static func lanesContent(_ heights: [CGFloat]) -> CGFloat { heights.reduce(addLaneHeight, +) }

    var transitionRect: CGRect {
        CGRect(x: 0, y: Self.rulerHeight, width: size.width, height: Self.transitionHeight)
    }

    var tempoRect: CGRect {
        CGRect(x: 0, y: Self.rulerHeight + Self.transitionHeight, width: size.width, height: tempoHeight)
    }

    /// Where the transition bars are in the strip, and the tags of those too
    /// narrow for what is on them (TransitionTags). All of them at once,
    /// those out of view too: how much room a tag has depends on the others.
    func boxes(for marks: [PlacedMark]) -> [MarkBox] {
        let tags = TransitionTags.tags(marks.map {
            TransitionTags.Bar(start: $0.start * pixelsPerBeat, end: $0.end * pixelsPerBeat,
                               title: Double(MarkBox.titleWidth($0)))
        })
        return zip(marks, tags).map { mark, tag in
            let strip = transitionRect.insetBy(dx: 0, dy: Self.transitionInset)
            let full = CGRect(x: x(mark.start), y: strip.minY,
                              width: CGFloat((mark.end - mark.start) * pixelsPerBeat), height: strip.height)
            guard let tag, let width = TransitionTags.width(tag, title: Double(MarkBox.titleWidth(mark))) else {
                return MarkBox(mark: mark, bar: full, tag: nil, content: .nothing, viewWidth: size.width)
            }
            // The line keeps the bar's time; the tag hangs right under it.
            let line = CGRect(x: full.minX, y: strip.minY - 1, width: full.width, height: MarkBox.lineHeight)
            let top = line.maxY + 1
            return MarkBox(mark: mark, bar: line,
                           tag: CGRect(x: full.midX - CGFloat(width) / 2, y: top, width: CGFloat(width),
                                       height: strip.maxY + 1 - top),
                           content: tag, viewWidth: size.width)
        }
    }

    func laneRect(_ lane: Int) -> CGRect {
        let row = laneOrder.firstIndex(of: lane) ?? lane
        let top = heights.prefix(row).reduce(lanesTop - scrollY, +)
        return CGRect(x: 0, y: top, width: size.width, height: row < heights.count ? heights[row] : 0)
    }

    func lane(atY y: CGFloat) -> Int? {
        guard y >= lanesTop else { return nil }
        var top = lanesTop - scrollY
        for (row, height) in heights.enumerated() {
            if y < top + height { return laneOrder[row] }
            top += height
        }
        return nil
    }

    /// One row of a lane: the clip's own (`part` nil) - the whole lane when
    /// it is not expanded - or a stem's under it.
    func rowRect(_ lane: Int, part: Stem?) -> CGRect {
        let rect = laneRect(lane)
        guard expanded.contains(lane) else { return rect }
        let rows = LaneGeometry.rows(laneHeight: Double(rect.height))
        let clip = CGFloat(rows.clip), stem = CGFloat(rows.stem)
        guard let part else { return CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: clip) }
        return CGRect(x: rect.minX, y: rect.minY + clip + CGFloat(part.rawValue) * stem, width: rect.width, height: stem)
    }

    /// The stem whose row holds `y` in an expanded lane; nil in the clip's
    /// row, or in a lane that is not expanded.
    func part(atY y: CGFloat, lane: Int) -> Stem? {
        guard expanded.contains(lane) else { return nil }
        return Stem.allCases.first { rowRect(lane, part: $0).minY <= y && y < rowRect(lane, part: $0).maxY }
    }

    func x(_ beat: Double) -> CGFloat {
        CGFloat(beat * pixelsPerBeat) + Self.leadingPad - scrollX
    }

    func beat(_ x: CGFloat) -> Double {
        Double(x + scrollX - Self.leadingPad) / pixelsPerBeat
    }

    var visibleBeats: ClosedRange<Double> {
        beat(0)...beat(size.width)
    }

    static func contentWidth(endBeat: Double, pixelsPerBeat: Double, viewport: CGFloat) -> CGFloat {
        max(viewport, CGFloat((endBeat + 64) * pixelsPerBeat) + leadingPad + viewport * 0.5)
    }

    /// A clip's box in its lane.
    func rect(for geometry: ClipGeometry, lane: Int) -> CGRect {
        let box = laneRect(lane).insetBy(dx: 0, dy: Self.clipInset)
        return CGRect(x: x(geometry.start), y: box.minY,
                      width: CGFloat(geometry.length * pixelsPerBeat), height: box.height)
    }

    // MARK: - Automation values

    /// Where a row's automation values run: the row, less a margin - a
    /// smaller one in a stem's thin row. In the clip's own row they stay
    /// under the strip with its name, as long as that leaves 36 points; a
    /// lower row lets the curve run over the strip rather than squash it.
    private func valueBox(_ lane: Int, _ part: Stem?) -> CGRect {
        let row = rowRect(lane, part: part)
        guard part == nil else { return row.insetBy(dx: 0, dy: 3) }
        let top = min(Self.clipInset + Self.nameHeight + 5, max(10, row.height - 46))
        return CGRect(x: row.minX, y: row.minY + top, width: row.width, height: row.height - top - 10)
    }

    func y(value: Double, kind: AutomationKind, lane: Int, part: Stem? = nil) -> CGFloat {
        let box = valueBox(lane, part)
        let unit: Double
        switch kind {
        case .volume: unit = Automation.faderTravel(dB: value)
        case .pan: unit = (value + 1) / 2
        case .lowPass, .highPass: unit = min(max(value, 0), 1)
        }
        return box.maxY - CGFloat(unit) * box.height
    }

    /// The value at height `y`, with a small detent at the natural resting
    /// place of each kind - unity volume, centre pan, a filter out (the top
    /// of a low-pass lane, the bottom of a high-pass one) - so the
    /// hand can find it without aiming.
    func value(atY y: CGFloat, kind: AutomationKind, lane: Int, part: Stem? = nil) -> Double {
        let box = valueBox(lane, part)
        let unit = Double(min(max((box.maxY - y) / box.height, 0), 1))
        switch kind {
        case .volume:
            return abs(unit - 0.5) < 0.012 ? 0 : (Automation.dB(faderTravel: unit) * 10).rounded() / 10
        case .pan:
            let value = unit * 2 - 1
            return abs(value) < 0.04 ? 0 : (value * 100).rounded() / 100
        case .lowPass:
            return unit > 0.98 ? 1 : (unit * 100).rounded() / 100
        case .highPass:
            return unit < 0.02 ? 0 : (unit * 100).rounded() / 100
        }
    }

    /// The values between two heights in a lane, lowest first - exactly,
    /// without the detents and rounding of `value(atY:)`, which would move
    /// a selection rectangle's edges. The bottom of a volume lane is silence.
    func valueRange(fromY a: CGFloat, toY b: CGFloat, kind: AutomationKind, lane: Int,
                    part: Stem? = nil) -> ClosedRange<Double> {
        let box = valueBox(lane, part)
        func value(_ y: CGFloat) -> Double {
            let unit = Double(min(max((box.maxY - y) / box.height, 0), 1))
            switch kind {
            case .volume: return Automation.dB(faderTravel: unit)
            case .pan: return unit * 2 - 1
            case .lowPass, .highPass: return unit
            }
        }
        let low = value(max(a, b))
        let high = value(min(a, b))
        return min(low, high)...max(low, high)
    }
}
