//
//  TimelinePanel.swift
//  Ultramix
//
//  The timeline view: the overview on top (TimelineOverview), lane headers on
//  the left, and the scrolling timeline -
//  two Canvases (TimelineDrawing) pinned to the viewport inside a horizontal
//  ScrollView, so the system provides the scrolling while the drawing only
//  covers what is on screen.
//
//  Every pointer interaction is one DragGesture that decides, when it starts,
//  what it has hold of: the ruler (scrub), a transition bar (its ⌄ button, an
//  end, or the whole; a double-click zooms to it; in empty strip a new one), a tempo point (up and down for the
//  tempo, ⌥ for its position), a clip edge (trim, or extend a loop), a clip
//  body (move, with everything else selected, across lanes too), an automation
//  node, or empty lane. The decision is made once, from where the pointer went
//  down, so a drag cannot change its mind half way.
//
//  The playhead moves only when it is put somewhere on purpose: a click in
//  empty lane, the ruler, Home.
//
//  The mouse wheel zooms around the pointer (WheelZoom). A horizontal
//  ScrollView has no use for vertical wheel deltas, so they are taken from
//  the event stream before it sees them - only while the pointer is over the
//  timeline and no drag is under way; ⇧ (scroll sideways) and ⌃ (the
//  system's zoom) pass through, and so does a sideways trackpad swipe. Over
//  the lane headers it scrolls the lanes.
//
//  Up and down only the lanes scroll, under the ruler and the strips below
//  it. They do that in the drawing (TimelineLayout.scrollY), not in a
//  ScrollView: the wheel over the timeline is its zoom.
//
//  A drag is one undo step, recorded when it actually starts moving something,
//  not on mouse-down: a click that selects a clip must not leave an empty step
//  on the undo stack.
//

import SwiftUI
import AppKit

struct TimelinePanel: View {
    let session: MixSession
    let library: Library
    @Binding var pixelsPerBeat: Double
    let follow: Bool
    let tool: TimelineTool
    let drawStyle: DrawStyle
    let period: Double
    /// The tempo lane folded down to a strip.
    @Binding var tempoFolded: Bool

    @State private var scrollX: CGFloat = 0
    /// How far the lanes are scrolled up, as asked for; `heldScrollY` is how
    /// far they are.
    @State private var scrollY: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(edge: .leading)
    /// The live set's lane order as it was when a drag began, held until
    /// it ends: dragging a clip past another would otherwise reorder the
    /// rows under the pointer, and the clip would jump lanes.
    @State private var heldOrder: [Int]?
    @State private var viewportWidth: CGFloat = 800
    @State private var viewportHeight: CGFloat = 600
    /// Following the playhead rests: the view was taken elsewhere on purpose
    /// while it plays. Until the playhead is in sight again, or stops - and
    /// not before this moment, when the view has got to where it was sent.
    @State private var followRests: Date?
    /// What was shown before the overview's double-click showed the whole
    /// mix, and the zoom that gave.
    @State private var wholeFrom: (near: Double, pixelsPerBeat: Double, scrollX: CGFloat)?
    @State private var drag: DragState?
    @State private var draft: DraftGesture?
    @State private var automationSelection: AutomationSelection?
    @State private var marquee: CGRect?
    /// A transition bar being drawn in the strip, in timeline beats.
    @State private var draftMark: ClosedRange<Double>?
    /// The bar under the pointer, for the right-click.
    @State private var hoveredMark: MarkRef?
    /// The bar whose ⌄ button is under the pointer.
    @State private var hoveredMenu: MarkRef?
    /// The bar whose panel is open (TransitionPanel), and the one whose panel
    /// closed last: a press on the ⌄ closes an open panel before the timeline
    /// hears of the press, and must not open it again.
    @State private var menuMark: MarkRef?
    @State private var menuClosed: (ref: MarkRef, time: Date)?
    /// The clip under the pointer, for the context menu.
    @State private var hoveredClip: UUID?
    /// The stem row under the pointer, in an expanded lane.
    @State private var hoveredPart: Stem?
    /// That clip's transition nearest to the pointer: what Delete Transition
    /// in its menu means.
    @State private var hoveredClipMark: PlacedMark?
    @State private var zoomBase: Double?
    /// The transition a double-click zoomed in on, the zoom that gave, and
    /// the zoom and place to go back to with the next.
    @State private var zoomedFrom: (mark: MarkRef, near: Double, pixelsPerBeat: Double, scrollX: CGFloat)?
    /// The wheel's state - a reference, so that tracking the pointer does not
    /// redraw the timeline on every move.
    @State private var wheel = WheelState()
    @FocusState private var focused: Bool
    @Environment(\.accent) private var accent
    @AppStorage(UltramixApp.showOverviewKey) private var showOverview = true
    @AppStorage(TimelineLook.clipFillKey) private var clipFill = TimelineLook.standard.clipFill
    @AppStorage(TimelineLook.gridStrengthKey) private var gridStrength = TimelineLook.standard.gridStrength
    @AppStorage(TimelineLook.laneTintKey) private var laneTint = TimelineLook.standard.laneTint
    @AppStorage(ClipSelectionStyle.storageKey) private var selectionStyle: ClipSelectionStyle = .standard
    @AppStorage(ClipSelectionStyle.colorKey) private var selectionHex = ""

    /// Wide enough for the lane's name, M/S and its two knobs side by side -
    /// under each other they would need twice the lowest lane height.
    static let headerWidth: CGFloat = 180

    fileprivate final class WheelState {
        /// The canvas as AppKit has it, to place a click on it, and what
        /// finds out what lies at a point of it.
        weak var canvas: NSView?
        var look: ((CGPoint) -> Void)?
        /// Where the pointer is over the timeline, in view coordinates; nil
        /// when it is elsewhere.
        var pointer: CGPoint?
        /// Scrolls the lanes while a clip is dragged out of them at the top
        /// or bottom, and where the pointer is then.
        var edgeTimer: Timer?
        var dragPoint = CGPoint.zero
        var monitor: Any?
        /// The window the timeline is in, for the keys it takes with ⌘.
        weak var window: NSWindow?
        /// The beat under the pointer, held between quick wheel events.
        var anchor: (beat: Double, point: CGPoint, time: Date)?
        /// Set just before a wheel zoom, taken by the zoom's onChange.
        var pending: (beat: Double, x: CGFloat)?
    }

    private enum DragState {
        case scrub
        case pendingClip(id: UUID, grab: Double)
        case moveClip(id: UUID, grab: Double)
        case trim(id: UUID, edge: ClipEdge, started: Bool)
        case tempo(id: UUID, origin: Double, startY: CGFloat, started: Bool)
        case tempoAnchor(id: UUID)
        /// Dragging any tempo point while the master tempo is locked: they
        /// all sit on the master, so the drag moves the master.
        case master(origin: Double, startY: CGFloat, started: Bool)
        /// Dragging the diamond where a clip's tempo ramp begins. `started`
        /// once the drag has recorded its undo step.
        case rampStart(id: UUID, started: Bool)
        /// Automation states carry the row they are in: the clip's own
        /// (`part` nil) or a stem's, in an expanded lane.
        case node(clip: UUID, lane: Int, part: Stem?, kind: AutomationKind, node: AutomationNode)
        /// Dragging out a gesture on `clip`, from timeline beat `start`.
        case draw(clip: UUID, lane: Int, part: Stem?, kind: AutomationKind, start: Double, startValue: Double)
        /// Pressed in empty space: a click places a node at `beat` on `clip`
        /// - outside every clip, nil, and a click does nothing - and a drag
        /// becomes a selection rectangle.
        case pendingNode(clip: UUID?, lane: Int, part: Stem?, kind: AutomationKind, beat: Double, value: Double)
        /// A rectangle stays in the row it began in; in a stem's, in its lane.
        case marquee(kind: AutomationKind, lane: Int, part: Stem?, origin: CGPoint)
        /// Pressed in empty transition strip: a drag draws a bar from `start`.
        case newMark(start: Double)
        /// Dragging one end of a bar; `fixed` is the other end.
        case markEdge(ref: MarkRef, edge: ClipEdge, fixed: Double, started: Bool)
        /// Dragging a whole bar, held `grab` beats from its start.
        case markMove(ref: MarkRef, grab: Double, length: Double, started: Bool)
        /// Pressed on a bar's ⌄ button: let go there, its panel opens - or
        /// closes, if it was open when the press came.
        case markMenu(ref: MarkRef, opens: Bool)
        /// Pressed in empty lane with the clip tool: a click seeks there, a
        /// drag does nothing - no rectangle, no scrolling.
        case emptyLane
        case nothing
    }

    /// The overview over the timeline, in the same columns as that.
    private var overview: some View {
        HStack(spacing: 0) {
            Text("Overview")
                .font(.callout.weight(.semibold))
                .padding(.leading, 12)
                .frame(width: Self.headerWidth, alignment: .leading)
            Divider()
            TimelineOverview(session: session, scrollX: scrollX, viewport: viewportWidth, pixelsPerBeat: pixelsPerBeat) { zoomed, offset in
                restFollowing()
                // The points left free before beat 0 are shown again once
                // that is where it is scrolled to.
                zoom(to: zoomed, keeping: offset / zoomed, at: offset > 0 ? 0 : TimelineLayout.leadingPad)
            } letGo: {
                focused = true
            } toggleWhole: {
                toggleWholeMix()
            }
            Color.clear.frame(width: TimelineScrollbar.height + 1)
        }
        .frame(height: TimelineOverview.height)
        .background(Color(nsColor: .controlBackgroundColor))
        .contentShape(Rectangle())
        .contextMenu {
            Button("Hide Overview") { showOverview = false }
                .menuShortcut(.overview)
        }
    }

    private var tempoHeight: CGFloat {
        tempoFolded ? TimelineLayout.tempoFoldedHeight : TimelineLayout.tempoOpenHeight
    }

    private var laneOrder: [Int] { heldOrder ?? session.laneOrder }

    /// The lanes' heights top to bottom, for the timeline and its headers.
    private var laneHeights: [CGFloat] {
        laneOrder.map { CGFloat(LaneGeometry.height(own: session.laneHeight($0), expanded: session.expandedLanes.contains($0))) }
    }

    /// How much of the lanes can be seen at once.
    private var lanesView: CGFloat { max(0, viewportHeight - TimelineLayout.lanesTop(tempoHeight: tempoHeight)) }

    /// How far the lanes are scrolled: what was asked for, as far as there
    /// are lanes - fewer or lower ones, or a higher window, hold it back.
    private var heldScrollY: CGFloat {
        CGFloat(LaneGeometry.scroll(Double(scrollY), content: Double(TimelineLayout.lanesContent(laneHeights)), view: Double(lanesView)))
    }

    private func makeLayout(_ size: CGSize) -> TimelineLayout {
        TimelineLayout(pixelsPerBeat: pixelsPerBeat, scrollX: scrollX, scrollY: heldScrollY, size: size,
                       laneOrder: laneOrder, heights: laneHeights, expanded: session.expandedLanes, tempoHeight: tempoHeight)
    }

