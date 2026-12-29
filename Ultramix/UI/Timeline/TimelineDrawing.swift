//
//  TimelineDrawing.swift
//  Ultramix
//
//  The timeline in two Canvases, one over the other. The backdrop: grid,
//  ruler, the tempo curve with its points, the clips with their waveforms. In
//  front of it what is dragged most: the automation curves, the selection
//  rectangle, the picked transition's range. Dragging a point redraws the
//  front alone; with everything in one Canvas each step drew every waveform
//  again, and the pointer ran ahead of the point. The playhead is in neither -
//  it moves sixty times a second and lives in its own overlay.
//
//  Only what is visible is drawn: waveforms column by column from the pyramid
//  level with about a bucket per pixel, curves sampled every two pixels. A
//  redraw costs by the window's width, not the length of the mix.
//

import SwiftUI

struct ClipDrawItem {
    let id: UUID
    let trackID: UUID
    let lane: Int
    let geometry: ClipGeometry
    let segments: [ClipSegment]
    let title: String
    let sourceBPM: Double
    let targetBPM: Double?
    let tempoAnchorBeat: Int
    let rampStartBeat: Int?
    let waveform: Waveform?
    let selected: Bool
    let muted: Bool
    let locked: Bool
    let looping: Bool
    let outOfRange: Bool
    let gainDB: Double
    let pitch: PitchShift
    let anchorBeat: Int
    /// In the clip's own beats; add `anchorBeat` for the timeline.
    let automation: ClipAutomation
    /// Its stems as they play - the lane's stem switches on top - drawn as
    /// rows under it when its lane is expanded.
    let parts: ClipParts
    let expanded: Bool
    /// The stems' waveforms, in the order of `Stem.allCases`; nil until the
    /// track is separated and they are loaded.
    let stemWaveforms: [Waveform]?
    /// How far the track's separation has got, while it runs.
    let separating: Double?
    /// Whether the track has stems of this separator's - from the library,
    /// not the disk, so drawing stats no files.
    let separated: Bool
    /// The stem row picked on this clip, if it is selected on one.
    let selectedPart: Stem?

    /// The automation of a row: the clip's own, or a stem's.
    func automation(_ part: Stem?) -> ClipAutomation {
        part.map { parts[$0].automation } ?? automation
    }

    /// The rows it draws automation in: its own, and its stems' when expanded.
    var rows: [Stem?] { expanded ? [nil] + Stem.allCases.map { $0 } : [nil] }

    /// The kinds of automation a row has anything drawn of. On a folded lane
    /// the clip is one thing, its stems' automation included - which nothing
    /// else would show there.
    func drawnKinds(_ part: Stem?) -> [AutomationKind] {
        AutomationKind.allCases.filter { kind in
            automation(part).has(kind)
                || (part == nil && !expanded && Stem.allCases.contains { parts[$0].automation.has(kind) })
        }
    }
}

/// A step, sine or triangle being dragged out, before it is committed.
struct DraftGesture {
    var clip: UUID
    var lane: Int
    /// The stem row it is drawn on; nil for the clip's own.
    var part: Stem? = nil
    /// As dragged, in timeline beats - what is committed.
    var drawn: AutomationGesture
    /// In the clip's own beats and cut to the clip - what is drawn.
    var gesture: AutomationGesture
}

/// What the Canvas draws, gathered once per update.
struct TimelineSnapshot {
    var clips: [ClipDrawItem] = []
    var tempo: TempoMap
    /// The master tempo while it is locked: every tempo point sits on it.
    var master: Double?
    var curves: [LanePlan]
    /// Each lane's stems' curves, `[lane][stem.rawValue]`, for the rows.
    var partCurves: [[LanePlan]]
    var laneMask: Int
    var tool: TimelineTool
    var draft: DraftGesture?
    var selection: AutomationSelection?
    var marquee: CGRect?
    /// The accent colour to draw with - a Canvas cannot read the
    /// environment, so it is carried in here (see AppAccent).
    var accent: Color
    /// Clip fill, grid and lane tint as set in Settings, for the same reason.
    var look: TimelineLook
    /// What a selected clip's border is drawn in; nil is its lane's colour.
    var clipSelection: Color?
    /// Each lane's colour, from the mix - worked out once here, since the
    /// Canvas cannot reach the session - and what a name on it is written in.
    var laneColors: [Color]
    var nameColors: [Color]
    /// The transition bars, the one picked, and one being drawn (timeline
    /// beats).
    var marks: [PlacedMark]
    var selectedMark: MarkRef?
    var draftMark: ClosedRange<Double>?
    /// Which two lanes each bar leads between, for the picture on it. Only
    /// for the backdrop, which draws the bars.
    var markLanes: [MarkRef: (outgoing: Int, incoming: Int)] = [:]

