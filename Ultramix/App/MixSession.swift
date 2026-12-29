//
//  MixSession.swift
//  Ultramix
//
//  The mix being edited: the document, its undo history, its file, and the
//  engine playing it.
//
//  Every change goes through `perform`, which works on a copy and commits the
//  whole change or none of it. On commit the old document goes on the undo
//  stack and a new render plan goes to the engine, so the next buffer already
//  plays the edit - editing while the mix runs needs nothing special.
//
//  A drag is one undo step: `beginGesture` records the document once, then the
//  pointer moves it with `perform(undoable: false)`.
//

import Foundation
import Observation
import AppKit

/// A request to open the beatgrid editor for a track.
struct BeatgridRequest: Identifiable {
    let id: UUID
    /// Opens the editor with the BPM correction panel already showing.
    var correctBPM = false
}

@Observable
final class MixSession {
    let library: Library
    let engine = PlaybackEngine()
    let preview = PreviewPlayer()
    /// A track asked to be auditioned whose audio is still being decoded.
    fileprivate(set) var pendingAudition: UUID?
    /// Auditioning, or about to: what keeps the library's arrow keys
    /// auditioning while the next track is decoded.
    var isAuditioning: Bool { preview.isPlaying || pendingAudition != nil }

    // View state that more than one view reaches for.
    /// Which editing tool the timeline is in. Here rather than in the view
    /// because adding a track has to bring it back to Clips.
    var tool: TimelineTool = .clips
    /// The transition ⇧⌘X and the Crossfade buttons apply: the one chosen
    /// last, remembered on this Mac.
    var transitionStyle: TransitionStyle = TransitionStyle(
        rawValue: UserDefaults.standard.string(forKey: "transitionStyle") ?? "") ?? .crossfade {
        didSet { UserDefaults.standard.set(transitionStyle.rawValue, forKey: "transitionStyle") }
    }
    /// The beatmix the toolbar's Beatmix button adds with: the one chosen
    /// last, remembered on this Mac.
    var beatmixLength: BeatmixLength = BeatmixLength.current {
        didSet { BeatmixLength.current = beatmixLength }
    }

    /// What Return and a double-click in the library do; see LibraryAddMode.
    var libraryAddMode: LibraryAddMode = LibraryAddMode.current {
        didSet { LibraryAddMode.current = libraryAddMode }
    }
    /// The beatmix last chosen at the library's insert button: what comes
    /// back after a cut or the plain add, which have none.
    var insertLength: BeatmixLength = LibraryAddMode.current.length.flatMap { $0 == .noTransition ? nil : $0 } ?? .beats16
    /// What a dragged clip snaps to, or whether it moves at all:
    /// remembered on this Mac.
    var moveMode: MoveMode = MoveMode.current {
        didSet { MoveMode.current = moveMode }
    }
    var showBounce = false
    /// The track open in the beatgrid pane. A new request always shows the
    /// pane, even when it was hidden: asking for a beatgrid is asking to see it.
    var beatgridRequest: BeatgridRequest? {
        didSet { if beatgridRequest != nil { beatgridHidden = false } }
    }
    /// The pane folded down to a bar: still open on its track, with its
    /// mark and zoom, but out of the way of the timeline. E or a click on
    /// the bar brings it back.
    var beatgridHidden = false

    /// The track Edit Beatgrid (inspector, ⌘E) means: the selected clips'
    /// track, or the one selected in the library, whichever was picked last.
    /// The editor works on the library's track, never on a clip, so a track
    /// not yet in the mix is as editable as one that is.
    var beatgridTarget: UUID? {
        let tracks = Set(outline.clips.filter { selection.contains($0.id) }.map(\.trackID))
        let fromClips = tracks.count == 1 ? tracks.first : nil
        let fromLibrary = library.selection.count == 1 ? library.selection.first : nil
        return lastPick == .library ? fromLibrary ?? fromClips : fromClips ?? fromLibrary
    }

    /// Edit Beatgrid (inspector, ⌘E): opens the target, or - when the pane
    /// already shows it - folds it away and back, as E does.
    func beatgridButton() {
        guard let target = beatgridTarget else { return }
        if beatgridRequest?.id == target {
            toggleBeatgrid()
        } else {
            beatgridRequest = BeatgridRequest(id: target)
        }
    }

    /// E: folds the beatgrid pane away, or brings it back; nothing while no
    /// track is open in it. A preview playing in the pane stops as it folds.
    func toggleBeatgrid() {
        guard beatgridRequest != nil else { return }
        if !beatgridHidden { preview.stop() }
        beatgridHidden.toggle()
    }
    /// When the output last clipped; the meter's overload lamp holds on it.
    @ObservationIgnored var lastOverload = Date.distantPast

    private(set) var document = MixDocument() {
        // Every change reaches the rows at once, whichever way it came: an
        // edit, undo, or a clip let go of.
        didSet {
            // Equal values reach nobody: a dragged point changes neither.
            outline = document.outline
            usedTracks = Set(document.clips.map(\.trackID))
            if isLive { liveOrder = LiveSet.compacted(liveOrder, before: oldValue, after: document) }
            if document.lanes.count != oldValue.lanes.count { fitLaneOrder() }
            if let mark = selectedMark, !document.hasMark(mark) { selectedMark = nil }
        }
    }
    /// The mix without the course of its curves (MixDocument.outline). What
    /// shows no curve reads this one, not `document`: a view that reads
    /// `document` is worked out again on every step of a dragged point, and
    /// the library, the inspector and the menus together cost more than the
    /// step itself.
    private(set) var outline = MixDocument()
    /// The songs in the mix. Stored for the same reason: the library's whole
    /// list hangs on it.
    private(set) var usedTracks: Set<UUID> = []
    private(set) var fileURL: URL?
    private(set) var isDirty = false
    var selection: Set<UUID> = [] {
        didSet {
            if !selection.isEmpty {
                lastPick = .clips
                selectedMark = nil
            }
            // A stem row belongs to the clip it was picked on.
            if selection != oldValue { selectedPart = nil }
        }
    }
    /// The stem row the selected clip was picked on, in an expanded lane:
    /// the inspector's gain and mute then work on that stem. Nil for the clip
    /// itself. Set after `selection`, which clears it.
    var selectedPart: Stem?
    /// The lanes shown with a row per stem under each clip. View state, as
    /// the tool is: not in the mix, not an undo step.
    private(set) var expandedLanes: Set<Int> = []