    private var timeline: some View {
        HStack(spacing: 0) {
            LaneHeaders(session: session, order: laneOrder, heights: laneHeights, scrollY: heldScrollY, tempoFolded: $tempoFolded)
                .frame(width: Self.headerWidth)
            Divider()
            VStack(spacing: 0) {
            GeometryReader { geometry in
                let layout = makeLayout(geometry.size)
                let look = TimelineLook(clipFill: clipFill, gridStrength: gridStrength, laneTint: laneTint)
                let clipSelection = selectionStyle.color(own: selectionHex, accent: accent)
                let snapshot = TimelineSnapshot(session: session, library: library, tool: tool, draft: draft,
                                                selection: automationSelection, marquee: marquee,
                                                accent: accent, look: look, clipSelection: clipSelection,
                                                draftMark: draftMark)
                ScrollView(.horizontal) {
                    Color.clear
                        .frame(width: TimelineLayout.contentWidth(endBeat: session.endBeat, pixelsPerBeat: pixelsPerBeat,
                                                                  viewport: geometry.size.width),
                               height: geometry.size.height)
                        .overlay(alignment: .topLeading) {
                            ZStack(alignment: .topLeading) {
                                TimelineBackdrop(session: session, library: library, layout: layout, tool: tool,
                                                 accent: accent, look: look, clipSelection: clipSelection)
                                    .equatable()
                                Canvas { context, size in
                                    TimelineDrawing.front(&context, size: size, snapshot: snapshot, layout: layout)
                                }
                                PlayheadOverlay(session: session, layout: layout, follow: follow && followRests == nil,
                                                rests: followRests, accent: accent) { target in
                                    scrollPosition.scrollTo(x: target)
                                } resume: {
                                    followRests = nil
                                }
                            }
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            // Every pointer modifier goes *before* the
                            // offset: one after `.offset` works in the
                            // view's un-offset frame, so locations arrive
                            // shifted by the scroll distance and points
                            // land that far right of the pointer.
                            .contentShape(Rectangle())
                            .gesture(dragGesture(layout, snapshot))
                            .simultaneousGesture(magnifyGesture)
                            .onContinuousHover { phase in hover(phase, layout, snapshot) }
                            .background(CanvasSpace(wheel: wheel) { p in hover(.active(p), layout, snapshot) })
                            .contextMenu { canvasMenu }
                            .dropDestination(for: String.self) { items, location in
                                drop(items, at: location, layout)
                            }
                            .offset(x: scrollX)
                        }
                }
                // The system's own scroller is an overlay that comes and goes;
                // TimelineScrollbar below is the one that stays.
                .scrollIndicators(.never)
                .scrollPosition($scrollPosition)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                    scrollX = x
                }
                // Not in onAppear: that one can come after the first change
                // of size, with the size from before it.
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                    viewportWidth = size.width
                    viewportHeight = size.height
                }
                .onChange(of: pixelsPerBeat) { old, new in
                    if let anchor = wheel.pending {
                        wheel.pending = nil
                        scrollPosition.scrollTo(x: CGFloat(WheelZoom.scrollX(
                            keeping: anchor.beat, at: Double(anchor.x), pixelsPerBeat: new,
                            leadingPad: Double(TimelineLayout.leadingPad))))
                    } else {
                        keepPlayheadInPlace(old: old, new: new, width: geometry.size.width)
                    }
                }
                // The live set moved back by whole bars (see LiveSet); scroll
                // back by as much, so what is on screen stays where it was.
                .onChange(of: session.liveShift) { old, new in
                    scrollPosition.scrollTo(x: max(0, scrollX - CGFloat(Double(new - old) * pixelsPerBeat)))
                }
                // Over the scroll view, not in it: `layout` already has
                // everything where it is seen.
                .overlay(alignment: .topLeading) { markMenus(layout, snapshot) }
            }
            Divider()
            TimelineScrollbar(
                offset: scrollX,
                content: TimelineLayout.contentWidth(endBeat: session.endBeat, pixelsPerBeat: pixelsPerBeat,
                                                     viewport: viewportWidth),
                viewport: viewportWidth
            ) { x in
                scrollPosition.scrollTo(x: x)
            }
            }
            Divider()
            // Beside the lanes, which it scrolls, and not the strips above.
            VStack(spacing: 0) {
                Color.clear.frame(height: TimelineLayout.lanesTop(tempoHeight: tempoHeight))
                TimelineScrollbar(axis: .vertical, offset: heldScrollY, content: TimelineLayout.lanesContent(laneHeights),
                                  viewport: lanesView) { scrollY = $0 }
                    .accessibilityLabel("Scroll the lanes")
                Color.clear.frame(height: TimelineScrollbar.height + 1)
            }
            .frame(width: TimelineScrollbar.height)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .onChange(of: session.reveal) { _, request in
            if let request { reveal(request.clip) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if showOverview {
                overview
                Divider()
            }
            timeline
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear {
            guard wheel.monitor == nil else { return }
            // Local monitors are called on the main thread, as the view is.
            wheel.monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown, .rightMouseDown, .leftMouseDown]) { event in
                switch event.type {
                case .keyDown: return commandKey(event)
                case .rightMouseDown, .leftMouseDown:
                    return Self.opensMenu(event) && pickForMenu(event) ? nil : event
                default: return wheelZoom(event)
                }
            }
        }
        .onDisappear {
            if let monitor = wheel.monitor { NSEvent.removeMonitor(monitor) }
            wheel.monitor = nil
            wheel.pointer = nil
            stopEdgeScroll()
        }
        // Every key of the timeline goes through the shortcuts as they are
        // set (Settings › Shortcuts). Here, on the view, and not in the menu
        // bar, so they act only while the timeline has the focus.
        .onKeyPress(phases: [.down, .repeat]) { press in
            guard let event = NSApp.currentEvent, event.type == .keyDown,
                  let action = shortcut(event) else { return .ignored }
            // A held key does it once, unless holding it means going on.
            guard press.phase == .down || action.repeats else { return .handled }
            return run(action)
        }
        // Another bar or a clip picked, or the bar gone: its panel closes.
        .onChange(of: session.selectedMark) { _, mark in
            if menuMark != nil, menuMark != mark { menuMark = nil }
        }
        .onChange(of: tool) {
            automationSelection = nil
            marquee = nil
        }
    }

    private func shortcut(_ event: NSEvent) -> ShortcutAction? {
        guard var combo = KeyCombo(event: event) else { return nil }
        let map = ShortcutStore.shared.map
        if let action = map.action(for: combo) { return action }
        // The key of + on a keyboard that has it with ⇧, pressed without.
        guard combo.key == "=" else { return nil }
        combo.key = "+"
        return map.action(for: combo)
    }

    /// A key with ⌘ given to an action without an item in the menu bar -
    /// zoom, a tool, the stems. Those work wherever the focus is, as the
    /// menus' do, except while something is being typed or a sheet is open.
    private func commandKey(_ event: NSEvent) -> NSEvent? {
        guard event.modifierFlags.contains(.command), let window = event.window, window === wheel.window,
              window.attachedSheet == nil, NSApp.modalWindow == nil, !(window.firstResponder is NSText),
              let action = shortcut(event), !action.isMenuItem else { return event }
        if !event.isARepeat || action.repeats { _ = run(action) }
        return nil
    }

    /// What a key does on the timeline; `.ignored` where there is nothing
    /// for it to act on.
    private func run(_ action: ShortcutAction) -> KeyPress.Result {
        switch action {
        case .play: session.togglePlay()
        case .goToStart: session.seek(toBeat: 0)
        case .recordKnobs:
            guard !session.isLive else { return .ignored }
            session.isRecording.toggle()
        case .split: session.splitSelection(atBeat: session.playheadBeat())
        case .duplicate:
            guard !session.selection.isEmpty else { return .ignored }
            session.duplicateSelection()
        case .loop: session.toggleLoopSelection()
        case .mute: session.toggleMuteSelection()
        case .delete:
            // A picked transition bar goes first: picking it let go of the clips.
            if session.selectedMark != nil {
                session.removeSelectedMark()
                return .handled
            }
            return deleteSelected()
        case .deleteAutomation:
            if session.selectedMark != nil {
                session.removeSelectedMark()
                return .handled
            }
            return deleteClipAutomation()
        case .deleteVolume: session.deleteSelectionAutomation(.volume)
        case .deletePan: session.deleteSelectionAutomation(.pan)
        case .deleteLowPass: session.deleteSelectionAutomation(.lowPass)
        case .deleteHighPass: session.deleteSelectionAutomation(.highPass)
        case .deleteTransition:
            guard let mark = session.transitionToDelete else { return .ignored }
            session.deleteTransition(mark.ref)
        case .applyTransition:
            guard session.document.clips.count > 1 else { return .ignored }
            session.autoCrossfade()
        case .nudgeLeft, .nudgeRight, .nudgeBarLeft, .nudgeBarRight, .nudgePhraseLeft, .nudgePhraseRight:
            return nudge(action.nudgeBeats ?? 0)
        case .editBeatgrid: session.toggleBeatgrid()
        case .separateStems:
            let tracks = session.selectedTracks.filter {
                library.track($0)?.stems?.isCurrent != true && library.separating[$0] == nil
            }
            guard !tracks.isEmpty else { return .ignored }
            library.separate(tracks)
        case .deleteStems: session.selectedTracks.forEach(library.deleteStems)
        case .toolClips: session.tool = .clips
        case .toolVolume: session.tool = .volume
        case .toolPan: session.tool = .pan
        case .toolLowPass: session.tool = .lowPass
        case .toolHighPass: session.tool = .highPass
        case .nextTool: return cycleTool(1)
        case .previousTool: return cycleTool(-1)
        case .zoomIn: return zoomStep(1.5)
        case .zoomOut: return zoomStep(1 / 1.5)
        case .scrollLeft: return scroll(-1, page: false)
        case .scrollRight: return scroll(1, page: false)
        case .pageLeft: return scroll(-1, page: true)
        case .pageRight: return scroll(1, page: true)
        case .overview: showOverview.toggle()
        // The menu bar's alone: their keys always have ⌘.
        case .mixTab, .liveTab, .undo, .redo, .find, .newMix, .openMix, .save, .saveAs, .bounce, .addTracks,
             .scanFiles:
            return .ignored
        }
        return .handled
    }

    /// Delete removes what the current tool has selected: automation in an
    /// automation tool, clips in the clip tool - never clips from an
    /// automation tool, where the selection on screen is a set of points. A
    /// clip goes with the automation drawn on it.
    private func deleteSelected() -> KeyPress.Result {
        if tool.kind != nil {
            guard let selection = automationSelection, !selection.isEmpty else { return .ignored }
            session.deleteAutomation(selection)
            automationSelection = nil
            return .handled
        }
        guard !session.selection.isEmpty else { return .ignored }
        session.deleteSelection()
        return .handled
    }

    /// ⌥⌫ in the clip tool deletes the automation drawn on the selected
    /// clips and keeps the clips - with nothing selected it does nothing. In
    /// an automation tool it is plain Delete, as it always was.
    private func deleteClipAutomation() -> KeyPress.Result {
        guard tool.kind == nil else { return deleteSelected() }
        guard !session.selection.isEmpty else { return .ignored }
        session.deleteSelectionAutomation()
        return .handled
    }

    /// + and − zoom by the zoom buttons' step; holding repeats. Matched by
    /// character, not key code, so the keys beside the letters work too. The
    /// playhead stays where it is on screen.
    private func zoomStep(_ factor: Double) -> KeyPress.Result {
        pixelsPerBeat = min(max(pixelsPerBeat * factor, TimelineZoom.range.lowerBound),
                            TimelineZoom.range.upperBound)
        return .handled
    }

    /// Tab steps to the next tool and ⇧Tab to the previous. Handled here so
    /// the key never reaches focus navigation; not a menu key, where it
    /// would take Tab from every text field in the window.
    private func cycleTool(_ step: Int) -> KeyPress.Result {
        let tools = TimelineTool.allCases
        let current = tools.firstIndex(of: tool) ?? 0
        session.tool = tools[(current + step + tools.count) % tools.count]
        return .handled
    }

    /// ⌥← / ⌥→ move the selected clips a beat in the clip tool, with ⇧ a
    /// bar, with ⌃ eight; a picked transition bar in any tool. With nothing
    /// to move they do nothing - not even scroll, so ⌥ always means an edit.
    private func nudge(_ beats: Int) -> KeyPress.Result {
        if session.selectedMark != nil {
            session.nudgeSelectedMark(byBeats: beats)
        } else if tool == .clips, !session.selection.isEmpty {
            session.nudgeSelection(byBeats: beats)
        }
        return .handled
    }

    /// ← / → scroll the timeline, whatever is selected: an eighth of the
    /// view per press, a whole view with ⇧, never past either end. Holding
    /// the key repeats.
    private func scroll(_ direction: Int, page: Bool) -> KeyPress.Result {
        let content = TimelineLayout.contentWidth(endBeat: session.endBeat, pixelsPerBeat: pixelsPerBeat,
                                                  viewport: viewportWidth)
        let step = viewportWidth * (page ? 1 : 0.125) * CGFloat(direction)
        let target = min(max(0, scrollX + step), max(0, content - viewportWidth))
        guard target != scrollX else { return .handled }
        scrollPosition.scrollTo(x: target)
        return .handled
    }

    // MARK: - Zoom

    /// A double-click on a transition bar: zoomed so the transition fills
    /// half the view, in its middle - and with the next one back to the zoom
    /// before, where the timeline was if the bar is in sight there.
    private func zoom(to mark: PlacedMark) {
        let width = Double(viewportWidth)
        let middle = (mark.start + mark.end) / 2
        let near = TransitionZoom.pixelsPerBeat(beats: mark.end - mark.start, viewport: width, range: TimelineZoom.range)
        if let back = zoomedFrom, back.mark == mark.ref, pixelsPerBeat == back.near {
            zoomedFrom = nil
            let left = Double(back.scrollX - TimelineLayout.leadingPad) / back.pixelsPerBeat
            let seen = left...(left + width / back.pixelsPerBeat)
            zoom(to: back.pixelsPerBeat, keeping: seen.contains(middle) ? left : middle,
                 at: seen.contains(middle) ? 0 : viewportWidth / 2)
            return
        }
        // From one transition straight to another: still back to where it
        // all began.
        if let back = zoomedFrom, pixelsPerBeat == back.near {
            zoomedFrom = (mark.ref, near, back.pixelsPerBeat, back.scrollX)
        } else {
            zoomedFrom = (mark.ref, near, pixelsPerBeat, scrollX)
        }
        zoom(to: near, keeping: middle, at: viewportWidth / 2)
    }

    /// Zooms with `beat` at `x` in the view. The scrolling waits for the new
    /// zoom, as it does for the wheel's.
    private func zoom(to zoomed: Double, keeping beat: Double, at x: CGFloat) {
        guard zoomed != pixelsPerBeat else {
            scrollPosition.scrollTo(x: CGFloat(WheelZoom.scrollX(
                keeping: beat, at: Double(x), pixelsPerBeat: zoomed, leadingPad: Double(TimelineLayout.leadingPad))))
            return
        }
        wheel.pending = (beat, x)
        pixelsPerBeat = zoomed
    }

    /// A double-click in the overview: the whole mix in sight - and once it
    /// is, back to what was shown before.
    private func toggleWholeMix() {
        let fit = min(max(Double(viewportWidth) / OverviewWindow.span(endBeat: session.endBeat), TimelineZoom.range.lowerBound),
                      TimelineZoom.range.upperBound)
        restFollowing()
        if let back = wholeFrom, abs(pixelsPerBeat - back.near) < 0.001 * back.near, scrollX < 1 {
            wholeFrom = nil
            zoom(to: back.pixelsPerBeat, keeping: Double(back.scrollX - TimelineLayout.leadingPad) / back.pixelsPerBeat, at: 0)
            return
        }
        wholeFrom = (fit, pixelsPerBeat, scrollX)
        zoom(to: fit, keeping: 0, at: TimelineLayout.leadingPad)
    }

    /// Shows a clip: its start near the left of the view, its lane in sight.
    /// The zoom stays, and so does the playhead.
    private func reveal(_ id: UUID) {
        guard let clip = session.outline.clips.first(where: { $0.id == id }), let grid = session.grids(clip.trackID) else { return }
        restFollowing()
        zoom(to: pixelsPerBeat, keeping: ClipGeometry(clip: clip, grid: grid).start, at: viewportWidth * 0.1)
        if let row = laneOrder.firstIndex(of: clip.lane) {
            let heights = laneHeights
            scrollY = CGFloat(LaneGeometry.scroll(Double(heldScrollY), showing: Double(heights.prefix(row).reduce(0, +)),
                                                  height: Double(heights[row]), content: Double(TimelineLayout.lanesContent(heights)),
                                                  view: Double(lanesView)))
        }
        focused = true
    }

    private func restFollowing() {
        if session.isPlaying { followRests = Date().addingTimeInterval(0.4) }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let base = zoomBase ?? pixelsPerBeat
                if zoomBase == nil { zoomBase = pixelsPerBeat }
                pixelsPerBeat = min(max(base * value.magnification, TimelineZoom.range.lowerBound),
                                    TimelineZoom.range.upperBound)
            }
            .onEnded { _ in zoomBase = nil }
    }

    /// A wheel event over the timeline zooms around the pointer and goes no
    /// further; anything else is handed on untouched.
    private func wheelZoom(_ event: NSEvent) -> NSEvent? {
        if overHeaders(event) { return wheelScroll(event) }
        guard let point = wheel.pointer, drag == nil else { return event }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !modifiers.contains(.shift), !modifiers.contains(.control),
              abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return event }
        // The glide after a flick on a trackpad or Magic Mouse would carry
        // the zoom on long after the fingers left: swallowed instead.
        guard event.momentumPhase.isEmpty else { return nil }
        let factor = WheelZoom.factor(deltaY: Double(event.scrollingDeltaY),
                                      precise: event.hasPreciseScrollingDeltas,
                                      inverted: event.isDirectionInvertedFromDevice)
        let zoomed = min(max(pixelsPerBeat * factor, TimelineZoom.range.lowerBound),
                         TimelineZoom.range.upperBound)
        guard zoomed != pixelsPerBeat else { return nil }
        let now = Date()
        let beat: Double
        if let held = wheel.anchor, now.timeIntervalSince(held.time) < WheelZoom.anchorHold,
           abs(held.point.x - point.x) <= 1, abs(held.point.y - point.y) <= 1 {
            beat = held.beat
        } else {
            beat = Double(point.x + scrollX - TimelineLayout.leadingPad) / pixelsPerBeat
        }
        wheel.anchor = (beat, point, now)
        wheel.pending = (beat, point.x)
        pixelsPerBeat = zoomed
        return nil
    }

    /// The headers stand right beside the canvas, and are as high.
    private func overHeaders(_ event: NSEvent) -> Bool {
        guard let canvas = wheel.canvas, let window = canvas.window, event.window === window, window.attachedSheet == nil else { return false }
        let point = canvas.convert(event.locationInWindow, from: nil)
        return point.x >= -Self.headerWidth - 1 && point.x < 0 && point.y >= 0 && point.y < canvas.bounds.height
    }

    /// Over the lane headers the wheel scrolls the lanes, as in any list.
    private func wheelScroll(_ event: NSEvent) -> NSEvent? {
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return event }
        let step = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 20)
        scrollY = heldScrollY - step
        return nil
    }

    /// Zoom keeps the playhead where it is on screen - or, when the playhead
    /// is out of view, the middle of the view - so zooming never throws away
    /// the place being looked at.
    private func keepPlayheadInPlace(old: Double, new: Double, width: CGFloat) {
        let playhead = session.playheadBeat()
        let playheadX = CGFloat(playhead * old) + TimelineLayout.leadingPad - scrollX
        let anchorX: CGFloat
        let anchorBeat: Double
        if playheadX >= 0 && playheadX <= width {
            anchorX = playheadX
            anchorBeat = playhead
        } else {
            anchorX = width / 2
            anchorBeat = Double(scrollX + width / 2 - TimelineLayout.leadingPad) / old
        }
        let target = CGFloat(anchorBeat * new) + TimelineLayout.leadingPad - anchorX
        scrollPosition.scrollTo(x: max(0, target))
    }

    // MARK: - Pointer

    private func dragGesture(_ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if drag == nil {
                    // The press that opens the menu reaches this gesture as
                    // well, but its release goes to the menu: a drag begun
                    // here would never end, and nothing hovered be seen.
                    guard !Self.opensMenu(NSApp.currentEvent) else { return }
                    focused = true
                    heldOrder = layout.laneOrder
                    drag = begin(at: value.startLocation, layout, snapshot)
                }
                update(value, layout, snapshot)
            }
            .onEnded { value in
                stopEdgeScroll()
                finish(value, layout)
                drag = nil
                heldOrder = nil
            }
    }

    private func begin(at p: CGPoint, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> DragState {
        let modifiers = NSEvent.modifierFlags
        if p.y < TimelineLayout.rulerHeight {
            session.seek(toBeat: max(0, layout.beat(p.x)))
            return .scrub
        }
        if layout.transitionRect.contains(p) {
            return beginMark(at: p, layout, snapshot)
        }
        if layout.tempoRect.contains(p) {
            // DragGesture has no click count; the mouse-down that starts it
            // is still AppKit's current event, and that one does.
            let doubleClick = (NSApp.currentEvent?.clickCount ?? 1) >= 2
            // Under a locked master only the up-and-down drag means
            // anything; the points' own tempo, place and ramp are not heard.
            if let master = snapshot.master {
                guard let clip = tempoPoint(near: p.x, layout, snapshot) else { return .nothing }
                session.selection = [clip.id]
                return .master(origin: master, startY: p.y, started: false)
            }
            if let clip = tempoPoint(near: p.x, layout, snapshot) {
                session.selection = [clip.id]
                if doubleClick {
                    // Back to the track's own tempo at this point.
                    session.perform { $0.setTargetBPM(clip.id, nil) }
                    return .nothing
                }
                if modifiers.contains(.option) {
                    session.beginGesture()
                    return .tempoAnchor(id: clip.id)
                }
                return .tempo(id: clip.id, origin: clip.targetBPM ?? clip.sourceBPM, startY: p.y, started: false)
            }
            if let clip = rampHandle(near: p.x, layout, snapshot) {
                session.selection = [clip.id]
                if doubleClick {
                    session.perform { $0.removeRampStart(clip.id) }
                    return .nothing
                }
                return .rampStart(id: clip.id, started: false)
            }
            // A click in the strip starts the ramp into the next tempo point
            // to its right, there; holding on drags it.
            let beat = layout.beat(p.x)
            guard let clip = nextTempoPoint(after: beat, snapshot) else { return .nothing }
            session.selection = [clip.id]
            session.perform { $0.setRampStart(clip.id, to: beat) }
            return .rampStart(id: clip.id, started: true)
        }
        guard let lane = layout.lane(atY: p.y) else {
            // The free room under the lanes: lets go of what is selected.
            session.selectedMark = nil
            if !modifiers.contains(.shift) { session.selection = [] }
            automationSelection = nil
            return .nothing
        }
        session.selectedMark = nil
        let beat = layout.beat(p.x)
        // A press in the stem rows of a clip whose song is not separated
        // separates it - in any tool: there is nothing in those rows yet to
        // draw on or pick.
        if layout.part(atY: p.y, lane: lane) != nil, let clip = clipHit(at: p, lane: lane, layout, snapshot),
           !clip.separated {
            if clip.separating == nil { library.separate([clip.trackID]) }
            return .nothing
        }
        if let kind = tool.kind {
            return beginAutomation(lane: lane, kind: kind, beat: beat, at: p, modifiers: modifiers, layout, snapshot)
        }
        if let clip = clipHit(at: p, lane: lane, layout, snapshot) {
            // A double-click opens the clip's beatgrid before trimming or
            // moving can take the press, so it leaves no undo step.
            // DragGesture has no click count; AppKit's current event does.
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2, !modifiers.contains(.shift),
               let trackID = session.document.clips.first(where: { $0.id == clip.id })?.trackID {
                session.selection = [clip.id]
                session.beatgridRequest = BeatgridRequest(id: trackID)
                return .nothing
            }
            if modifiers.contains(.shift) {
                if session.selection.contains(clip.id) { session.selection.remove(clip.id) } else { session.selection.insert(clip.id) }
            } else {
                if !session.selection.contains(clip.id) { session.selection = [clip.id] }
                // Its row: a stem's in an expanded lane, which the inspector's
                // gain and mute then work on; the clip's own otherwise.
                if session.selection == [clip.id] { session.selectedPart = layout.part(atY: p.y, lane: lane) }
            }
            let rect = layout.rect(for: clip.geometry, lane: lane)
            let edge = min(8, rect.width / 4)
            if p.x - rect.minX < edge { return .trim(id: clip.id, edge: .start, started: false) }
            if rect.maxX - p.x < edge { return .trim(id: clip.id, edge: .end, started: false) }
            let anchor = session.document.clips.first { $0.id == clip.id }?.anchorBeat ?? 0
            return .pendingClip(id: clip.id, grab: beat - Double(anchor))
        }
        if !modifiers.contains(.shift) { session.selection = [] }
        return .emptyLane
    }

    /// Automation is drawn only on a clip: a press outside every clip places
    /// and draws nothing, though a drag from there still selects. A locked
    /// clip is treated like no clip: its points cannot be grabbed, and
    /// nothing is placed or drawn on it.
    private func beginAutomation(lane: Int, kind: AutomationKind, beat: Double, at p: CGPoint,
                                 modifiers: NSEvent.ModifierFlags, _ layout: TimelineLayout,
                                 _ snapshot: TimelineSnapshot) -> DragState {
        // In an expanded lane, the row under the pointer: the clip's own or
        // a stem's. Everything below is the same for either.
        let part = layout.part(atY: p.y, lane: lane)
        // A node within grabbing distance, on any clip of the lane - one on a
        // clip's edge can be grabbed from just outside it. Nodes hidden by a
        // trim are not on screen, and cannot be hit either.
        for clip in snapshot.clips where clip.lane == lane && !clip.locked {
            let anchor = Double(clip.anchorBeat)
            guard let hit = clip.automation(part).nodes(kind).first(where: {
                $0.beat + anchor >= clip.geometry.start && $0.beat + anchor <= clip.geometry.end
                    && hypot(layout.x($0.beat + anchor) - p.x,
                             layout.y(value: $0.value, kind: kind, lane: lane, part: part) - p.y) < 7
            }) else { continue }
            if modifiers.contains(.option) {
                session.perform { $0.removeAutomationNode(clip: clip.id, part: part, kind: kind, node: hit) }
                return .nothing
            }
            // A double-click puts the point back at its kind's resting
            // value. Click count comes from AppKit's current event.
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                session.perform { $0.resetAutomationNode(hit, kind: kind, clip: clip.id, part: part) }
                return .nothing
            }
            session.beginGesture()
            return .node(clip: clip.id, lane: lane, part: part, kind: kind, node: hit)
        }
        let clip = clipHit(at: p, lane: lane, layout, snapshot).flatMap { $0.locked ? nil : $0 }
        if modifiers.contains(.option) {
            if let clip, let gesture = clip.automation(part).gestures.first(where: {
                let local = beat - Double(clip.anchorBeat)
                return $0.kind == kind && local >= $0.start && local <= $0.end
            }) {
                session.perform { $0.removeGesture(gesture.id, clip: clip.id, part: part) }
            }
            return .nothing
        }
        let value = layout.value(atY: p.y, kind: kind, lane: lane, part: part)
        if drawStyle != .nodes {
            // Dragging draws the movement; with ⇧ it selects instead.
            if modifiers.contains(.shift) { return .marquee(kind: kind, lane: lane, part: part, origin: p) }
            if let clip {
                return .draw(clip: clip.id, lane: lane, part: part, kind: kind, start: snap(beat), startValue: value)
            }
            return .pendingNode(clip: nil, lane: lane, part: part, kind: kind, beat: beat, value: value)
        }
        // A click places a node, a drag selects - which one is only known
        // once the pointer moves, or is released without moving.
        return .pendingNode(clip: clip?.id, lane: lane, part: part, kind: kind, beat: snap(beat), value: value)
    }

    private func update(_ value: DragGesture.Value, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) {
        guard let drag else { return }
        let p = value.location
        let grids = session.grids
        let moved = hypot(value.translation.width, value.translation.height)
        switch drag {
        case .scrub:
            session.seek(toBeat: max(0, layout.beat(p.x)))
        case .pendingClip(let id, let grab):
            guard moved > 3, canDrag(id) else { return }
            session.beginGesture()
            self.drag = .moveClip(id: id, grab: grab)
            moveClip(id, grab: grab, to: p, layout)
        case .moveClip(let id, let grab):
            moveClip(id, grab: grab, to: p, layout)
        case .trim(let id, let edge, let started):
            if !started {
                guard moved > 1 else { return }
                session.beginGesture()
                self.drag = .trim(id: id, edge: edge, started: true)
            }
            session.perform(undoable: false, quiet: true) { document in
                try document.trimClip(id, edge: edge, to: layout.beat(p.x), grids: grids)
            }
        case .tempo(let id, let origin, let startY, let started):
            if !started {
                guard abs(value.translation.height) > 2 else { return }
                session.beginGesture()
                self.drag = .tempo(id: id, origin: origin, startY: startY, started: true)
            }
            // A tenth of a BPM per pixel; with Shift, a hundredth.
            let perPixel = NSEvent.modifierFlags.contains(.shift) ? 0.01 : 0.1
            let bpm = ((origin + Double(startY - p.y) * perPixel) * 100).rounded() / 100
            session.perform(undoable: false, quiet: true) { $0.setTargetBPM(id, bpm) }
        case .master(let origin, let startY, let started):
            if !started {
                guard abs(value.translation.height) > 2 else { return }
                session.beginGesture()
                self.drag = .master(origin: origin, startY: startY, started: true)
            }
            let perPixel = NSEvent.modifierFlags.contains(.shift) ? 0.01 : 0.1
            let bpm = ((origin + Double(startY - p.y) * perPixel) * 100).rounded() / 100
            session.perform(undoable: false, quiet: true) { $0.setMasterBPM(bpm) }
        case .rampStart(let id, let started):
            if !started {
                guard moved > 2 else { return }
                session.beginGesture()
                self.drag = .rampStart(id: id, started: true)
            }
            session.perform(undoable: false, quiet: true) { $0.setRampStart(id, to: layout.beat(p.x)) }
        case .tempoAnchor(let id):
            session.perform(undoable: false, quiet: true) { document in
                document.moveTempoAnchor(id, to: layout.beat(p.x), grids: grids)
            }
        case .node(let clip, let lane, let part, let kind, let node):
            // Held to the clip: dragged past its edge, the point stops on it -
            // and to its row: the value is read in the row it was grabbed in.
            let beat = snap(layout.beat(p.x))
            let level = layout.value(atY: p.y, kind: kind, lane: lane, part: part)
            var stored: AutomationNode?
            session.perform(undoable: false, quiet: true) { document in
                stored = document.moveAutomationNode(clip: clip, part: part, kind: kind, from: node, toBeat: beat,
                                                     value: level, grids: grids)
            }
            if let stored { self.drag = .node(clip: clip, lane: lane, part: part, kind: kind, node: stored) }
        case .draw(let clip, let lane, let part, let kind, let start, let startValue):
            guard let shape = drawStyle.shape else { return }
            let end = snap(layout.beat(p.x))
            let level = layout.value(atY: p.y, kind: kind, lane: lane, part: part)
            let drawn = AutomationGesture(kind: kind, start: min(start, end), end: max(start, end),
                                          shape: shape, period: period, low: level, high: startValue)
            draft = session.document.clippedGesture(drawn, clip: clip, grids: grids)
                .map { DraftGesture(clip: clip, lane: lane, part: part, drawn: drawn, gesture: $0) }
        case .pendingNode(_, let lane, let part, let kind, _, _):
            guard moved > 3 else { return }
            self.drag = .marquee(kind: kind, lane: lane, part: part, origin: value.startLocation)
            updateMarquee(kind: kind, lane: lane, part: part, from: value.startLocation, to: p, layout, snapshot)
        case .marquee(let kind, let lane, let part, let origin):
            updateMarquee(kind: kind, lane: lane, part: part, from: origin, to: p, layout, snapshot)
        case .newMark(let start):
            guard moved > 3 else { return }
            let end = snapMark(layout.beat(p.x), layout)
            draftMark = min(start, end)...max(start, end)
        case .markEdge(let ref, let edge, let fixed, let started):
            if !started {
                guard moved > 1 else { return }
                session.beginGesture()
            }
            // Never shorter than a beat, on whichever side the end belongs.
            let minimum = MixDocument.minimumMarkBeats
            let beat = snapMark(layout.beat(p.x), layout)
            let end = edge == .start ? min(beat, fixed - minimum) : max(beat, fixed + minimum)
            let now = session.moveMark(ref, from: fixed, to: end) ?? ref
            self.drag = .markEdge(ref: now, edge: edge, fixed: fixed, started: true)
        case .markMove(let ref, let grab, let length, let started):
            if !started {
                guard moved > 3 else { return }
                session.beginGesture()
            }
            let start = snapMarkStart(layout.beat(p.x) - grab, length: length, layout)
            let now = session.moveMark(ref, from: start, to: start + length) ?? ref
            self.drag = .markMove(ref: now, grab: grab, length: length, started: true)
        case .markMenu, .emptyLane, .nothing:
            break
        }
    }

    private func finish(_ value: DragGesture.Value, _ layout: TimelineLayout) {
        guard let drag else { return }
        let grids = session.grids
        switch drag {
        case .emptyLane:
            // Only a click: a drag that wandered off and came back is not
            // a decision about where the playhead goes.
            if hypot(value.translation.width, value.translation.height) < 3 {
                session.seek(toBeat: max(0, layout.beat(value.location.x)))
            }
        case .draw:
            // A draft exists only when a quarter beat or more of it lies on
            // the clip (see MixDocument.clippedGesture).
            if let draft {
                session.perform { _ = $0.addGesture(draft.drawn, clip: draft.clip, part: draft.part, grids: grids) }
            }
            draft = nil
        case .pendingNode(let clip, _, let part, let kind, let beat, let value):
            if let clip {
                session.perform {
                    _ = $0.addAutomationNode(clip: clip, part: part, kind: kind, beat: beat, value: value, grids: grids)
                }
            }
            automationSelection = nil
        case .marquee:
            marquee = nil
            if automationSelection?.isEmpty == true { automationSelection = nil }
        case .newMark:
            if let range = draftMark { session.addMark(from: range.lowerBound, to: range.upperBound) }
            draftMark = nil
        case .markMenu(let ref, let opens):
            if hypot(value.translation.width, value.translation.height) < 8 {
                menuMark = opens ? ref : nil
            }
        default:
            break
        }
    }

    /// Drags the clip under the pointer - and with it everything else that
    /// is selected, which keeps its distance. One clip on its own is the
    /// same move as before: it is a selection of one.
    private func moveClip(_ id: UUID, grab: Double, to p: CGPoint, _ layout: TimelineLayout) {
        guard let clip = session.document.clips.first(where: { $0.id == id }) else { return }
        let lane = layout.lane(atY: p.y) ?? clip.lane
        let grids = session.grids
        let ids = session.selection.contains(id) ? session.selection : [id]
        guard let step = session.moveMode.step(free: NSEvent.modifierFlags.contains(.command)) else { return }
        scrollAtEdge(p, layout)
        session.perform(undoable: false, quiet: true) { document in
            try document.moveClips(ids, dragging: id, anchorBeat: layout.beat(p.x) - grab,
                                   lane: lane, step: step, grids: grids)
        }
    }

    /// A clip dragged above or below the lanes that are in sight scrolls
    /// them, for as long as it is held there: the lane it is to go to may
    /// be one of the others.
    private func scrollAtEdge(_ p: CGPoint, _ layout: TimelineLayout) {
        wheel.dragPoint = p
        let area = layout.lanesRect
        guard LaneGeometry.edgeStep(y: p.y, top: area.minY, bottom: area.maxY) != 0 else { return stopEdgeScroll() }
        guard wheel.edgeTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard case .moveClip(let id, let grab) = drag else { return stopEdgeScroll() }
                let layout = makeLayout(CGSize(width: viewportWidth, height: viewportHeight))
                let area = layout.lanesRect, p = wheel.dragPoint
                let step = LaneGeometry.edgeStep(y: p.y, top: area.minY, bottom: area.maxY)
                let target = CGFloat(LaneGeometry.scroll(Double(layout.scrollY) + step,
                                                         content: Double(TimelineLayout.lanesContent(layout.heights)),
                                                         view: Double(area.height)))
                guard target != layout.scrollY else { return }
                scrollY = target
                moveClip(id, grab: grab, to: p, makeLayout(layout.size))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        wheel.edgeTimer = timer
    }

    private func stopEdgeScroll() {
        wheel.edgeTimer?.invalidate()
        wheel.edgeTimer = nil
    }

    /// Whether a drag from this clip may start moving: not with the move
    /// mode off, and not with a locked clip in what would move. Checked
    /// before the gesture begins, so a refused drag leaves no undo step.
    private func canDrag(_ id: UUID) -> Bool {
        guard session.moveMode.step != nil else { return false }
        let ids = session.selection.contains(id) ? session.selection : [id]
        return !session.document.clips.contains { ids.contains($0.id) && $0.locked }
    }

    /// Draws the selection rectangle and picks what it encloses, clip by
    /// clip, so nothing a trim hid is ever picked. Locked clips are passed
    /// over; a new rectangle replaces the old selection. It picks in one
    /// row: the clips' own rows across the lanes, or one stem's row in the
    /// lane it began in.
    private func updateMarquee(kind: AutomationKind, lane: Int, part: Stem?, from origin: CGPoint, to point: CGPoint,
                               _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) {
        let rect = CGRect(x: min(origin.x, point.x), y: min(origin.y, point.y),
                          width: abs(point.x - origin.x), height: abs(point.y - origin.y))
        marquee = rect
        // Nothing of a lane that is scrolled out of sight.
        let seen = rect.intersection(layout.lanesRect)
        let beats = layout.beat(rect.minX)...layout.beat(rect.maxX)
        var selection = AutomationSelection(kind: kind, part: part)
        for clip in snapshot.clips where !clip.locked && (part == nil || clip.lane == lane) {
            let inRow = seen.intersection(layout.rowRect(clip.lane, part: part))
            guard !inRow.isNull, inRow.height > 0 else { continue }
            let low = max(beats.lowerBound, clip.geometry.start)
            let high = min(beats.upperBound, clip.geometry.end)
            guard low <= high else { continue }
            let anchor = Double(clip.anchorBeat)
            let values = layout.valueRange(fromY: inRow.minY, toY: inRow.maxY, kind: kind, lane: clip.lane, part: part)
            let picked = clip.automation(part).selection(kind: kind, beats: (low - anchor)...(high - anchor), values: values)
            if !picked.nodes.isEmpty { selection.nodes[clip.id] = picked.nodes }
            if !picked.gestures.isEmpty { selection.gestures[clip.id] = picked.gestures }
        }
        automationSelection = selection
    }

    // MARK: - Transition bars

    /// A press in the transition strip: on a bar it picks it and holds an
    /// end or the whole, or opens its panel; in empty strip it starts drawing
    /// a new one.
    private func beginMark(at p: CGPoint, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> DragState {
        guard let box = markHit(at: p, layout, snapshot) else {
            session.selectedMark = nil
            return .newMark(start: snapMark(layout.beat(p.x), layout))
        }
        let mark = box.mark
        session.selection = []
        session.selectedMark = mark.ref
        if box.menuButton?.contains(p) == true {
            let justClosed = menuClosed.map { $0.ref == mark.ref && Date().timeIntervalSince($0.time) < 0.3 } ?? false
            return .markMenu(ref: mark.ref, opens: menuMark != mark.ref && !justClosed)
        }
        // As in the lanes: the click count is that of AppKit's current event.
        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
            zoom(to: mark)
            return .nothing
        }
        guard !mark.locked else { return .nothing }
        if let edge = box.edge(at: p) {
            return .markEdge(ref: mark.ref, edge: edge, fixed: edge == .start ? mark.end : mark.start, started: false)
        }
        return .markMove(ref: mark.ref, grab: layout.beat(p.x) - mark.start, length: mark.end - mark.start,
                         started: false)
    }

    /// The bar under the pointer, or whose tag is; of two over each other,
    /// the shorter. One the pointer only just misses comes last.
    private func markHit(at p: CGPoint, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> MarkBox? {
        let near = layout.boxes(for: snapshot.marks).filter { $0.isNear(p) }
        let hit = near.filter { $0.contains(p) }
        return (hit.isEmpty ? near : hit).min { $0.bar.width < $1.bar.width }
    }

    /// What the panels of the bars hang on, where the ⌄ buttons are drawn:
    /// the button's light under the pointer, and the button for VoiceOver.
    /// The clicks are the canvas's own (beginMark).
    private func markMenus(_ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.boxes(for: snapshot.marks).filter { $0.mark.ref == menuMark || $0.visible.width > 0 },
                    id: \.mark.ref) { shown in
                let ref = shown.mark.ref
                let button = shown.menuButton
                let box = button ?? shown.visible
                let lit = button != nil && (menuMark == ref || hoveredMenu == ref)
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.primary.opacity(lit ? 0.22 : 0))
                    .frame(width: max(box.width, 1), height: box.height)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel("Transition \(shown.mark.title)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { openMenu(ref) }
                    .popover(isPresented: menuShown(ref), arrowEdge: .bottom) {
                        TransitionPanel(session: session, ref: ref) { menuMark = nil }
                    }
                    // Undone with its panel open: not open again with a redo.
                    .onDisappear { if menuMark == ref { menuMark = nil } }
                    .offset(x: box.minX, y: box.minY)
            }
        }
    }

    private func menuShown(_ ref: MarkRef) -> Binding<Bool> {
        Binding(get: { menuMark == ref }, set: { shown in
            guard !shown, menuMark == ref else { return }
            menuMark = nil
            menuClosed = (ref, Date())
        })
    }

    private func openMenu(_ ref: MarkRef) {
        pick(ref)
        menuMark = ref
    }

    /// How near, in pixels, an end of a bar has to come to stick.
    static let markMagnet: CGFloat = 8

    /// Where an end of a bar sticks: the edges of an overlap - where the
    /// incoming clip starts, where the outgoing one ends - before a bar
    /// line, each within `markMagnet` pixels. Nil when nothing is that near.
    private func magnet(_ beat: Double, _ layout: TimelineLayout) -> Double? {
        let reach = Double(Self.markMagnet) / layout.pixelsPerBeat
        let edges = session.document.transitions(session.grids).flatMap { [$0.start, $0.end] }
        if let edge = edges.min(by: { abs($0 - beat) < abs($1 - beat) }), abs(edge - beat) <= reach {
            return edge
        }
        let bar = Double(Clip.beatsPerBar)
        let line = (beat / bar).rounded() * bar
        return abs(line - beat) <= reach ? line : nil
    }

    /// An end of a bar: stuck to an overlap edge or a bar line when near
    /// one, otherwise on the whole beat. ⌘ lets go of all of it and lands
    /// on sixteenth notes.
    private func snapMark(_ beat: Double, _ layout: TimelineLayout) -> Double {
        if NSEvent.modifierFlags.contains(.command) { return (beat * 16).rounded() / 16 }
        return magnet(beat, layout) ?? beat.rounded()
    }

    /// The start of a whole bar being moved: whichever end is nearer to
    /// something it sticks to, decides; the length stays.
    private func snapMarkStart(_ start: Double, length: Double, _ layout: TimelineLayout) -> Double {
        if NSEvent.modifierFlags.contains(.command) { return (start * 16).rounded() / 16 }
        let byStart = magnet(start, layout)
        let byEnd = magnet(start + length, layout).map { $0 - length }
        switch (byStart, byEnd) {
        case let (a?, b?): return abs(a - start) <= abs(b - start) ? a : b
        case let (a?, nil): return a
        case let (nil, b?): return b
        case (nil, nil): return start.rounded()
        }
    }

    /// What a right-click on a clip offers - in an expanded lane on the stem
    /// under it: mute, the automation drawn on it kind by kind, its
    /// transition, and its stems. On a transition bar it opens the bar's
    /// panel instead (`pickForMenu`).
    /// Separating its song is asked for here, or by a click in its stem
    /// rows, never done by expanding a lane.
    ///
    /// A right-click selects what it means (`pickForMenu`), as every item
    /// here does again, so the keys shown beside the items do the same.
    @ViewBuilder
    private var canvasMenu: some View {
        if hoveredMark == nil, let id = hoveredClip, let clip = session.document.clips.first(where: { $0.id == id }) {
            let ids = menuClips(id)
            let part = ids.count == 1 ? hoveredPart : nil
            let muted = part.map { clip.parts[$0].muted } ?? clip.muted
            let name = part.map { $0.name.capitalized } ?? (ids.count == 1 ? "Clip" : "Clips")
            Button("\(muted ? "Unmute" : "Mute") \(name)") {
                pickClip(id, part)
                session.toggleMuteSelection()
            }
            .menuShortcut(.mute)
            Divider()
            ForEach(AutomationKind.allCases) { kind in
                Button("Delete \(kind.menuName)") {
                    pickClip(id, part)
                    session.deleteSelectionAutomation(kind)
                }
                .menuShortcut(.deleting(kind))
                .disabled(clip.locked || !session.hasAutomation(kind, clips: ids, part: part))
            }
            // Always the whole clip, its stems included, as ⌥⌫ does - on a
            // stem row that has to be said.
            Button(part == nil ? "Delete All Automation" : "Delete All Automation of the Clip") {
                pickClip(id, part)
                session.deleteSelectionAutomation()
            }
            // In an automation tool ⌥⌫ means the selected points.
            .menuShortcut(.deleteAutomation, when: tool == .clips)
            .disabled(!session.document.clips.contains {
                ids.contains($0.id) && !$0.locked && (!$0.automation.isEmpty || $0.parts.hasAutomation)
            })
            Divider()
            Button(hoveredClipMark.map { "Delete Transition “\($0.title)”" } ?? "Delete Transition") {
                if let mark = hoveredClipMark { session.deleteTransition(mark.ref) }
            }
            // The key goes by the playhead, the menu by the pointer.
            .menuShortcut(.deleteTransition, when: hoveredClipMark == nil || hoveredClipMark?.ref == session.transitionToDelete?.ref)
            .disabled(hoveredClipMark.map(\.locked) ?? true)
            Divider()
            let separated = library.track(clip.trackID)?.stems?.isCurrent == true
            let separating = library.separating[clip.trackID] != nil
            Button(separating ? "Separating Stems…" : "Separate Stems") { library.separate([clip.trackID]) }
                .menuShortcut(.separateStems, when: ids.count == 1)
                .disabled(separated || separating)
            Button("Delete Stems") { library.deleteStems(clip.trackID) }
                .menuShortcut(.deleteStems, when: ids.count == 1)
                .disabled(!separated && !separating)
        }
    }

    /// The clips a right-click on this one means: all that are selected when
    /// it is one of them, otherwise it alone.
    private func menuClips(_ id: UUID) -> Set<UUID> {
        session.selection.contains(id) ? session.selection : [id]
    }

    private func pickClip(_ id: UUID, _ part: Stem?) {
        let ids = menuClips(id)
        if session.selection != ids { session.selection = ids }
        session.selectedMark = nil
        session.selectedPart = ids.count == 1 ? part : nil
    }

    /// A right-click, or a click with ⌃.
    static func opensMenu(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        return switch event.type {
        case .rightMouseDown, .rightMouseDragged, .rightMouseUp: true
        case .leftMouseDown: event.modifierFlags.contains(.control)
        default: false
        }
    }

    /// A right-click selects the clip, or its stem, before its menu opens.
    /// What is under it comes from where it is, not from the last movement
    /// reported: none is while a menu is open or the content scrolls away
    /// under the pointer, and the menu would delete from the clip before.
    ///
    /// On a transition bar it opens the bar's panel. True when it did: the
    /// click is used up, and no menu is to look for something to show.
    private func pickForMenu(_ event: NSEvent) -> Bool {
        guard let canvas = wheel.canvas, event.window === canvas.window else { return false }
        let point = canvas.convert(event.locationInWindow, from: nil)
        guard canvas.bounds.contains(point) else { return false }
        wheel.look?(point)
        if let ref = hoveredMark {
            focused = true
            openMenu(ref)
            return true
        }
        guard let id = hoveredClip else { return false }
        pickClip(id, hoveredPart)
        focused = true
        return false
    }

    private func pick(_ ref: MarkRef) {
        session.selection = []
        session.selectedMark = ref
    }

    /// Automation lands on sixteenth notes unless ⌘ is held.
    private func snap(_ beat: Double) -> Double {
        NSEvent.modifierFlags.contains(.command) ? beat : (beat * 16).rounded() / 16
    }

    private func clipHit(at p: CGPoint, lane: Int, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> ClipDrawItem? {
        snapshot.clips.last { $0.lane == lane && layout.rect(for: $0.geometry, lane: lane).insetBy(dx: -2, dy: 0).contains(p) }
    }

    private func tempoPoint(near x: CGFloat, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> ClipDrawItem? {
        snapshot.clips
            .filter { abs(layout.x(Double($0.tempoAnchorBeat)) - x) < 8 }
            .min { abs(layout.x(Double($0.tempoAnchorBeat)) - x) < abs(layout.x(Double($1.tempoAnchorBeat)) - x) }
    }

    /// The ramp-start diamond nearest `x`, within grabbing distance.
    private func rampHandle(near x: CGFloat, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) -> ClipDrawItem? {
        func distance(_ clip: ClipDrawItem) -> CGFloat {
            clip.rampStartBeat.map { abs(layout.x(Double($0)) - x) } ?? .infinity
        }
        return snapshot.clips.filter { distance($0) < 8 }.min { distance($0) < distance($1) }
    }

    /// The clip whose tempo point is the first one after `beat` - the ramp a
    /// click at `beat` belongs to.
    private func nextTempoPoint(after beat: Double, _ snapshot: TimelineSnapshot) -> ClipDrawItem? {
        snapshot.clips.filter { Double($0.tempoAnchorBeat) > beat }.min { $0.tempoAnchorBeat < $1.tempoAnchorBeat }
    }

    private func hover(_ phase: HoverPhase, _ layout: TimelineLayout, _ snapshot: TimelineSnapshot) {
        if case .active(let p) = phase {
            wheel.pointer = p
            wheel.window = NSApp.currentEvent?.window ?? wheel.window
        } else {
            wheel.pointer = nil
        }
        guard drag == nil else { return }
        guard case .active(let p) = phase else {
            hoveredMark = nil
            hoveredMenu = nil
            hoveredClip = nil
            NSCursor.arrow.set()
            return
        }
        let overClip = layout.lane(atY: p.y).flatMap { clipHit(at: p, lane: $0, layout, snapshot) }?.id
        if hoveredClip != overClip { hoveredClip = overClip }
        let overPart = overClip == nil ? nil : layout.lane(atY: p.y).flatMap { layout.part(atY: p.y, lane: $0) }
        if hoveredPart != overPart { hoveredPart = overPart }
        let clipMark = overClip.flatMap { session.document.mark(ofClip: $0, near: layout.beat(p.x), grids: session.grids) }
        if hoveredClipMark != clipMark { hoveredClipMark = clipMark }
        let overMark = layout.transitionRect.contains(p) ? markHit(at: p, layout, snapshot) : nil
        if hoveredMark != overMark?.mark.ref { hoveredMark = overMark?.mark.ref }
        let overMenu = overMark.flatMap { $0.menuButton?.contains(p) == true ? $0.mark.ref : nil }
        if hoveredMenu != overMenu { hoveredMenu = overMenu }
        if layout.transitionRect.contains(p) {
            if let box = overMark, !box.mark.locked, overMenu == nil {
                if box.edge(at: p) != nil {
                    NSCursor.resizeLeftRight.set()
                } else {
                    NSCursor.openHand.set()
                }
            } else {
                NSCursor.arrow.set()
            }
            return
        }
        if layout.tempoRect.contains(p), tempoPoint(near: p.x, layout, snapshot) != nil {
            NSCursor.resizeUpDown.set()
            return
        }
        if layout.tempoRect.contains(p), snapshot.master == nil, rampHandle(near: p.x, layout, snapshot) != nil {
            NSCursor.resizeLeftRight.set()
            return
        }
        if tool == .clips, let lane = layout.lane(atY: p.y), let clip = clipHit(at: p, lane: lane, layout, snapshot) {
            let rect = layout.rect(for: clip.geometry, lane: lane)
            let edge = min(8, rect.width / 4)
            if p.x - rect.minX < edge || rect.maxX - p.x < edge {
                NSCursor.resizeLeftRight.set()
            } else if clip.locked || session.moveMode.step == nil {
                // Nothing to grab: the hand would promise a move.
                NSCursor.arrow.set()
            } else {
                NSCursor.openHand.set()
            }
            return
        }
        NSCursor.arrow.set()
    }

    /// A track from the library, or a song from Apple Music that is not in
    /// it yet: imported, and placed here once it is analysed.
    private func drop(_ items: [String], at location: CGPoint, _ layout: TimelineLayout) -> Bool {
        guard let text = items.first else { return false }
        let lane = layout.lane(atY: location.y)
        let beat = max(0, layout.beat(location.x))
        if let id = UUID(uuidString: text) {
            session.addTrack(id, lane: lane, startBeat: beat)
            return true
        }
        guard let songID = AppleMusicDrag.id(text),
              let song = AppleMusicSource.shared.songs[songID], song.block == nil else { return false }
        // Its file may not be known yet: looked up first, then imported.
        Task {
            guard let located = await AppleMusicSource.shared.locate([songID]).first,
                  located.block == nil, let url = located.url else { return }
            session.addFile(url, lane: lane, startBeat: beat)
        }
        return true
    }
}

// MARK: - Playhead

/// The playhead, redrawn every display frame from the engine's frame
/// counter, over a timeline that is not redrawn at all. With follow on it
/// turns the page rather than scrolling continuously, which would redraw
/// every frame and be harder to read while it moves.
struct PlayheadOverlay: View {
    let session: MixSession
    let layout: TimelineLayout
    let follow: Bool
    /// Set while following rests: from then on the playhead in sight, or
    /// stopped, ends that (`resume`).
    let rests: Date?
    /// Handed in as a value rather than read from the environment: this view
    /// lives inside a TimelineView, whose children only redraw when the
    /// inputs they were given change.
    let accent: Color
    let scroll: (CGFloat) -> Void
    let resume: () -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { _ in
            let beat = session.playheadBeat()
            let x = layout.x(beat)
            let away = x > layout.size.width * 0.88 || x < 0
            let turnPage = follow && session.isPlaying && away
            let back = rests.map { Date() >= $0 && (!away || !session.isPlaying) } ?? false
            PlayheadMark(accent: accent)
                .equatable()
                .frame(width: PlayheadMark.width, height: layout.size.height)
                .offset(x: x - PlayheadMark.width / 2)
                .opacity(x >= -2 && x <= layout.size.width + 2 ? 1 : 0)
                .allowsHitTesting(false)
            .onChange(of: turnPage) { _, turn in
                guard turn else { return }
                let playheadContentX = CGFloat(beat * layout.pixelsPerBeat) + TimelineLayout.leadingPad
                scroll(max(0, playheadContentX - layout.size.width * 0.1))
            }
            .onChange(of: back) { _, back in
                if back { resume() }
            }
        }
    }
}

