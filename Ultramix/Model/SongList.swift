//
//  SongList.swift
//  Ultramix
//
//  The songs of a mix in the order they come in, for the list at the foot of
//  the inspector (SongListPanel): which clips belong to which entry, and when
//  each begins.
//
//  A song split into pieces that follow on from each other is one entry - one
//  record, whatever was cut out of it. The same song coming back after it was
//  gone is another.
//

import Foundation

nonisolated struct SongList {
    struct Entry: Identifiable, Equatable, Sendable {
        /// The first of its clips.
        let id: UUID
        let trackID: UUID
        let lane: Int
        let start: Double
        fileprivate(set) var end: Double
        fileprivate(set) var clips: [UUID]
        /// None of its clips is heard.
        fileprivate(set) var muted: Bool
    }

    /// Pieces of a song this near to each other still follow on: edges land
    /// on quarter beats.
    static let gap = 0.25

    static func entries(_ document: MixDocument, grids: GridLookup) -> [Entry] {
        let placed = document.clips.compactMap { clip in
            grids(clip.trackID).map { (clip: clip, geometry: ClipGeometry(clip: clip, grid: $0)) }
        }
        .sorted { ($0.geometry.start, $0.clip.lane) < ($1.geometry.start, $1.clip.lane) }
        var entries: [Entry] = []
        for (clip, geometry) in placed {
            if let last = entries.lastIndex(where: { $0.trackID == clip.trackID }),
               geometry.start <= entries[last].end + gap {
                entries[last].end = max(entries[last].end, geometry.end)
                entries[last].clips.append(clip.id)
                entries[last].muted = entries[last].muted && clip.muted
            } else {
                entries.append(Entry(id: clip.id, trackID: clip.trackID, lane: clip.lane, start: geometry.start,
                                     end: geometry.end, clips: [clip.id], muted: clip.muted))
            }
        }
        return entries
    }
}