    /// Expands or folds a lane. Expanding loads the stems' waveforms of the
    /// songs on it that are separated; the others are separated only when
    /// asked to, clip by clip (TimelinePanel), never by expanding.
    func setLaneExpanded(_ lane: Int, _ expanded: Bool) {
        if expanded { expandedLanes.insert(lane) } else { expandedLanes.remove(lane) }
        if !expanded, let id = selection.first, document.clips.first(where: { $0.id == id })?.lane == lane {
            selectedPart = nil
        }
        prepareExpandedStems()
    }

    /// How high each lane's own row is, where that was set (LaneGeometry).
    /// View state too, kept on this Mac - the live set's apart from the mix's.
    private(set) var laneHeights: [Int: Double] = [:]
    private var laneHeightsKey: String { isLive ? "laneHeights.live" : "laneHeights" }

    func laneHeight(_ lane: Int) -> Double { LaneGeometry.held(laneHeights[lane] ?? LaneGeometry.standardLane) }

    /// Sets the height of these lanes' own rows. A drag stores it only when
    /// it ends (`storeLaneHeights`).
    func setLaneHeight(_ height: Double, lanes: [Int]) {
        for lane in lanes where laneHeights[lane] != height { laneHeights[lane] = height }
    }

    func storeLaneHeights() {
        let stored = Dictionary(uniqueKeysWithValues: laneHeights.map { (String($0), $1) })
        UserDefaults.standard.set(stored, forKey: laneHeightsKey)
    }

    private func readLaneHeights() {
        let stored = UserDefaults.standard.dictionary(forKey: laneHeightsKey) as? [String: Double] ?? [:]
        for (lane, height) in stored {
            if let lane = Int(lane), (0..<Clip.maxLanes).contains(lane) { laneHeights[lane] = LaneGeometry.held(height) }
        }
    }

    /// A clip the timeline is asked to go to (the song list); a new one every
    /// time, so the same clip can be asked for twice.
    struct Reveal: Equatable {
        let clip: UUID
        private let stamp = UUID()
        init(clip: UUID) { self.clip = clip }
    }
    var reveal: Reveal?

    /// The stems' waveforms of the separated songs on the expanded lanes.
    private func prepareExpandedStems() {
        let tracks = document.clips.filter { expandedLanes.contains($0.lane) }.map(\.trackID)
        guard !tracks.isEmpty else { return }
        library.prepareStemWaveforms(tracks)
    }
    /// The transition bar picked in the strip under the ruler. Picking one
    /// lets go of the clips, so Delete and ⇧⌘X mean the bar.
    var selectedMark: MarkRef?
    /// Which was picked last, clips on the timeline or a row in the library:
    /// Edit Beatgrid opens that one's track.
    enum PickSource { case clips, library }
    var lastPick: PickSource = .clips
    /// A message for the user - an edit that was refused, a file that would
    /// not open. Shown once and cleared by the view.
    var message: String?

    /// The live set (see LiveSet): its own session in its own tab, at most
    /// three clips, never saved.
    let isLive: Bool
    /// Grows by the beats the live set moved back by each time it let go of
    /// what had played, so the timeline can scroll with it and the picture
    /// stays still.
    private(set) var liveShift = 0
    @ObservationIgnored private var liveTimer: Timer?
    /// The Rec button (see KnobRecorder): the mix only, never the live set.
    @ObservationIgnored private var recorder: KnobRecorder?
    var isRecording = false {
        didSet { recorder?.armed = isRecording }
    }
    /// The other tab's session - the live set for the mix, the mix for the
    /// live set. There is one output: the two must not play over each other.
    @ObservationIgnored weak var partner: MixSession?
    /// Auto: whenever nothing waits in the playing set, the next track of
    /// the library's visible order goes in with a Beatmix 4. Off at every
    /// launch.
    var autoOn = false
    /// The track that went into the set last, by any means; Auto takes the
    /// one after it. One id, not a history.
    private(set) var lastAdded: UUID?

    private(set) var canUndo = false
    private(set) var canRedo = false
    @ObservationIgnored private var history = UndoHistory<MixDocument>()

    /// The plan the engine is playing, for the curves the timeline draws.
    /// A new one with every change; its tempo and its warnings are beside it,
    /// so that who needs only those hears only of those.
    private(set) var plan: RenderPlan?
    /// The tempo the engine is playing.
    private(set) var tempo = MixDocument().tempoMap { _ in nil }
    /// Clips whose tempo leaves the stretcher's range somewhere.
    private(set) var outOfRange: Set<UUID> = []

    /// The mixes in the working directory's Mixes folder, newest first, for
    /// File › Open Mix.
    private(set) var mixFiles: [URL] = []
    @ObservationIgnored private var activeObserver: NSObjectProtocol?
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    /// The loudness target from Settings, as the plan was last built with it.
    @ObservationIgnored private var loudnessTarget = LoudnessTarget.current()

