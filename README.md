# MuseScore Piano Roll

[![Latest release](https://img.shields.io/github/v/release/tavca/musescore-pianoroll?label=release)](https://github.com/tavca/musescore-pianoroll/releases/latest)
![MuseScore Studio 4.7+](https://img.shields.io/badge/MuseScore%20Studio-4.7%2B-blue)
[![License: GPL v3](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
![Created with Claude](https://img.shields.io/badge/Created%20with%20Claude-black?logo=claudecode)

A DAW-style piano roll for **MuseScore Studio 4.7+**, built as a plugin. If you
know the piano roll from Ableton Live, FL Studio or Bitwig, you can enter and
edit notes the same way, and the score updates as you go.

The roll and the score stay in sync **both ways**:

- Drawing, moving, resizing or deleting notes in the roll writes real notation
  into the score: rests, ties across barlines, dotted values, triplets, and up
  to four voices.
- Anything you change in the score (normal note input, the palette, copy and
  paste, undo/redo, ...) shows up in the roll within a fraction of a second.

![Piano roll under the score](docs/screenshot.png)

## Features

- **Draw** notes by clicking or dragging on the grid. Each note gets the last
  length you used, or a fixed length you pick in the toolbar.
- **Move** notes in time and pitch, **resize** them from the right edge, and
  **delete** them with right-click, double-click or the Delete key.
- **Multi-select** with Shift+click or Shift+drag (rubber band); all selected
  notes move, resize and transpose together.
- **Snap to grid**: 1/4, 1/8, 1/16, 1/32, 1/8 triplets, 1/16 triplets, or off.
  Hold Alt while dragging to place notes freely.
- **Overlapping notes** become voices. A note that overlaps another note with
  a different length goes to voice 2, 3 or 4 automatically. Notes that start
  and end together form chords. Notes are coloured by voice.
- **Velocity lane**: drag the stems under the grid to set note velocity
  (MuseScore's per-note "velocity" property). Hollow stems mean "automatic"
  (velocity from dynamics).
- **Audio preview**: clicking a key or a note, or moving a note to a new
  pitch, plays it with the staff's instrument.
- **Selection sync**: notes you select in the score are selected in the roll,
  and vice versa. "Follow score" also switches staff and scrolls to the
  selection.
- **Playback position**: a line shows where MuseScore is playing (or will
  start playing), in the grid, the ruler and the velocity lane. Click or drag
  on the ruler to move the playback position. While playing with "Follow
  score" on, the roll scrolls along.
- **One undo step per edit**, in MuseScore's normal undo history. Ctrl+Z works
  in the roll and in the score.
- **Both hands at once**: for a part with several staves (piano, organ,
  harp), the staff picker has a "*Piano (both staves)*" entry that shows all
  of its staves in one roll, and it is picked by default. Notes of the lower
  staff are drawn as outlines. New notes go to the upper staff from middle C
  up and to the lower staff below it (a dashed line marks the split).
  Dragging a note keeps it on its staff; move notes to the other staff with
  the ↑/↓ buttons in the toolbar or Ctrl+Shift+↑/↓. An edit that touches both
  staves is still a single undo step. You can also pick a single staff.
- Works with any pitched staff.

## Installation

1. Download `PianoRoll-<version>.zip` from the
   [latest release](https://github.com/tavca/musescore-pianoroll/releases/latest),
   unzip it and copy the **`PianoRoll`** folder into your MuseScore plugins
   folder:
   - Windows: `%HOMEPATH%\Documents\MuseScore4\Plugins`
   - macOS: `~/Documents/MuseScore4/Plugins`
   - Linux: `~/Documents/MuseScore4/Plugins`

   (The exact path is set under *Preferences → Folders → Plugins*.)
2. In MuseScore open **Home → Plugins**, find **Piano Roll** and enable it.
3. Open a score and start it from **Plugins → Composing/arranging tools →
   Piano Roll**. You can also give it a keyboard shortcut in the Plugin Manager.

The roll opens in its own window next to the score. Resize or maximize it like any
window (or use the grip in the bottom-right corner); size, grid and zoom are
remembered.

## Controls

| Action | Mouse / key |
| --- | --- |
| Add a note | click on empty grid; drag right to set the length |
| Move notes | drag a note (time and pitch) |
| Resize notes | drag the right edge of a note, or Shift+← / → (one grid step; Shift+Alt: fine steps) |
| Delete notes | right-click, double-click, or Delete / Backspace |
| Add to / remove from selection | Shift+click |
| Rubber-band selection | Shift+drag on empty grid |
| Select all / clear selection | Ctrl+A / Esc |
| Transpose selection | ↑ / ↓ (Shift: octave) |
| Move selection by one grid step | ← / → |
| Duplicate selection a semitone up / down | Alt+↑ / ↓ (Shift+Alt: octave); the copies get selected |
| Put selection in voice 1–4 | the Voice buttons in the toolbar, or Ctrl+Alt+1 … 4 (the button of the selection's voice is highlighted) |
| Move selection to the staff above / below | Ctrl+Shift+↑ / ↓, or the arrow buttons in the toolbar (when both staves are shown) |
| Place without snapping | hold Alt while dragging |
| Undo / redo | Ctrl+Z / Ctrl+Shift+Z or Ctrl+Y |
| Scroll | mouse wheel (Shift: horizontal), or drag with the middle mouse button |
| Zoom | Ctrl+wheel (time), Alt+wheel (pitch), or − / + in the toolbar |
| Play a pitch | click a key on the keyboard |
| Move the playback position | click or drag on the ruler (snaps to the grid) |

The keys above are the defaults. If one clashes with your system or your
keyboard layout, change it under the gear button at the right end of the
toolbar (**Keyboard shortcuts**): click a shortcut, then press the new keys.
Each action can have two shortcuts, and a key can only do one thing, so a
key that is already in use moves to the action you are editing. **Reset**
restores one action, **Reset all** all of them. Your shortcuts are saved with
the plugin settings.

## How it works

MuseScore 4 plugins can't attach to the score's change notifications (the
`onScoreStateChanged` hook from MuseScore 3 is never called in 4.x). So the
roll **polls** the staff a few times per second and redraws only when the
notes actually changed. On large scores the polling slows down by itself.

Edits from the roll go through the regular plugin API, and each one is
wrapped in its own undo step:

- **Pitch, velocity and delete** change the existing notes in place, so
  articulations, lyrics, slurs and so on stay attached. Pitch changes use
  MuseScore's own *pitch up/down* commands, so accidentals are spelled the
  same way as with keyboard input.
- **Adding, moving and resizing** re-write the affected measures of the
  staves the edit changes. The plugin turns the roll's notes into notatable rhythms: rests,
  dotted values, ties, and 3:2 tuplets where notes sit on a triplet grid. It
  also spreads overlapping notes over voices 1-4, and notes that didn't move
  keep their voice. Each note is written once with a notatable length and
  then stretched to its real length, so MuseScore adds the ties itself.
  Plugins can't add ties directly: the "tie" command is ignored while a
  plugin window has focus.
- **Audio preview** works around the missing "play note" call in the plugin
  API. It writes a temporary note one semitone off and moves it onto the
  pitch with MuseScore's *pitch up/down* command, which plays the note. Then
  it rolls the whole thing back. The score and the undo history stay
  unchanged; only the playback position moves to that measure.

## Limitations

- Changes made in the score reach the roll after a short delay (0.3–1.5 s).
- Moving or resizing notes re-writes the touched measures of that staff.
  Markings attached to *chords* in those measures (articulations, lyrics,
  fingerings, chord-attached text) can be lost. Pitch, velocity and delete
  edits keep them, and undo always brings them back.
- A note on the triplet grid that crosses a barline is written as two notes
  without a tie, because MuseScore can't tie out of a tuplet without the "tie"
  command. The toolbar warns about it, and you can add the tie in the score.
- If you use MuseScore's *input by duration* note input mode, leave note
  input (Esc) before editing pitches in the roll. In that mode MuseScore's
  pitch commands, which the roll uses, move the input cursor instead.
- Only triplets are written. Other tuplets (quintuplets, ...) are shown in
  the roll, but editing near them rewrites them on the 1/64 or triplet grid.
- Grace notes are not shown.
- Drum and tablature staves are not supported.
- A staff holds at most 4 voices. If an edit would need a fifth, the extra
  notes are not written and the toolbar shows a warning.
- The window is resized with the grip in its bottom-right corner, because
  MuseScore doesn't let plugin windows be resized directly.

## Development

```
PianoRoll/
  PianoRoll.qml        plugin entry point, state, roll <-> score wiring
  qml/                 UI components (toolbar, ruler, keyboard, grid, notes, velocity lane)
  js/model.js          pure logic: voices, rhythm decomposition, write plans
  js/scoreReader.js    score -> roll
  js/scoreWriter.js    roll -> score
tests/
  unit/                node:test tests for js/model.js
  integration/         tests that run inside a real MuseScore
```

Run the tests:

```sh
node --test tests/unit/*.test.js

# needs MuseScore Studio 4.7 (e.g. the AppImage) and an X display or xvfb-run
MSCORE=/path/to/MuseScore-Studio.AppImage tests/integration/run.sh
```

The integration tests copy both plugins into your MuseScore plugin folder
(`PLUGINS_DIR`, default `~/Documents/MuseScore4/Plugins`). They open a fixture
score through MuseScore's command-line converter
(`--extension musescore://extensions/v1/pianorolltests/pianorolltests.qml`)
and check the round trip score → roll → score.

> Files in `PianoRoll/qml/` must not contain the word "MuseScore". MuseScore
> lists every `.qml` file containing it as a separate plugin.

## License

GPL-3.0, the same license as MuseScore. See [LICENSE](LICENSE).
