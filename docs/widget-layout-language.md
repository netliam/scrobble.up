# Widget layout language

A small, declarative format for desktop widgets. A widget is a JSON file that describes a tree
of native building blocks; the app renders it with SwiftUI. No web views, no scripting.

## Goals

- **Native only.** Every node maps to a SwiftUI view or modifier. Nothing is interpreted beyond
  templates and simple conditions.
- **Primitives, not features.** Nodes are layout parts (stack, text, image), not widgets
  ("now playing card"). Feature requests should be answerable with a new binding or action, rarely
  a new node.
- **Built-ins use the same format.** The shipped widgets are JSON files in the app bundle. If a
  built-in needs something the format can't express, the format is missing something.
- **Safe to share.** A widget file can't run code, read files or reach the network.

## Non-goals

- Scripting, loops, variables or arithmetic. If it needs logic, it becomes a binding computed in Swift.
- Remote images or fonts (privacy and offline behavior).
- A visual editor (later, and only if hand-editing proves too hard).
- Pixel-perfect parity with WidgetKit or any other system.

## File format

JSON via `Codable`, so no new dependency. File extension `.json` inside the widgets folder.

```json
{
  "format": 1,
  "name": "Artwork",
  "size": { "width": 160, "height": 160 },
  "root": { "type": "stack", "axis": "z", "children": [ ... ] }
}
```

| Key | Type | Notes |
|---|---|---|
| `format` | Int | Format version. Additive changes don't bump it. |
| `name` | String | Shown in Settings. |
| `size` | `{width, height}` | Window content size in points. |
| `root` | Node | The tree. |

## Nodes

Every node has a `type`. Container nodes have `children`.

| Type | Properties | SwiftUI |
|---|---|---|
| `stack` | `axis`: `h`/`v`/`z`, `spacing`, `alignment` | `HStack` / `VStack` / `ZStack` |
| `spacer` | `minLength` | `Spacer` |
| `text` | `text` (template), `font`, `color`, `lineLimit`, `alignment` | `Text` |
| `artwork` | `contentMode`: `fill`/`fit`; `motion`: `true` to play the moving cover | `Image(nsImage:)` with the placeholder when missing; with `motion`, a muted looping video fades in over it |
| `symbol` | `name` (SF Symbol or binding), `font`, `color` | `Image(systemName:)` |
| `shape` | `shape`: `rect`/`roundedRect`/`circle`/`capsule`, `fill`, `stroke` | `Shape` |
| `progress` | `style`: `bar`/`ring`, `color`, `track` (track color) | shows `track.progress`; a bar is 4pt tall |

Later, if wanted: `list` (repeats an item template over `recentTracks`), `image` (images bundled
next to the widget file).

### Modifiers

Any node can also have these keys. They apply in this fixed order, so files don't need to care
about modifier order:

| Key | Value |
|---|---|
| `frame` | `{width, height, maxWidth, maxHeight, alignment}`; `"fill"` means `.infinity` |
| `padding` | number, or `{top, leading, bottom, trailing}` / `{horizontal, vertical}` |
| `background` | Fill (see Values) |
| `cornerRadius` | number; uses `.continuous` corners |
| `clip` | bool |
| `shadow` | `{color, radius, x, y}` |
| `opacity` | 0…1 |
| `visible` | Condition (see Conditions) |
| `transition` | `fade`/`slide`/`scale`/`move-top`/`move-bottom`, used when `visible` changes |
| `action` | Action (see Actions); makes the node a plain button |
| `help` | template; tooltip |

## Values

- **Color:** `"#RRGGBB"`, `"#RRGGBBAA"`, or a system name: `primary`, `secondary`, `accent`,
  `white`, `black`, `clear`. Optional `{ "color": "white", "opacity": 0.8 }`.
- **Fill:** a color, a material (`"material:ultraThin"`, `thin`, `regular`, `thick`), a
  gradient `{ "gradient": ["#FFFFFF", "#00000000"], "angle": 90 }` (0° runs leading to trailing,
  90° top to bottom), or `"artwork"` (blurred artwork).
- **Font:** a text style (`"title"`, `"headline"`, `"body"`, `"caption"`…) or
  `{ "size": 13, "weight": "semibold", "design": "rounded" }`.

## Data and templates

Text and some properties accept templates: `"{track.artist} — {track.album}"`. A missing value
renders empty; `{track.album|Unknown album}` supplies a fallback.

| Key | Type | Notes |
|---|---|---|
| `track.title`, `track.artist`, `track.album` | String | |
| `track.elapsed`, `track.duration` | String | `3:07`; duration is empty when the player doesn't report it |
| `track.remaining` | String | `-2:10`; empty without a duration |
| `player.name` | String | The player app's name, e.g. "Music" |
| `track.loved`, `player.isPlaying` | Bool | For conditions |
| `track.artwork` | Image | Used by `artwork` and the `"artwork"` fill |
| `track.progress` | 0…1 | Used by `progress` |

Not yet: `user.scrobbles` (only the menu's stats fetch it) and `recentTracks` (for a later `list`
node).

Position comes from `AppState.playback`: the elapsed time at the last player event plus how long
it has been playing since, so nothing ticks in the background. The renderer redraws once a second
only while music plays. MediaRemote reports the real position; the per-app Apple Music and Spotify
readers don't, so with those it counts from 0 at each new track and freezes while paused.

Bindings are read through one `WidgetContext` (`ObservableObject`) so the renderer never touches
managers directly, and new data is one property plus one key.

## Conditions

Used by `visible`. Deliberately not a language:

