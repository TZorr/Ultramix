//
//  InsertBar.swift
//  Ultramix
//
//  The button at the foot of the library that puts the selection into the
//  mix: what Return and a double-click do, said in full, in the accent
//  colour. The arrow beside it opens where the track goes and how long the
//  beatmix is (LibraryAddMode); the choice can be made before a track is.
//
//  A song from Apple Music that is not in the library yet has to come in
//  first, and then the button says that instead.
//

import SwiftUI

struct InsertBar: View {
    let session: MixSession
    /// The selected library tracks, and how many selected songs are not in
    /// the library but can come in.
    let tracks: [UUID]
    var songs = 0
    /// Narrow: the Return sign goes, so the words can stay.
    let compact: Bool
    /// What Return does.
    let activate: () -> Void

    @State private var choosing = false
    /// Just put in: said on the button for a moment, since the clip may be
    /// out of sight on the timeline.
    @State private var inserted: Task<Void, Never>?
    @Environment(\.accent) private var accent

    private var mode: LibraryAddMode { session.libraryAddMode }
    private var imports: Bool { tracks.isEmpty && songs > 0 }

    private var refusal: String? {
        if imports { return nil }
        if tracks.isEmpty { return "Select a track to put into the mix." }
        return session.refusal(adding: tracks, mode: mode)
    }

    var body: some View {
        let label = AppAccent.label(on: accent)
        let refusal = refusal
        HStack(spacing: 0) {
            Button(action: insert) {
                HStack(spacing: 9) {
                    Image(systemName: inserted != nil ? "checkmark" : imports ? "plus" : "arrow.down.to.line")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 18)
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    if !imports {
                        Text(mode.lengthTitle).monospacedDigit().fixedSize()
                    }
                    if !compact {
                        Image(systemName: "return")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 26, height: 20)
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(label.opacity(0.5)))
                            .accessibilityHidden(true)
                    }
                }
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .opacity(refusal == nil ? 1 : 0.55)
            }
            .buttonStyle(InsertButtonStyle())
            .disabled(refusal != nil)
            .help(refusal ?? (imports ? "Import the selected songs from Apple Music (Return)"
                              : "\(mode.title) (Return or double-click)"))
            Rectangle().fill(label.opacity(0.35)).frame(width: 1)
            Button { choosing.toggle() } label: {
                Image(systemName: choosing ? "chevron.down" : "chevron.up")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 38)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(InsertButtonStyle())
            .accessibilityLabel("Insert options")
            .help("Where the track goes, and the length of the beatmix")
        }
        .foregroundStyle(label)
        .frame(height: 38)
        .background(accent.opacity(refusal == nil ? 1 : 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .popover(isPresented: $choosing, arrowEdge: .top) {
            InsertOptions(session: session) { choosing = false }
        }
        .onDisappear { inserted?.cancel() }
    }

    private var title: String {
        if imports { return songs == 1 ? "Add to Library" : "Add \(songs) to Library" }
        return (inserted != nil ? "Inserted " : "Insert ") + mode.position.phrase
    }

    private func insert() {
        let before = session.document.clips.count
        choosing = false
        activate()
        guard session.document.clips.count > before else { return }
        inserted?.cancel()
        inserted = Task {
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { inserted = nil }
        }
    }
}

/// Lighter under the pointer, darker while pressed: the ground is the bar's.
private struct InsertButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.black.opacity(0.18)
                        : hovering && enabled ? Color.white.opacity(0.12) : .clear)
            .onHover { hovering = $0 }
    }
}

/// Where the track goes, and how long the beatmix is.
private struct InsertOptions: View {
    let session: MixSession
    let close: () -> Void

    var body: some View {
        let mode = session.libraryAddMode
        VStack(alignment: .leading, spacing: 2) {
            heading("Insert position")
            ForEach(LibraryAddMode.Position.allCases) { position in
                PositionRow(position: position, isOn: mode.position == position) {
                    session.libraryAddMode = mode.moved(to: position, length: session.insertLength)
                    close()
                }
            }
            Divider().padding(.vertical, 8)
            heading("Mix length")
            HStack(spacing: 5) {
                ForEach(BeatmixLength.allCases) { length in
                    Button {
                        session.libraryAddMode = mode.with(length)
                        if length != .noTransition { session.insertLength = length }
                    } label: {
                        Text(length == .noTransition ? "Cut" : "\(length.beats)")
                            .monospacedDigit()
                            .frame(minWidth: 22)
                    }
                    .buttonStyle(LibraryButtonStyle(isOn: mode.length == length, height: 28))
                    .disabled(!mode.position.allows(length))
                    .accessibilityAddTraits(mode.length == length ? .isSelected : [])
                    .help(length == .noTransition
                          ? "No transition: the track starts after the end of the mix. Only at the end."
                          : "\(length.beats) beats, \(length.beats / Clip.beatsPerBar) bars")
                }
            }
        }
        .padding(12)
        .fixedSize()
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.bottom, 3)
    }
}

private struct PositionRow: View {
    let position: LibraryAddMode.Position
    let isOn: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 14)
                    .opacity(isOn ? 1 : 0)
                Text(position.title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hovering ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(position.summary)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
