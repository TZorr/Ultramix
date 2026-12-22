//
//  SourceTree.swift
//  Ultramix
//
//  What the library sidebar lists, chosen in a tree above the table:
//  Ultramix's own library with the user's playlists and folders under it (in
//  the code and in their file "crates", as they were called up to 1.8; see
//  Crates), then the Music app's songs and playlists (see AppleMusicBrowser),
//  which are read when Apple Music is first opened.
//
//  Tracks go into a playlist by dragging them onto it - from the library, or
//  from Apple Music, where a song not yet in the library is imported on the
//  way - or from the tables' Add to Playlist menu. A playlist from Music comes
//  in as a playlist of its own, a folder of them as a folder.
//

import SwiftUI
import AppKit

/// Whether Apple Music is listed in the tree at all (Settings › Library).
/// Hidden, it is never read, and the Music library is never asked for.
nonisolated enum AppleMusicVisibility {
    static let storageKey = "showAppleMusic"
}

/// What the sidebar's table lists.
enum LibrarySource: Hashable {
    case library
    case crate(UUID)
    case appleSongs
    case applePlaylist(UInt64)

    var isAppleMusic: Bool {
        switch self {
        case .library, .crate: false
        case .appleSongs, .applePlaylist: true
        }
    }

    var crate: UUID? {
        if case .crate(let id) = self { id } else { nil }
    }
}

/// A playlist or folder dragged within the tree, as text like the tracks
/// and songs dropped there.
nonisolated enum CrateDrag {
    static let prefix = "crate:"

    static func payload(_ id: UUID) -> String { prefix + id.uuidString }

    static func id(_ text: String) -> UUID? {
        guard text.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(text.dropFirst(prefix.count)))
    }
}

/// What the tree asks the library panel to do.
struct SourceTreeActions {
    let importSongs: ([UInt64]) -> Void
    let importAsCrates: (AppleMusicPlaylist) -> Void
    /// The song ids a drag of one song stands for: the selection, when the
    /// dragged song is part of it.
    let draggedSongs: (UInt64) -> [UInt64]
    /// Adds dragged items - library tracks or Apple Music songs - to a crate.
    let addDropped: ([String], UUID) -> Bool
    /// Makes an empty playlist or folder in a folder, or at the top, and
    /// has its name typed.
    let create: (_ folder: Bool, _ parent: UUID?) -> Void
    let delete: (UUID) -> Void
}

struct SourceTree: View {
    @Binding var source: LibrarySource
    @Binding var appleExpanded: Bool
    @Binding var cratesExpanded: Bool
    /// The folders that are open.
    @Binding var openFolders: Set<UUID>
    /// The playlist or folder whose name is being typed in its row.
    @Binding var renaming: UUID?
    /// What a drag is over: it lights up where the drop would go.
    @State private var dropTarget: LibrarySource?
    let library: Library
    let actions: SourceTreeActions
    private var music = AppleMusicSource.shared
    @AppStorage(AppleMusicVisibility.storageKey) private var showAppleMusic = true

    init(source: Binding<LibrarySource>, appleExpanded: Binding<Bool>, cratesExpanded: Binding<Bool>,
         openFolders: Binding<Set<UUID>>, renaming: Binding<UUID?>, library: Library, actions: SourceTreeActions) {
        _source = source
        _appleExpanded = appleExpanded
        _cratesExpanded = cratesExpanded
        _openFolders = openFolders
        _renaming = renaming
        self.library = library
        self.actions = actions
    }

    var body: some View {
        let crates = library.crates.tree()
        List(selection: Binding(get: { source }, set: { if let value = $0 { source = value } })) {
            if crates.isEmpty {
                libraryLabel
            } else {
                DisclosureGroup(isExpanded: $cratesExpanded) {
                    crateRows(crates)
                } label: {
                    libraryLabel
                }
            }
            if showAppleMusic {
                DisclosureGroup(isExpanded: $appleExpanded) {
                    appleContent
                } label: {
                    Label { Text("Apple Music").fontWeight(.semibold) } icon: { Image(systemName: "music.note") }
                        .contextMenu {
                            Button("Reload") { music.reload() }
                                .disabled(music.state == .loading || music.state == .idle)
                        }
                }
            }
        }
        .listStyle(.sidebar)
        // Grey symbols and close rows: the names are what is read, and the
        // accent is kept for what plays and what goes into the mix.
        .labelStyle(GreySymbolLabelStyle())
        .environment(\.sidebarRowSize, .small)
        .environment(\.defaultMinListRowHeight, 22)
        .onChange(of: appleExpanded && showAppleMusic, initial: true) { _, open in
            if open { music.loadIfNeeded() }
        }
    }