    /// - Parameter curves: false for the backdrop, which draws none. It then
    ///   goes by the mix's outline, which a dragged point leaves as it is.
    init(session: MixSession, library: Library, tool: TimelineTool, curves withCurves: Bool = true, draft: DraftGesture? = nil,
         selection: AutomationSelection? = nil, marquee: CGRect? = nil, accent: Color = .accentColor,
         look: TimelineLook = .standard, clipSelection: Color? = nil,
         draftMark: ClosedRange<Double>? = nil) {
        self.selection = selection
        self.marquee = marquee
        self.accent = accent
        self.look = look
        self.clipSelection = clipSelection
        self.draftMark = draftMark
        selectedMark = session.selectedMark
        let document = withCurves ? session.document : session.outline
        marks = document.placedMarks(session.grids)
        tempo = session.tempo
        master = document.masterLocked ? document.masterBPM : nil
        laneColors = (0..<Clip.maxLanes).map { LaneStyle.color($0, document) }
        nameColors = (0..<Clip.maxLanes).map { LaneStyle.color(hex: HexColor.nameColor(on: document.laneColor($0))) }
        laneMask = session.laneMask
        self.tool = tool
        self.draft = draft
        let grids = session.grids
        var curves = !withCurves ? [] : session.plan?.lanes
            ?? (0..<Clip.maxLanes).map { LanePlan(document: document, lane: $0, grids: grids) }
        var partCurves = !withCurves ? [] : session.plan?.partLanes ?? (0..<Clip.maxLanes).map { lane in
            Stem.allCases.map { LanePlan(document: document, lane: lane, grids: grids, part: $0) }
        }
        if let draft {
            // The row being drawn on, with the gesture in it.
            var withDraft = document
            if let i = withDraft.clips.firstIndex(where: { $0.id == draft.clip }) {
                if let part = draft.part {
                    withDraft.clips[i].parts[part].automation.gestures.append(draft.gesture)
                } else {
                    withDraft.clips[i].automation.gestures.append(draft.gesture)
                }
            }
            if let part = draft.part {
                partCurves[draft.lane][part.rawValue] = LanePlan(document: withDraft, lane: draft.lane, grids: grids, part: part)
            } else {
                curves[draft.lane] = LanePlan(document: withDraft, lane: draft.lane, grids: grids)
            }
        }
        self.curves = curves
        self.partCurves = partCurves
        if !withCurves, !marks.isEmpty {
            let transitions = document.transitions(grids)
            for mark in marks {
                guard let found = MixDocument.transition(over: mark.start, mark.end, among: transitions) else { continue }
                markLanes[mark.ref] = (found.outgoingLane, found.incomingLane)
            }
        }
        let outOfRange = session.outOfRange
        for clip in document.clips {
            guard let track = library.track(clip.trackID), let grid = track.grid else { continue }
            let geometry = ClipGeometry(clip: clip, grid: grid)
            clips.append(ClipDrawItem(
                id: clip.id, trackID: clip.trackID, lane: clip.lane, geometry: geometry, segments: geometry.segments(),
                title: track.displayName, sourceBPM: grid.bpm, targetBPM: clip.targetBPM,
                tempoAnchorBeat: clip.tempoAnchorBeat, rampStartBeat: clip.rampStartBeat,
                waveform: library.waveforms[clip.trackID],
                selected: session.selection.contains(clip.id), muted: clip.muted,
                locked: clip.locked, looping: clip.looping, outOfRange: outOfRange.contains(clip.id), gainDB: clip.gainDB,
                pitch: clip.pitch, anchorBeat: clip.anchorBeat, automation: clip.automation,
                parts: document.playedParts(clip), expanded: session.expandedLanes.contains(clip.lane),
                stemWaveforms: library.stemWaveforms[clip.trackID], separating: library.separating[clip.trackID],
                separated: track.stems?.isCurrent == true,
                selectedPart: session.selection.contains(clip.id) ? session.selectedPart : nil))
        }
    }
}

/// The timeline without its curves (see the top of this file). It is drawn
/// again when one of its values changes, or something it reads - and it reads
/// the mix's outline, never the mix itself.
struct TimelineBackdrop: View, Equatable {
    let session: MixSession
    let library: Library
    let layout: TimelineLayout
    let tool: TimelineTool
    let accent: Color
    let look: TimelineLook
    let clipSelection: Color?

    static func == (a: TimelineBackdrop, b: TimelineBackdrop) -> Bool {
        a.session === b.session && a.library === b.library && a.layout == b.layout && a.tool == b.tool
            && a.accent == b.accent && a.look == b.look && a.clipSelection == b.clipSelection
    }

    var body: some View {
        let snapshot = TimelineSnapshot(session: session, library: library, tool: tool, curves: false,
                                        accent: accent, look: look, clipSelection: clipSelection)
        let layout = layout
        Canvas { context, size in
            TimelineDrawing.backdrop(&context, size: size, snapshot: snapshot, layout: layout)
        }
    }
}

enum TimelineDrawing {

    static func backdrop(_ context: inout GraphicsContext, size: CGSize, snapshot: TimelineSnapshot, layout: TimelineLayout) {
        background(&context, size, snapshot, layout)
        grid(&context, size, snapshot.look, layout)
        ruler(&context, size, layout)
        transitionStrip(&context, size, snapshot, layout)
        tempoLane(&context, size, snapshot, layout)
        // Scrolled up, the lanes go under the strips above them.
        var lanes = context
        lanes.clip(to: Path(layout.lanesRect))
        for clip in snapshot.clips {
            self.clip(&lanes, clip, snapshot.laneColors[clip.lane], snapshot.nameColors[clip.lane], snapshot.look, snapshot.clipSelection, (snapshot.tool.kind, snapshot.accent), size, layout)
        }
    }

    static func front(_ context: inout GraphicsContext, size: CGSize, snapshot: TimelineSnapshot, layout: TimelineLayout) {
        draftBar(&context, snapshot, layout)
        var lanes = context
        lanes.clip(to: Path(layout.lanesRect))
        automation(&lanes, size, snapshot, layout)
        markSpan(&context, size, snapshot, layout)
    }

    // MARK: - Background and grid