/// The playhead's line and head, drawn once and then only moved: as a Canvas
/// the size of the timeline it was that many pixels to fill at every frame.
private struct PlayheadMark: View, Equatable {
    let accent: Color
    static let width: CGFloat = 14

    var body: some View {
        Canvas { context, size in
            let x = size.width / 2
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            context.stroke(line, with: .color(accent.opacity(0.9)), lineWidth: 1.2)
            var head = Path()
            head.move(to: CGPoint(x: x - 6, y: 0))
            head.addLine(to: CGPoint(x: x + 6, y: 0))
            head.addLine(to: CGPoint(x: x, y: 9))
            head.closeSubpath()
            context.fill(head, with: .color(accent))
        }
    }
}

// MARK: - Lane headers

/// Lane names and mute/solo, beside the timeline.
///
/// The rows take the height the column offers and ask for none: they are
/// laid out inside it, as high as the lanes are and scrolled as far, and what
/// does not fit is cut off (LaneRowsLayout). Rows that made the column taller
/// than what it had been given once sent the inspector's split view round in
/// circles over the window's minimum size until AppKit aborted - every time
/// a working directory opened.
///
/// They line up with the canvas lanes by construction: the column holds the
/// same ruler, transition and tempo heights at the top and the scroll bar's
/// height at the bottom, and the rows have the timeline's own heights.
/// The tempo strip's header: its name, and the master tempo - a lock that
/// holds the whole mix at one tempo, and the tempo it holds.
/// The tempo lane's header: the master tempo, its lock, and the fold.
/// Folded, one line - the tempo and whether it is locked; open, the lock
/// and the field to type the master tempo into.
struct MasterTempoHeader: View {
    let session: MixSession
    @Binding var folded: Bool

