//
//  UltramixApp.swift
//  Ultramix
//
//  One window, one mix, one working directory. Ultramix edits one mix at a
//  time on purpose: the library is shared, and so is the audio device. Two mix
//  windows would compete for both, and neither would be the obvious owner of
//  the transport.
//
//  The window starts on the working-directory picker; the mix appears once a
//  working directory is open (see AppModel).
//

import SwiftUI
import AppKit

@main
struct UltramixApp: App {
    static let scannerWindow = "scanner"
    static let helpWindow = "help"
    static let settingsWindow = "settings"
    static let mainWindow = "main"
    static let showLibraryKey = "showLibrary"
    static let inspectorOnLeftKey = "inspectorOnLeft"
    static let showOverviewKey = "showOverview"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    /// Dark unless changed: a mix is built with the lights down, and the
    /// waveforms read better on a dark ground.
    @AppStorage("appearance") private var appearance: AppAppearance = .dark
    /// Empty while the system's own accent is in use; see AppAccent.
    @AppStorage("accentColor") private var accentHex = AppAccent.system
    @AppStorage(UltramixApp.inspectorOnLeftKey) private var inspectorOnLeft = true
    @AppStorage(UltramixApp.showOverviewKey) private var showOverview = true

    var body: some Scene {
        Window("Ultramix", id: Self.mainWindow) {
            Group {
                if let session = model.activeSession, let library = model.library, let workspace = model.workspace {
                    ContentView(session: session, library: library, workspaceName: workspace.name,
                                tab: Binding(get: { model.tab }, set: { model.tab = $0 }))
                } else {
                    WorkspacePicker(model: model)
                }
            }
            .frame(minWidth: 1000, minHeight: 620)
            .environment(\.accent, AppAccent.color(accentHex))
            .tint(AppAccent.controlTint)
            .onAppear { appearance.apply() }
            .onChange(of: appearance) { _, value in value.apply() }
        }
        .defaultSize(width: 1440, height: 880)
        .commands {
            MixCommands(model: model)
            CommandGroup(before: .toolbar) {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { option in
                        Label(option.label, systemImage: option.systemImage).tag(option)
                    }
                }
                Divider()
                Toggle("Overview", isOn: $showOverview)
                    .menuBarKey(.overview)
                Toggle("Inspector on the Left", isOn: $inspectorOnLeft)
                Divider()
            }
        }
        Window("BPM Scanner", id: Self.scannerWindow) {
            ScannerWindow(scanner: model.scanner)
                .environment(\.accent, AppAccent.color(accentHex))
                .tint(AppAccent.color(accentHex))
        }
        .defaultSize(width: 780, height: 520)
        Window("Ultramix Help", id: Self.helpWindow) {
            HelpView()
                .environment(\.accent, AppAccent.color(accentHex))
                .tint(AppAccent.color(accentHex))
        }
        .defaultSize(width: 920, height: 680)
        // A window of its own rather than SwiftUI's Settings scene: that
        // one could not be resized - a resize edge set in AppKit was there,
        // and dragging it still moved nothing. Here the width follows the
        // form and the height is free above its minimum; the form scrolls.
        Window("Ultramix Settings", id: Self.settingsWindow) {
            // The library, because one setting - converting the copies to
            // 32-bit float - is a piece of work on the open working
            // directory and not just a stored value.
            SettingsView(library: model.library)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: SettingsView.width, height: 600)
    }
}

