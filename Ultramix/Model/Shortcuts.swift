//
//  Shortcuts.swift
//  Ultramix
//
//  The keyboard shortcuts, and that they can be changed (Settings ›
//  Shortcuts). Every action a key triggers has a name here and the keys it
//  comes with - up to two: a plain key for the timeline, which works while the
//  timeline has the focus, and one with ⌘ for the menu bar, which works
//  anywhere. Only what differs from these is stored (see ShortcutStore).
//
//  One key, one action: whoever had a key before loses it to the new one.
//

import Foundation

/// A key with its modifiers.
nonisolated struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    /// A character in lower case, or the name of a key without one: "space",
    /// "return", "delete", "tab", "left", "home", "f5" …
    var key: String
    var command = false
    var shift = false
    var option = false
    var control = false

    init(_ key: String, command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.key = key
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    private static let names = ["space": "Space", "return": "↩", "delete": "⌫", "tab": "⇥", "left": "←", "right": "→",
                                "up": "↑", "down": "↓", "home": "↖", "end": "↘", "pageup": "⇞", "pagedown": "⇟", "-": "−"]

    /// As it is shown: modifiers in the order of the menus, then the key.
    var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
            + (Self.names[key] ?? key.uppercased())
    }

    /// As it can be searched for: shown, and spelled out.
    var words: String {
        var words = [display, key]
        if command { words += ["cmd", "command"] }
        if shift { words.append("shift") }
        if option { words += ["option", "alt"] }
        if control { words += ["ctrl", "control"] }
        return words.joined(separator: " ").lowercased()
    }

    /// Keys macOS and every text field use: given away, they would take
    /// quitting, or copy and paste, with them.
    var isReserved: Bool {
        guard command else { return key == "escape" }
        if control { return key == "f" || key == "space" || key == "q" }
        if ["q", "w", "h", "m", ",", "space", "tab", "escape"].contains(key) { return true }
        return !shift && !option && ["c", "v", "x", "a"].contains(key)
    }
}