    var body: some View {
        let document = session.outline
        let locked = document.masterLocked
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Button {
                    folded.toggle()
                } label: {
                    Image(systemName: folded ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 12)
                    Text("Tempo")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(folded ? "Show the tempo lane" : "Fold the tempo lane to a strip")
                if folded {
                    Spacer(minLength: 4)
                    if locked {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                            .help("Master tempo locked")
                    }
                    Text(String(format: "%.2f", document.masterBPM ?? document.projectBPM))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(locked ? .primary : .secondary)
                        .padding(.trailing, 10)
                }
            }
            if !folded {
                Toggle(isOn: Binding(get: { locked }, set: { on in
                    let here = session.tempo.bpm(atBeat: max(0, session.playheadBeat()))
                    session.perform { $0.setMasterLocked(on, fallbackBPM: here) }
                })) {
                    Label("Master", systemImage: locked ? "lock.fill" : "lock.open")
                }
                .toggleStyle(.button)
                .help(locked
                      ? "Master tempo locked: the whole mix plays at this tempo. Click to unlock - every tempo point goes back to its own tempo."
                      : "Lock the whole mix to the master tempo. The tempo points keep their own tempo and get it back when unlocked.")
                BPMField(value: document.masterBPM ?? document.projectBPM, fractionDigits: 2, width: 70) { value in
                    session.perform { $0.setMasterBPM(value) }
                }
                .help(locked ? "The master tempo, heard at once" : "The master tempo, heard once it is locked")
            }
        }
    }
}