    private var libraryLabel: some View {
        Label("Ultramix Library", systemImage: "music.note.house")
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(dropLight(.library))
            .tag(LibrarySource.library)
            .dropDestination(for: String.self) { items, _ in
                // A playlist or folder dropped here goes to the top level.
                let moved = move(items, into: nil)
                let ids = items.compactMap(AppleMusicDrag.id).flatMap(actions.draggedSongs)
                guard !ids.isEmpty else { return moved }
                actions.importSongs(ids)
                return true
            } isTargeted: { light(.library, $0) }
            .contextMenu {
                newItems(in: nil)
            }
            .help("Ultramix's own library. Drop songs from Apple Music here to import them.")
    }

    /// The rows of one folder, or of the top. Not an OutlineGroup: that
    /// keeps to itself which folders are open, and a new playlist has to
    /// open the one it is made in.
    private func crateRows(_ nodes: [CrateNode]) -> AnyView {
        AnyView(ForEach(nodes) { node in
            if let children = node.children {
                DisclosureGroup(isExpanded: Binding(
                    get: { openFolders.contains(node.id) },
                    set: { if $0 { openFolders.insert(node.id) } else { openFolders.remove(node.id) } })) {
                    crateRows(children)
                } label: {
                    crateRow(node.crate)
                }
            } else {
                crateRow(node.crate)
            }
        })
    }

    private func crateRow(_ crate: Crate) -> some View {
        Label {
            if renaming == crate.id {
                CrateNameField(name: crate.name) { name in
                    if let name { library.editCrates { $0.rename(crate.id, to: name) } }
                    if renaming == crate.id { renaming = nil }
                }
            } else {
                Text(crate.name)
            }
        } icon: {
            Image(systemName: crate.isFolder ? "folder" : "music.note.list")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(dropLight(.crate(crate.id)))
        .badge(crate.isFolder ? 0 : crate.tracks.count)
        .tag(LibrarySource.crate(crate.id))
        // The list's own way to drag a row. `.draggable` takes the mouse
        // down before the list sees it, and clicks no longer select.
        .itemProvider { NSItemProvider(object: CrateDrag.payload(crate.id) as NSString) }
        .dropDestination(for: String.self) { items, _ in
            guard !crate.isFolder else { return move(items, into: crate.id) }
            return actions.addDropped(items, crate.id)
        } isTargeted: { light(.crate(crate.id), $0) }
        .contextMenu {
            if crate.isFolder {
                newItems(in: crate.id)
                Divider()
            }
            Button("Rename") { renaming = crate.id }
            let targets = library.crates.moveTargets(for: crate.id)
            Menu("Move To") {
                if crate.parent != nil {
                    Button("Top Level") { library.editCrates { $0.move(crate.id, into: nil) } }
                    if !targets.isEmpty { Divider() }
                }
                ForEach(targets, id: \.id) { target in
                    Button(target.path) { library.editCrates { $0.move(crate.id, into: target.id) } }
                }
            }
            .disabled(crate.parent == nil && targets.isEmpty)
            Divider()
            Button(crate.isFolder ? "Delete Folder…" : "Delete Playlist…") { actions.delete(crate.id) }
        }
    }

    /// Dragged playlists and folders into a folder, or to the top; false
    /// when there were none, or none could go there - a folder into itself.
    private func move(_ items: [String], into parent: UUID?) -> Bool {
        let ids = items.compactMap(CrateDrag.id)
        guard !ids.isEmpty else { return false }
        let moved = library.editCrates { crates in
            ids.map { crates.move($0, into: parent) }.contains(true)
        }
        if moved, let parent { openFolders.insert(parent) }
        return moved
    }

    private func light(_ target: LibrarySource, _ on: Bool) {
        if on { dropTarget = target } else if dropTarget == target { dropTarget = nil }
    }

    private func dropLight(_ target: LibrarySource) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.primary.opacity(dropTarget == target ? 0.18 : 0))
            .padding(.horizontal, -3)
    }

    /// New Playlist and New Folder, at the top or inside a folder.
    @ViewBuilder
    private func newItems(in parent: UUID?) -> some View {
        Button("New Playlist") { actions.create(false, parent) }
        Button("New Folder") { actions.create(true, parent) }
    }

    @ViewBuilder
    private var appleContent: some View {
        switch music.state {
        case .idle, .loading:
            // The seconds count, and after a while say why it may take so
            // long: a read that only says "Reading…" looks hung.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = music.loadingSince.map { Int(context.date.timeIntervalSince($0)) } ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(seconds >= 3 ? "Reading the Music library… \(seconds) s" : "Reading the Music library…")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    if seconds >= 10 {
                        Text("The Music app may be busy with its library - updating or syncing it. Ultramix waits for it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        case .denied:
            VStack(alignment: .leading, spacing: 4) {
                Text("Ultramix may not read the Music library. Allow it in System Settings › Privacy & Security › Media & Apple Music, then try again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Open System Settings") { music.openPrivacySettings() }
                    Button("Try Again") { music.reload() }
                }
                .controlSize(.small)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") { music.reload() }
                    .controlSize(.small)
            }
        case .loaded:
            Label("Songs", systemImage: "music.note")
                .badge(music.allSongs.count)
                .tag(LibrarySource.appleSongs)
                .contextMenu {
                    Button("Reload") { music.reload() }
                }
            if music.unlocated > 0 {
                Text("Finding song files… \(music.unlocated) left")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help("Music tells where each song lies one song at a time, slowly while it is busy. The list shown goes first; ✓ appears as songs are matched with the library.")
            }
            OutlineGroup(music.playlists, children: \.children) { playlist in
                Label(playlist.name, systemImage: playlist.symbol)
                    .tag(LibrarySource.applePlaylist(playlist.id))
                    .contextMenu {
                        let usable = playlist.songs.contains { music.songs[$0]?.block == nil }
                        Button(playlist.isFolder ? "Add Folder to Library" : "Add Playlist to Library") {
                            actions.importSongs(playlist.songs)
                        }
                        .disabled(!usable)
                        Button(playlist.isFolder ? "Import Folder as Playlists" : "Import as Playlist") {
                            actions.importAsCrates(playlist)
                        }
                        .disabled(!usable)
                    }
            }
        }
    }
}