    private static func background(_ context: inout GraphicsContext, _ size: CGSize,
                                   _ snapshot: TimelineSnapshot, _ layout: TimelineLayout) {
        context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: TimelineLayout.rulerHeight)),
                     with: .color(Color.primary.opacity(0.05)))
        context.fill(Path(layout.tempoRect), with: .color(Color.primary.opacity(0.025)))
        var lanes = context
        lanes.clip(to: Path(layout.lanesRect))
        var separators = Path()
        for lane in layout.laneOrder {
            let rect = layout.laneRect(lane)
            let audible = snapshot.laneMask & (1 << lane) != 0
            lanes.fill(Path(rect), with: .color(audible ? snapshot.laneColors[lane].opacity(snapshot.look.laneTint) : Color.black.opacity(0.14)))
            separators.move(to: CGPoint(x: 0, y: rect.minY))
            separators.addLine(to: CGPoint(x: size.width, y: rect.minY))
        }
        separators.move(to: CGPoint(x: 0, y: layout.lanesBottom))
        separators.addLine(to: CGPoint(x: size.width, y: layout.lanesBottom))
        lanes.stroke(separators, with: .color(Color.primary.opacity(0.12)), lineWidth: 1)
        // Under the last lane the timeline is empty, down to its end.
        let below = max(layout.lanesTop, layout.lanesBottom)
        context.fill(Path(CGRect(x: 0, y: below, width: size.width, height: max(0, size.height - below))),
                     with: .color(Color.black.opacity(context.environment.colorScheme == .dark ? 0.18 : 0.05)))
        var strips = Path()
        for y in [TimelineLayout.rulerHeight, layout.tempoRect.minY, layout.lanesTop] {
            strips.move(to: CGPoint(x: 0, y: y))
            strips.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(strips, with: .color(Color.primary.opacity(0.12)), lineWidth: 1)
    }

    /// Every how many bars a line (or label) goes, so that they are at least
    /// `minimum` pixels apart.
    static func barStep(barWidth: Double, minimum: Double) -> Int {
        for step in [1, 2, 4, 8, 16, 32, 64, 128, 256] where Double(step) * barWidth >= minimum { return step }
        return 512
    }

    private static func barRange(_ layout: TimelineLayout) -> ClosedRange<Int> {
        let visible = layout.visibleBeats
        let first = max(0, Int((visible.lowerBound / 4).rounded(.down)))
        let last = max(first, Int((visible.upperBound / 4).rounded(.up)))
        return first...last
    }

    private static func grid(_ context: inout GraphicsContext, _ size: CGSize, _ look: TimelineLook,
                             _ layout: TimelineLayout) {
        let barWidth = layout.pixelsPerBeat * 4
        let lineStep = barStep(barWidth: barWidth, minimum: 7)
        let strongStep = barStep(barWidth: barWidth, minimum: 56)
        let bars = barRange(layout)
        let top = TimelineLayout.rulerHeight
        // No grid in the free room under the lanes: nothing can lie there.
        let bottom = min(size.height, max(layout.lanesTop, layout.lanesBottom))
        var faint = Path()
        var strong = Path()
        var bar = bars.lowerBound - bars.lowerBound % lineStep
        while bar <= bars.upperBound {
            let x = layout.x(Double(bar * 4))
            if bar % strongStep == 0 {
                strong.move(to: CGPoint(x: x, y: top))
                strong.addLine(to: CGPoint(x: x, y: bottom))
            } else {
                faint.move(to: CGPoint(x: x, y: top))
                faint.addLine(to: CGPoint(x: x, y: bottom))
            }
            bar += lineStep
        }
        if layout.pixelsPerBeat >= 12 {
            let visible = layout.visibleBeats
            for beat in max(0, Int(visible.lowerBound))...max(0, Int(visible.upperBound)) where beat % 4 != 0 {
                let x = layout.x(Double(beat))
                faint.move(to: CGPoint(x: x, y: layout.lanesTop))
                faint.addLine(to: CGPoint(x: x, y: bottom))
            }
        }
        context.stroke(faint, with: .color(Color.primary.opacity(0.05 * look.gridStrength)), lineWidth: 1)
        context.stroke(strong, with: .color(Color.primary.opacity(0.13 * look.gridStrength)), lineWidth: 1)
    }

    private static func ruler(_ context: inout GraphicsContext, _ size: CGSize, _ layout: TimelineLayout) {
        let barWidth = layout.pixelsPerBeat * 4
        let labelStep = barStep(barWidth: barWidth, minimum: 56)
        let bars = barRange(layout)
        var ticks = Path()
        var bar = bars.lowerBound - bars.lowerBound % labelStep
        while bar <= bars.upperBound {
            let x = layout.x(Double(bar * 4))
            ticks.move(to: CGPoint(x: x, y: 14))
            ticks.addLine(to: CGPoint(x: x, y: TimelineLayout.rulerHeight))
            context.draw(Text("\(bar + 1)").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary),
                         at: CGPoint(x: x + 3, y: 3), anchor: .topLeading)
            bar += labelStep
        }
        if layout.pixelsPerBeat >= 5 {
            let visible = layout.visibleBeats
            for beat in max(0, Int(visible.lowerBound))...max(0, Int(visible.upperBound)) where beat % 4 != 0 {
                let x = layout.x(Double(beat))
                ticks.move(to: CGPoint(x: x, y: 21))
                ticks.addLine(to: CGPoint(x: x, y: TimelineLayout.rulerHeight))
            }
        }
        context.stroke(ticks, with: .color(Color.primary.opacity(0.35)), lineWidth: 1)
    }

    // MARK: - Transition bars

    /// The strip under the ruler: a bar per transition, with a picture of its
    /// fade and its style's name where there is room, the ⌄ button that opens
    /// its panel, the picked one stronger, grips at both ends. A narrow one is
    /// a line with a tag under it (MarkBox).
    private static func transitionStrip(_ context: inout GraphicsContext, _ size: CGSize,
                                        _ snapshot: TimelineSnapshot, _ layout: TimelineLayout) {
        let accent = snapshot.accent
        for box in layout.boxes(for: snapshot.marks) {
            let mark = box.mark
            let rect = box.bar
            let reach = box.tag.map { $0.union(rect) } ?? rect
            guard reach.maxX >= 0, reach.minX <= size.width else { continue }
            let picked = mark.ref == snapshot.selectedMark
            // Neutral until picked: the accent marks what is selected, and a
            // strip of accent bars said nothing about any of them.
            let tone = picked ? accent : Color.primary
            if let tag = box.tag {
                // The transition's time, to the point, and under it the tag.
                let line = Path(roundedRect: rect, cornerRadius: min(2, rect.width / 2))
                context.fill(line, with: .color(tone.opacity(mark.locked ? 0.35 : picked ? 1 : 0.7)))
                let shape = Path(roundedRect: tag, cornerRadius: 5)
                context.fill(shape, with: .color(tone.opacity(mark.locked ? 0.10 : picked ? 0.55 : 0.20)))
                context.stroke(shape, with: .color(tone.opacity(mark.locked ? 0.25 : picked ? 1 : 0.45)),
                               lineWidth: picked ? 1.5 : 1)
            } else {
                let shape = Path(roundedRect: rect, cornerRadius: 5)
                context.fill(shape, with: .color(tone.opacity(mark.locked ? 0.10 : picked ? 0.55 : 0.20)))
                context.stroke(shape, with: .color(tone.opacity(mark.locked ? 0.25 : picked ? 1 : 0.45)),
                               lineWidth: picked ? 1.5 : 1)
                if !mark.locked && rect.width > 14 {
                    var grips = Path()
                    for x in [rect.minX + 3, rect.maxX - 3] {
                        grips.move(to: CGPoint(x: x, y: rect.minY + 7))
                        grips.addLine(to: CGPoint(x: x, y: rect.maxY - 7))
                    }
                    context.stroke(grips, with: .color(Color.primary.opacity(0.5)), lineWidth: 1)
                }
            }
            let body = box.tag ?? rect
            let title = context.resolve((mark.locked ? Text("\(Image(systemName: "lock.fill")) \(mark.title)") : Text(mark.title))
                .font(.system(size: box.tag == nil ? 12 : 11, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(mark.locked ? 0.6 : 0.95)))
            let titleWidth = title.measure(in: CGSize(width: 400, height: body.height)).width
            let button = box.menuButton
            let picture: CGSize, gap: CGFloat
            var left: CGFloat
            let withPicture: Bool, withTitle: Bool
            if let tag = box.tag {
                // What is on a tag is settled, and the tag made to measure.
                picture = CGSize(width: CGFloat(TransitionTags.tagPicture), height: tag.height - 7)
                gap = CGFloat(TransitionTags.tagGap)
                left = tag.minX + CGFloat(TransitionTags.tagMargin)
                withPicture = true
                withTitle = box.content == .all
            } else {
                // Picture and name; the name alone; or, for a short bar with
                // a long name, the picture alone.
                picture = CGSize(width: CGFloat(TransitionTags.barPicture), height: rect.height - 10)
                gap = CGFloat(TransitionTags.gap)
                left = box.visible.minX + CGFloat(TransitionTags.barMargin) + 2
                let room = (button?.minX ?? box.visible.maxX) - gap - left
                withPicture = room >= picture.width + gap + titleWidth || (room < titleWidth && room >= picture.width)
                withTitle = room >= titleWidth
            }
            if withPicture {
                let lanes = snapshot.markLanes[mark.ref]
                fade(&context, CGRect(x: left, y: body.midY - picture.height / 2, width: picture.width, height: picture.height),
                     mark.choice?.moves ?? TransitionStyle.crossfade.moves,
                     outgoing: lanes.map { snapshot.laneColors[$0.outgoing] } ?? Color(white: 0.45),
                     incoming: lanes.map { snapshot.laneColors[$0.incoming] } ?? Color(white: 0.6),
                     opacity: mark.locked ? 0.5 : 1)
                left += picture.width + gap
            }
            if withTitle {
                context.draw(title, at: CGPoint(x: left, y: body.midY), anchor: .leading)
            }
            if let button {
                context.fill(Path(roundedRect: button, cornerRadius: box.tag == nil ? 5 : 4),
                             with: .color(Color.primary.opacity(mark.locked ? 0.08 : 0.18)))
                context.draw(Text(Image(systemName: "chevron.down")).font(.system(size: box.tag == nil ? 10 : 9, weight: .bold))
                    .foregroundStyle(Color.primary.opacity(mark.locked ? 0.5 : 0.95)),
                             at: CGPoint(x: button.midX, y: button.midY))
            }
        }
    }

    /// The two records of a transition, small: each in its lane's colour and
    /// as high as it is loud - the inspector's preview without its lines.
    private static func fade(_ context: inout GraphicsContext, _ box: CGRect, _ moves: TransitionMoves,
                             outgoing: Color, incoming: Color, opacity: Double) {
        var inner = context
        inner.clip(to: Path(roundedRect: box, cornerRadius: 3))
        inner.opacity = opacity
        inner.fill(Path(box), with: .color(.black.opacity(0.45)))
        let steps = 16
        for side in [false, true] {
            let volume = side ? moves.incoming.volume : moves.outgoing.volume
            var area = Path()
            area.move(to: CGPoint(x: box.minX, y: box.maxY))
            for step in 0...steps {
                let t = Double(step) / Double(steps)
                let gain = min(max(volume.value(t, incoming: side) ?? 1, 0), 1)
                area.addLine(to: CGPoint(x: box.minX + box.width * CGFloat(t),
                                         y: box.maxY - (box.height - 2) * CGFloat(gain)))
            }
            area.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            area.closeSubpath()
            inner.fill(area, with: .color((side ? incoming : outgoing).opacity(side ? 0.8 : 0.9)))
        }
    }

    /// A transition bar while it is being drawn.
    private static func draftBar(_ context: inout GraphicsContext, _ snapshot: TimelineSnapshot, _ layout: TimelineLayout) {
        if let draft = snapshot.draftMark {
            let accent = snapshot.accent
            let strip = layout.transitionRect.insetBy(dx: 0, dy: TimelineLayout.transitionInset)
            let rect = CGRect(x: layout.x(draft.lowerBound), y: strip.minY,
                              width: CGFloat((draft.upperBound - draft.lowerBound) * layout.pixelsPerBeat),
                              height: strip.height)
            let shape = Path(roundedRect: rect, cornerRadius: 5)
            context.fill(shape, with: .color(accent.opacity(0.2)))
            context.stroke(shape, with: .color(accent), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        }
    }

    /// The picked bar's range down through the lanes, so what it covers -
    /// and what deleting it would clear - is in sight.
    private static func markSpan(_ context: inout GraphicsContext, _ size: CGSize,
                                 _ snapshot: TimelineSnapshot, _ layout: TimelineLayout) {
        let range = snapshot.draftMark
            ?? snapshot.marks.first { $0.ref == snapshot.selectedMark }.map { $0.start...$0.end }
        guard let range else { return }
        let (x0, x1) = (layout.x(range.lowerBound), layout.x(range.upperBound))
        guard x1 >= 0, x0 <= size.width else { return }
        let top = layout.lanesTop
        let bottom = min(size.height, max(top, layout.lanesBottom))
        context.fill(Path(CGRect(x: x0, y: top, width: x1 - x0, height: bottom - top)),
                     with: .color(snapshot.accent.opacity(0.07)))
        var edges = Path()
        for x in [x0, x1] {
            edges.move(to: CGPoint(x: x, y: layout.transitionRect.maxY))
            edges.addLine(to: CGPoint(x: x, y: bottom))
        }
        context.stroke(edges, with: .color(snapshot.accent.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    }

    // MARK: - Tempo

    /// The tempo range the lane shows: what plays in view, the visible
    /// clips' targets, and at least ±2 BPM so a flat mix is not a line
    /// glued to an edge.
    static func tempoScale(_ snapshot: TimelineSnapshot, _ layout: TimelineLayout) -> ClosedRange<Double> {
        var low = Double.infinity
        var high = -Double.infinity
        var x: CGFloat = 0
        while x <= layout.size.width {
            let bpm = snapshot.tempo.bpm(atBeat: max(0, layout.beat(x)))
            low = min(low, bpm)
            high = max(high, bpm)
            x += 6
        }
        for clip in snapshot.clips {
            let px = layout.x(Double(clip.tempoAnchorBeat))
            guard px > -20, px < layout.size.width + 20 else { continue }
            let bpm = snapshot.master ?? clip.targetBPM ?? clip.sourceBPM
            low = min(low, bpm)
            high = max(high, bpm)
        }
        if !low.isFinite { low = 120; high = 120 }
        let middle = (low + high) / 2
        let half = max(high - low, 4) / 2 + 1
        return (middle - half)...(middle + half)
    }

    static func tempoY(_ bpm: Double, scale: ClosedRange<Double>, layout: TimelineLayout) -> CGFloat {
        let rect = layout.tempoRect.insetBy(dx: 0, dy: min(10, layout.tempoRect.height * 0.2))
        let unit = (bpm - scale.lowerBound) / (scale.upperBound - scale.lowerBound)
        return rect.maxY - CGFloat(unit) * rect.height
    }

    private static func tempoLane(_ context: inout GraphicsContext, _ size: CGSize,
                                  _ snapshot: TimelineSnapshot, _ layout: TimelineLayout) {
        let scale = tempoScale(snapshot, layout)
        let bottom = layout.tempoRect.maxY
        var line = Path()
        var x: CGFloat = 0
        while x <= size.width + 2 {
            let y = tempoY(snapshot.tempo.bpm(atBeat: max(0, layout.beat(x))), scale: scale, layout: layout)
            if x == 0 { line.move(to: CGPoint(x: x, y: y)) } else { line.addLine(to: CGPoint(x: x, y: y)) }
            x += 2
        }
        var area = line
        area.addLine(to: CGPoint(x: size.width + 2, y: bottom))
        area.addLine(to: CGPoint(x: 0, y: bottom))
        area.closeSubpath()
        context.fill(area, with: .color(snapshot.accent.opacity(0.08)))
        context.stroke(line, with: .color(snapshot.accent.opacity(0.9)), lineWidth: 1.4)

        // Ramp starts first, under the points: a diamond on the line where the
        // climb to a clip's tempo point begins, in the clip's lane colour.
        // None under a locked master: nothing climbs.
        for clip in snapshot.clips where snapshot.master == nil {
            guard let start = clip.rampStartBeat else { continue }
            let sx = layout.x(Double(start))
            guard sx > -8, sx < size.width + 8 else { continue }
            let sy = tempoY(snapshot.tempo.bpm(atBeat: Double(start)), scale: scale, layout: layout)
            var diamond = Path()
            diamond.move(to: CGPoint(x: sx, y: sy - 5))
            diamond.addLine(to: CGPoint(x: sx + 5, y: sy))
            diamond.addLine(to: CGPoint(x: sx, y: sy + 5))
            diamond.addLine(to: CGPoint(x: sx - 5, y: sy))
            diamond.closeSubpath()
            context.fill(diamond, with: .color(Color(nsColor: .windowBackgroundColor)))
            context.stroke(diamond, with: .color(snapshot.laneColors[clip.lane]), lineWidth: clip.selected ? 2.2 : 1.4)
        }

        // Folded to a strip there is no room for numbers: the curve and its
        // points stay, and the header says the tempo.
        let labelled = layout.tempoRect.height >= 60
        // The scale first: its two numbers are in the corners, and the
        // point labels keep clear of them.
        let top = context.resolve(Text(String(format: "%.0f", scale.upperBound)).font(.system(size: 9)).foregroundStyle(.tertiary))
        let low = context.resolve(Text(String(format: "%.0f", scale.lowerBound)).font(.system(size: 9)).foregroundStyle(.tertiary))
        let topSize = top.measure(in: size)
        let lowSize = low.measure(in: size)
        if labelled {
            context.draw(top, at: CGPoint(x: 4, y: layout.tempoRect.minY + 2), anchor: .topLeading)
            context.draw(low, at: CGPoint(x: 4, y: layout.tempoRect.maxY - 2), anchor: .bottomLeading)
        }
        let corners = [
            CGRect(x: 4, y: layout.tempoRect.minY + 2, width: topSize.width, height: topSize.height),
            CGRect(x: 4, y: layout.tempoRect.maxY - 2 - lowSize.height, width: lowSize.width, height: lowSize.height),
        ]

        var points: [(clip: ClipDrawItem, bpm: Double, label: GraphicsContext.ResolvedText, point: TempoLabels.Point)] = []
        for clip in snapshot.clips {
            let px = layout.x(Double(clip.tempoAnchorBeat))
            guard px > -12, px < size.width + 12 else { continue }
            let bpm = snapshot.master ?? clip.targetBPM ?? clip.sourceBPM
            let label = context.resolve(Text(String(format: "%.2f", bpm)).font(.system(size: 9.5, weight: .medium)).monospacedDigit())
            let point = TempoLabels.Point(x: px, y: tempoY(bpm, scale: scale, layout: layout), size: label.measure(in: size))
            points.append((clip, bpm, label, point))
        }
        let slots = TempoLabels.place(points.map(\.point), in: layout.tempoRect, blocked: corners)
        for (item, slot) in zip(points, slots) {
            let point = CGPoint(x: item.point.x, y: item.point.y)
            let color = snapshot.laneColors[item.clip.lane]
            let dot = Path(ellipseIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10))
            context.fill(dot, with: .color(item.clip.targetBPM == nil && snapshot.master == nil ? Color(nsColor: .windowBackgroundColor) : color))
            context.stroke(dot, with: .color(color), lineWidth: item.clip.selected ? 2.2 : 1.4)
            guard labelled, slot != .hidden else { continue }
            let rect = TempoLabels.rect(slot, for: item.point)
            context.draw(item.label, at: CGPoint(x: rect.minX, y: rect.midY), anchor: .leading)
        }
    }

    // MARK: - Clips

    /// A muted clip's name strip, and the name on it: grey, whatever its lane.
    private static let mutedStrip = LaneStyle.color(hex: "5D5D63")
    private static let mutedName = LaneStyle.color(hex: "D8D8DE")

    private static func clip(_ context: inout GraphicsContext, _ clip: ClipDrawItem, _ laneColor: Color, _ nameColor: Color,
                             _ look: TimelineLook, _ selection: Color?, _ active: ActiveKind,
                             _ size: CGSize, _ layout: TimelineLayout) {
        let rect = layout.rect(for: clip.geometry, lane: clip.lane)
        guard rect.maxX > -4, rect.minX < size.width + 4, rect.width > 0.5,
              rect.maxY > layout.lanesTop, rect.minY < size.height else { return }
        let color = clip.outOfRange ? Color.red : laneColor
        let shape = Path(roundedRect: rect, cornerRadius: 5)

        var inner = context
        inner.clip(to: shape)
        if clip.muted { inner.opacity = 0.35 }
        inner.fill(shape, with: .color(color.opacity(look.clipFill)))
        // Darker than its fill alone: the strip with the name and the
        // waveform, both in the lane's colour, stand out from it.
        inner.fill(shape, with: .color(.black.opacity(context.environment.colorScheme == .dark ? 0.4 : 0.12)))
        // The clip's own row: the whole clip, or its top row when expanded.
        let own = layout.rowRect(clip.lane, part: nil)
        let top = rect.minY, bottom = clip.expanded ? own.maxY : rect.maxY
        let strip = CGRect(x: rect.minX, y: top, width: rect.width, height: TimelineLayout.nameHeight)
        let waveRect = CGRect(x: rect.minX, y: strip.maxY + 3, width: rect.width, height: max(8, bottom - strip.maxY - 6))
        for segment in clip.segments {
            waveform(&inner, segment, clip.waveform, clip, waveRect, color, size, layout)
        }
        if clip.expanded { stemRows(&inner, clip, rect, color, active, size, layout) }
        if clip.segments.count > 1 {
            var seams = Path()
            for segment in clip.segments.dropFirst() {
                let x = layout.x(segment.start)
                seams.move(to: CGPoint(x: x, y: strip.maxY))
                seams.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
            inner.stroke(seams, with: .color(color.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        var title = clip.title
        // A gain is invisible in the waveform, which is drawn from the file;
        // the title is where a clip that plays quieter says so.
        if clip.gainDB != 0 { title = String(format: "%+.0f dB · ", clip.gainDB) + title }
        // So is a key shift.
        if !clip.pitch.isNone { title = "Key \(clip.pitch.label) · " + title }
        // And stems played apart, which a folded lane does not show.
        if !clip.parts.isNeutral {
            if !clip.separated { title = "Stems · not separated · " + title } else if !clip.expanded { title = "Stems · " + title }
        }
        if clip.looping { title = "∞  " + title }
        if clip.muted { title = "Muted · " + title }
        // Not red alone: a lane can now be red itself, and the warning would
        // vanish into it.
        if clip.outOfRange { title = "⚠︎ " + title }
        let label = clip.locked ? Text("\(Image(systemName: "lock.fill")) \(title)") : Text(title)
        // The name on a strip of its own in the lane's full colour, parted
        // from the body by a dark line. Never paler with a muted clip - its
        // name could not be read - but grey.
        var head = context
        head.clip(to: shape)
        head.fill(Path(strip), with: .color(clip.muted ? mutedStrip : color))
        head.fill(Path(CGRect(x: strip.minX, y: strip.maxY - 1, width: strip.width, height: 1)), with: .color(.black.opacity(0.45)))
        let titleEnd = automationBadges(&head, clip.drawnKinds(nil), active, left: max(rect.minX, 0) + 6,
                                        right: min(rect.maxX, size.width) - 4, top: rect.minY + 1.5)
        var titled = head
        titled.clip(to: Path(CGRect(x: rect.minX, y: rect.minY, width: max(0, titleEnd - rect.minX), height: rect.height)))
        titled.draw(label.font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(clip.muted ? mutedName : clip.outOfRange ? LaneStyle.color(hex: HexColor.ink) : nameColor),
                    at: CGPoint(x: max(rect.minX, 0) + 6, y: strip.midY - 0.5), anchor: .leading)

        stemBadges(&inner, clip, rect, size)

        context.stroke(shape, with: .color(clip.selected ? selection ?? color : color.opacity(0.55)),
                       lineWidth: clip.selected ? 2 : 1)
    }

    /// An expanded clip's stems, a row each under its own: the stem's
    /// waveform at the song's scale, its name and level - grey, with an M,
    /// when it is silent - the row picked on it tinted - or, until the song
    /// is separated, how far that has got.
    private static func stemRows(_ context: inout GraphicsContext, _ clip: ClipDrawItem, _ rect: CGRect,
                                 _ color: Color, _ active: ActiveKind, _ size: CGSize, _ layout: TimelineLayout) {
        var lines = Path()
        for stem in Stem.allCases {
            let row = layout.rowRect(clip.lane, part: stem)
            let box = CGRect(x: rect.minX, y: row.minY, width: rect.width, height: row.height)
            lines.move(to: CGPoint(x: rect.minX, y: row.minY))
            lines.addLine(to: CGPoint(x: rect.maxX, y: row.minY))
            let part = clip.parts[stem]
            // A silent stem steps back to the timeline's ground and loses the
            // lane's colour; paler alone was easily missed.
            if part.muted {
                context.fill(Path(box), with: .color(Color(nsColor: .windowBackgroundColor).opacity(0.65)))
            }
            if clip.selectedPart == stem {
                context.fill(Path(box), with: .color(color.opacity(0.18)))
            }
            var layer = context
            if part.muted { layer.opacity = 0.45 }
            if let waves = clip.stemWaveforms {
                let waveBox = box.insetBy(dx: 0, dy: 2)
                for segment in clip.segments {
                    waveform(&layer, segment, waves[stem.rawValue], clip, waveBox, part.muted ? .gray : color, size, layout)
                }
            }
            var label = stem.name.capitalized
            if !part.muted, part.gainDB != 0 { label += String(format: " · %+.0f dB", part.gainDB) }
            if box.height >= 14 {
                var origin = CGPoint(x: max(rect.minX, 0) + 6, y: box.minY + 1)
                if part.muted {
                    let badge = CGRect(x: origin.x - 1, y: box.minY + 3, width: 13, height: 12)
                    stemBadge(&context, "M", badge, silent: true, struck: false)
                    origin = CGPoint(x: badge.maxX + 4, y: badge.minY)
                }
                context.draw(Text(label).strikethrough(part.muted).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary),
                             at: origin, anchor: .topLeading)
                automationBadges(&context, clip.drawnKinds(stem), active, left: origin.x + 40,
                                 right: min(rect.maxX, size.width) - 4, top: box.minY + 2)
            }
        }
        context.stroke(lines, with: .color(color.opacity(0.35)), lineWidth: 0.5)
        guard clip.stemWaveforms == nil else { return }
        let first = layout.rowRect(clip.lane, part: Stem.allCases.first!)
        let last = layout.rowRect(clip.lane, part: Stem.allCases.last!)
        let note = clip.separating.map { "Separating into stems… \(Int($0 * 100)) %" }
            ?? (clip.separated ? "Loading the stems…" : "Click to separate into stems")
        context.draw(Text(note).font(.system(size: 10)).foregroundStyle(.secondary),
                     at: CGPoint(x: max(rect.minX, 0) + 60, y: (first.minY + last.maxY) / 2), anchor: .leading)
    }

    /// The kind the tool in use draws, if it draws one, and the colour for it.
    private typealias ActiveKind = (kind: AutomationKind?, accent: Color)

    /// VOL PAN LPF HPF at the right of a clip's title, or of a stem's row: the
    /// kinds of automation drawn there, in every tool, since each tool shows
    /// only its own curve. Where they do not fit, one dot says that there is
    /// some. The kind of the tool in use - `active` - stands on the accent
    /// colour, as its button does: where there is something to edit with it
    /// can be seen at a glance. Returns where the title has to end.
    @discardableResult
    private static func automationBadges(_ context: inout GraphicsContext, _ kinds: [AutomationKind],
                                         _ active: ActiveKind,
                                         left: CGFloat, right: CGFloat, top: CGFloat) -> CGFloat {
        guard !kinds.isEmpty, right - left >= 6 else { return right }
        let (width, gap): (CGFloat, CGFloat) = (24, 3)
        let total = CGFloat(kinds.count) * (width + gap) - gap
        guard right - left >= total + 24 else {
            let dot = CGRect(x: right - 7, y: top + 2, width: 7, height: 7)
            context.fill(Path(ellipseIn: dot), with: .color(.black.opacity(0.6)))
            context.fill(Path(ellipseIn: dot.insetBy(dx: 1, dy: 1)), with: .color(active.kind.map(kinds.contains) == true ? active.accent : .white))
            return dot.minX - 3
        }
        var box = CGRect(x: right - total, y: top, width: width, height: 12)
        for kind in kinds {
            context.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(kind == active.kind ? active.accent : .black.opacity(0.6)))
            context.draw(Text(kind.shortName).font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(kind == active.kind ? AppAccent.label(on: active.accent) : .white),
                         at: CGPoint(x: box.midX, y: box.midY))
            box.origin.x += width + gap
        }
        return right - total - 4
    }

    /// D B V O under a folded clip's title while one of its stems is silent,
    /// so which one it is shows without expanding the lane. Not before the
    /// song is separated: until then all of it is heard.
    private static func stemBadges(_ context: inout GraphicsContext, _ clip: ClipDrawItem, _ rect: CGRect, _ size: CGSize) {
        guard !clip.expanded, clip.separated, Stem.allCases.contains(where: { clip.parts[$0].muted }) else { return }
        var box = CGRect(x: max(rect.minX, 0) + 6, y: rect.minY + TimelineLayout.nameHeight + 3, width: 14, height: 13)
        guard min(rect.maxX, size.width) - box.minX >= CGFloat(Stem.allCases.count) * 17 else { return }
        for stem in Stem.allCases {
            let silent = clip.parts[stem].muted
            stemBadge(&context, String(stem.name.prefix(1)).uppercased(), box, silent: silent, struck: silent)
            box.origin.x += 17
        }
    }

    /// Yellow, as the mute buttons are, when silent.
    private static func stemBadge(_ context: inout GraphicsContext, _ letter: String, _ box: CGRect, silent: Bool, struck: Bool) {
        context.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(silent ? .yellow : .black.opacity(0.35)))
        context.draw(Text(letter).strikethrough(struck).font(.system(size: 9, weight: .bold))
            .foregroundStyle(silent ? Color.black : Color.white.opacity(0.85)), at: CGPoint(x: box.midX, y: box.midY))
    }

    private static func waveform(_ context: inout GraphicsContext, _ segment: ClipSegment, _ waveform: Waveform?,
                                 _ clip: ClipDrawItem, _ rect: CGRect, _ color: Color, _ size: CGSize,
                                 _ layout: TimelineLayout) {
        guard let waveform else { return }
        let framesPerBeat = 60 / clip.sourceBPM * AudioFrames.sampleRate
        let framesPerPixel = framesPerBeat / layout.pixelsPerBeat
        var levelIndex = 0
        while levelIndex + 1 < waveform.levels.count,
              Double(waveform.framesPerBucket << (levelIndex + 1)) <= framesPerPixel {
            levelIndex += 1
        }
        let level = waveform.levels[levelIndex]
        let bucketFrames = Double(waveform.framesPerBucket << levelIndex)
        let x0 = max(layout.x(segment.start), 0, rect.minX)
        let x1 = min(layout.x(segment.end), size.width, rect.maxX)
        guard x1 > x0 else { return }
        let middle = rect.midY
        let half = rect.height / 2
        let count = level.count
        // Each as one closed shape: as a rectangle per pixel the waveforms
        // were most of what a redraw cost.
        var peaks = WaveShape(), body = WaveShape()
        var px = x0.rounded(.down)
        while px < x1 {
            let f0 = (layout.beat(px) - segment.fileStart) * framesPerBeat
            let f1 = (layout.beat(px + 1) - segment.fileStart) * framesPerBeat
            let i0 = max(0, Int((f0 / bucketFrames).rounded(.down)))
            let i1 = min(count - 1, Int((f1 / bucketFrames).rounded(.down)))
            if i0 <= i1 {
                var high: Float = 0, low: Float = 0, rms: Float = 0
                for i in i0...i1 {
                    high = max(high, level.maxL[i], level.maxR[i])
                    low = min(low, level.minL[i], level.minR[i])
                    rms = max(rms, level.rmsL[i], level.rmsR[i])
                }
                peaks.add(px, top: middle - CGFloat(high) * half, bottom: middle - CGFloat(low) * half)
                body.add(px, top: middle - CGFloat(rms) * half, bottom: middle + CGFloat(rms) * half)
            } else {
                peaks.close()
                body.close()
            }
            px += 1
        }
        peaks.close()
        body.close()
        context.fill(peaks.path, with: .color(color.opacity(0.45)))
        context.fill(body.path, with: .color(color.opacity(0.9)))
    }

    /// The outline of a wave, a place every point: along its upper edge and
    /// back along the lower. Never thinner than a point.
    private struct WaveShape {
        private(set) var path = Path()
        private var upper: [CGPoint] = []
        private var lower: [CGPoint] = []

        mutating func add(_ x: CGFloat, top: CGFloat, bottom: CGFloat) {
            let spare = max(0, 1 - (bottom - top)) / 2
            upper.append(CGPoint(x: x, y: top - spare))
            lower.append(CGPoint(x: x, y: bottom + spare))
        }

        /// Ends the shape begun, at the right edge of its last point.
        mutating func close() {
            guard let top = upper.last, let bottom = lower.last else { return }
            upper.append(CGPoint(x: top.x + 1, y: top.y))
            lower.append(CGPoint(x: bottom.x + 1, y: bottom.y))
            path.addLines(upper + lower.reversed())
            path.closeSubpath()
            upper.removeAll(keepingCapacity: true)
            lower.removeAll(keepingCapacity: true)
        }
    }

    // MARK: - Automation

    private static func automation(_ context: inout GraphicsContext, _ size: CGSize,
                                   _ snapshot: TimelineSnapshot, _ layout: TimelineLayout) {
        for kind in AutomationKind.allCases {
            let active = snapshot.tool.kind == kind
            // In the clip tool only a drawn volume curve is shown, without
            // its points; the other kinds are named in the clip's title.
            guard active || (snapshot.tool == .clips && kind == .volume) else { continue }
            for clip in snapshot.clips {
                for part in clip.rows {
                    let drawn = clip.automation(part)
                    guard active || !drawn.nodes(kind).isEmpty
                            || drawn.gestures.contains(where: { $0.kind == kind }) else { continue }
                    clipAutomation(&context, clip, part: part, kind: kind, active: active, size, snapshot, layout)
                }
            }
        }
        if let marquee = snapshot.marquee {
            context.fill(Path(marquee), with: .color(snapshot.accent.opacity(0.08)))
            context.stroke(Path(marquee), with: .color(snapshot.accent.opacity(0.9)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }

    /// One clip's curve of one kind. Automation exists only inside clips, so
    /// everything here is cut to the clip: the curve, the guide and the bands
    /// to its width, the nodes to its visible span. What a trim hid stays
    /// stored, but it is neither heard nor shown.
    private static func clipAutomation(_ context: inout GraphicsContext, _ clip: ClipDrawItem, part: Stem?,
                                       kind: AutomationKind, active: Bool, _ size: CGSize,
                                       _ snapshot: TimelineSnapshot, _ layout: TimelineLayout) {
        let lane = clip.lane
        let rect = layout.rect(for: clip.geometry, lane: lane)
        let x0 = max(rect.minX, 0)
        let x1 = min(rect.maxX, size.width)
        guard x1 > x0, rect.maxY > layout.lanesTop, rect.minY < size.height else { return }
        let anchor = Double(clip.anchorBeat)
        let span = clip.geometry.start...clip.geometry.end
        let color = snapshot.laneColors[lane]
        let curve = part.map { snapshot.partCurves[lane][$0.rawValue].curve(kind) } ?? snapshot.curves[lane].curve(kind)
        let drawn = clip.automation(part)
        let picked = snapshot.selection?.part == part ? snapshot.selection : nil
        func y(_ value: Double) -> CGFloat { layout.y(value: value, kind: kind, lane: lane, part: part) }
        let laneRect = layout.rowRect(lane, part: part)
        // The full row height, so a curve at +12 dB or silence is not cut
        // off at the clip's inset.
        var inner = context
        inner.clip(to: Path(CGRect(x: x0, y: laneRect.minY, width: x1 - x0, height: laneRect.height)))

        if active {
            // A stem's volume rests where the clip's does: the curve is a
            // change on top of its level, and at rest it is none.
            let rest = y(kind == .volume && part == nil ? 0 : kind.restValue)
            var guide = Path()
            guide.move(to: CGPoint(x: x0, y: rest))
            guide.addLine(to: CGPoint(x: x1, y: rest))
            inner.stroke(guide, with: .color(Color.primary.opacity(0.15)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            // In the clip's own row the body under the name strip.
            let bandTop = laneRect.minY + (part == nil ? TimelineLayout.clipInset + TimelineLayout.nameHeight : 1)
            let bandHeight = laneRect.maxY - (part == nil ? TimelineLayout.clipInset : 1) - bandTop
            func band(_ gesture: AutomationGesture) -> Path? {
                let start = max(gesture.start + anchor, span.lowerBound)
                let end = min(gesture.end + anchor, span.upperBound)
                guard end > start else { return nil }
                return Path(roundedRect: CGRect(x: layout.x(start), y: bandTop,
                                                width: CGFloat((end - start) * layout.pixelsPerBeat), height: bandHeight),
                            cornerRadius: 3)
            }
            for gesture in drawn.gestures where gesture.kind == kind {
                guard let shape = band(gesture) else { continue }
                let chosen = picked?.contains(gesture: gesture.id, clip: clip.id) == true
                inner.fill(shape, with: .color(chosen ? snapshot.accent.opacity(0.22) : Color.primary.opacity(0.07)))
            }
            if let draft = snapshot.draft, draft.clip == clip.id, draft.part == part, draft.gesture.kind == kind,
               let shape = band(draft.gesture) {
                inner.fill(shape, with: .color(snapshot.accent.opacity(0.14)))
            }
        }

        // The lane curve holds this clip's curve over its span; the last
        // sample is taken just inside the end, where the lane already rests.
        var path = Path()
        var x = x0
        while true {
            let beat = min(layout.beat(x), span.upperBound - 1e-9)
            let point = CGPoint(x: x, y: y(curve.value(at: beat)))
            if x == x0 { path.move(to: point) } else { path.addLine(to: point) }
            if x >= x1 { break }
            x = min(x + 2, x1)
        }
        // On the background's colour first: over a waveform the line alone,
        // in whatever colour, was lost.
        inner.stroke(path, with: .color(Color(nsColor: .windowBackgroundColor).opacity(0.7)), lineWidth: 4)
        inner.stroke(path, with: .color(Color.primary.opacity(active ? 0.95 : 0.85)), lineWidth: 1.6)

        guard active else { return }
        let radius: CGFloat = part == nil ? 4 : 3
        for node in drawn.nodes(kind) where span.contains(node.beat + anchor) {
            let point = CGPoint(x: layout.x(node.beat + anchor), y: y(node.value))
            guard point.x > -6, point.x < size.width + 6 else { continue }
            let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
            context.fill(dot, with: .color(color))
            context.stroke(dot, with: .color(Color.white.opacity(0.9)), lineWidth: 1)
            if picked?.contains(node, clip: clip.id) == true {
                let ring = Path(ellipseIn: CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14))
                context.stroke(ring, with: .color(snapshot.accent), lineWidth: 2)
            }
        }
    }
}
