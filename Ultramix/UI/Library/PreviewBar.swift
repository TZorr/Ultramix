//
//  PreviewBar.swift
//  Ultramix
//
//  Under the library's table: the selected track to listen to, with where it
//  is and how loud, and its beatgrid. What puts it into the mix is the
//  InsertBar below.
//

import SwiftUI

/// The quiet buttons and fields of the library: a flat ground of their own,
/// so what can be clicked is seen without the frame of a push button.
struct LibraryButtonStyle: ButtonStyle {
    /// Switched on, as the selected one of several.
    var isOn = false
    var height: CGFloat = 26
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: height)
            .foregroundStyle(isOn ? Color(nsColor: .windowBackgroundColor) : Color.primary)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color.primary.opacity(isOn ? 0.85 : configuration.isPressed ? 0.2 : 0.1)))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
    }
}

/// Audition the selected track.
struct PreviewBar: View {
    let session: MixSession
    let library: Library
    let trackID: UUID?
    /// A song from Apple Music not in the library: auditioned from its file.
    var song: AppleMusicSong? = nil
    /// In a narrow sidebar the beatgrid button gives up its words and the
    /// volume its speaker, so the title keeps some room.
    let compact: Bool
    @AppStorage(PreviewPlayer.volumeKey) private var volumeDB = 0.0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let item = item
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    playButton(item)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item?.title ?? "No track selected")
                            .fontWeight(.medium)
                            .foregroundStyle(item == nil ? .secondary : .primary)
                        Text(item == nil ? "Select one to preview it" : item?.artist ?? " ")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    volume
                    Button {
                        if let id = trackID { session.beatgridRequest = BeatgridRequest(id: id) }
                    } label: {
                        if compact { Image(systemName: "ruler") } else { Text("Beatgrid") }
                    }
                    .buttonStyle(LibraryButtonStyle())
                    .fixedSize()
                    .disabled(trackID.flatMap { library.track($0) }?.state != .done)
                    .accessibilityLabel("Beatgrid")
                    .help("Edit the selected track's beatgrid in the drawer under the timeline")
                }
                position(item)
            }
        }
        .onChange(of: volumeDB, initial: true) { session.preview.volumeDB = PreviewPlayer.storedVolumeDB() }
    }

    /// What there is to listen to: a library track, or a song read straight
    /// from its file.
    private struct Item {
        let id: UUID
        let title: String
        let artist: String?
        let duration: Double
        /// Why it cannot be played; nil when it can.
        var refusal: String?
        let play: (Double) -> Void
    }

    private var item: Item? {
        if let id = trackID, let track = library.track(id) {
            return Item(id: id, title: track.title, artist: track.artist,
                        duration: max(track.durationSeconds, 0.001),
                        refusal: track.state == .done ? nil : "The track is not analysed yet") {
                session.audition(id, fromSeconds: $0)
            }
        }
        if let song {
            let id = song.previewID
            return Item(id: id, title: song.title, artist: song.artist, duration: max(song.seconds, 0.001),
                        refusal: song.block?.reason) { from in
                Task {
                    // Its file may not be known yet: looked up first.
                    guard let located = await AppleMusicSource.shared.locate([song.id]).first,
                          located.block == nil, let url = located.url else { return }
                    session.auditionFile(url, id: id, fromSeconds: from)
                }
            }
        }
        return nil
    }

    private func playButton(_ item: Item?) -> some View {
        let preview = session.preview
        let playing = item != nil && preview.isPlaying && preview.trackID == item?.id
        let loading = item != nil && session.pendingAudition == item?.id
        return Button {
            guard let item else { return }
            if playing {
                preview.stop()
            } else {
                // On from where it was stopped, unless that was the end.
                item.play(preview.trackID == item.id && preview.positionSeconds < item.duration ? preview.positionSeconds : 0)
            }
        } label: {
            ZStack {
                Circle().fill(Color.primary.opacity(0.12))
                if loading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 13))
                }
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(item == nil || item?.refusal != nil || loading)
        .opacity(item == nil || item?.refusal != nil ? 0.4 : 1)
        .accessibilityLabel(playing ? "Pause the preview" : "Play the preview")
        .help(item?.refusal ?? (playing ? "Pause the preview" : "Preview the selected track"))
    }

    private func position(_ item: Item?) -> some View {
        let preview = session.preview
        let loaded = item != nil && preview.trackID == item?.id
        let duration = item?.duration ?? 1
        let now = loaded ? min(preview.positionSeconds, duration) : 0
        return HStack(spacing: 8) {
            Text(LibraryTime.text(now)).frame(minWidth: 28, alignment: .leading)
            Slider(value: Binding(get: { now }, set: { preview.seek(toSeconds: $0) }), in: 0...duration)
                .controlSize(.mini)
                .disabled(!loaded)
                .accessibilityLabel("Preview position")
            Text(item.map { LibraryTime.text($0.duration) } ?? "–").frame(minWidth: 28, alignment: .trailing)
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }

    /// How loud auditioning is, on top of the lanes' resting level - some
    /// masters are far louder than a mix held to a loudness target.
    private var volume: some View {
        HStack(spacing: 3) {
            if !compact {
                Image(systemName: volumeDB > -10 ? "speaker.wave.3" : volumeDB > -20 ? "speaker.wave.2" : "speaker.wave.1")
                    .foregroundStyle(.secondary)
                    .frame(width: 20, alignment: .leading)
            }
            Slider(value: $volumeDB, in: PreviewPlayer.volumeRange)
                .controlSize(.mini)
                .frame(width: compact ? 48 : 64)
                .accessibilityLabel("Preview volume")
        }
        .help("Preview volume: \(volumeDB < -0.05 ? "−" : "")\(String(format: "%.0f", abs(volumeDB))) dB")
    }
}

/// A length as the library writes it: 6:07.
enum LibraryTime {
    static func text(_ seconds: Double) -> String {
        "\(Int(seconds) / 60):\(String(format: "%02d", Int(seconds) % 60))"
    }
}