/// A sidebar draws its symbols in the system's accent; these are grey.
private struct GreySymbolLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label { configuration.title } icon: { configuration.icon.foregroundStyle(.secondary) }
    }
}

/// The name of a playlist or folder, typed in its row: Return or a click
/// elsewhere takes it, Escape leaves the one it had.
private struct CrateNameField: View {
    let name: String
    /// The new name, or nil for none.
    let done: (String?) -> Void
    @State private var draft = ""
    @State private var finished = false
    /// Whether this one ever had the keyboard: the list keeps a second copy
    /// of a row that is never typed in, and its leaving must not write the
    /// old name over the new one.
    @State private var typed = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Name", text: $draft)
            .labelsHidden()
            .textFieldStyle(.plain)
            .focused($focused)
            .onAppear {
                draft = name
                // The row has to be in the window before it can take the
                // keyboard; the field then selects its whole text.
                DispatchQueue.main.async { focused = true }
            }
            .onSubmit { finish(draft) }
            .onExitCommand { finish(nil) }
            .onChange(of: focused) { was, now in
                if now { typed = true }
                if was, !now { finish(draft) }
            }
            // Scrolled away or folded in while typing.
            .onDisappear { if typed { finish(draft) } }
    }

    /// Once only: Return also ends the focus.
    private func finish(_ name: String?) {
        guard !finished else { return }
        finished = true
        done(name)
    }
}

/// What the list of sources is, with the buttons that add to it. A new
/// playlist goes into the folder that is selected, or beside the playlist
/// that is.
struct SourceTreeBar: View {
    let create: (_ folder: Bool) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text("Playlists")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button { create(false) } label: { symbol("text.badge.plus") }
                .help("New playlist")
                .accessibilityLabel("New Playlist")
            Button { create(true) } label: { symbol("folder.badge.plus") }
                .help("New folder for playlists")
                .accessibilityLabel("New Folder")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .frame(height: 26)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).frame(width: 24, height: 20).contentShape(Rectangle())
    }
}

/// "Add to Playlist": every playlist by its path, and a new one made of the
/// selection.
struct AddToCrateMenu: View {
    let crates: Crates
    let add: (UUID) -> Void
    let newCrate: () -> Void

    var body: some View {
        Menu("Add to Playlist") {
            Button("New Playlist", action: newCrate)
            let choices = crates.crateChoices()
            if !choices.isEmpty { Divider() }
            ForEach(choices, id: \.id) { choice in
                Button(choice.path) { add(choice.id) }
            }
        }
    }
}

/// The edge under the tree, dragged to give it more or less of the sidebar.
struct SourceTreeResizeHandle: View {
    @Binding var height: Double
    @State private var base: Double?

    static let range = 90.0...560.0

    var body: some View {
        ZStack {
            Divider()
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 36, height: 3)
        }
        .frame(height: 9)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    let start = base ?? height
                    if base == nil { base = height }
                    height = min(max(start + Double(value.translation.height), Self.range.lowerBound),
                                 Self.range.upperBound)
                }
                .onEnded { _ in base = nil }
        )
        .onHover { inside in
            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
        .accessibilityLabel("Resize the list of sources")
    }
}