struct LaneHeaders: View {
    let session: MixSession
    /// The lanes top to bottom, as the timeline beside it draws them.
    let order: [Int]
    /// Their heights, and how far they are scrolled up.
    let heights: [CGFloat]
    let scrollY: CGFloat
    @Binding var tempoFolded: Bool

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: TimelineLayout.rulerHeight)
            Text("Transitions")
                .font(.callout.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
                .frame(height: TimelineLayout.transitionHeight)
                .overlay(alignment: .top) { Divider() }
            MasterTempoHeader(session: session, folded: $tempoFolded)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
                .frame(height: tempoFolded ? TimelineLayout.tempoFoldedHeight : TimelineLayout.tempoOpenHeight)
                .overlay(alignment: .top) { Divider() }
            // In the rows' order, keyed by lane: a header moves with its
            // lane rather than being renamed.
            LaneRowsLayout(heights: heights + [TimelineLayout.addLaneHeight], scrollY: scrollY) {
                ForEach(order, id: \.self) { lane in
                    laneHeader(lane)
                        .overlay(alignment: .bottom) {
                            LaneResizeHandle(session: session, lane: lane, all: order)
                                .padding(.leading, LaneColorButton.width)
                        }
                }
                addLaneRow
            }
            .clipped()
            // Cut off is not enough: a header scrolled out of sight would
            // still take the clicks meant for what is there now.
            .contentShape(Rectangle())
            // The scroll bar and its divider, under the timeline.
            Color.clear.frame(height: TimelineScrollbar.height + 1)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    /// Under the last lane: another lane, up to six, or one fewer. Both
    /// work at the bottom - added under the others, removed from under them
    /// - so the lanes above never change their number. It scrolls with the
    /// lanes (TimelineLayout.addLaneHeight).
    private var addLaneRow: some View {
        let count = session.outline.lanes.count
        let full = count >= Clip.maxLanes
        let bottom = order.last
        let removable = bottom.map { session.outline.canRemoveLane($0) } ?? false
        return HStack(spacing: 14) {
            Button {
                session.addLane()
            } label: {
                Label("Lane", systemImage: "plus")
            }
            .disabled(full)
            .help(full ? "A mix has at most \(Clip.maxLanes) lanes"
                       : "Add a lane under the others (up to \(Clip.maxLanes))")
            Button {
                if let bottom { session.removeLane(bottom) }
            } label: {
                Label("Lane", systemImage: "minus")
            }
            .disabled(!removable)
            .help(removeHelp(bottom: bottom, count: count))
            Spacer()
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .font(.callout)
        .padding(.leading, 12)
        .frame(height: TimelineLayout.addLaneHeight)
        .overlay(alignment: .top) { Divider() }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func removeHelp(bottom: Int?, count: Int) -> String {
        guard let bottom else { return "" }
        if count <= Clip.defaultLanes { return "A mix keeps at least \(Clip.defaultLanes) lanes" }
        if session.outline.clips.contains(where: { $0.lane == bottom }) {
            return "Lane \(LaneStyle.number(bottom)) still holds clips - move or delete them to remove it"
        }
        return "Remove the bottom lane, Lane \(LaneStyle.number(bottom))"
    }

    /// One lane's header: its colour down the whole edge, its name and
    /// switches, its knobs, and in an expanded lane its stems' names, at
    /// their rows.
    @ViewBuilder
    private func laneHeader(_ lane: Int) -> some View {
        let state = session.outline.lanes[lane]
        let expanded = session.expandedLanes.contains(lane)
        LaneRowLayout(expanded: expanded) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 3) {
                        Text("Lane \(LaneStyle.number(lane))")
                            .font(.callout.weight(.semibold))
                        // The playhead is the engine's frame counter, which
                        // nothing observes, so the mark polls it - and is
                        // handed a plain Bool, since a TimelineView's child
                        // only redraws when its inputs change.
                        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                            LanePlayMark(on: session.isPlaying && session.outline.soundingLanes(
                                atBeat: session.playheadBeat(), grids: session.grids, laneMask: session.laneMask
                            ).contains(lane), color: LaneStyle.color(lane, session.outline))
                        }
                    }
                    HStack(spacing: 4) {
                        LaneToggle(title: "M", on: state.muted, tint: .yellow) { session.toggleLaneMute(lane) }
                            .help("Mute lane \(LaneStyle.number(lane))")
                        LaneToggle(title: "S", on: state.solo, tint: .green) { session.toggleLaneSolo(lane) }
                            .help("Solo lane \(LaneStyle.number(lane))")
                    }
                }
                Spacer(minLength: 4)
                // Keyed by lane, like the rest of the header: in the live set
                // a lane's knobs move with its row.
                HStack(spacing: 2) {
                    ForEach(0..<LaneKnobMath.knobsPerLane, id: \.self) { knob in
                        LaneKnob(slot: LaneKnobMath.slot(lane: lane, knob: knob))
                    }
                }
                .padding(.trailing, 6)
            }
            .padding(.leading, LaneColorButton.width + 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Divider() }
            if expanded {
                ForEach(Stem.allCases, id: \.self) { stem in
                    // The stem's own mute and solo, for every clip on the
                    // lane; solo across the mix, as the lane's own is.
                    HStack(spacing: 3) {
                        Text(stem.name.capitalized)
                            .font(.caption2)
                            .foregroundStyle(session.outline.stemAudible(lane: lane, stem) ? .secondary : .tertiary)
                        Spacer(minLength: 4)
                        LaneToggle(title: "M", on: state.mutedStems.contains(stem), tint: .yellow, compact: true) {
                            session.toggleStemMute(lane, stem)
                        }
                        .help("Mute the \(stem.name) of every clip on lane \(LaneStyle.number(lane))")
                        LaneToggle(title: "S", on: state.soloStems.contains(stem), tint: .green, compact: true) {
                            session.toggleStemSolo(lane, stem)
                        }
                        .help("Solo the \(stem.name) of lane \(LaneStyle.number(lane)): while any stem is soloed, only soloed stems are heard, on every lane")
                    }
                    .padding(.leading, LaneColorButton.width + 18)
                    .padding(.trailing, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Divider().opacity(0.5) }
                }
            }
        }
        // The lane's colour runs down its whole edge, stem rows and all; a
        // click on it changes the colour. The arrow that shows the stems sits
        // on it, at the bottom of the lane's own row, above the stem rows.
        // The height read here is the header's own and only places the
        // arrow; no row is laid out from it.
        .overlay(alignment: .leading) {
            GeometryReader { geometry in
                let height = geometry.size.height
                let row = expanded ? CGFloat(LaneGeometry.rows(laneHeight: Double(height)).clip) : height
                ZStack(alignment: .topLeading) {
                    LaneColorButton(session: session, lane: lane)
                    LaneExpandButton(on: expanded, laneHex: session.outline.laneColor(lane)) {
                        session.setLaneExpanded(lane, !expanded)
                    }
                    .help(expanded ? "Fold the stems of lane \(LaneStyle.number(lane)) away"
                                   : "Show the stems of lane \(LaneStyle.number(lane))'s clips - drums, bass, vocals and the rest, each a row with its own level, mute and automation. Songs never separated are separated now.")
                    .offset(y: max(0, row - LaneExpandButton.height))
                }
            }
            .frame(width: LaneColorButton.width)
        }
    }
}