/// Asks about unsaved changes before quitting; nothing else.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var session: MixSession?
    private var keyWindowObserver: NSObjectProtocol?

    /// No alert sound for keys nobody wants (see SilentResponder): every
    /// window gets the silent end of the chain when it becomes key.
    func applicationDidFinishLaunching(_ notification: Notification) {
        TitleBarDoubleClick.install()
        for window in NSApp.windows { SilentResponder.install(in: window) }
        keyWindowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated { SilentResponder.install(in: window) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let session = Self.session else { return .terminateNow }
        return FilePanels.confirmDiscard(session) ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// The menus. They take their keys from ShortcutStore, and only those with ⌘:
/// a plain letter as a menu key equivalent would fire while typing a tempo
/// into a text field, and ⌥⌫ would take delete-word away from it. The keys
/// without ⌘ live on the timeline itself (TimelinePanel), where they only act
/// while it has focus. Everything
/// that needs a mix is disabled while the working-directory picker shows.
struct MixCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    /// The session in front: what the clip, undo and transport commands
    /// work on.
    private var session: MixSession? { model.activeSession }
    /// The mix's tab is in front: what saving, opening and bouncing need.
    /// They work on the mix, and doing that behind the live tab, on a mix
    /// nobody can see, would be a surprise.
    private var mixMode: Bool { model.session != nil && model.tab == .mix }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openWindow(id: UltramixApp.settingsWindow) }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Mix") {
                if let session, FilePanels.confirmDiscard(session) { session.newMix() }
            }
            .menuBarKey(.newMix)
            .disabled(!mixMode)
            Button("Open…") {
                if let session { FilePanels.open(session) }
            }
            .menuBarKey(.openMix)
            .disabled(!mixMode)
            // The mixes in the working directory's Mixes folder, newest first:
            // where nearly every mix lives, one pick away. A folder's contents
            // rather than a history - a history remembers mixes that were
            // deleted or belong to another working directory.
            Menu("Open Mix") {
                if let session {
                    ForEach(session.mixFiles, id: \.self) { url in
                        Toggle(url.deletingPathExtension().lastPathComponent, isOn: Binding(
                            get: { url.standardizedFileURL == session.fileURL?.standardizedFileURL },
                            set: { _ in FilePanels.open(session, url: url) }))
                    }
                }
            }
            .disabled(!mixMode || session?.mixFiles.isEmpty ?? true)
            Divider()
            Button("Add Tracks to Library…") {
                if let library = model.library { FilePanels.importTracks(library) }
            }
            .menuBarKey(.addTracks)
            .disabled(model.library == nil)
            // Deliberately not disabled without a working directory: this is
            // what you do before there is one.
            Button("Scan Files for BPM…") { openWindow(id: UltramixApp.scannerWindow) }
                .menuBarKey(.scanFiles)
            // With nothing selected it writes the whole library, the way
            // Auto Crossfade fades every transition.
            Button(model.library?.selection.isEmpty ?? true ? "Write BPM to All Files" : "Write BPM to Selected Files") {
                guard let library = model.library else { return }
                let ids = library.selection.isEmpty ? Set(library.tracks.map(\.id)) : library.selection
                library.writeBPMTags(ids)
            }
            .disabled(model.library?.tracks.isEmpty ?? true || model.library?.writingTags == true)
            Button("Write BPM to Original Files…") {
                if let library = model.library { FilePanels.writeOriginals(library) }
            }
            .disabled(model.library?.tracks.isEmpty ?? true || model.library?.writingTags == true)
            Divider()
            Button("Switch Working Directory…") { model.close() }
                .disabled(session == nil)
        }
        CommandGroup(replacing: .saveItem) {
            // A live set is never saved or bounced.
            Button("Save") { if let session { FilePanels.save(session) } }
                .menuBarKey(.save)
                .disabled(!mixMode)
            Button("Save As…") { if let session { FilePanels.saveAs(session) } }
                .menuBarKey(.saveAs)
                .disabled(!mixMode)
            Divider()
            Button("Bounce Mix…") { session?.showBounce = true }
                .menuBarKey(.bounce)
                .disabled(!mixMode || session?.document.clips.isEmpty ?? true)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { session?.undo() }
                .menuBarKey(.undo)
                .disabled(!(session?.canUndo ?? false))
            Button("Redo") { session?.redo() }
                .menuBarKey(.redo)
                .disabled(!(session?.canRedo ?? false))
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Search Library") {
                openWindow(id: UltramixApp.mainWindow)
                // The sidebar may be put away (ContentView's showLibrary).
                UserDefaults.standard.set(true, forKey: UltramixApp.showLibraryKey)
                model.library?.searchRequested = true
            }
            .menuBarKey(.find)
            .disabled(model.library == nil)
        }
        CommandMenu("Clip") {
            Group {
                Button("Split at Playhead") {
                    if let session { session.splitSelection(atBeat: session.playheadBeat()) }
                }
                .menuBarKey(.split)
                Button("Duplicate") { session?.duplicateSelection() }
                    .menuBarKey(.duplicate)
                Button("Loop") { session?.toggleLoopSelection() }
                    .menuBarKey(.loop)
                Button(session?.selectedPart != nil ? "Mute Stem" : "Mute Clip") { session?.toggleMuteSelection() }
                    .menuBarKey(.mute)
                Divider()
                Button("Delete") { session?.deleteSelection() }
                    .menuBarKey(.delete)
                Menu("Delete Automation") {
                    ForEach(AutomationKind.allCases) { kind in
                        Button(kind.menuName) { session?.deleteSelectionAutomation(kind) }
                            .menuBarKey(.deleting(kind))
                            .disabled(session.map { !$0.hasAutomation(kind, clips: $0.selection, part: $0.selectedPart) } ?? true)
                    }
                    Divider()
                    Button("All Automation of the Clip") { session?.deleteSelectionAutomation() }
                        .menuBarKey(.deleteAutomation)
                }
            }
            .disabled(session?.selection.isEmpty ?? true)
            Divider()
            // The selected clip's track, or the one selected in the library
            // - whichever was picked last. E does the same on the timeline;
            // ⌘B was taken by Bounce.
            Button(session.map { $0.beatgridRequest != nil && $0.beatgridRequest?.id == $0.beatgridTarget
                                 && !$0.beatgridHidden } ?? false ? "Hide Beatgrid" : "Edit Beatgrid…") {
                session?.beatgridButton()
            }
            .menuBarKey(.editBeatgrid)
            .disabled(session?.beatgridTarget == nil)
            Divider()
            // Outside the group: with nothing selected they write every
            // transition in the mix.
            Button("Apply \(session?.transitionStyle.title ?? "Crossfade")"
                   + (session?.selection.isEmpty ?? true && session?.selectedMark == nil ? " to All Transitions" : "")) {
                session?.autoCrossfade()
            }
            .menuBarKey(.applyTransition)
            .disabled((session?.outline.clips.count ?? 0) < 2)
            Button("Delete Transition") {
                if let session, let mark = session.transitionToDelete { session.deleteTransition(mark.ref) }
            }
            .menuBarKey(.deleteTransition)
            .disabled(session?.transitionToDelete.map(\.locked) ?? true)
            Menu("Transition") {
                if let session {
                    ForEach(TransitionStyle.allCases) { style in
                        Toggle(style.title, isOn: Binding(
                            get: { session.transitionStyle == style },
                            set: { _ in session.autoCrossfade(style) }))
                    }
                }
            }
            .disabled((session?.outline.clips.count ?? 0) < 2)
        }
        CommandMenu("Transport") {
            Button("Play / Pause") { session?.togglePlay() }
                .menuBarKey(.play)
                .disabled(session == nil)
            Button("Go to Start") { session?.seek(toBeat: 0) }
                .menuBarKey(.goToStart)
                .disabled(session == nil)
            // A menu key as it comes, so it works wherever the focus is, the
            // beatgrid editor included, and takes nothing from a text field.
            Toggle("Record Knobs", isOn: Binding(get: { session?.isRecording ?? false },
                                                 set: { session?.isRecording = $0 }))
                .menuBarKey(.recordKnobs)
                .disabled(session == nil || session?.isLive == true)
            Divider()
            ForEach(AppTab.allCases) { tab in
                Toggle(tab.title, isOn: Binding(get: { model.tab == tab }, set: { _ in model.tab = tab }))
                    .menuBarKey(tab == .mix ? .mixTab : .liveTab)
                    .disabled(model.session == nil)
            }
        }
        // Replaces the system's item, which only says that no help exists.
        // Never disabled: help is for before there is a mix, too.
        CommandGroup(replacing: .help) {
            Button("Ultramix Help") { openWindow(id: UltramixApp.helpWindow) }
                .keyboardShortcut("?", modifiers: .command)
        }
    }
}