    /// - Parameter live: a live set rather than a mix. Its owner wires the
    ///   library's track changes to both sessions (see AppModel).
    init(library: Library, live: Bool = false) {
        self.library = library
        isLive = live
        readLaneHeights()
        rebuild()
        if live {
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pruneLive()
                    self?.autoTick()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            liveTimer = timer
        }
        if let failure = engine.failure { message = failure }
        if !live { recorder = KnobRecorder(session: self) }
        refreshMixFiles()
        // A mix copied into the folder in Finder shows up once Ultramix is in
        // front again; the folder is not watched while nobody can open a menu.
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMixFiles() }
        }
        // Any default changing posts this, so the plan is rebuilt only
        // when the target itself changed.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let target = LoudnessTarget.current()
                guard target != self.loudnessTarget else { return }
                self.loudnessTarget = target
                self.rebuild()
            }
        }
    }

    var grids: GridLookup {
        let library = library
        return { library.grid(for: $0) }
    }

    // MARK: - Editing

    var title: String {
        isLive ? "Live Set" : fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled Mix"
    }

    var endBeat: Double { outline.endBeat(grids) }

    /// - Parameter quiet: a refused change says nothing. A drag that runs
    ///   into a neighbouring clip simply stops there; a message box on every
    ///   mouse movement would be worse than useless.
    func perform(undoable: Bool = true, quiet: Bool = false, _ change: (inout MixDocument) throws -> Void) {
        var copy = document
        do {
            try change(&copy)
        } catch {
            if !quiet { message = error.localizedDescription }
            return
        }
        guard copy != document else { return }
        if isLive, let refusal = LiveSet.refusal(before: document.clips.count, after: copy.clips.count) {
            if !quiet { message = refusal }
            return
        }
        if isLive {
            // What has played keeps its tempo (see LiveSet.protectPast). An
            // edit that still moves the clock while the set plays - a tempo
            // point dragged behind the playhead - is refused rather than
            // heard as a jump.
            let playhead = playheadBeat()
            copy = LiveSet.protectPast(copy, old: document, playhead: playhead)
            if isPlaying, LiveSet.clockMoved(copy, old: document, playhead: playhead, grids: grids) {
                if !quiet { message = "That would change the tempo of what has already played. Stop the set to change it." }
                return
            }
            let known = Set(document.clips.map(\.id))
            if let newest = copy.clips.last(where: { !known.contains($0.id) }) { lastAdded = newest.trackID }
        }
        if undoable { history.record(document) }
        document = copy
        isDirty = true
        selection = selection.filter { id in document.clips.contains { $0.id == id } }
        refreshUndo()
        rebuild()
    }

    /// Records the document once, before a drag starts changing it.
    func beginGesture() {
        history.record(document)
        refreshUndo()
    }

    func undo() {
        guard let previous = history.undo(from: document) else { return }
        document = previous
        isDirty = true
        refreshUndo()
        rebuild()
    }

    func redo() {
        guard let next = history.redo(from: document) else { return }
        document = next
        isDirty = true
        refreshUndo()
        rebuild()
    }

    private func refreshUndo() {
        canUndo = history.canUndo
        canRedo = history.canRedo
    }

    // MARK: - Clips

    /// A song dropped on a lane before it was in the library: where it
    /// goes once its analysis has found a beatgrid. Nothing is drawn in the
    /// meantime - the clip cannot be sized without the grid.
    struct Placement {
        let lane: Int?
        let startBeat: Double
    }

    /// Songs being imported and analysed for a place on the timeline.
    private(set) var awaitingPlacement: [UUID: Placement] = [:]

    /// Imports a song file and puts it where it was dropped once it is
    /// analysed - at once if it is in the library already and analysed.
    /// False when the file is not a song that can be imported.
    @discardableResult
    func addFile(_ url: URL, lane: Int?, startBeat: Double) -> Bool {
        guard let id = library.importResolving([url]).first ?? nil else { return false }
        awaitingPlacement[id] = Placement(lane: lane, startBeat: startBeat)
        placeAwaited(id)
        return true
    }

    /// Called whenever a track changes: a song waiting for its analysis is
    /// placed when the analysis is done, and given up when it failed.
    func placeAwaited(_ trackID: UUID) {
        guard let placement = awaitingPlacement[trackID] else { return }
        guard let track = library.track(trackID) else {
            awaitingPlacement[trackID] = nil
            return
        }
        switch track.state {
        case .pending, .running:
            return
        case .failed:
            awaitingPlacement[trackID] = nil
            message = "“\(track.displayName)” could not be read, so it was not put into the mix."
        case .done:
            awaitingPlacement[trackID] = nil
            addTrack(trackID, lane: placement.lane, startBeat: placement.startBeat)
        }
    }

    func addTrack(_ trackID: UUID, lane: Int? = nil, startBeat: Double? = nil) {
        guard let grid = library.grid(for: trackID) else {
            message = "That track has no beatgrid yet - wait for its analysis to finish."
            return
        }
        var added: UUID?
        perform { document in
            added = try document.addClip(trackID: trackID, grid: grid, lane: lane, startBeat: startBeat, grids: grids)
        }
        if let added {
            selection = [added]
            tool = .clips
        }
    }

    /// Adds tracks one after another at the end of the mix, each with a
    /// beatmix of `beatmix` into it (see Beatmix.swift). One undo step for
    /// all of them; if one cannot be placed, none is. The length is remembered
    /// - loops made in the beatgrid editor are added with it - unless
    /// `remember` is false.
    func addTracks(_ trackIDs: [UUID], beatmix: BeatmixLength, remember: Bool = true) {
        guard !trackIDs.isEmpty else { return }
        if remember { beatmixLength = beatmix }
        guard trackIDs.allSatisfy({ library.grid(for: $0) != nil }) else {
            message = trackIDs.count == 1
                ? "That track has no beatgrid yet - wait for its analysis to finish."
                : "Not every one of these tracks has a beatgrid yet - wait for their analysis to finish."
            return
        }
        let library = library
        let step = isLive && beatmix == .noTransition
        var added: [UUID] = []
        perform { document in
            added = []
            for id in trackIDs {
                guard let grid = library.grid(for: id) else { continue }
                added.append(try document.addClip(trackID: id, grid: grid, beatmix: beatmix, grids: grids,
                                                  stepTempo: step))
            }
        }
        if !added.isEmpty, document.clips.contains(where: { $0.id == added[0] }) {
            selection = Set(added)
            tool = .clips
        }
    }

    /// Puts one track into the mix at the playhead with a beatmix of
    /// `beatmix` from the record playing there (see `insertClip`). One undo
    /// step. The toolbar's length is left as it is - that button still adds
    /// at the end.
    func insertTrack(_ trackID: UUID, beatmix: BeatmixLength) {
        guard let grid = library.grid(for: trackID) else {
            message = "That track has no beatgrid yet - wait for its analysis to finish."
            return
        }
        let playhead = playheadBeat()
        // In a live set nothing playing at the playhead is ordinary, and
        // the track is simply the next in the queue: the same beatmix at
        // the end of the set. A mix keeps the refusal.
        if isLive, !document.clips.isEmpty, document.playing(atBeat: playhead, grids: grids) == nil {
            addTracks([trackID], beatmix: beatmix, remember: false)
            return
        }
        var added: UUID?
        perform { document in
            added = try document.insertClip(trackID: trackID, grid: grid, beatmix: beatmix,
                                            atBeat: playhead, grids: grids)
        }
        if let added, document.clips.contains(where: { $0.id == added }) {
            selection = [added]
            tool = .clips
        }
    }

    /// A track's cue points, for the model - `CueLookup`.
    var cues: CueLookup { { [library] in library.cuePoints(for: $0) } }

    /// Puts one track into the mix at the next cue point of the record
    /// playing. One undo step, and the toolbar's length is left as it is,
    /// as At Playhead leaves it.
    func insertTrackAtCue(_ trackID: UUID, beatmix: BeatmixLength) {
        guard let grid = library.grid(for: trackID) else {
            message = "That track has no beatgrid yet - wait for its analysis to finish."
            return
        }
        let playhead = playheadBeat()
        let cues = cues
        var added: UUID?
        perform { document in
            added = try document.insertClip(trackID: trackID, grid: grid, beatmix: beatmix,
                                            atCueAfter: playhead, cues: cues, grids: grids)
        }
        if let added, document.clips.contains(where: { $0.id == added }) {
            selection = [added]
            tool = .clips
        }
    }

    /// Puts one track into the mix after the clip selected in the timeline
    /// (see `insertClip(afterClip:)`). One undo step.
    func insertTrackAfterSelection(_ trackID: UUID, beatmix: BeatmixLength) {
        if let refusal = refusal(adding: [trackID], mode: .after(beatmix)) {
            message = refusal
            return
        }
        guard let grid = library.grid(for: trackID) else { return }
        // The first track of a mix goes in as it always does.
        guard let clip = selection.first, !document.clips.isEmpty else {
            addTrack(trackID)
            return
        }
        var added: UUID?
        perform { document in
            added = try document.insertClip(trackID: trackID, grid: grid, beatmix: beatmix, afterClip: clip, grids: grids)
        }
        if let added, document.clips.contains(where: { $0.id == added }) {
            selection = [added]
            tool = .clips
        }
    }

    /// Why these tracks cannot go in the way `mode` says, as far as that can
    /// be said before trying; nil when nothing speaks against it.
    func refusal(adding trackIDs: [UUID], mode: LibraryAddMode) -> String? {
        guard trackIDs.allSatisfy({ library.grid(for: $0) != nil }) else {
            return trackIDs.count == 1
                ? "That track has no beatgrid yet - wait for its analysis to finish."
                : "Not every one of these tracks has a beatgrid yet - wait for their analysis to finish."
        }
        switch mode.position {
        case .plain, .end: return nil
        case .playhead, .cue, .after:
            if trackIDs.count > 1 { return "\(mode.position.title) adds one track at a time." }
            if mode.position == .after, !document.clips.isEmpty, selection.count != 1 {
                return "Select the one clip in the timeline that the track goes after."
            }
            return nil
        }
    }

    // MARK: - Loops

    /// Puts the region marked in the beatgrid editor into the mix as a
    /// looping clip: at the end of the mix with `beatmix`, or at the
    /// playhead when `atPlayhead` says so. The
    /// loop is the same kind of clip a dragged-out loop is; only the way it
    /// is placed is new.
    func addLoop(_ trackID: UUID, region: LoopRegion, repeats: Int, beatmix: BeatmixLength,
                 atPlayhead: Bool = false) {
        guard let grid = library.grid(for: trackID) else {
            message = "That track has no beatgrid yet - wait for its analysis to finish."
            return
        }
        guard let draft = ClipDraft.loop(region: region, grid: grid, repeats: repeats) else {
            message = "The marked stretch is too short to loop - mark at least a beat of the song."
            return
        }
        let playhead = playheadBeat()
        var added: UUID?
        perform { document in
            if atPlayhead {
                added = try document.insertClip(trackID: trackID, grid: grid, beatmix: beatmix,
                                                atBeat: playhead, grids: grids, draft: draft)
            } else {
                added = try document.addClip(trackID: trackID, grid: grid, beatmix: beatmix, grids: grids,
                                             stepTempo: isLive && beatmix == .noTransition, draft: draft)
            }
        }
        if let added, document.clips.contains(where: { $0.id == added }) {
            selection = [added]
            tool = .clips
        }
    }

    /// Adds library tracks the way `mode` says - Return and double-click.
    /// A beatmix at the end leaves the toolbar's length as it is.
    func add(_ trackIDs: [UUID], mode: LibraryAddMode) {
        switch mode {
        case .plain:
            trackIDs.forEach { addTrack($0) }
        case .end(let length):
            addTracks(trackIDs, beatmix: length, remember: false)
        case .playhead(let length):
            guard trackIDs.count == 1, let id = trackIDs.first else {
                if trackIDs.count > 1 { message = "At Playhead adds one track at a time." }
                return
            }
            insertTrack(id, beatmix: length)
        case .cue(let length):
            guard trackIDs.count == 1, let id = trackIDs.first else {
                if trackIDs.count > 1 { message = "At Cue adds one track at a time." }
                return
            }
            insertTrackAtCue(id, beatmix: length)
        case .after(let length):
            if let refusal = refusal(adding: trackIDs, mode: mode) {
                message = refusal
            } else if let id = trackIDs.first {
                insertTrackAfterSelection(id, beatmix: length)
            }
        }
    }

    func deleteSelection() {
        let ids = selection
        guard !ids.isEmpty else { return }
        let grids = grids
        perform { $0.removeClips(ids, grids: grids) }
        selection = []
    }

    func splitSelection(atBeat beat: Double) {
        let ids = selection
        perform { document in
            for id in ids {
                guard let clip = document.clips.first(where: { $0.id == id }),
                      let shape = document.geometry(clip, grids), shape.contains(beat) else { continue }
                try document.splitClip(id, at: beat, grids: grids)
            }
        }
    }

    func duplicateSelection() {
        let ids = selection
        var copies: Set<UUID> = []
        perform { document in
            for id in ids { copies.insert(try document.duplicateClip(id, grids: grids)) }
        }
        if !copies.isEmpty { selection = copies }
    }

    func toggleLoopSelection() {
        let ids = selection
        perform { document in
            for id in ids {
                let looping = document.clips.first { $0.id == id }?.looping ?? false
                document.setLooping(id, !looping)
            }
        }
    }

    /// M: mutes the selected clips - or, with one clip picked on a stem row
    /// (`selectedPart`), only that stem; the clip's own row is the sum.
    func toggleMuteSelection() {
        let ids = selection
        if ids.count == 1, let id = ids.first, let part = selectedPart {
            perform { document in
                let muted = document.clips.first { $0.id == id }?.parts[part].muted ?? false
                document.setPartMuted(id, part, !muted)
            }
            return
        }
        perform { document in
            for id in ids {
                let muted = document.clips.first { $0.id == id }?.muted ?? false
                document.setMuted(id, !muted)
            }
        }
    }

    /// Moves the selected clips by whole beats; one undo step per call. A
    /// nudge that cannot happen does nothing - no alert, and no alert sound
    /// either (see SilentResponder).
    func nudgeSelection(byBeats beats: Int) {
        let ids = selection
        guard !ids.isEmpty else { return }
        let grids = grids
        perform(quiet: true) { try $0.nudgeClips(ids, byBeats: beats, grids: grids) }
    }

    /// The same for the picked transition bar: its style is written again
    /// where it lands, as when it is dragged. Never to before the mix, and
    /// not off the overlap it leads across.
    func nudgeSelectedMark(byBeats beats: Int) {
        let grids = grids
        guard let ref = selectedMark, let mark = document.placedMarks(grids).first(where: { $0.ref == ref }) else { return }
        let start = mark.start + Double(beats)
        guard start >= 0 else { return }
        var moved: MarkRef?
        perform(quiet: true) {
            moved = try $0.moveMark(ref, from: start, to: mark.end + Double(beats), grids: grids)
        }
        if let moved { selectedMark = moved }
    }

    /// Deletes the automation selected on the timeline; one undo step.
    func deleteAutomation(_ selection: AutomationSelection) {
        perform { $0.deleteAutomation(selection) }
    }

    /// Deletes the automation drawn on the selected clips and keeps the
    /// clips, and their selection; one undo step.
    func deleteSelectionAutomation() {
        let ids = selection
        guard !ids.isEmpty else { return }
        perform { try $0.removeAutomation(onClips: ids) }
    }

    /// The lanes on which a clip is one thing, its stems included.
    private var foldedLanes: Set<Int> { Set(outline.lanes.indices).subtracting(expandedLanes) }

    /// Deletes one kind of automation from the selected clips, or from the
    /// stem row picked on the one selected; one undo step.
    func deleteSelectionAutomation(_ kind: AutomationKind) {
        let (ids, part, folded) = (selection, selectedPart, foldedLanes)
        guard !ids.isEmpty else { return }
        perform { try $0.removeAutomation(kind, onClips: ids, part: part, wholeLanes: folded) }
    }

    /// Whether these clips - or this stem of them - have automation of a
    /// kind to delete.
    func hasAutomation(_ kind: AutomationKind, clips ids: Set<UUID>, part: Stem?) -> Bool {
        outline.hasAutomation(kind, onClips: ids, part: part, wholeLanes: foldedLanes)
    }

    /// The bar a Delete Transition key means: the one picked, or that of the
    /// one selected clip nearest to the playhead.
    var transitionToDelete: PlacedMark? {
        if let ref = selectedMark { return outline.placedMarks(grids).first { $0.ref == ref } }
        guard selection.count == 1, let id = selection.first else { return nil }
        return outline.mark(ofClip: id, near: playheadBeat(), grids: grids)
    }

    func deleteTransition(_ ref: MarkRef) {
        let grids = grids
        perform { try $0.removeMark(ref, grids: grids) }
    }

    /// The songs of the selected clips.
    var selectedTracks: Set<UUID> {
        Set(outline.clips.filter { selection.contains($0.id) }.map(\.trackID))
    }

    /// Writes a transition over the overlaps of the selected clips, or over
    /// every transition in the mix when nothing is selected. One undo step.
    /// A style given here becomes the one ⇧⌘X applies next.
    /// With a transition bar picked, it writes into that bar alone.
    func autoCrossfade(_ style: TransitionStyle? = nil) {
        if let style { transitionStyle = style }
        let chosen = transitionStyle
        let grids = grids
        if let mark = selectedMark {
            perform { try $0.apply(.preset(chosen), toMark: mark, grids: grids) }
            return
        }
        let ids = selection.isEmpty ? nil : selection
        perform { try $0.autoCrossfade(ids, style: chosen, grids: grids) }
    }

    // MARK: - Transition bars

    /// Draws a transition bar and writes the current style there; it is
    /// picked afterwards.
    func addMark(from start: Double, to end: Double) {
        let style = transitionStyle
        let grids = grids
        var added: MarkRef?
        perform { added = try $0.addMark(from: start, to: end, style: style, grids: grids) }
        if let added {
            selection = []
            selectedMark = added
        }
    }

    /// One step of a drag on a bar - recorded by `beginGesture`, as every
    /// drag is. Returns where the bar is now; nil when this step was refused
    /// and the bar stayed where it was.
    func moveMark(_ ref: MarkRef, from start: Double, to end: Double) -> MarkRef? {
        let grids = grids
        var moved: MarkRef?
        perform(undoable: false, quiet: true) {
            moved = try $0.moveMark(ref, from: start, to: end, grids: grids)
        }
        if let moved, selectedMark == ref { selectedMark = moved }
        return moved
    }

    /// Writes a style or custom moves into the picked bar. One undo step.
    func applyToSelectedMark(_ choice: TransitionChoice) {
        guard let mark = selectedMark else { return }
        if case .preset(let style) = choice { transitionStyle = style }
        let grids = grids
        perform { try $0.apply(choice, toMark: mark, grids: grids) }
    }

    func removeSelectedMark() {
        guard let mark = selectedMark else { return }
        let grids = grids
        perform { try $0.removeMark(mark, grids: grids) }
    }

    // MARK: - Lanes

    func toggleLaneMute(_ lane: Int) {
        perform { $0.lanes[lane].muted.toggle() }
    }

    func toggleLaneSolo(_ lane: Int) {
        perform { $0.lanes[lane].solo.toggle() }
    }

    /// A lane's stem switched off or on, for every clip on the lane.
    func toggleStemMute(_ lane: Int, _ stem: Stem) {
        perform { $0.lanes[lane].mutedStems.formSymmetricDifference([stem]) }
        separateForStemSwitches()
    }

    /// A lane's stem soloed or let go of. Across the mix, as a lane's solo
    /// is: while any stem is soloed, only soloed stems are heard.
    func toggleStemSolo(_ lane: Int, _ stem: Stem) {
        perform { $0.lanes[lane].soloStems.formSymmetricDifference([stem]) }
        separateForStemSwitches()
    }

    /// The songs the stem switches now need apart and that never were: a
    /// switch is asked for like a click in a stem row, so it separates. A
    /// lane silenced as a whole needs no stems and starts nothing.
    private func separateForStemSwitches() {
        let document = document
        let needed = document.clips
            .filter { !$0.muted && document.playedParts($0).playsStems && !library.hasStems($0.trackID) }
            .map(\.trackID)
        if !needed.isEmpty { library.separate(Set(needed)) }
    }

    /// Mute and solo resolved into the renderer's lane mask: a lane is heard
    /// when it is not muted and either nothing is soloed or it is.
    var laneMask: Int {
        let lanes = outline.lanes
        let anySolo = lanes.contains { $0.solo }
        var mask = 0
        for (lane, state) in lanes.enumerated() where !state.muted && (!anySolo || state.solo) {
            mask |= 1 << lane
        }
        return mask
    }

    // MARK: - Live

    /// The live set's rows, top to bottom: empty lanes at the bottom (see
    /// LiveSet.compacted). Not saved, like the set.
    private(set) var liveOrder = Array(0..<Clip.defaultLanes)

    /// The lanes top to bottom: in order in a mix, the live set's own order
    /// in a live set.
    var laneOrder: [Int] { isLive ? liveOrder : Array(outline.lanes.indices) }

    /// After the number of lanes changed - added, removed, undone, a mix
    /// opened: the live order keeps the lanes it had, in its order, and
    /// gets the new ones at the bottom; a lane that is gone is folded no
    /// more.
    private func fitLaneOrder() {
        let lanes = document.lanes.indices
        liveOrder = liveOrder.filter { lanes.contains($0) }
        liveOrder += lanes.filter { !liveOrder.contains($0) }
        expandedLanes = expandedLanes.filter { lanes.contains($0) }
    }

    /// "+ Lane": an empty lane under the others, one undo step.
    func addLane() {
        perform { try $0.addLane() }
    }

    /// Takes an empty lane away; the ones under it move up. Its place in the
    /// live order and its fold go with it, and those under it move up there
    /// too.
    func removeLane(_ lane: Int) {
        let before = document.lanes.count
        let order = liveOrder
        let expanded = expandedLanes
        perform { try $0.removeLane(lane) }
        guard document.lanes.count < before else { return }
        liveOrder = order.filter { $0 != lane }.map { $0 > lane ? $0 - 1 : $0 }
        expandedLanes = Set(expanded.filter { $0 != lane }.map { $0 > lane ? $0 - 1 : $0 })
        laneHeights = Dictionary(uniqueKeysWithValues: laneHeights.filter { $0.key != lane }
            .map { ($0.key > lane ? $0.key - 1 : $0.key, $0.value) })
        storeLaneHeights()
    }

    var liveSubtitle: String {
        let count = outline.clips.count
        return "\(count) of \(LiveSet.clipLimit) clips"
    }

    /// The track Auto would take now, for the library's "Next" readout and
    /// for Auto itself.
    func autoNext(order: [UUID]) -> UUID? {
        let library = library
        return LiveSet.autoNext(order: order, lastAdded: lastAdded, inSet: usedTracks,
                                hasGrid: { library.grid(for: $0) != nil })
    }

    /// Auto's turn on the live timer. Not while a mouse button is down, like
    /// letting go: a track dropping in under a drag would be a surprise.
    /// The added clip is not selected - the user's selection stays theirs.
    private func autoTick() {
        // The next track's audio, ready before Auto needs it.
        if autoOn, let next = autoNext(order: library.visibleOrder) { library.prepare([next]) }
        guard autoOn, NSEvent.pressedMouseButtons == 0,
              LiveSet.needsAuto(document, playhead: playheadBeat(), grids: grids) else { return }
        guard let next = autoNext(order: library.visibleOrder), let grid = library.grid(for: next) else {
            autoOn = false
            message = "Auto reached the end of the list."
            return
        }
        let before = document
        let grids = grids
        perform { try $0.addClip(trackID: next, grid: grid, beatmix: LiveSet.autoBeatmix, grids: grids, stepTempo: true) }
        // A track that cannot go in would be tried four times a second.
        if document == before { autoOn = false }
    }

    /// Lets go of the clips that have played. Not while a mouse button is
    /// down: a drag works out where a clip goes from where it started, and
    /// would put it back on the old beats.
    private func pruneLive() {
        guard isLive, NSEvent.pressedMouseButtons == 0 else { return }
        switch LiveSet.pruned(document, playhead: playheadBeat(), playing: isPlaying, grids: grids) {
        case .unchanged:
            return
        case .rebased(let next, let shift):
            document = next
            liveShift += shift
        case .emptied(let empty):
            document = empty
            engine.seek(toFrame: 0)
        }
        // The undo steps hold the set on its old beats; one of them put back
        // would move the clock under the playhead.
        history.clear()
        refreshUndo()
        selection = selection.filter { id in document.clips.contains { $0.id == id } }
        rebuild()
    }

    // MARK: - Engine

    func rebuild() {
        let document = document
        let grids = grids
        let library = library
        let gain = clipGain()
        engine.install { generation in
            RenderPlan(document: document, grids: grids, audio: { library.audio(for: $0) }, generation: generation,
                       gainDB: gain, shiftedAudio: { library.audio(for: $0, pitch: $1) },
                       stemAudio: { library.stems(for: $0, pitch: $1) })
        }
        engine.setLaneMask(laneMask)
        plan = engine.currentPlan
        tempo = plan?.tempo ?? document.tempoMap(grids)
        outOfRange = plan?.outOfRange ?? []
        // A track whose audio the cache's size limit took is silent in this
        // plan; it is decoded now, and the mix rebuilt when it is there.
        // Earliest clips first: they are the ones heard first.
        let missing = document.clips.sorted { $0.anchorBeat < $1.anchorBeat }.map(\.trackID)
            .filter { library.audio(for: $0) == nil }
        if !missing.isEmpty { library.prepare(missing) }
        // Pitch shifts likewise; such a clip plays unshifted until its shift is
        // rendered. Called with none too: that is how a shift stepped past
        // or back to 0 is dropped from the queue.
        let ordered = document.clips.sorted { $0.anchorBeat < $1.anchorBeat }
        let shifts = ordered
            .filter { !$0.pitch.isNone }
            .map { Library.ShiftKey(track: $0.trackID, pitch: $0.pitch) }
            .filter { library.audio(for: $0.track, pitch: $0.pitch) == nil }
        // Stems likewise, decoded or shifted - but only of songs that are
        // separated: separating is asked for, clip by clip, and a song whose
        // stems were deleted stays without them. Such a clip plays the whole
        // song; a bounce separates what it needs (prepareAudio).
        let stems = ordered
            .filter { document.playedParts($0).playsStems && library.hasStems($0.trackID) }
            .map { Library.ShiftKey(track: $0.trackID, pitch: $0.pitch, stems: true) }
            .filter { library.stems(for: $0.track, pitch: $0.pitch) == nil }
        library.prepareShifts(shifts + stems)
        prepareExpandedStems()
    }

    /// Every track the mix plays, decoded, every pitch shift rendered and
    /// every clip's stems ready - a bounce has no second chance at a clip
    /// whose audio arrives late. False,
    /// with a message, if one cannot be.
    func prepareAudio() async -> Bool {
        let ids = Set(document.clips.filter { !$0.muted }.map(\.trackID))
        let missing = await library.ready(ids)
        guard missing.isEmpty else {
            let names = missing.compactMap { library.track($0)?.displayName }.sorted()
            message = "Not bounced: the audio of \(names.joined(separator: ", ")) could not be decoded."
            return false
        }
        let shifts = Set(document.clips.filter { !$0.muted && !$0.pitch.isNone }
            .map { Library.ShiftKey(track: $0.trackID, pitch: $0.pitch) })
        let unshifted = await library.readyShifts(shifts)
        guard unshifted.isEmpty else {
            let names = Set(unshifted.compactMap { library.track($0.track)?.displayName }).sorted()
            message = "Not bounced: the pitch shift of \(names.joined(separator: ", ")) could not be rendered."
            return false
        }
        let document = document
        let stemClips = document.clips.filter { !$0.muted && document.playedParts($0).playsStems }
        let unseparated = await library.readySeparations(Set(stemClips.map(\.trackID)))
        guard unseparated.isEmpty else {
            let names = unseparated.compactMap { library.track($0)?.displayName }.sorted()
            message = "Not bounced: the stems of \(names.joined(separator: ", ")) could not be separated."
            return false
        }
        let stems = Set(stemClips.map { Library.ShiftKey(track: $0.trackID, pitch: $0.pitch, stems: true) })
        let unprepared = await library.readyShifts(stems)
        guard unprepared.isEmpty else {
            let names = Set(unprepared.compactMap { library.track($0.track)?.displayName }).sorted()
            message = "Not bounced: the stems of \(names.joined(separator: ", ")) could not be prepared."
            return false
        }
        return true
    }

    /// Before the working directory closes: both engines stop and the plan
    /// goes, so nothing keeps mapped audio from that folder in use.
    func shutdown() {
        liveTimer?.invalidate()
        liveTimer = nil
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        activeObserver = nil
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        engine.shutdown()
        preview.shutdown()
        filePreviews = []
        FilePreview.keepOnly(partner?.filePreviews.map(\.id) ?? [])
        plan = nil
    }

    // MARK: - Transport

    var isPlaying: Bool { engine.isPlaying }

    /// Notes an overload and says whether the lamp should be lit. It holds
    /// for a second, so a single clipped block is still seen.
    func overloadLamp(_ overloaded: Bool) -> Bool {
        let now = Date()
        if overloaded { lastOverload = now }
        return now.timeIntervalSince(lastOverload) < 1
    }

    func togglePlay() {
        if engine.isPlaying {
            engine.pause()
        } else {
            // One output, one set playing. A running live set is never
            // stopped from the mix's tab; the live set takes over from a
            // mix that was only being listened to.
            if let partner, partner.isPlaying {
                guard isLive else {
                    message = "The live set is playing. Stop it in the Live tab before playing the mix."
                    return
                }
                partner.engine.pause()
            }
            // One transport at a time: the mix takes over from the browser -
            // unless auditioning has an output of its own (see AudioRouting).
            if !AudioDevices.shared.isSplit {
                preview.stop()
                partner?.preview.stop()
                pendingAudition = nil
                partner?.pendingAudition = nil
            }
            engine.play()
        }
    }

    /// The beatgrid editor's Play: the timeline stops, in this tab and the
    /// other - the editor is where the ear is now. Unlike an audition in
    /// the library, a split output makes no exception.
    func pauseForEditorPreview() {
        engine.pause()
        partner?.engine.pause()
        partner?.preview.stop()
    }

    /// The live set, when it is playing: nothing else may reach the output.
    private var livePlaying: Bool {
        (isLive && isPlaying) || (partner?.isLive == true && partner?.isPlaying == true)
    }

    /// Auditions a library track and pauses the mix while it does; the mix
    /// keeps its position, so Space picks it up where it was.
    ///
    /// With an audition output of its own (AudioRouting) it is the cue: the
    /// mix and the live set play on, and an audition is allowed over a live
    /// set.
    func audition(_ trackID: UUID, fromSeconds seconds: Double = 0) {
        let cue = AudioDevices.shared.isSplit
        // Without a headphone cue an audition would be heard in the set, and
        // pausing for it would stop the set.
        guard cue || !livePlaying else {
            preview.stop()
            pendingAudition = nil
            message = "The live set is playing - an audition would be heard in it."
            return
        }
        guard let audio = library.audio(for: trackID) else {
            // Carrying on with the track before it would be worse than a
            // moment's silence. Its audio is decoded first; only the latest
            // request plays when it arrives.
            preview.stop()
            pendingAudition = trackID
            library.whenReady(trackID) { [weak self] audio in
                guard let self, self.pendingAudition == trackID else { return }
                self.pendingAudition = nil
                if audio != nil { self.audition(trackID, fromSeconds: seconds) }
            }
            return
        }
        pendingAudition = nil
        startPreview(audio, id: trackID, fromSeconds: seconds)
    }

    /// The tail of every audition: the mix pauses unless auditioning has an
    /// output of its own, and only one preview plays.
    private func startPreview(_ audio: AudioFrames, id: UUID, fromSeconds seconds: Double) {
        if !AudioDevices.shared.isSplit {
            engine.pause()
            partner?.engine.pause()
        }
        partner?.preview.stop()
        preview.play(audio, track: id, fromSeconds: seconds)
    }

    /// Songs auditioned from a file outside the library - Apple Music's -
    /// by their preview id: the last few, so stepping back and forth through
    /// a playlist does not decode the same song twice.
    @ObservationIgnored private var filePreviews: [(id: UUID, audio: AudioFrames)] = []

    /// Auditions a song that is not in the library, straight from its file:
    /// decoded into a temporary file of its own (FilePreview), never into
    /// the library or its cache. Silence for the moment the decode takes;
    /// only the latest request plays.
    func auditionFile(_ url: URL, id: UUID, fromSeconds seconds: Double = 0) {
        let cue = AudioDevices.shared.isSplit
        guard cue || !livePlaying else {
            preview.stop()
            pendingAudition = nil
            message = "The live set is playing - an audition would be heard in it."
            return
        }
        if let held = filePreviews.first(where: { $0.id == id }) {
            pendingAudition = nil
            startPreview(held.audio, id: id, fromSeconds: seconds)
            return
        }
        preview.stop()
        pendingAudition = id
        Task.detached(priority: .userInitiated) {
            let decoded = Result { try FilePreview.decode(url, id: id) }
            await MainActor.run { [weak self] in
                guard let self, self.pendingAudition == id else { return }
                self.pendingAudition = nil
                switch decoded {
                case .success(let audio):
                    self.filePreviews = Array((self.filePreviews.filter { $0.id != id } + [(id, audio)]).suffix(3))
                    FilePreview.keepOnly(self.filePreviews.map(\.id) + (self.partner?.filePreviews.map(\.id) ?? []))
                    self.startPreview(audio, id: id, fromSeconds: seconds)
                case .failure:
                    self.message = "“\(url.deletingPathExtension().lastPathComponent)” could not be read."
                }
            }
        }
    }

    /// Where the playhead is, in beats - read from the engine's own frame
    /// counter, converted with the map the engine is playing.
    func playheadBeat() -> Double {
        tempo.beat(atSeconds: Double(engine.positionFrame) / AudioFrames.sampleRate)
    }

    func seek(toBeat beat: Double) {
        let seconds = tempo.seconds(atBeat: max(0, beat))
        engine.seek(toFrame: Int((seconds * AudioFrames.sampleRate).rounded()))
    }

    // MARK: - Files

    /// Reads the Mixes folder again: `.ultramix` only, no subfolders, no
    /// hidden files, most recently changed first. A folder that cannot be
    /// read lists nothing rather than failing.
    func refreshMixFiles() {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let found = (try? FileManager.default.contentsOfDirectory(
            at: library.workspace.mixes, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let dated = found.compactMap { url -> (URL, Date)? in
            guard url.pathExtension == MixDocument.fileExtension,
                  let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }
        let sorted = dated.sorted { $0.1 > $1.1 }.map(\.0)
        if sorted != mixFiles { mixFiles = sorted }
    }

    func newMix() {
        engine.pause()
        document = MixDocument()
        fileURL = nil
        isDirty = false
        selection = []
        history.clear()
        refreshUndo()
        engine.seek(toFrame: 0)
        rebuild()
        refreshMixFiles()
    }

    func open(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let loaded = try MixDocument.load(from: Data(contentsOf: url))
            for reference in loaded.tracks { library.adopt(reference) }
            engine.pause()
            document = loaded
            fileURL = url
            isDirty = false
            selection = []
            history.clear()
            refreshUndo()
            engine.seek(toFrame: 0)
            rebuild()
            refreshMixFiles()
        } catch {
            message = "\(url.lastPathComponent) could not be opened: \(error.localizedDescription)"
        }
    }

    func save(to url: URL) {
        var stored = document
        let used = Set(document.clips.map(\.trackID))
        stored.tracks = used.compactMap { library.reference(for: $0) }.sorted { $0.path < $1.path }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            try stored.write(to: url)
            document.tracks = stored.tracks
            fileURL = url
            isDirty = false
            refreshMixFiles()
        } catch {
            message = "The mix could not be saved: \(error.localizedDescription)"
        }
    }

    // MARK: - Bounce

    /// A plan of the bounce's own - its stretch memos must not be shared with
    /// the audio thread's.
    func bouncePlan() -> RenderPlan {
        let library = library
        return RenderPlan(document: document, grids: grids, audio: { library.audio(for: $0) }, generation: -1,
                          gainDB: clipGain(), shiftedAudio: { library.audio(for: $0, pitch: $1) },
                          stemAudio: { library.stems(for: $0, pitch: $1) })
    }

    /// The gain each clip plays with: its own, or - with a loudness target
    /// on - the gain bringing it to the target with its own as an offset
    /// (ClipLoudness.effectiveGainDB). The mix's stored gains never change.
    private func clipGain() -> (Clip) -> Double {
        guard let target = loudnessTarget else { return { $0.gainDB } }
        let grids = grids
        let profiles = library.loudness
        return { clip in
            guard let grid = grids(clip.trackID) else { return clip.gainDB }
            return ClipLoudness.effectiveGainDB(clip, grid: grid, profile: profiles[clip.trackID], target: target)
        }
    }
}