/// The lower edge of a lane's header: dragged, it makes the lane higher or
/// lower - with ⌥ all of them as high as this one -, and a double-click gives
/// it the height a new lane has.
struct LaneResizeHandle: View {
    let session: MixSession
    let lane: Int
    let all: [Int]
    @State private var base: Double?
    @State private var hovering = false

    var body: some View {
        let expanded = session.expandedLanes.contains(lane)
        Rectangle()
            .fill(Color.primary.opacity(base != nil ? 0.6 : hovering ? 0.35 : 0))
            .frame(height: 2)
            .frame(maxWidth: .infinity)
            .frame(height: 6, alignment: .bottom)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .pointerStyle(.rowResize)
            // In window coordinates: the edge moves with the height it sets.
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = base ?? LaneGeometry.height(own: session.laneHeight(lane), expanded: expanded)
                        if base == nil { base = start }
                        set(LaneGeometry.own(height: start + Double(value.translation.height), expanded: expanded))
                    }
                    .onEnded { _ in
                        base = nil
                        session.storeLaneHeights()
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                set(LaneGeometry.standardLane)
                session.storeLaneHeights()
            })
            .help("Drag to make lane \(LaneStyle.number(lane)) higher or lower, with ⌥ all lanes; double-click for the standard height")
            .accessibilityLabel("Height of lane \(LaneStyle.number(lane))")
    }

    private func set(_ height: Double) {
        session.setLaneHeight(height, lanes: NSEvent.modifierFlags.contains(.option) ? all : [lane])
    }
}