/// What a key can trigger.
nonisolated enum ShortcutAction: String, CaseIterable, Identifiable, Sendable {
    case play, goToStart, recordKnobs, mixTab, liveTab
    case split, duplicate, loop, mute, delete, nudgeLeft, nudgeRight, nudgeBarLeft, nudgeBarRight
    case nudgePhraseLeft, nudgePhraseRight, editBeatgrid, separateStems, deleteStems
    case deleteVolume, deletePan, deleteLowPass, deleteHighPass, deleteAutomation, applyTransition, deleteTransition
    case toolClips, toolVolume, toolPan, toolLowPass, toolHighPass, nextTool, previousTool
    case zoomIn, zoomOut, scrollLeft, scrollRight, pageLeft, pageRight, overview
    case undo, redo, find
    case newMix, openMix, save, saveAs, bounce, addTracks, scanFiles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .play: "Play / Pause"
        case .goToStart: "Go to start"
        case .recordKnobs: "Record the lane knobs on / off"
        case .mixTab: "Mix tab"
        case .liveTab: "Live tab"
        case .split: "Split at playhead"
        case .duplicate: "Duplicate"
        case .loop: "Loop on / off"
        case .mute: "Mute the clip, or the stem picked on it"
        case .delete: "Delete clips, or the selected points or transition"
        case .nudgeLeft: "Move the selected clips or transition a beat to the left"
        case .nudgeRight: "Move the selected clips or transition a beat to the right"
        case .nudgeBarLeft: "Move the selected clips or transition a bar to the left"
        case .nudgeBarRight: "Move the selected clips or transition a bar to the right"
        case .nudgePhraseLeft: "Move the selected clips or transition 8 bars to the left"
        case .nudgePhraseRight: "Move the selected clips or transition 8 bars to the right"
        case .editBeatgrid: "Edit beatgrid"
        case .separateStems: "Separate stems"
        case .deleteStems: "Delete stems"
        case .deleteVolume: "Delete volume automation"
        case .deletePan: "Delete pan automation"
        case .deleteLowPass: "Delete LPF automation"
        case .deleteHighPass: "Delete HPF automation"
        case .deleteAutomation: "Delete all automation of the selected clips"
        case .applyTransition: "Apply the current transition"
        case .deleteTransition: "Delete transition"
        case .toolClips: "Clips tool"
        case .toolVolume: "Volume tool"
        case .toolPan: "Pan tool"
        case .toolLowPass: "LPF tool"
        case .toolHighPass: "HPF tool"
        case .nextTool: "Next tool"
        case .previousTool: "Previous tool"
        case .zoomIn: "Zoom in"
        case .zoomOut: "Zoom out"
        case .scrollLeft: "Scroll left"
        case .scrollRight: "Scroll right"
        case .pageLeft: "Scroll a whole screen left"
        case .pageRight: "Scroll a whole screen right"
        case .overview: "Show or hide the overview"
        case .undo: "Undo"
        case .redo: "Redo"
        case .find: "Search the library"
        case .newMix: "New mix"
        case .openMix: "Open"
        case .save: "Save"
        case .saveAs: "Save as"
        case .bounce: "Bounce mix"
        case .addTracks: "Add tracks to the library"
        case .scanFiles: "Scan files for BPM"
        }
    }

    /// The keys Ultramix comes with, the one shown in the right-click menus
    /// first; none for an action that can be given one in Settings.
    var standard: [KeyCombo] {
        switch self {
        case .play: [KeyCombo("space")]
        case .goToStart: [KeyCombo("home")]
        case .recordKnobs: [KeyCombo("r", command: true)]
        case .mixTab: [KeyCombo("1", command: true)]
        case .liveTab: [KeyCombo("2", command: true)]
        case .split: [KeyCombo("b"), KeyCombo("t", command: true)]
        case .duplicate: [KeyCombo("d", command: true)]
        case .loop: [KeyCombo("l"), KeyCombo("l", command: true)]
        case .mute: [KeyCombo("m"), KeyCombo("m", command: true, control: true)]
        case .delete: [KeyCombo("delete"), KeyCombo("delete", command: true)]
        case .nudgeLeft: [KeyCombo("left", option: true)]
        case .nudgeRight: [KeyCombo("right", option: true)]
        case .nudgeBarLeft: [KeyCombo("left", shift: true, option: true)]
        case .nudgeBarRight: [KeyCombo("right", shift: true, option: true)]
        case .nudgePhraseLeft: [KeyCombo("left", option: true, control: true)]
        case .nudgePhraseRight: [KeyCombo("right", option: true, control: true)]
        case .editBeatgrid: [KeyCombo("e"), KeyCombo("e", command: true)]
        case .deleteAutomation: [KeyCombo("delete", option: true)]
        case .applyTransition: [KeyCombo("x", command: true, shift: true)]
        case .nextTool: [KeyCombo("tab")]
        case .previousTool: [KeyCombo("tab", shift: true)]
        case .zoomIn: [KeyCombo("+")]
        case .zoomOut: [KeyCombo("-")]
        case .scrollLeft: [KeyCombo("left")]
        case .scrollRight: [KeyCombo("right")]
        case .pageLeft: [KeyCombo("left", shift: true)]
        case .pageRight: [KeyCombo("right", shift: true)]
        case .overview: [KeyCombo("o", command: true, option: true)]
        case .undo: [KeyCombo("z", command: true)]
        case .redo: [KeyCombo("z", command: true, shift: true)]
        case .find: [KeyCombo("f", command: true)]
        case .newMix: [KeyCombo("n", command: true)]
        case .openMix: [KeyCombo("o", command: true)]
        case .save: [KeyCombo("s", command: true)]
        case .saveAs: [KeyCombo("s", command: true, shift: true)]
        case .bounce: [KeyCombo("b", command: true)]
        case .addTracks: [KeyCombo("i", command: true, shift: true)]
        case .scanFiles: [KeyCombo("b", command: true, shift: true)]
        case .separateStems, .deleteStems, .deleteVolume, .deletePan, .deleteLowPass, .deleteHighPass, .deleteTransition,
             .toolClips, .toolVolume, .toolPan, .toolLowPass, .toolHighPass: []
        }
    }

    /// Only an item of the menu bar, so its key needs ⌘: a plain key as a
    /// menu key would fire while a name or a tempo is being typed.
    var needsCommand: Bool {
        switch self {
        case .mixTab, .liveTab, .undo, .redo, .find, .newMix, .openMix, .save, .saveAs, .bounce, .addTracks, .scanFiles: true
        default: false
        }
    }

    /// Has an item in the menu bar, which takes its key with ⌘. The others
    /// are triggered by the timeline.
    var isMenuItem: Bool {
        switch self {
        case .nudgeLeft, .nudgeRight, .nudgeBarLeft, .nudgeBarRight, .nudgePhraseLeft, .nudgePhraseRight,
             .separateStems, .deleteStems, .toolClips, .toolVolume, .toolPan, .toolLowPass, .toolHighPass,
             .nextTool, .previousTool, .zoomIn, .zoomOut, .scrollLeft, .scrollRight, .pageLeft, .pageRight: false
        default: true
        }
    }

    /// Goes on while the key is held. A held M must not mute and unmute.
    var repeats: Bool {
        if nudgeBeats != nil { return true }
        return switch self {
        case .zoomIn, .zoomOut, .scrollLeft, .scrollRight, .pageLeft, .pageRight: true
        default: false
        }
    }

    /// How far a key moves what is selected, in beats, to the left below
    /// zero; nil for every other action.
    var nudgeBeats: Int? {
        switch self {
        case .nudgeLeft: -1
        case .nudgeRight: 1
        case .nudgeBarLeft: -Clip.beatsPerBar
        case .nudgeBarRight: Clip.beatsPerBar
        case .nudgePhraseLeft: -8 * Clip.beatsPerBar
        case .nudgePhraseRight: 8 * Clip.beatsPerBar
        default: nil
        }
    }

    static func deleting(_ kind: AutomationKind) -> ShortcutAction {
        switch kind {
        case .volume: .deleteVolume
        case .pan: .deletePan
        case .lowPass: .deleteLowPass
        case .highPass: .deleteHighPass
        }
    }

    static let groups: [(title: String, actions: [ShortcutAction])] = [
        ("Transport", [.play, .goToStart, .recordKnobs, .mixTab, .liveTab]),
        ("Clips and Stems", [.split, .duplicate, .loop, .mute, .delete, .nudgeLeft, .nudgeRight, .nudgeBarLeft,
                             .nudgeBarRight, .nudgePhraseLeft, .nudgePhraseRight, .editBeatgrid, .separateStems, .deleteStems]),
        ("Automation and Transitions", [.deleteVolume, .deletePan, .deleteLowPass, .deleteHighPass, .deleteAutomation,
                                        .applyTransition, .deleteTransition]),
        ("Tools", [.toolClips, .toolVolume, .toolPan, .toolLowPass, .toolHighPass, .nextTool, .previousTool]),
        ("Zoom and Scrolling", [.zoomIn, .zoomOut, .scrollLeft, .scrollRight, .pageLeft, .pageRight, .overview]),
        ("Edit", [.undo, .redo, .find]),
        ("File", [.newMix, .openMix, .save, .saveAs, .bounce, .addTracks, .scanFiles]),
    ]
}

