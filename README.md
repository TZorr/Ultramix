# Ultramix

<img src="Ultramix/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png" width="128" align="right" alt="Ultramix icon: a neon cassette with ULTRAMIX on its label">

> **Ultramix is the original project, developed and maintained by
> [T'Zorr](https://github.com/TZorr).** Its official source is
> [github.com/TZorr/Ultramix](https://github.com/TZorr/Ultramix), and new
> versions come out on its
> [releases page](https://github.com/TZorr/Ultramix/releases). If you are
> reading this in another repository, you are looking at a fork.

A native macOS DJ mix editor: build a complete mix on a beat-based timeline
before the party, hear every transition while you shape it, and bounce the
finished set to WAV or MP3.

![The Ultramix window: the library sidebar with the search field, the tempo range and the playlists above the songs, the insert button at its foot; beside it the inspector for a transition, with a picture of the beatmix handover, its moves for volume, filters and pan, and its start and end, and below that the three songs of the mix in their order; above the timeline the overview, with a frame around the part shown; on the timeline two blue songs on lane 1 and an orange one on lane 2 between them, while the tempo rises from 118.31 to 121.30 BPM and falls again, and free space below the lanes; the transitions as bars above them, the second with its panel open, with every style by Fade, Filter, Stereo and Other, and Delete Transition; at the bottom the beatgrid editor with the waveform of a song, its bars numbered, and a bar that shows how well the grid fits](screenshot.png)

Swift, SwiftUI and AVFoundation, Apple Silicon only.

```
No SignUp
No User Profiling
No Tracking
No Cookie Banners
No Terms & Conditions
No Paywalls
No Ads
No Data Mining
```

Your files, your machine. Ultramix opens no network connection of any kind,
has no account, no telemetry and no plugins, and never writes to a song file
unless you ask it to.

## What it does

- **The window** — the library as a sidebar on the left, then the inspector
  for whatever is picked - a clip, with its transition and a picture of it on
  top, then tempo, level, key and grid, or a transition bar - and the timeline beside it; View ›
  Inspector on the Left off moves the inspector to the right edge.
  The toolbar's middle holds the transport, one readout of bar, time and
  BPM, and the output level in dBFS and LUFS-S. The Move mode, the
  tool, Follow Playhead and zoom sit in a bar right above the ruler; a status line
  runs along the bottom. Library and inspector can each be put away, and
  Settings › Appearance can draw the window without transparency, and sets
  how solid the timeline's clips, grid lines and lane tint are, what marks a
  selected clip and how large the library's text is. A
  double-click on the title bar fills the screen between menu bar and Dock,
  as System Settings › Desktop & Dock says.
- **Library** — import files or whole folders (MP3, AAC/M4A, WAV, AIFF,
  FLAC). Every track is analysed in the background for tempo, beatgrid and
  first downbeat, and gets a peak/RMS waveform. **⌘F** searches it, and a
  tempo range narrows it. The button at its foot puts the selected track into
  the mix, as Return does: at the playhead, at the next cue point, after the
  clip selected in the timeline or at the end, with a beatmix of 4 to 64 beats.
- **Apple Music** — the Music app's songs, folders and playlists as a tree
  above the library, read-only. Songs are imported like any file, one by
  one or a whole playlist at a time, and then analysed. Only songs with a
  file of their own can come in: a song from an Apple Music subscription is
  protected (DRM), and one only in the cloud has no file yet; both are
  listed, dimmed, with the reason. Not using Music? Settings › Library
  hides it from the sidebar.
- **Playlists** — your own lists of library tracks, in folders you name, in
  the tree above the library; the buttons over it make new ones. Drag tracks
  onto a playlist, or right-click › Add to Playlist, and playlists into
  folders; a playlist from Music comes in as one of your own (a folder of
  them as a folder). A playlist lists its tracks in the order they came in
  until a column header sorts them, and Live's Auto plays it as listed.
- **Two beat analysers** — Settings › Library. *Beat This!*, the
  default, adds a neural network (small model, 8 MB, run on the Mac's own
  Neural Engine) that decides the tempo, whether a beat is on or off the
  beat and which beat is the one; the Ultramix kick fit then places the
  lines. *Ultramix* is that kick fit on its own. The choice applies to songs
  imported afterwards and to Analyse Again, and no song already analysed
  changes.
- **BPM into the files** — File › Write BPM to All Files puts the measured
  (or corrected) tempo into the songs themselves: a TBPM frame in an MP3's
  ID3 tag, to two decimals, and a `tmpo` atom in an M4A, whole numbers as
  that format allows. Every other tag in the file is left exactly as it was.
  *Write BPM to Original Files…* does the same to the files the songs were
  imported from, once you point it at the folder they live in, and the
  import panel can tick the originals along as each track is analysed.
  Only on command, never on its own.
- **BPM scanner** — File › Scan Files for BPM… opens a window of its own.
  Drop songs, folders or a selection straight out of Music on it and their
  tempo is measured and written into their own tags, where they lie: nothing
  is copied, no library is involved, and no working directory is needed. The
  list sorts by tempo, which is what picking records out of a playlist wants.
  A song that already carries a BPM is listed with it and skipped, unless
  you ask for it to be measured again. Double-click a song to correct its
  tempo by hand (see *Correct BPM*); the tag is rewritten.
- **Correct BPM** — for a tempo the analysis got an octave wrong (174 where
  the song is 87). Play the song, tap along on every beat for a few seconds,
  and the measured tempo is offered at half, as it is and at double, with
  the one nearest your taps preselected; ÷2 and ×2 step through by hand.
  In the beatgrid editor, the library's context menu and the BPM scanner.
- **Beatgrid editor** — a drawer under the timeline, opened for one track
  (**Edit Beatgrid…** in the inspector or the library, or **⌘E** for the
  clip or library track picked last) and draggable taller, with the mix
  still in sight; **E** folds it to a one-line bar and back without losing
  anything. Its header names the analyser and how confident it was, and
  whether the grid was edited by hand; the **Analysis** menu analyses again
  near the mix's tempo or the track's, or reverts to the analysis. When
  analysis needs help: tempo and bar one as one field each, stepped to the
  hundredth or the millisecond (⇧ coarser), Correct BPM, a kick clicked for
  bar one, the downbeat shifted by a beat. Corrections are yours;
  re-analysis never overwrites them. A legend names the waveform's marks:
  bar lines strong, beat lines faint, bar 1 in its own colour, and a red dot
  under every kick that sits beside the grid. The window shows a fixed span
  — ±2, ±5, ±15 or ±30 seconds — and the grid-fit bar under it, green where
  the kicks sit on the lines, is the overview to drag it along the song.
  **Play** stops the timeline; with **Cycle** it goes round the marked
  stretch, and ← → / ⌥← ⌥→ move its ends a beat (⇧: a bar) while it plays.
- **Cue points** — up to eight marks per song, set with **1**…**8** where the
  song is, pressed again to go there, **⌥1**…**⌥8** to take one away. They
  say where the next record comes in: **At Cue: Beatmix N** in the library's
  right-click menu, or **At Next Cue Point** at its insert button, starts the beatmix at the next cue of the record
  being mixed out of, on that record's nearest bar line. Saved with the track,
  never written by an analyser.
- **Loops** — drag across the waveform to mark a stretch (**I** and **O** set
  its ends); **Loop at End** and **Loop at Playhead** put it into the mix as a
  looping clip, repeated as often as **Repeat** says, with the beatmix length
  chosen last in the library. The loop is an ordinary clip afterwards: trim it, draw on
  it, replace its transition.
- **Timeline** — numbered stereo lanes: a mix starts with Lane 1 and 2,
  **+ Lane** adds more up to six, and **− Lane** takes the bottom one away
  while it is empty. Each lane has its own colour - click its
  colour edge to choose another from seven palettes. Clips are pinned by their first
  downbeat and snap to bar lines, so bars stay aligned whatever the intros
  hold. **⌥← / ⌥→** move the selected clips a beat, with **⇧** a bar, with
  **⌃** eight bars, and **⌘** while dragging lands on any beat. Trim, split, duplicate, loop and mute clips; everything is undoable.
  The mouse wheel zooms around the pointer (⇧ scrolls sideways), as do a
  pinch and **+** / **−**. Drag the lower edge of a lane's header to make the
  lane higher or lower (**⌥**: all lanes); lanes that do not fit scroll with
  the bar at the right or the wheel over the headers.
- **Overview** — the whole mix in a strip above the ruler, with a frame
  around what the timeline shows: drag it to scroll, down and up to zoom,
  click beside it to go there, double-click for the whole mix and back.
  **⌥⌘O** hides it.
- **Song list** — at the foot of the inspector, the songs in the order they
  come in, with their start times; a double-click goes to the clip.
- **One tempo map** — each clip sets the tempo the mix reaches at its tempo
  point, and the mix ramps between them. The tempo changes only on beat
  boundaries, where the transient hides it, and every clip follows it through
  pitch-preserving time-stretching.
- **Master tempo** — type a tempo at the head of the tempo lane (which folds
  to a thin strip when it is not needed) and click
  the lock: the whole mix plays at that one tempo, and every tempo point sits
  on it; dragging any point moves the master. Unlock, and each point has its
  own tempo back - the lock never overwrites them.
- **Key shift** — **Transpose − / +** in the inspector plays a clip up to six
  semitones higher or lower, showing the Camelot code of the key it then plays
  in, and **Fine − / +** tunes it in steps of 5 cents, up to 50 either way, for
  a record a little off concert pitch. The length, the beatgrid and every
  curve stay exactly as they are; only the pitch moves. Each shift is rendered
  once in the background, a second or two per song, with a Swift port of
  Signalsmith Stretch, and kept in the cache; until it is ready the clip plays
  unshifted, and a bounce waits for it.
- **Stems** — the arrow on a lane's colour edge expands it: under each clip a row
  each for its drums, bass, vocals and everything else, with the stem's own
  waveform. Every automation tool works in a stem row as in the clip's own -
  a fade on the vocals alone, a low-pass on the drums, pan on the bass - and
  picked on a stem row, Gain and Mute (and **M**) work on that stem; the
  clip's own row works on the four together. Each stem row has its own **M**
  and **S** for every clip on the lane; solo works across the mix, as a
  lane's does, so a stem soloed anywhere leaves only soloed stems heard. A
  silent stem's row turns grey, and a folded clip marks its silent stems.
  Where the clip sits, its length,
  tempo and key stay the clip's, so the stems always add up to the song. A
  song is separated only when you ask - a click in a clip's stem rows, or
  right-click › Separate Stems - with Demucs v4 as a Core ML model, a few
  seconds a song, once, and the stems are kept in the working directory. A
  bounce separates what it needs first.
- **Transition bars** — every transition and beatmix gets a bar in a strip
  under the ruler, like a cycle range in a DAW. Drag its ends or the whole bar
  and the transition is written again there; the ⌄ on the bar, or a
  right-click, opens a panel with every style, which stays open to try one
  after the other. Zoomed out, a short transition keeps its picture, name and
  ⌄ on a tag under its bar, and a double-click zooms in on it and back;
  delete it and every point inside its range goes, on every lane. A picked
  bar shows in the inspector: which two records it hands over between, its
  style, its start and end to the beat, and Delete.
- **Custom transitions** — besides the nine styles, a transition can be
  made move by move, grouped by **Volume**, **Filter** (low-pass, high-pass)
  and **Pan**, each chosen for the outgoing and the incoming record: an
  equal-power or a late fade, a low-pass closing deep on the way out, the
  next record coming in from the right. The styles are made of the same
  moves, so changing one move of a style keeps the rest of it. A custom bar
  keeps its moves when it is dragged.
- **Automation** — volume (fader taper), pan, low-pass and high-pass on each
  clip, as exact nodes or as drawn step/sine/triangle gestures. **Rec**
  records the lane knobs into the clip under the playhead while the mix
  plays (Touch). The volume shows as a line over every waveform, below the
  strip in the lane's colour that carries the clip's name, and small
  VOL, PAN, LPF and HPF labels on a clip or stem row name what is drawn
  there, whichever tool is chosen; the kind the tool edits is in the accent
  colour. A right-click deletes one kind of it, all
  of it, or the transition.
- **Shortcuts** — Settings › Shortcuts lists every action with its keys, one
  with ⌘ and one without; click a key and press another. Menus show the keys
  as they are set.
- **Lane knobs** — two knobs in every lane header, each a low-pass,
  high-pass, pan or volume, turned by mouse or by a MIDI controller
  (Settings › MIDI: pick the inputs, Learn a CC per knob). They
  act on playback in the Mix and Live tabs, on top of the automation; a
  bounce never hears them and a mix never stores them.
- **Live** — a tab of its own beside the mix (⌘1 / ⌘2) plays a set on the
  same timeline, with the same beatmixes, that never piles anything up: at
  most three clips (the one playing and the ones waiting), and a bar after a
  clip ends it is let go of and the set moves back by whole bars. The tempo
  map takes the clock time of that point as its origin, so the sound does not
  change by a sample. An empty lane drops to the bottom the moment it is
  empty and the others move up. The set plays on while the mix is edited, and
  is never saved. **Auto** keeps it from running empty: whenever nothing
  waits, the next track of the library list as shown goes in with a
  Beatmix 4, so there is no pause (optionally in BPM order). Adding while the
  set plays never changes the tempo of what has already played.
- **Bounce** — the same renderer as playback, faster than real time, to
  16-bit WAV with dither or 320 kbps MP3, with an optional look-ahead
  mastering limiter.

## Working directory

Ultramix keeps everything for your mixes in one folder you choose — for
example on an external drive. It asks which one to use every time it starts
(the last one is preselected), and **File › Switch Working Directory…**
changes it later.

```
<Working directory>/
  Ultramix Library.json   the library: tracks, analysis, corrections
  Ultramix Crates.json    your playlists and folders
  Audio/                  copies of the imported songs
  Mixes/                  saved mixes (.ultramix)
  Bounces/                WAV and MP3 exports
  Stems/                  separated stems (Apple Lossless), kept
  Cache/                  decoded audio, key shifts, waveforms — safe to delete
```

Imported songs are **copied** into `Audio/`, and every path is stored
relative to the folder, so the same drive works on another Mac.
If your songs already live on the same drive, switch off **Settings ›
Library › Copy imported songs into the working directory** (or untick it in
the import panel): songs outside the working directory are then read where
they lie. They must stay there — a song moved on the same drive is still
found, one deleted or renamed elsewhere is not — and the permission to read
them belongs to this Mac, so on another Mac only copied songs play. Each
working directory has its own library; app settings (appearance, zoom,
bounce settings) stay on the Mac.

The decoded audio in `Cache/` is about 10 MB per minute of music. It is kept
under a size limit (**Settings › Library › Audio Cache**, 5 GB by default): above it,
the songs used longest ago give their decoded audio back, and it is decoded
again — in under a second — when a mix, the live set or the library needs
it. Songs in the open mix and live set are always kept. A clip with a key
shift adds a rendered copy of its song, the same size; it counts towards the
limit with that song and goes with it.

A separated song keeps its drums, bass and vocals in `Stems/` for good -
about 10 MB per minute of music, the rest being the song less those three -
so it is separated once. To play, they are decoded into the cache like the
song, three times its size, and given back under the limit with it.
Right-click › Delete Stems frees the space.

On a drive with room, **Settings › Library › Keep every song decoded** takes
the limit away: every song is decoded once and kept, so nothing is decoded and
nothing is given back while the music plays. Switching it on decodes the whole
library in one go, with a progress bar and a Stop, and says first how many
songs and how many gigabytes that is. The song files are never touched — the
decoded audio is a bare stream of samples and carries no tags — and switching
it off puts the chosen size back.

**Eject the drive before unplugging it.** Ultramix closes the working
directory cleanly when the drive is ejected. Pulling the cable without
ejecting while a mix is open can crash the app, because the decoded audio
is read straight from the drive.

## Privacy

Ultramix is an offline application. It has no network code, contacts no
server, collects no analytics and stores nothing outside your Mac and the
working directory you pick.

This is enforced, not just promised: the app runs in the macOS sandbox and
is built without the network entitlement, so it *cannot* open an outgoing
connection even if it tried. Its entitlements are the sandbox itself,
read-write access to the files and folders you pick, and read-only access to
your music folder — nothing else. The Music library itself is read only
when you open Apple Music in the sidebar, and macOS asks you first; hidden
in Settings › Library, it is never read at all.

App settings live in the normal macOS preferences for the app; the library,
your mixes and the cache live in the working directory you chose. Song files
are only ever written when you ask for a BPM to be written into them, and
then only the BPM tag changes.

A saved mix (`.ultramix`) is plain JSON and carries no security-scoped
bookmarks, so passing one to somebody else hands over no hidden trace of
your Mac. It does name the songs it uses: paths relative to the working
directory for copied songs, and the full path for a song you chose to keep
where it lies (**Settings › Library › Copy imported songs**, off). If a mix
is going to leave your machine, import with copying on.

## Build

Requirements: macOS 26.5, Xcode 26.

```
./build_dmg.sh                # Release build → /Applications → .dmg
./build_dmg.sh --no-install   # build and package only
Verification/run.sh           # the verification harness (-O for Release)
```

There is no test target. `Verification/main.swift` is compiled with the
model, analysis, engine and export sources and checks them against values
worked out by hand.

The build is signed ad-hoc, without a developer account, so a `.dmg` passed
to another Mac is quarantined by Gatekeeper. Open it once with right-click ›
Open, or remove the flag with
`xattr -d com.apple.quarantine /Applications/Ultramix.app`. Building from
source on your own Mac avoids this.

## Tools

`Tools/music-tags.py` makes Music show what is in the files. Music keeps its
own database and does not read a song again once it has read it, so a tempo
written afterwards stays invisible there; the script compares every file
track against its file and then asks Music to `refresh` the ones that are out
of date. Run it without arguments to see what would change, with `--refresh`
to do it, and with `--refresh --all` to have Music read every file again.

`Tools/convert-demucs.py` makes the stem model: it converts Demucs's
`htdemucs` weights to Core ML - the network alone, the spectrum and the
chunking being Swift's - checks the result against PyTorch, and writes the
reference values the verification harness holds the Swift side to. It needs
a Python environment with PyTorch, coremltools and Demucs; the header says
which versions.

## License

Ultramix is © 2026 T'Zorr, MIT — see [LICENSE](LICENSE).

It contains four third-party components, all of which keep their own
licences and attributions:

- **LAME** (`libmp3lame`), LGPL-2.0, used for MP3 export.
- **Beat This!** (`small0` weights) as a Core ML model, MIT, used by the
  optional neural beat analyser.
- **Signalsmith Stretch** and the parts of **Signalsmith Linear** it runs on,
  MIT, ported to Swift for the key shift.
- **Demucs v4** (`htdemucs` weights, Meta) as a Core ML model, MIT, used to
  separate songs into stems.

The full details, copyright holders and licence texts are in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Keep that file with the
source and with any binary you pass on.

## Contact

T'Zorr — <TZorr@gmx.de>
