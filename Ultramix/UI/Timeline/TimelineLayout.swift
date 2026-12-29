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
    let size: CGSize
    /// Which lane each row shows, top to bottom. A, B, C in a mix; the live
    /// set reorders them (see LiveSet.compacted). Everything that places a
    /// lane or finds one under the pointer goes through here, so drawing,
    /// hits and drops follow the order together.
    let laneOrder: [Int]
    /// The lanes shown with a row per stem under each clip (LaneGeometry).
    let expanded: Set<Int>
    let tempoHeight: CGFloat
    /// Each row's height, top to bottom. Worked out once: a curve asks for
    /// its row at every other pixel.
    private let heights: [CGFloat]

    init(pixelsPerBeat: Double, scrollX: CGFloat, size: CGSize, laneOrder: [Int] = Array(0..<Clip.defaultLanes),
         expanded: Set<Int> = [], tempoHeight: CGFloat = TimelineLayout.tempoOpenHeight) {
        self.pixelsPerBeat = pixelsPerBeat
        self.scrollX = scrollX
        self.size = size
        self.laneOrder = laneOrder
        self.expanded = expanded
        self.tempoHeight = tempoHeight
        let top = Self.rulerHeight + Self.transitionHeight + tempoHeight
        heights = LaneGeometry.heights(total: Double(size.height - top - Self.addLaneHeight),
                                       expanded: laneOrder.map { expanded.contains($0) })
            .map { CGFloat($0) }
    }

    /// Where the clip lanes begin.
    var lanesTop: CGFloat { Self.rulerHeight + Self.transitionHeight + tempoHeight }

    /// The strip under the last lane where "+ Lane" sits in the header.
    static let addLaneHeight: CGFloat = 28

    var transitionRect: CGRect {
        CGRect(x: 0, y: Self.rulerHeight, width: size.width, height: Self.transitionHeight)
    }

    var tempoRect: CGRect {
        CGRect(x: 0, y: Self.rulerHeight + Self.transitionHeight, width: size.width, height: tempoHeight)
    }

    /// A transition bar's box in the strip.
    func rect(for mark: PlacedMark) -> CGRect {
        let strip = transitionRect.insetBy(dx: 0, dy: Self.transitionInset)
        return CGRect(x: x(mark.start), y: strip.minY, width: CGFloat((mark.end - mark.start) * pixelsPerBeat),
                      height: strip.height)
    }

    /// The part of a transition bar that is in view.
    func visibleRect(for mark: PlacedMark) -> CGRect {
        let bar = rect(for: mark)
        let left = min(max(bar.minX, 0), size.width)
        let right = max(min(bar.maxX, size.width), left)
        return CGRect(x: left, y: bar.minY, width: right - left, height: bar.height)
    }

    /// The ⌄ button at the right of a transition bar, clear of the end that
    /// is dragged. It stays in view while the bar runs out of it. Nil on a
    /// bar too narrow for it, which leaves the right-click.
    func menuButton(for mark: PlacedMark) -> CGRect? {
        let bar = visibleRect(for: mark)
        let margin: CGFloat = 7
        let width = min(22, bar.width - 2 * margin)
        guard width >= 14 else { return nil }
        return CGRect(x: bar.maxX - margin - width, y: bar.midY - 9, width: width, height: 18)
    }

    func laneRect(_ lane: Int) -> CGRect {
        let row = laneOrder.firstIndex(of: lane) ?? lane
        let top = heights.prefix(row).reduce(lanesTop, +)
        return CGRect(x: 0, y: top, width: size.width, height: row < heights.count ? heights[row] : 0)
    }

    func lane(atY y: CGFloat) -> Int? {
        guard y >= lanesTop else { return nil }
        var top = lanesTop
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