/// The keys as they are: what Ultramix comes with, and on top of that what the
/// user changed - per action its keys, an empty list for none.
nonisolated struct ShortcutMap: Codable, Equatable, Sendable {
    /// By the action's raw name, so an action a later version adds does not
    /// lose what is stored.
    private(set) var changed: [String: [KeyCombo]] = [:]

    /// Most keys an action can have.
    static let slots = 2

    func keys(_ action: ShortcutAction) -> [KeyCombo] { changed[action.rawValue] ?? action.standard }

    /// The first key with ⌘ - the only kind a menu bar item may take.
    func menuKey(_ action: ShortcutAction) -> KeyCombo? { keys(action).first(where: \.command) }

    func action(for combo: KeyCombo) -> ShortcutAction? {
        // A key given by hand comes first: it may since have become the
        // standard one of an action added later.
        let owners = ShortcutAction.allCases.filter { keys($0).contains(combo) }
        return owners.first(where: isChanged) ?? owners.first
    }

    func isChanged(_ action: ShortcutAction) -> Bool { changed[action.rawValue] != nil }

    /// Why an action cannot have this key; nil when it can.
    func refusal(_ combo: KeyCombo, for action: ShortcutAction) -> String? {
        if combo.isReserved { return "\(combo.display) belongs to macOS." }
        if action.needsCommand, !combo.command { return "“\(action.title)” is a menu command: its key needs ⌘." }
        return nil
    }

    /// Gives an action a key, in place of `old` or as a further one. Returns
    /// the action that had it and has lost it, to tell the user.
    @discardableResult
    mutating func assign(_ combo: KeyCombo, to action: ShortcutAction, replacing old: KeyCombo? = nil) -> ShortcutAction? {
        guard refusal(combo, for: action) == nil else { return nil }
        var own = keys(action)
        if own.contains(combo) { return nil }
        let loser = self.action(for: combo)
        if let loser { store(keys(loser).filter { $0 != combo }, for: loser) }
        if let old, let i = own.firstIndex(of: old) {
            own[i] = combo
        } else if own.count < Self.slots {
            own.append(combo)
        } else {
            own[Self.slots - 1] = combo
        }
        store(own, for: action)
        return loser
    }

    mutating func remove(_ combo: KeyCombo, from action: ShortcutAction) {
        store(keys(action).filter { $0 != combo }, for: action)
    }

    /// Back to the keys it came with, which whoever has them now loses.
    mutating func reset(_ action: ShortcutAction) {
        for other in ShortcutAction.allCases where other != action {
            let kept = keys(other).filter { !action.standard.contains($0) }
            if kept != keys(other) { store(kept, for: other) }
        }
        store(action.standard, for: action)
    }

    private mutating func store(_ keys: [KeyCombo], for action: ShortcutAction) {
        changed[action.rawValue] = keys == action.standard ? nil : keys
    }
}
