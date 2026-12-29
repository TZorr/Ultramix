//
//  HelpView.swift
//  Ultramix
//
//  The help window (Help › Ultramix Help, ⌘?): the basics of building a mix,
//  and every shortcut in one place.
//
//  A SwiftUI window rather than an Apple Help Book: a help book is a separate
//  HTML bundle that has to be rebuilt and re-registered on every change, and
//  the help viewer caches it so stubbornly that an updated page often does not
//  appear until the Mac restarts.
//
//  Keep it in step with the code: when a gesture or a key changes, the table
//  here changes with it.
//

import SwiftUI

enum HelpTopic: String, CaseIterable, Identifiable {
    case start, library, clips, tempo, automation, beatgrid, bounce, live, scanner, workspace, settings, shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .start: "Getting Started"
        case .library: "Library"
        case .clips: "Timeline and Clips"
        case .tempo: "Tempo"
        case .automation: "Automation"
        case .beatgrid: "Beatgrid and BPM"
        case .bounce: "Bounce"
        case .live: "Live"
        case .scanner: "BPM Scanner"
        case .workspace: "Working Directory"
        case .settings: "Settings"
        case .shortcuts: "Keyboard Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .start: "sparkles"
        case .library: "music.note.list"
        case .clips: "rectangle.split.3x1"
        case .tempo: "metronome"
        case .automation: "slider.horizontal.3"
        case .beatgrid: "waveform"
        case .bounce: "square.and.arrow.up"
        case .live: "dot.radiowaves.left.and.right"
        case .scanner: "tag"
        case .workspace: "externaldrive"
        case .settings: "gearshape"
        case .shortcuts: "command"
        }
    }
}

struct HelpView: View {
    @State private var topic: HelpTopic? = .start