/// The lane headers top to bottom, at the timeline's heights and scrolled as
/// far, in whatever height the column offers.
struct LaneRowsLayout: Layout {
    let heights: [CGFloat]
    let scrollY: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY - scrollY
        for (index, subview) in subviews.enumerated() where index < heights.count {
            let height = heights[index]
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height
        }
    }
}

/// One lane header: the lane's own row, and in an expanded lane a row per
/// stem under it, as the timeline's rows (LaneGeometry.rows).
struct LaneRowLayout: Layout {
    let expanded: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard expanded, subviews.count > 1 else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            return
        }
        let rows = LaneGeometry.rows(laneHeight: Double(bounds.height))
        let clip = CGFloat(rows.clip), stem = CGFloat(rows.stem)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: clip))
        for (index, subview) in subviews.dropFirst().enumerated() {
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY + clip + CGFloat(index) * stem),
                          proposal: ProposedViewSize(width: bounds.width, height: stem))
        }
    }
}

/// Expands a lane into its stems' rows: an arrow on the lane's colour edge.
struct LaneExpandButton: View {
    let on: Bool
    /// The colour it sits on; the arrow is black or white, whichever reads
    /// better there.
    let laneHex: String
    let action: () -> Void

    /// What a click takes, the full width of the edge; the box drawn in it
    /// is smaller and stands clear of the row's lower end.
    static let height: CGFloat = 24
    private static let box: CGFloat = 15

