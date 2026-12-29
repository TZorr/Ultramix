//
//  SongListPanel.swift
//  Ultramix
//
//  The songs of the mix in the order they come in (SongList), at the foot of
//  the inspector: a click picks a song, a double-click brings it into view on
//  the timeline. The playhead stays where it is - the list can be used while
//  the mix plays. The heading folds the list, the line above it makes it
//  higher; both are remembered on this Mac.
//

import SwiftUI

/// The inspector's column: the inspector, and the songs under it.
struct InspectorPane: View {
    let session: MixSession
    let library: Library

    var body: some View {
        VStack(spacing: 0) {
            ClipInspector(session: session, library: library)
                .frame(maxHeight: .infinity)
            SongListPanel(session: session, library: library)
        }
    }
}

struct SongListPanel: View {
    let session: MixSession
    let library: Library

    @AppStorage("songListHeight") private var height = 190.0
    @AppStorage("songListFolded") private var folded = false
    @State private var base: Double?

    static let range = 60.0...700.0

    var body: some View {
        let entries = SongList.entries(session.outline, grids: session.grids)
        VStack(spacing: 0) {
            if folded { Divider() } else { handle }
            Button { folded.toggle() } label: {
                HStack(spacing: 6) {
                    Text("Songs").fontWeight(.semibold)
                    Spacer(minLength: 4)
                    Text("\(entries.count)")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Image(systemName: folded ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 10)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 18)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(folded ? "Show the songs of the mix in their order" : "Fold the list of songs away")
            .accessibilityValue(folded ? "collapsed" : "expanded")
            if !folded {
                list(entries)
                    // Gives way to the inspector in a low window.
                    .frame(minHeight: 0, maxHeight: height)
            }
        }
    }

    private var handle: some View {
        ZStack {
            Divider()
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 36, height: 3)
        }
        .frame(height: 9)
        .contentShape(Rectangle())
        .pointerStyle(.rowResize)
        // In window coordinates: the line moves with the height it sets.
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    let start = base ?? height
                    if base == nil { base = height }
                    height = min(max(start - Double(value.translation.height), Self.range.lowerBound), Self.range.upperBound)
                }
                .onEnded { _ in base = nil }
        )
        .accessibilityLabel("Resize the list of songs")
    }

    @ViewBuilder
    private func list(_ entries: [SongList.Entry]) -> some View {
        if entries.isEmpty {
            Text("No songs in the mix yet")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Which songs are heard is asked for here and handed to the rows
            // as a plain value: a TimelineView's child only redraws when its
            // inputs change.
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let beat = session.isPlaying ? session.playheadBeat() : nil
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            row(index + 1, entry, playing: beat.map { !entry.muted && $0 >= entry.start && $0 < entry.end } ?? false)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private func row(_ number: Int, _ entry: SongList.Entry, playing: Bool) -> some View {
        SongRow(number: number, title: library.track(entry.trackID)?.displayName ?? "Missing track",
                time: Self.clock(session.tempo.seconds(atBeat: max(0, entry.start))),
                color: LaneStyle.color(entry.lane, session.outline), lane: entry.lane, muted: entry.muted, playing: playing,
                selected: entry.clips.contains(where: session.selection.contains)) {
            session.selection = Set(entry.clips)
        } jump: {
            session.selection = Set(entry.clips)
            session.reveal = MixSession.Reveal(clip: entry.id)
        }
    }

    static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded(.down))
        return whole >= 3600 ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
                             : String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

private struct SongRow: View {
    let number: Int
    let title: String
    let time: String
    let color: Color
    let lane: Int
    let muted: Bool
    let playing: Bool
    let selected: Bool
    let pick: () -> Void
    let jump: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            ZStack(alignment: .trailing) {
                Text("\(number)").opacity(playing ? 0 : 1)
                Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(color).opacity(playing ? 1 : 0)
            }
            .foregroundStyle(.secondary)
            .frame(width: 20, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 14)
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(muted ? .secondary : .primary)
            Spacer(minLength: 4)
            Text(time).foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .padding(.trailing, 8)
        .frame(height: 24)
        .background(Color.primary.opacity(selected ? 0.16 : hovering ? 0.07 : 0), in: .rect(cornerRadius: 5))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // Together, not one after the other: a click must not wait for a
        // second one that may come.
        .gesture(TapGesture(count: 2).onEnded { jump() })
        .simultaneousGesture(TapGesture().onEnded { pick() })
        .help("\(title) - Lane \(LaneStyle.number(lane)), at \(time)\(muted ? ", muted" : ""). Double-click to go there on the timeline")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { jump() }
    }
}