    var body: some View {
        NavigationSplitView {
            List(HelpTopic.allCases, selection: $topic) { topic in
                Label(topic.title, systemImage: topic.symbol).tag(topic)
            }
            .windowSurface()
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text((topic ?? .start).title).font(.largeTitle.weight(.semibold))
                    content(topic ?? .start)
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle("Ultramix Help")
    }

    // MARK: - Topics

    @ViewBuilder
    private func content(_ topic: HelpTopic) -> some View {
        switch topic {
        case .start: start
        case .library: library
        case .clips: clips
        case .tempo: tempo
        case .automation: automation
        case .beatgrid: beatgrid
        case .bounce: bounce
        case .live: live
        case .scanner: scanner
        case .workspace: workspace
        case .settings: settings
        case .shortcuts: shortcuts
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("Ultramix builds a DJ mix on a beat-based timeline: two to six lanes, one tempo for the whole mix, and every transition audible while you shape it. The finished set is bounced to WAV or MP3.")
            HelpHeading("A mix in six steps")
            HelpSteps([
                "**Choose a working directory** when Ultramix starts. Everything for your mixes lives in it.",
                "**Add tracks** to the library: drop files or folders on it, or use + (⇧⌘I). Each track is analysed for tempo, bar one and key in the background.",
                "**Put tracks on the timeline**: drag them onto a lane, or double-click them to add each after the last. Clips snap to bar lines, so their beats line up.",
                "**Shape the transitions**: slide clips over each other on different lanes, then apply a transition (⇧⌘X) - Crossfade, Tape Fade, Filter Reveal and more - or draw volume, pan, low-pass and high-pass by hand.",
                "**Set the tempo**: each clip has a tempo point; drag it up or down, and the mix ramps between them.",
                "**Bounce** the mix (⌘B) to WAV or MP3.",
            ])
            HelpHeading("The window")
            HelpKeys([
                ("Toolbar", "Mix | Live; the transport - go to start, play, Rec - and one readout of bar, time and BPM, and beside it the output level in dBFS and LUFS-S, all in the middle; at the right the inspector switch."),
                ("Left", "The library, as a sidebar. The sidebar button in the toolbar shows and hides it."),
                ("Timeline bar", "Above the ruler: at the left the Move mode and, with an automation tool, how it draws; in the middle the **tool** (Clips, Volume, Pan, LPF, HPF); at the right Follow Playhead and zoom. In a narrow window the names get shorter and zoom goes; the mouse wheel, a pinch and + / − still zoom."),
                ("Overview", "The whole mix in a strip above the ruler, a thin row per lane, with a frame around what the timeline shows. Drag the frame to scroll, down and up to zoom in and out, or one of its edges; click beside it to go there; double-click for the whole mix, and again to go back. While the mix plays, Follow Playhead waits until the playhead is back in sight. View › Overview (⌥⌘O) or a right-click on it hides it."),
                ("Middle", "The ruler, the **tempo** lane (› folds it to a strip) and the lanes, numbered from **1**, each with mute (M), solo (S), its stems (›) and two knobs. A new mix starts with Lane 1 and 2; **+ Lane** under the last one adds another, up to six, and **− Lane** beside it removes the bottom lane while it is empty (two always stay). Click a lane's coloured edge to change its colour, drag the lower edge of its header to change its height. Lanes that do not fit are scrolled with the bar at the right or the mouse wheel over the headers; below the last one the space stays free."),
                ("Inspector", "The selected clip: Lock, Loop and Mute on top, then **Transition**, always open, with a picture of the one chosen; below it Tempo, Level, Key and Grid, each folded and opened by a click on its title. Beside the timeline on its left; View › Inspector on the Left off puts it at the window's right edge. Shown and hidden with the inspector button."),
                ("Songs", "At the foot of the inspector: the songs of the mix in the order they come in, with the time each one starts and ▶ at those that are playing. Click one to select its clip, double-click to go to it in the timeline; the playhead stays. Drag the edge above the list to make it higher, click its title to fold it."),
                ("Beatgrid drawer", "Opened under the timeline for one track, with its own header, controls, waveform, cue points and loop marking; E folds it to a bar and back, Done closes it. See Beatgrid and BPM."),
                ("Status line", "At the bottom: how many clips and how long the mix is, and what is selected."),
            ])
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("Imported songs are copied into the working directory and analysed for tempo, bar one and key. A pencil in the last column marks a tempo or bar one corrected by hand.")
            HelpKeys([
                ("Drop / +", "Add files or folders (MP3, AAC/M4A, WAV, AIFF, FLAC). + is in the toolbar above the library."),
                ("Double-click  /  Return", "Add the selected tracks the way the insert button at the foot of the library says, or click the button."),
                ("Insert button", "Its arrow opens where a track goes and how long the beatmix is. **At Playhead** and **At Next Cue Point**: out of the record playing. **After Selected Clip**: out of the one clip selected in the timeline, at its end, in the place of the one that followed. In all three the rest of the mix moves along, and one track goes in at a time; into an empty mix it simply goes in first. **At End of Mix**: any number of tracks, with a beatmix or as a **Cut**. **At End, Without Points**: 32 beats over the last clip, with no volume points - the way it is until you choose another."),
                ("Space (in the list)", "Play or stop the mix, as in the timeline. A click in the list gives it the keyboard: ↑ ↓, Return and Space act there until you click the timeline."),
                ("Drag onto a lane", "Add the track at that lane and position."),
                ("Search (⌘F)", "Every word you type, anywhere in artist, title and folder. Escape or ✕ clears it."),
                ("BPM range", "Tick BPM under the search to list only tracks from one tempo to the other, both included. Type a bound, or step it a whole BPM with ↑ ↓; changing a bound switches the range on. Unanalysed tracks are hidden while it is on. It starts off at every launch and remembers its bounds."),
                ("½× 2×", "Also list tracks whose half or double tempo is in the BPM range - a 62 BPM track for 122-125."),
                ("Around Selection", "Set the BPM range to ±2 BPM about the selected track's tempo and switch it on."),
                ("↑ ↓", "Step through the list; while a preview plays, each track is auditioned as you reach it."),
                ("Play (bottom)", "Preview the selected track; the slider seeks. Auditioning pauses the mix - unless Settings › Audio gives Audition an output of its own (headphones), where it plays beside the mix and the live set."),
                ("Right-click", "No Transition, Beatmix 4 to 64 (see Timeline and Clips › Beatmix), At Playhead: Beatmix 4 to 64 (one track), Edit Beatgrid…, Correct BPM…, Analyse Again (with the analyser chosen in Settings), Write BPM to File, Separate Stems / Delete Stems (see Timeline and Clips › Stems), Remove from Library."),
                ("Key", "The key the analysis hears, as its Camelot code and name (8A Am): the same number, or one either side with the same letter, mixes in key. Dimmed where another key fits almost as well. Click the header to sort round the wheel. It is an estimate - check by ear."),
                ("Right-click the header", "Show or hide columns: BPM, Time, Key, LUFS (the whole song's loudness, before any trim or gain) and Type (the file format). Drag a header to reorder, drag its edge to resize. Ultramix remembers the layout on this Mac."),
            ])
            HelpHeading("Playlists")
            HelpText("Playlists are your own lists of library tracks, kept in folders, in the list of sources above the table under **Ultramix Library**. A track can be in any number of playlists and stays one track in the library. Choose a playlist and the table lists its tracks in the order they came in; a click on a column header sorts them, and the search and the BPM range work as in the library. In the Live tab, Auto plays the playlist as it is listed. Playlists belong to the working directory (Ultramix Crates.json).")
            HelpKeys([
                ("Buttons above the list", "New playlist and new folder - in the folder selected, or beside the playlist selected. The name is typed in the row: Return takes it, Escape keeps the one it had. Also with a right-click on Ultramix Library."),
                ("Right-click a folder", "New Playlist or New Folder inside it, Rename, Move To, Delete Folder…"),
                ("Right-click a playlist", "Rename, Move To (a folder, or Top Level), Delete Playlist…. Deleting asks first when it holds tracks; the tracks stay in the library."),
                ("Drag a playlist or folder", "Onto a folder: into it. Onto Ultramix Library: back to the top level."),
                ("Drag onto a playlist", "Add tracks from the library, or songs from Apple Music - those not in the library yet are imported on the way."),
                ("Right-click tracks › Add to Playlist", "Into any playlist, or into a new one made of the selection. In a playlist: Remove from Playlist, which leaves the track in the library."),
                ("Remove from Library", "Takes the track out of every playlist as well."),
            ])
            HelpHeading("Apple Music")
            HelpText("Open **Apple Music** in the list of sources above the table to see the Music app's songs, folders and playlists; Ultramix asks once for access to your music. A song comes into a mix the way any file does: it is imported first - copied or read where it lies, as Settings › Library says - and analysed. Until then the BPM column shows Music's own figure, in grey. Not wanted? Switch it off in Settings › Library, and it is neither listed nor read.")
            HelpKeys([
                ("Double-click  /  Return", "A song already in the library (✓) goes into the mix the way the insert button at the foot of the library says; any other is imported."),
                ("Play (bottom)", "Preview the selected song, in the library or not: one not imported yet is read straight from its file in the Music library, without importing it. While a preview plays, ↑ ↓ audition each song as you reach it."),
                ("Drag onto Ultramix Library", "Import the dragged songs."),
                ("Drag onto a lane", "The song goes into the mix there. One not yet in the library is imported first and appears once its analysis is done; the status line under the timeline counts the songs on their way."),
                ("Right-click a song", "Add to Library, Show in Finder."),
                ("Right-click a playlist", "Add Playlist (or Folder) to Library: every song in it that can come in. Import as Playlist: the same, kept as a playlist of Ultramix's own in Music's order; a folder of playlists stays a folder."),
                ("Right-click songs › Add to Playlist", "Import them where needed and put them into a playlist."),
                ("Right-click Apple Music or Songs", "Reload, after changing the library in Music."),
                ("✓", "Already in the library; its tempo and key are Ultramix's own."),
                ("🔒", "Protected by an Apple Music subscription (DRM). Its audio cannot be read, so it cannot be analysed, stretched or bounced; buy it or use your own file."),
                ("☁︎", "Only in the cloud. Download it in Music first, then reload."),
            ])
            HelpHeading("Status icons")
            HelpKeys([
                ("●", "The track is in the mix (it cannot be removed from the library)."),
                ("✎", "Beatgrid corrected by hand."),
                ("?", "Low confidence (below 35 %) - worth checking the beatgrid."),
                ("⚠︎", "The file could not be read."),
            ])
        }
    }

    private var clips: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("In the **Clips** tool you arrange the mix. A clip is pinned by its bar one, which snaps to a bar line, so bars stay aligned whatever the intros hold. Two clips cannot overlap on the same lane.")
            HelpHeading("Mouse")
            HelpKeys([
                ("Click a clip", "Select it. The playhead stays where it is."),
                ("Click in empty space", "Move the playhead there, and clear the selection."),
                ("⇧-click", "Add a clip to the selection, or take it out."),
                ("Double-click a clip", "Open its track's beatgrid."),
                ("Drag a clip", "Move it - to the nearest step of the Move mode (a bar line in Full), and to another lane. The whole selection moves together, with the automation drawn on it. A locked clip, or one in the selection, does not move."),
                ("Drag a clip's edge", "Trim it, on quarter beats. On a looping clip the edge extends the loop."),
                ("Drag in empty space", "Nothing - no rectangle, and the playhead stays."),
                ("Drag a lane header's lower edge", "Make the lane higher or lower, with ⌥ all lanes; double-click the edge for the standard height. The heights are kept on this Mac, not in the mix."),
                ("Drag a clip past the top or bottom", "The lanes scroll along, to one that is out of sight."),
                ("Click or drag the ruler", "Move the playhead."),
                ("Click a lane's colour bar", "Choose the lane's colour from one of seven palettes - Classic, Standard, Pastel, Bold, Earthy, Neon, Grays -, from those used last, or any other from the colour well. Automatic goes back to the colour the lane has by its place; Automatic colours says which palette those come from, for the whole mix. Both are saved with the mix and undoable."),
                ("Right-click a clip or a stem row", "Selects it and offers Mute, Delete Volume, Delete Pan, Delete LPF, Delete HPF, Delete All Automation, Delete Transition, Separate Stems and Delete Stems, each with its key on the right (Settings › Shortcuts). On a stem row the automation deleted is that stem's; on a folded lane the clip's and its stems'; on an expanded lane the clip's own. Delete All Automation always means the whole clip with its stems. With several clips selected it applies to all of them. Delete Transition takes the clip's bar nearest the pointer. What is greyed out has nothing to delete."),
                ("Volume line, VOL PAN LPF HPF", "Every clip shows its volume as a line over the waveform. The small labels at the right of its title - or of a stem row - name the automation drawn there, whichever tool is chosen. The one the chosen tool edits is in the accent colour, like the tool itself in the timeline bar; a dot stands for them where there is no room."),
                ("Pinch", "Zoom."),
                ("Mouse wheel", "Zoom around the pointer: away from you zooms in, towards you out. ⇧ with the wheel scrolls sideways, as before; on a trackpad a sideways swipe scrolls, an up or down swipe zooms. Over the lane headers it scrolls the lanes."),
            ])
            HelpHeading("Keys")
            HelpKeys([
                ("⌫  /  ⌘⌫", "Delete the selected clips - with the automation drawn on them, including what lies over their trimmed-away part."),
                ("⌥⌫", "Delete only the automation drawn on the selected clips, including what lies over their trimmed-away part; the clips stay."),
                ("← →", "Scroll the timeline; ⇧ scrolls a whole screen."),
                ("⌥← ⌥→", "Move the selected clips a beat, whatever the Move mode; with ⇧ a bar, with ⌃ eight bars. With no clip selected, a locked clip among them, or no room there: nothing. With a transition bar picked they move the bar."),
                ("B  /  ⌘T", "Split the selected clips at the playhead, on the nearest beat."),
                ("⌘D", "Duplicate: to the lane below, above, or next to it."),
                ("L  /  ⌘L", "Loop on or off."),
                ("M  /  ⌃⌘M", "Mute the clip - or, with a stem row picked (expanded lane), only that stem."),
                ("⇧⌘X", "Apply the current transition to the selection's overlaps - or to every transition, with nothing selected."),
                ("Lock (inspector)", "Lock the selected clip: it cannot be dragged, nudged or moved to another lane, and its automation cannot be changed - no points placed, moved or deleted, no movements drawn, ⌥⌫ leaves it, a transition writes only the other clip, and a beatmix adds the next track without fading it. It shows a lock in its title. Trim, gain, tempo, loop, mute, split and delete still work. Saved with the mix; a split or duplicate keeps it. To guard only against moving clips, set Move to Off."),
                ("Move (timeline bar)", "What dragging a clip snaps to, for every clip: Off - dragging does not move clips; Free - any beat; Half - every half bar; Full - bar lines. Hold ⌘ while dragging to land on any beat for once. Remembered on this Mac."),
                ("Gain − / + (inspector)", "Make the selected clip quieter or louder, 1 dB per click, from −24 to +12 dB. 0 dB plays it as it is. The gain comes before the lane's volume, pan and filters, so fades drawn on it keep working, and a split or duplicate keeps it. A clip with a gain shows it in its title. With the loudness target on, the gain is an offset from the target."),
                ("Transpose − / + (inspector)", "Play the selected clip a semitone lower or higher, up to six either way. Its length, beatgrid and curves stay exactly as they are - only the pitch moves. Beside the number, the key it then plays in, as a Camelot code, when the track's key is known. The shift is rendered once in the background (a second or two for a track) and kept in the cache; until it is ready the clip plays unshifted, and a bounce waits for it. A split or duplicate keeps it, and the clip's title shows it."),
                ("Fine − / + (inspector)", "Tune the selected clip in cents, 5 per click, up to 50 either way - for a record a little off concert pitch, alone or on top of a key shift. Rendered together with the key shift, the same way; the Camelot code beside Transpose does not change."),
                ("Stems (› on the colour edge)", "Expands the lane: under each clip a row each for its drums, bass, vocals and everything else, with the stem's own waveform. Every automation tool works in a stem row exactly as in the clip's - draw volume, pan, a low-pass or high-pass on the vocals alone, select, delete, double-click to reset - and a stem row at rest plays the stem as it is. Click a stem row to pick it: Gain and Mute in the inspector then work on that stem (−24 to +12 dB). The clip's own row, on top, works on the four together, as before. Where the clip sits, its length, loop, tempo and key are the clip's - the stems move and change with it, and split and duplicate keep them. A song is separated only when you ask: click in the stem rows of a clip not yet separated, or right-click it › Separate Stems (Demucs, a neural network; a few seconds a song, once). The stems are kept in the working directory's Stems folder; right-click › Delete Stems frees the space. Without stems the clip plays the whole song, its title says \"not separated\", and a bounce separates what it needs first. Transitions and beatmixes write the clip's own row only. Stem rows are bounced; LUFS and Match measure the whole clip."),
                ("M / S in a stem row", "Mute or solo that stem for every clip on the lane - the drums of everything on lane 1, say. Solo works across the mix, as a lane's does: while any stem is soloed, only soloed stems are heard, on every lane. On top of a clip's own stem mute and the lane's M and S; saved with the mix and undoable. A song not yet separated is separated when a switch needs its stems. A silent stem's row is grey, with a yellow M and its name struck through; a folded clip shows D B V O under its title, the silent ones yellow."),
                ("Loudness (inspector)", "How loud the selected clip plays: integrated loudness (EBU R128) of the part of the song it plays, trims included, with the gain it plays with. The lane's volume, pan and filters are not included. It follows every gain step and trim at once."),
                ("Match (inspector)", "Set the gain, to the whole dB, so the clip is as loud as the clip it mixes out of - the one on another lane playing where it starts - or, with none, the clip that ended last before it. Muted clips are skipped. One undo step; at the end of the gain range it gets as close as it can. Off while the loudness target is on."),
                ("Loudness target (Settings)", "Optional: every clip plays at one loudness, −14 LUFS unless you type another, to 0.1 dB and within −24 … +12 dB of gain. Playback and bounce follow it; the gains in the mix are kept, so switching it off brings them back. It belongs to this Mac, not to the mix."),
                ("LUFS-S (toolbar)", "Short-term loudness of the output while playing: the last 3 seconds, after the limiter. It reads about 4 dB below the inspector's loudness, because a lane without drawn volume rests at −4 dB - headroom for several lanes summed - and the inspector leaves the lane out."),
            ])
            HelpText("The plain keys (Space, Tab, B, L, M, + and −, ⌫, arrows) act while the timeline has focus - click it first. Everything is undoable with ⌘Z.")
            HelpHeading("Transitions")
            HelpText("Where a clip on one lane comes in while a clip on another lane is still playing, a transition covers exactly that overlap. Pick one under Transition in the inspector or in Clip › Transition; the picture above the list shows it: how loud the two records are, in their lanes' colours, and a line for each filter or pan that moves. **Apply Transition** in the inspector or ⇧⌘X applies the current one - to the selected clip's overlaps, or to every transition with nothing selected.")
            HelpKeys(TransitionStyle.allCases.map { ($0.title, $0.summary) })
            HelpText("A transition is written as ordinary volume, pan, low-pass and high-pass points you can reshape afterwards. It replaces the points of those kinds inside the overlap - including ones you drew there - so switching from one transition to another leaves nothing of the first behind.")
            HelpText("Every transition and beatmix leaves a bar in the **Transitions** strip under the ruler. Drag in empty strip to draw one over two overlapping clips (the current transition is written there); drag a bar's ends or the whole bar to move it - its style is written again over the new range, and the old range is cleared. A beatmix stays a beatmix: its three volume points go along, and both records keep the level they have beside it. Click the ⌄ on a bar, or right-click the bar, for its panel: every style in sight, the bar's own in the accent colour, and Delete Transition. The panel stays open after a click, so you can try one style after the other. A picked bar also shows its style, its start and end - to the beat, ⇧ to the bar - and Delete in the inspector. There, **Custom** sets the bar's moves one by one, grouped by Volume, Filter (low-pass, high-pass) and Pan, each for the outgoing and the incoming track; changing a single move of a style makes the bar Custom with the style's other moves kept, and a custom bar keeps its moves when it is moved. Select a bar and press Delete to remove it together with every volume, pan, low-pass and high-pass point inside its range, on every lane; the curves either side stay. A bar's ends stick to the edges of the overlap and to bar lines when they come near, and land on whole beats elsewhere; hold ⌘ to place them freely on sixteenths. ⌥← ⌥→ move a picked bar a beat, with ⇧ a bar, with ⌃ eight bars.")
            HelpText("Zoomed out, a bar too narrow for its picture and name becomes a line, still exactly as long as the transition, with a tag under it that carries them and the ⌄. Take hold of the ends of the line, a little outside it too, and drag the tag to move the whole. Where the next transition is too near, the tag shows less, or is left out. **Double-click** a bar or its tag to zoom in on the transition, and again to go back.")
            HelpHeading("Beatmix")
            HelpText("A beatmix adds a track and makes its transition in one go. Right-click tracks in the library and choose a Beatmix length. No Transition, in the same list, puts the track right after the end instead. Several tracks are chained in the library's order, as one undo step.")
            HelpKeys(BeatmixLength.allCases.map { ($0.title, $0.summary) })
            HelpText("The end of the mix is where the music ends, not the file: silence at the end of a track (below −70 LUFS) does not count, unless the clip loops or is trimmed before it. The beatmix ends on the last bar line the last clip's music reaches, and the new clip's bar one lands where it starts, on another lane. Each clip gets three volume points on whole beats: the outgoing clip goes from its level down by 6 dB and is cut to silence at the end; the incoming clip starts 6 dB below its level and rises to it. Reshape the points by hand, or replace them with a transition (⇧⌘X).")
            HelpText("At Playhead: Beatmix 4 to 64 (library right-click, one track) puts the track into the mix at the playhead instead of at the end. The beatmix starts on the next four-bar line of the record playing there, counted from its bar one and at least one bar ahead, so it can be chosen while the mix plays. The new track's bar one lands there, on another lane. The playing record gets the same three points and is trimmed where the beatmix ends. Every clip that starts later moves by whole bars, so the rest of the mix follows the new track as it followed the old one. The new track also fades out into the next clip, with the same three points: from that clip's bar one to the last bar line of the new track's music.")
        }
    }

    private var tempo: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("The mix has one tempo map. Each clip has a **tempo point** in the tempo strip: the tempo the mix reaches there. Between points the tempo ramps, changing only on beat boundaries, and every clip follows through pitch-preserving time-stretching.")
            HelpKeys([
                ("Drag a point up / down", "Change its tempo, 0.1 BPM per point; with ⇧, 0.01 BPM."),
                ("⌥-drag a point", "Move it to another bar inside its clip."),
                ("Double-click a point", "Back to the track's own tempo."),
                ("Click in the strip", "Set where the ramp into the next point begins - a ◆ on the nearest bar. Until there the old tempo holds."),
                ("Drag a ◆", "Move the ramp start."),
                ("Double-click a ◆", "Remove it: the ramp runs from the previous point again."),
                ("At its point (inspector)", "Type the tempo for the selected clip's point, then Return. The arrow beside it goes back to the track's native tempo."),
                ("Native", "Go back to the track's own tempo."),
                ("Master (lock)", "Left of the tempo strip. Type a tempo and lock it: the whole mix plays at that one tempo, and every point shows it. Dragging any point then moves the master. Unlock, and each point has its own tempo back. Locking while a live set plays is refused, like any edit that would change what has played."),
            ])
            HelpText("A ramp start belongs to its clip and moves with it.")
            HelpText("A clip is marked when the mix asks it to play below half or above double its own tempo - beyond what stretching does well.")
        }
    }

    private var automation: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("Choose **Volume**, **Pan**, **LPF** or **HPF** as the tool to draw on a clip. Automation belongs to the clip and exists only inside it: it moves with the clip, to another lane too, is copied with it, and is deleted with it. Outside every clip a lane rests at −4 dB, centre, both filters out. A point dragged past a clip's edge stops on the edge. Trimming a clip hides the automation over the cut-off part, and extending the clip again brings it back. **LPF** is a low-pass: at the top it is open, lower down it closes towards 90 Hz. **HPF** is a high-pass: at the bottom it is off, higher up it cuts from below, up to 12 kHz. A clip can have both - a band. (Mixes saved before 2026-09-21 had one filter for both; they open without it.)")
            HelpHeading("Recording the knobs")
            HelpText("Switch on **Rec** (the red circle beside Play, or ⌘R) and play the mix: a lane knob you turn - with the mouse or a MIDI controller - writes its movement into the clip under the playhead on its lane, as LPF, HPF, Pan or Volume points over the lane's whole range. It writes while you turn it, and half a second after you stop it lets go and the curve returns to what was drawn there before (Touch). Only inside a clip; a locked clip is not written. While Rec is on you hear the knobs through the automation they write, and when the mix stops the knobs you turned go back to neutral, so nothing counts twice. One run from Play to Stop is one Undo.")
            HelpHeading("Nodes")
            HelpKeys([
                ("Click on a clip", "Place a point, on sixteenth notes. Hold ⌘ to place it freely. A click beside a clip places nothing."),
                ("Drag a point", "Move it, within its clip."),
                ("Drag in empty space", "Select points with a rectangle - across several clips, too."),
                ("⌫", "Delete the selected points and movements."),
                ("⌥-click a point", "Delete it."),
                ("Double-click a point", "Reset it to its resting value: −4 dB, centre, filter out."),
            ])
            HelpHeading("Step, Sine, Triangle")
            HelpKeys([
                ("Drag on a clip", "Draw a repeating movement across the range you drag, cut to the clip. Where you start and where you end set its two levels."),
                ("Period", "The length of one cycle, from 1/16 to bars."),
                ("⇧-drag", "Select with a rectangle."),
                ("⌥-click a movement", "Delete it."),
            ])
            HelpText("Inside a movement's range the movement wins over points.")
        }
    }

    private var beatgrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("Open the beatgrid editor from the library (**Edit Beatgrid…** at the bottom, or right-click › Edit Beatgrid…), from a clip (double-click it, or **Edit Beatgrid…** in the inspector), or with **⌘E** (Clip › Edit Beatgrid…), which opens the clip or the library track you picked last - a track not yet in the mix too - and pressed again folds the drawer away and back. It opens as a drawer under the timeline, so the mix stays in sight; drag the bar on its top edge to make it taller. **E**, ⌘E, or dragging the top edge well down folds it to a one-line bar that keeps the track, the mark and the span - click the bar or press E again to bring it back. **Done** or Escape closes it.")
            HelpText("The drawer's header names the track, the analyser and how confident it was (the dot is green from 80 %, yellow from 50 %, red below), and whether the grid was **edited by hand**. Every change is saved as a correction at once and the mix follows. The **Analysis** menu runs the analysis again near the mix's tempo or near the track's - this replaces the correction - opens Correct BPM…, or with **Revert to Analysis** goes back to the grid as analysed.")
            HelpText("**Analyser (Settings › Library).** *Beat This!* is the default: it runs a neural network (Beat This!, CPJKU, small model, MIT) that decides the tempo, whether a beat is on or off the beat, and bar one; the kick fit of the Ultramix analysis then places the lines. *Ultramix* is the app's own analysis on its own, without the network. The choice applies to songs imported afterwards, to right-click › Analyse Again and to the **Analysis** menu's Re-analyse; songs already analysed keep their grid. The drawer's header names the analyser that made the grid.")
            HelpKeys([
                ("Click", "Select the nearest gridline (yellow). **Play** starts on it, and ← → step a beat. Play stops the timeline."),
                ("Cycle", "With a stretch marked, Play goes round it until stopped. While it plays, ← → move the stretch's start a beat, ⌥← ⌥→ its end; with ⇧ a bar. The loop follows at once."),
                ("⌥-click a kick", "Put bar one there."),
                ("Window", "How much of the song the strip shows, either side of the middle: ±2, ±5, ±15 or ±30 seconds, picked above the strip. Changing it holds the spot being played, or the middle of the view."),
                ("Center", "Center Playhead, between Play and Cycle: show the spot of the song that lies under the timeline's playhead. Available while a clip of this song is there."),
                ("Marks", "The legend above the strip names them: bar lines strong, beat lines faint, bar 1 in amber. Along the bottom, the kicks the analyser hears: a faint tick on the grid, a red dot where a kick sits beside it. A row of red dots means bar one or the tempo is off. A kick that is quiet in the bass - a filtered intro - may get no mark."),
                ("Grid fit (under the waveform)", "The whole track, eight bars a cell: green where the kicks sit on the grid, yellow and red as they move off it, grey where there is no steady kick. It is also the overview: the frame is the part shown above; click or drag to move it."),
                ("Align to Kicks", "Shown when the kicks sit early or late on the whole track and moving bar one would put clearly more of them on the lines: moves bar one onto them."),
                ("Intro warning", "Shown when the kicks sit beside the grid at the start, for at least 24 bars, before the grid fits - an intro played differently or in another tempo. **Show** goes there."),
                ("Drift warning", "Shown when the kicks move away from the grid part way through and stay away - a tempo change or an edit. One tempo per track cannot follow it; fit the grid to the part you mix. **Show** goes there."),
                ("Tempo", "Type a tempo and apply it with Return; Escape discards it. Nothing changes while you type, and a change of more than a quarter asks first. − and + nudge it 0.01 BPM, with ⇧ 0.1."),
                ("Bar 1 at", "− and + move bar one 1 ms, with ⇧ 10 ms."),
                ("Shift grid ◀ 1 beat  /  1 beat ▶", "Move bar one a whole beat - when the grid's one is really the two."),
                ("Metronome", "Click along with the preview to hear the grid."),
                ("Analysis › Re-analyse near", "Analyse again, searching only close to the mix's tempo or the track's."),
            ])
            HelpHeading("Cue points")
            HelpText("Up to eight marks per song, saved with the track: where the next record comes in. Press **1**…**8** to set one where the song is - what is being heard while it plays, the selected gridline while it does not - and press the same number again to go there; **⌥1**…**⌥8** takes one away, and so does ⌥-clicking its button. Drag a flag along the top of the strip to move it. They are set by hand and no analysis ever writes them.")
            HelpText("To use one: select the next track in the library and pick **At Cue: Beatmix N** from its right-click menu, or from the Return menu at the bottom of the library. The beatmix starts at the next cue point of the record being mixed out of - the one playing at the playhead, or the one the mix ends on - rounded to that record's nearest bar line and at least a bar ahead of the playhead. Everything else is the beatmix at the playhead: the old record is cut where the beatmix ends and the rest of the mix follows.")
            HelpHeading("Loops")
            HelpText("Drag across the waveform, or the bar above it, to mark a stretch; drag its ends to resize it, drag the middle of the bar to move it, and **I** and **O** set its start and end where the song is. It snaps to gridlines, with ⌥ for the spot itself. A click on the empty bar clears it.")
            HelpText("**Loop at End** and **Loop at Playhead** then put that stretch into the mix as a looping clip, repeated as often as **Repeat** says, with the beatmix length chosen last in the library. The loop is an ordinary clip: its edges can be dragged, its automation drawn, and ⇧⌘X replaces its transition. The mark itself is not saved - it belongs to the loop being made, not to the record.")
            HelpHeading("How the analysis decides")
            HelpKeys([
                ("Tempo", "Measured from the whole track and fitted through the kicks, to about a millisecond. A measured tempo within a hair of a whole or half BPM - one that moves the grid's ends by 10 ms or less and fits as well - is taken as that round tempo: 127 rather than 126.997."),
                ("Octave", "Half and double tempo are the same pulse to the analysis. In a near tie it leans to the middle of the dance range, so a fast track (174) can come out at half, and a slow one at double. Correct BPM puts it right."),
                ("Bar one", "Where the kick starts to play steadily, and which beat after it brings the most change - bass and chords move on the one. ◀ Beat / Beat ▶ fixes a one that landed on the two."),
                ("Key", "From the notes of the whole track against the 24 keys; see Library › Key."),
                ("New versions", "When an update improves the analysis, tracks are analysed again at launch. Corrections made by hand are kept."),
            ])
            HelpHeading("Correct BPM")
            HelpText("For a tempo an octave out - 87 where the song is 174, or 180 where it is 90. Play the song, tap along on every beat for a few seconds with **T** or the Tap button, and the measured tempo is offered at half, as it is and at double, with the one nearest your taps already chosen. ÷2 and ×2 step by hand; Return uses it.")
            HelpHeading("BPM into the files")
            HelpText("File › Write BPM to All Files writes the tempo into the songs in the working directory - an MP3's ID3 tag to two decimals, an M4A's tag as a whole number. Write BPM to Original Files… does the same to the files you imported from. Nothing else in the files changes, and it only happens on command.")
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("Ultramix › Settings… (⌘,), in five tabs: **Appearance**, **Audio** (Audio Output, Loudness), **MIDI**, **Library** (Songs, Audio Cache, Beat Detection) and **Shortcuts**. The tab used last opens again. The settings belong to this Mac, not to a working directory: the same drive on another Mac does not repaint the app there, nor play its mixes at another level.")
            HelpHeading("Appearance")
            HelpText("System, light or dark, and the accent colour. Ultramix draws the tempo curve, the selection rectangle and everything selected with this colour, and tints its own controls with it. The menu bar and the system's own panels keep the system colour. With Transparent window switched off, the library, the inspector, the toolbar and the bars are drawn solid, so what lies behind the window no longer tints them.")
            HelpText("**Clip Fill**, **Grid Strength** and **Lane Tint** set how solid the timeline draws its clips' background, its bar and beat lines, and each lane's colour behind its clips. Less fill lets the grid show through and the waveform stand out; it ends at 75 %, because the waveform has the clip's own colour. The strip with a clip's name always has the lane's full colour, grey while the clip is muted. A Lane Tint of 0 % leaves the lanes neutral. Default puts these three back.")
            HelpText("**Selected Clips** is the colour of a selected clip's border: the accent - the default -, its lane's, or one of your own; the clip itself keeps its lane's colour. **Library Text** writes the library's songs and the Apple Music list in the system's size or smaller, with lower rows.")
            HelpHeading("Audio Output")
            HelpKeys([
                ("Interface", "The audio interface both outputs are on. System Output follows the output chosen in System Settings - the default."),
                ("Main Mix", "The stereo pair for the mix and the live set."),
                ("Audition", "The stereo pair for the library, the beatgrid editor and the BPM scanner - headphones, typically."),
            ])
            HelpText("On the same output nothing changes: an audition pauses the mix, and none plays over a running live set. On different outputs you audition in the headphones while the mix or the live set plays on; playing the mix no longer stops an audition. The mix and the live set still never play at once - both are on the main output. An interface that is unplugged falls back to the system output on 1–2 and is used again when it is back.")
            HelpHeading("Loudness")
            HelpText("Each clip plays at the target's integrated loudness, −30 to −5 LUFS, measured over the part of its song it plays. The gain − / + buttons then shift a clip from the target, and Match is off. The gains in the mix are kept: switch this off and they play as before. A bounce made on this Mac uses it; the mix file does not store it.")
            HelpHeading("MIDI Controller")
            HelpText("Every lane header has two knobs; Settings lists them for all six lanes a mix can have. Each one is a Low-Pass, High-Pass, Pan or Volume, chosen here or in its right-click menu, and shows the value 0…127 its controller sends. They act while the mix or the live set plays, on top of the clip automation - except while Rec is on, when they write it instead (see Automation); a bounce never hears them and a mix never stores them, and they start where they do nothing at every launch: Low-Pass and Volume at 127, High-Pass at 0, Pan at 64.")
            HelpKeys([
                ("Controller", "Tick the MIDI inputs to listen to. A ticked controller that is unplugged is picked up again when it is back. Rescan looks again."),
                ("Learn", "Click Learn beside a knob, then move a control on the controller: its CC number and channel are the knob's from now on. A CC learned for one knob is taken from any other. The × forgets it."),
                ("Function", "A knob that gets a new function starts where that function does nothing. The controller's own knob then jumps the first time it is moved."),
                ("In the lane header", "Drag a knob up or down to turn it; double-click puts it back where it does nothing."),
            ])
            HelpHeading("Library")
            HelpText("On, every song is copied into the Audio folder: the working directory holds everything, and the drive works on another Mac. Off, songs outside the working directory are read where they lie - no second copy when they are on the same drive already. They must stay there then: their decoded audio is given back under the cache limit and decoded again from the original, and the permission to read them belongs to this Mac. A song moved on the same drive is still found. The import panel can change this for one import; songs already imported stay as they are.")
            HelpText("**Keep every song decoded** takes the cache limit away: every song is decoded to 32-bit float once and kept, so nothing is decoded and nothing is given back while the music plays - the steadiest playback the drive allows. It applies to every song, copied or read where it lies. Switching it on decodes the whole library in one go, with a bar at the foot of the window and a Stop; it asks first and says how many songs and how many gigabytes. The song files themselves are never touched - the decoded audio is a bare stream of samples and carries no tags, so titles and tempos stay where they belong. Switching it off puts the chosen size back, and what is over it is given back as before.")
            HelpHeading("Audio Cache")
            HelpText("Every song is decoded once to 32-bit float for analysis and playback - about 10 MB a minute, eight times the song file - and kept in the working directory's Cache folder. Above the size chosen the songs used longest ago give their decoded audio back; it is decoded again, in under a second, when the mix, the live set or the library needs it. Songs in the open mix and live set are always kept, even above the limit. Waveforms and loudness stay either way.")
            HelpText("The choice is greyed out while every song is kept decoded: nothing is given back then, so the size decides nothing.")
            HelpHeading("Beat Detection")
            HelpText("Used for songs imported from now on and for Analyse Again. Beat This!, the default, is a neural network (CPJKU, small model) that decides the tempo, the beat and bar one; Ultramix's kick fit then places the lines. It answers the musical questions - half or double tempo, on or off the beat, which beat is the one - that the kick fit alone cannot. Songs already analysed keep their grid, and a grid corrected by hand is never replaced.")
            HelpHeading("Shortcuts")
            HelpText("Every action with its keys; the field on top searches names and keys. An action can have two: one with ⌘, which the menu bar shows and which works everywhere in the Mix tab, and one without, which works while the timeline has the focus. A few - deleting one kind of automation, for example - have none until you give them one.")
            HelpKeys([
                ("Click a key or +", "Then press the new key. ⌫ takes the key away, Esc leaves it as it was."),
                ("A key in use", "Goes to the new action; the line at the bottom says which action has lost it. Keys that belong to macOS (⌘Q, ⌘C, ⌘V …) are refused."),
                ("↺  /  Reset All", "Back to the keys Ultramix came with - of one action, or of all."),
            ])
        }
    }

    private var bounce: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("File › Bounce Mix… (⌘B) renders the mix with the same engine as playback, faster than real time, and shows the file in Finder when it is done. Muted and soloed lanes are bounced the way you hear them.")
            HelpKeys([
                ("WAV", "16-bit with dither."),
                ("MP3", "320 kbps constant bit rate, with a gapless tag. The ceiling drops to −1 dB."),
                ("Mastering limiter", "Threshold raises the mix, Ceiling caps every peak; release follows the music unless you set it."),
            ])
            HelpText("The settings are remembered. Bounces go to the working directory's Bounces folder by default.")
        }
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("The Live tab holds a set of its own beside the mix: the same timeline, the same beatmixes, and nothing piles up. It holds at most three clips, lets go of what has played, and is never saved.")
            HelpKeys([
                ("Mix | Live  (⌘1 / ⌘2)", "Switch tabs with the toolbar switch or the Transport menu, at any time. Each tab keeps its own document; the live set plays on while you look at or edit the mix."),
                ("One output", "While the live set plays, the mix cannot be played - both would be heard on the main output. Playing the live set pauses the mix. Tracks cannot be auditioned either, unless Audition has an output of its own in Settings › Audio: then you audition in the headphones while the set plays on."),
                ("Three clips", "The one playing and the ones waiting to its right - two during a beatmix, one waiting. A fourth is refused until the oldest has played; so is a split or a duplicate that would make four. Add as in a mix: a beatmix at the end, At Playhead, double-click, or drag onto a lane. At Playhead where nothing plays - stopped before the first track, or between two - adds the track at the end with the same beatmix."),
                ("Auto (under the library)", "Whenever nothing waits in the set, the next track of the list as it is on screen - its sort, search and BPM range - goes in with a Beatmix 4 - one bar over the end of the playing track, so there is no pause - and the set never runs empty. It takes the one after the track added last, skips tracks in the set, and never starts a set by itself. Next: shows what it will take. At the end of the list it switches itself off. Off at every launch."),
                ("BPM order", "Sorts the list by tempo, slowest first, so Auto goes up the tempo scale. Switching it off brings the previous sort back; clicking a column header switches it off."),
                ("Tempo while it plays", "Adding a track never changes the tempo of what has already played: a beatmix glides to the new tempo from the next bar, and No Transition and Auto keep each song at its own tempo and step where the new one begins."),
                ("▶ in a lane header", "A clip on that lane is heard at the playhead - two during a beatmix. It shows which lane is playing, wherever the rows have moved it; in a mix too."),
                ("Lane order", "A lane goes to the very bottom the moment it is empty - when its track is let go of, deleted or dragged to another lane - and the others move up in their order. So the next beatmix lands in the row right under the last track, and adding a track moves nothing. A lane keeps its name, colour, mute and solo; only its position changes."),
                ("Letting go", "A bar after a clip ends it leaves the timeline, and the set moves back by whole bars so the beats start again from a small number. The tempo and the sound do not change, and the picture stays where it was. Undo starts over each time."),
                ("When the set ends", "Stopped after the last clip, the set is empty again, ready for the next track."),
                ("Not in Live", "New, Open, Save and Bounce belong to the mix and work in its tab. Quitting asks only about the mix."),
            ])
        }
    }

    private var scanner: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("File › Scan Files for BPM… (⇧⌘B) opens a window of its own. Drop songs, folders or a selection from Music on it, and the tempo is measured and written into the files where they are - nothing is copied, no library and no working directory needed.")
            HelpKeys([
                ("Drop / Choose Files…", "Add songs to scan."),
                ("Sort by BPM", "Tempo groups in a playlist stand out."),
                ("Double-click", "Correct the tempo by tapping; the tag is rewritten."),
                ("Measure tagged files again", "Off: songs that already carry a BPM keep it."),
                ("Right-click", "Correct BPM…, Show in Finder."),
            ])
            HelpText("Music keeps its own copy of what a song's tags said and does not read the file again by itself, so a tempo written afterwards may not show there straight away.")
        }
    }

    private var workspace: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("Ultramix asks for a working directory every time it starts - the last one is preselected - and File › Switch Working Directory… changes it. Paths are stored relative to it, so the same drive works on another Mac.")
            HelpKeys([
                ("Ultramix Library.json", "The library: tracks, tempo and key analysis, corrections."),
                ("Audio", "Copies of the imported songs."),
                ("Mixes", "Saved mixes (.ultramix). File › Open Mix lists them, newest first."),
                ("Bounces", "WAV and MP3 exports."),
                ("Stems", "Songs separated into drums, bass and vocals, kept so they are separated once."),
                ("Cache", "Decoded audio, waveforms and loudness - safe to delete; it is rebuilt."),
            ])
            HelpText("**Eject an external drive before unplugging it.** Ultramix closes the working directory when the drive is ejected; pulling the cable while a mix is open can crash it.")
            HelpText("Appearance, transparency, accent colour, the beat analyser, the loudness target and the shortcuts are in Settings (⌘,) and stay with the Mac.")
        }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 14) {
            HelpText("These are the keys Ultramix comes with. Those of the transport, the timeline and the menus can be changed in **Settings › Shortcuts**; keys without ⌘ work while the timeline has the focus.")
            HelpHeading("Transport")
            HelpKeys([
                ("Space", "Play / Pause"),
                ("⌘R", "Rec on / off: record the lane knobs (Mix tab)"),
                ("Home", "Go to start"),
                ("⌘1  /  ⌘2", "Mix tab / Live tab"),
                ("Tab  /  ⇧Tab", "Next / previous tool: Clips, Volume, Pan, LPF, HPF"),
                ("+  /  −", "Zoom in / out (numeric keypad or main keys); hold to repeat"),
                ("⌥⌘O", "Show or hide the overview"),
                ("E  /  ⌘E", "Edit the beatgrid of the selected clip or library track; again folds the drawer"),
            ])
            HelpHeading("Clips tool")
            HelpKeys([
                ("⌫  or  ⌘⌫", "Delete selected clips and their automation, trimmed part included"),
                ("⌥⌫", "Delete only the selected clips' automation, trimmed part included"),
                ("← →", "Scroll"),
                ("⇧← ⇧→", "Scroll a whole screen"),
                ("⌥← ⌥→", "Move selected clips, or the picked transition, a beat"),
                ("⇧⌥← ⇧⌥→", "The same by a bar"),
                ("⌃⌥← ⌃⌥→", "The same by eight bars"),
                ("⌘ while dragging", "Land on any beat, whatever the Move mode"),
                ("Double-click a transition", "Zoom in on it, and back"),
                ("B  or  ⌘T", "Split at playhead"),
                ("⌘D", "Duplicate"),
                ("L  or  ⌘L", "Loop"),
                ("M  or  ⌃⌘M", "Mute clip"),
                ("⇧⌘X", "Apply the current transition"),
                ("⇧-click", "Add to the selection"),
            ])
            HelpHeading("Automation tools")
            HelpKeys([
                ("⌫", "Delete selected points and movements"),
                ("⌥-click", "Delete one point or movement"),
                ("Double-click", "Reset a point"),
                ("⌘ while placing", "Place without snapping"),
                ("⇧-drag", "Select (Step, Sine, Triangle)"),
            ])
            HelpHeading("Tempo strip")
            HelpKeys([
                ("Drag", "Change tempo, 0.1 BPM per point"),
                ("⇧-drag", "Change tempo, 0.01 BPM per point"),
                ("⌥-drag", "Move the tempo point"),
                ("Double-click a point", "Reset to the track's own tempo"),
                ("Drag a point, master locked", "Change the master tempo"),
                ("Click", "Set a ramp start ◆"),
                ("Double-click a ◆", "Remove the ramp start"),
            ])
            HelpHeading("Files and editing")
            HelpKeys([
                ("⌘N", "New Mix"),
                ("⌘O", "Open…"),
                ("⌘S  /  ⇧⌘S", "Save  /  Save As…"),
                ("⇧⌘I", "Add Tracks to Library…"),
                ("⇧⌘B", "Scan Files for BPM…"),
                ("⌘B", "Bounce Mix…"),
                ("⌘Z  /  ⇧⌘Z", "Undo  /  Redo"),
                ("⌘,", "Settings"),
                ("⌘?", "This help"),
            ])
            HelpHeading("Library and beatgrid")
            HelpKeys([
                ("↑ ↓", "Step through the library"),
                ("T", "Tap in Correct BPM"),
                ("Return", "Use the chosen tempo / Done"),
                ("← →", "Beatgrid editor: select the gridline before / after"),
                ("1 … 8", "Beatgrid editor: set a cue point, or go to it"),
                ("⌥1 … ⌥8", "Beatgrid editor: take that cue point away"),
                ("I  /  O", "Beatgrid editor: mark begins / ends here"),
                ("P", "Beatgrid editor: play from the selected gridline, or round the stretch with Cycle"),
                ("← →  /  ⌥← ⌥→", "Beatgrid editor, Cycle playing: move the stretch's start / end a beat (⇧: a bar)"),
                ("E", "Fold the beatgrid editor down to a bar, and back - or drag its top edge well down"),
                ("Esc", "Close the beatgrid editor"),
            ])
        }
    }
}

// MARK: - Building blocks

private struct HelpHeading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .padding(.top, 8)
    }
}

/// A paragraph. The text is a localized key so `**bold**` renders.
private struct HelpText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(LocalizedStringKey(text))
            .fixedSize(horizontal: false, vertical: true)
            .lineSpacing(2)
    }
}

private struct HelpSteps: View {
    let steps: [String]
    init(_ steps: [String]) { self.steps = steps }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1).")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 18, alignment: .trailing)
                    HelpText(step)
                }
            }
        }
    }
}

/// Two columns: what you press or where, and what it does.
private struct HelpKeys: View {
    let rows: [(String, String)]
    init(_ rows: [(String, String)]) { self.rows = rows }

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(verbatim: row.0)
                        .fontWeight(.medium)
                        .frame(minWidth: 150, alignment: .leading)
                    HelpText(row.1)
                }
                Divider().gridCellUnsizedAxes(.horizontal)
            }
        }
    }
}