    private var arrowColor: Color {
        let black = HexColor.contrastRatio(laneHex, "000000") ?? 1
        let white = HexColor.contrastRatio(laneHex, "FFFFFF") ?? 0
        return black >= white ? .black : .white
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: on ? "chevron.down" : "chevron.right")
                .font(.system(size: 9, weight: .bold))
                // Filled while the stems are open, the arrow in the lane's
                // colour then.
                .foregroundStyle(on ? LaneStyle.color(hex: laneHex) : arrowColor.opacity(0.8))
                .frame(width: Self.box, height: Self.box)
                .background(on ? arrowColor.opacity(0.85) : .clear, in: RoundedRectangle(cornerRadius: 4))
                .frame(width: LaneColorButton.width, height: Self.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Hide stems" : "Show stems")
    }
}

/// ▶ beside a lane's name while a clip on it is heard - which lane is
/// playing, wherever the live set's rows have moved it. Its room is kept
/// when it is off, so the name beside it never shifts.
struct LanePlayMark: View {
    let on: Bool
    let color: Color

    var body: some View {
        Image(systemName: "play.fill")
            .font(.caption2)
            .foregroundStyle(color)
            .opacity(on ? 1 : 0)
            .padding(.leading, 2)
            .accessibilityLabel(on ? "Playing" : "")
            .help(on ? "Playing" : "")
    }
}

/// The colour edge down a lane header, and the popover that changes it.
struct LaneColorButton: View {
    let session: MixSession
    let lane: Int
    /// Wide enough to carry the arrow that shows the stems (LaneExpandButton).
    static let width: CGFloat = 18
    static let shape = UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4)
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Self.shape
                .fill(LaneStyle.color(lane, session.outline))
                .frame(width: Self.width)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Lane \(LaneStyle.number(lane)) colour")
        .accessibilityLabel("Lane \(LaneStyle.number(lane)) colour")
        .popover(isPresented: $showing, arrowEdge: .trailing) {
            LaneColorPicker(session: session, lane: lane) { showing = false }
        }
    }
}

/// The palettes, as in FreeBus: one of them chosen above, its colours, the
/// ones used last, Automatic and any other colour from the system's panel;
/// below, which palette the lanes without a colour of their own take.
///
/// The colour well sends a value for every movement in the colour panel,
/// so it is treated like a drag: the first real change records the document
/// once, the rest do not - one undo step per visit to the popover.
///
/// A low contrast is reported, never corrected.
struct LaneColorPicker: View {
    let session: MixSession
    let lane: Int
    let close: () -> Void
    /// The palette shown, remembered on this Mac.
    @AppStorage("laneColorPalette") private var paletteID = LanePalettes.classic.id
    @AppStorage(LanePalettes.recentKey) private var recent = ""
    @State private var recorded = false
    @Environment(\.colorScheme) private var colorScheme

    static let swatch: CGFloat = 23
    static let gap: CGFloat = 5

    private var current: String { session.outline.laneColor(lane) }
    /// Whether the lane was given its colour, rather than taking it by its
    /// place.
    private var chosen: Bool { session.outline.lanes[lane].color != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Lane \(LaneStyle.number(lane)) Colour").font(.headline)
            paletteTabs
            swatches(LanePalettes.palette(paletteID).colors)
            let recent = LanePalettes.recent(recent)
            if !recent.isEmpty {
                Text("Recent").font(.caption2).foregroundStyle(.secondary)
                swatches(recent)
            }
            HStack(spacing: 8) {
                Button("Automatic") { choose(nil) }
                    .disabled(!chosen)
                    .help("The colour the palette below has for this lane")
                Spacer()
                ColorPicker("Other", selection: well, supportsOpacity: false)
                    .help("Any colour, from the system's colour panel")
            }
            .controlSize(.small)
            if let ratio = contrast, ratio < 3 {
                Text("Hard to see on the timeline: contrast \(String(format: "%.1f", ratio)):1, 3:1 is the minimum.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(spacing: 6) {
                Text("Automatic colours").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Picker("Automatic colours", selection: Binding(
                    get: { LanePalettes.palette(session.outline.lanePalette).id },
                    set: { id in session.perform { $0.setLanePalette(id) } })) {
                    ForEach(LanePalettes.all) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .help("The palette the lanes of this mix take their colours from when they were given none. Saved with the mix.")
            }
        }
        .padding(12)
        .frame(width: CGFloat(LanePalette.columns) * Self.swatch + CGFloat(LanePalette.columns - 1) * Self.gap + 24)
        // A colour from the panel is remembered once it is settled on.
        .onDisappear {
            if recorded { recent = LanePalettes.remembering(current, in: recent) }
            recorded = false
        }
    }

    /// Which palette: a row of four and one of three.
    private var paletteTabs: some View {
        VStack(spacing: 4) {
            ForEach([0, 4], id: \.self) { start in
                HStack(spacing: 4) {
                    ForEach(LanePalettes.all.dropFirst(start).prefix(4)) { palette in
                        let on = LanePalettes.palette(paletteID).id == palette.id
                        Button { paletteID = palette.id } label: {
                            Text(palette.name)
                                .font(.caption)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(on ? 0.3 : 0.08), in: RoundedRectangle(cornerRadius: 4))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func swatches(_ colors: [String]) -> some View {
        let columns = Array(repeating: GridItem(.fixed(Self.swatch), spacing: Self.gap), count: LanePalette.columns)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: Self.gap) {
            ForEach(colors.indices, id: \.self) { index in
                let hex = colors[index]
                Button { choose(hex) } label: {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(LaneStyle.color(hex: hex))
                        .frame(width: Self.swatch, height: Self.swatch)
                        .overlay(RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.primary.opacity(hex == current ? 1 : 0.15), lineWidth: hex == current ? 2 : 0.5))
                }
                .buttonStyle(.plain)
                .help("#\(hex)")
                .accessibilityLabel("Colour \(hex)")
            }
        }
    }

    /// The colour well, recording the document once per popover visit.
    private var well: Binding<Color> {
        Binding(get: { LaneStyle.color(lane, session.outline) }) { color in
            guard let hex = HexColor.normalized(AppAccent.hex(color)), hex != current else { return }
            if !recorded {
                session.beginGesture()
                recorded = true
            }
            session.perform(undoable: false, quiet: true) { $0.setLaneColor(lane, hex) }
        }
    }

    private func choose(_ hex: String?) {
        // A click after dragging the well is a step of its own.
        recorded = false
        session.perform { $0.setLaneColor(lane, hex) }
        if let hex { recent = LanePalettes.remembering(hex, in: recent) }
        close()
    }

    /// The lane colour against the timeline's background, as the current
    /// appearance draws it. `colorScheme` is read so a switch of appearance
    /// works it out again.
    private var contrast: Double? {
        _ = colorScheme
        var background: String?
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            if let color = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) {
                let value = { (component: CGFloat) in Int((component * 255).rounded()) }
                background = String(format: "%02X%02X%02X", value(color.redComponent), value(color.greenComponent),
                                    value(color.blueComponent))
            }
        }
        return background.flatMap { HexColor.contrastRatio(current, $0) }
    }
}

struct LaneToggle: View {
    let title: String
    let on: Bool
    let tint: Color
    /// Smaller in a stem row, which can be as low as 18 points.
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 9 : 10, weight: .bold))
                .frame(width: compact ? 18 : 22, height: compact ? 14 : 17)
                .foregroundStyle(on ? Color.black : Color.secondary)
                .background(RoundedRectangle(cornerRadius: 4).fill(on ? tint : Color.secondary.opacity(0.15)))
        }
        .buttonStyle(.plain)
    }
}

/// Lies behind the canvas, exactly as large, and draws nothing: it turns a
/// click's place in the window into a point on the canvas.
private struct CanvasSpace: NSViewRepresentable {
    let wheel: TimelinePanel.WheelState
    let look: (CGPoint) -> Void

    final class Space: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Space { Space() }

    func updateNSView(_ view: Space, context: Context) {
        wheel.canvas = view
        wheel.look = look
    }
}