```json
"visible": "hovering"
"visible": { "not": "player.isPlaying" }
"visible": { "all": ["hovering", "canLove"] }
"visible": { "any": ["trackChanged", "hovering"] }
"visible": { "has": "track.album" }
```

Bool keys are any Bool binding plus widget state:

| Key | Meaning |
|---|---|
| `hovering` | Pointer is over the widget |
| `trackChanged` | True for a few seconds after the track changes (`trackChangedDuration` at the top level, default 5) |
| `canLove` | Love is available for the current player or scrobbler |

## Actions

| Action | Does |
|---|---|
| `love` | Toggles love, like the shortcut |
| `openTrackPage`, `openArtistPage` | Opens the page in the "Open links in" app |
| `copyTrack` | Copies "Artist — Title" |
| `openPlayer` | Brings the current player app forward |
| `playPause`, `next`, `previous` | Sent through MediaRemote, so they work with any player |

## Example: today's widget

[`ScrobbleUp/Widgets/Built-in/Artwork.json`](../ScrobbleUp/Widgets/Built-in/Artwork.json) is
today's widget in this format. Two things worth knowing from building it:

- **The heart is two symbols**, `heart.fill` in pink with `"visible": "track.loved"` and `heart` in
  white with the opposite condition. That covers the icon and its color without any expressions
  in templates or colors.
- **The track-change overlay crossfades** between a one-line bar and a full overlay, rather than
  the bar growing, because sizes can't depend on conditions. If growing turns out to matter, the
  smallest addition is letting `frame` take a condition-dependent value.

## Swift structure

```
ScrobbleUp/Widgets/
  WidgetDefinition.swift   Codable: WidgetDefinition, WidgetNode (indirect enum), Modifiers, values
  WidgetContext.swift      ObservableObject: bindings, hover/trackChanged state, actions
  WidgetRenderer.swift     SwiftUI: renders a WidgetNode recursively, applies modifiers
  WidgetTemplate.swift     template parsing ({key}, {key|fallback}) and conditions
  WidgetLibrary.swift      loads built-ins + user files, watches the folder, reports errors
  Built-in/*.json          shipped widgets
```

- `WidgetNode` is an `indirect enum` with one case per node type plus a shared `Modifiers` struct.
  Decoding switches on `type`.
- `WidgetRenderer` is one `@ViewBuilder` switch over the node, then `.modifier(NodeModifiers(...))`.
  Expected size: a few hundred lines in total.
- `DesktopWidgetWindowController` keeps doing window behavior; it shows `WidgetLibrary.current` and
  swaps in a new widget when the selection or the file changes, keeping the window's top-left
  corner in place.

## Loading and errors

- Built-ins come from the app bundle. User widgets live in
  `~/Library/Containers/<bundle id>/Data/Library/Application Support/Widgets/*.json` (the sandboxed
  Application Support folder), with "Show widgets folder" in Settings.
- The folder is checked every second (modification dates), so saving a file re-renders the widget
  within a second, however the editor saves. That makes hand-editing workable without an editor.
- Unknown `type` or invalid value: the widget doesn't load. Settings shows the error with its JSON
  path (`root.children[1].font.weight: unknown weight "heavyy"`). The last good version stays on screen.
- Unknown keys: ignored, with a warning in the same place, so newer files partly work in older apps.
  Checked at the top level and on nodes; keys inside values (a font's or frame's keys) aren't.
- Limits: depth 32, 500 nodes, files up to 256 KB.

## Settings (Widget tab)

- Picker for the active widget (built-ins first, then user widgets), with the selected file's error
  or warnings underneath.
- Duplicate (any widget, built-ins included, becomes an editable copy in the folder, keeping its
  formatting) and Show Widgets Folder.
- No Import/Export buttons: file panels need the user-selected-files sandbox entitlement. Importing
  is dropping a file into the folder; exporting is copying one out.
- Window behavior stays as it is.

## Milestones

1. **Done.** Format and renderer, built-ins only (`progress` moves to milestone 2 with the data it
   needs).
2. **Done.** Playback state and position, `progress`, player controls and `openPlayer`, and two new
   built-ins: Compact (a bar) and Card.
3. **Done.** User widgets: folder, change detection, errors and warnings, limits, Settings picker,
   Duplicate and Show Widgets Folder.
4. **Later, if wanted:** several widgets on screen at once, `list` over recent tracks, bundled
   images, a visual editor.

Tests: decoding (valid files, every error path), templates and conditions (pure functions), and
a snapshot of each built-in rendered off-screen.

## Moving covers

`"motion": true` on an `artwork` node plays Apple Music's animated cover when the album has one.
The Apple Music API doesn't give `editorialVideo` to third-party apps, so `MotionArtworkService`
finds the album with the catalog search (needs Apple Music access; it never asks for it), then
reads the `motionDetailSquare` HLS link from the album's public music.apple.com page. Up to three
matching editions are tried, explicit first, since not every edition carries the video. Results,
including "none", are cached per album for the session; failed requests aren't. The video is muted,
loops, pauses with the music, and only appears once its first frame is ready. Settings › Widget has
a "Play moving album covers" switch (on by default). Artwork and Card use it; Compact doesn't.

## Open questions

- **Size:** fixed per widget (simplest), or resizable with `frame: fill` layouts? Starting fixed.
- **Artwork colors:** a `track.artworkColor` binding (dominant color) would allow tinted
  backgrounds. Cheap to compute once per track; worth it?
- **Dark/light:** system colors adapt automatically; do hex colors need `{ "light": …, "dark": … }`?
- **Sharing:** plain `.json` is enough to start. A package folder (`.scrobblewidget`) only matters
  once bundled images exist.
