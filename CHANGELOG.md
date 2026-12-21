# Changelog

## 0.2.0 – 2026-12-21

- Playback position line in the grid, ruler and velocity lane. It follows
  MuseScore's playback (tempo markings and repeats included), and the roll
  scrolls along while playing when "Follow score" is on. Click or drag on the
  ruler to move the playback position.
- Choose the voice of notes: Voice 1–4 buttons in the toolbar (the selection's
  voice is highlighted) or Ctrl+Alt+1–4. Useful to move a note back into
  voice 1 after the notes that pushed it into voice 2 are gone. A note that
  overlaps a note of a different length in that voice stays where it is,
  and the roll says why.
- The toolbar no longer runs off narrow windows: undo, redo and the
  settings button stay at the right, the rest scrolls sideways. Status
  messages now show at the bottom of the grid.
- Keyboard shortcuts can be changed: gear button in the toolbar opens
  **Keyboard shortcuts**, with two keys per action, Reset and Reset all.
  Useful when a default key clashes with your system or keyboard layout.
- Pan the roll by dragging with the middle mouse button.
- Resize the selected notes from the keyboard: Shift+←/→ shortens or
  lengthens them by one grid step, Shift+Alt+←/→ in fine steps.
- Duplicate the selected notes a semitone up or down with Alt+↑/↓
  (Shift+Alt+↑/↓: an octave). The copies are selected, so pressing again
  stacks another copy.
- Fixed keyboard shortcuts in the roll (arrow keys, Ctrl+Z/Ctrl+Y, Delete,
  Ctrl+A, Esc) doing nothing: MuseScore's own shortcuts took the keys first.
  The roll also gets the keyboard back after you use the toolbar, the piano
  keys or the velocity lane.

- The roll window can be maximized and resized from its frame (MuseScore
  opens plugin windows with a fixed size, which broke maximizing on Windows).
- Edit both staves of a piano (or any part with several staves) in one roll:
  "Piano (both staves)" in the staff picker, default for such parts. New notes
  split at middle C; move notes between staves with Ctrl+Shift+↑/↓ or the
  toolbar arrows. Lower-staff notes are drawn as outlines.

## 0.1.0 – 2026-11-14

First release, for MuseScore Studio 4.7.

- Piano roll window with keyboard, measure ruler, note grid and velocity lane.
- Draw, move, resize and delete notes; multi-selection; snap to grid
  (binary and triplet) or free placement.
- Overlapping notes are written into voices 1-4 automatically.
- Writes notatable rhythms: rests, dotted values, ties across barlines,
  3:2 tuplets for triplet positions.
- Two-way sync with the score, including selection.
- Fast paths for pitch, velocity and delete that keep markings attached to notes.
- Audio preview of keys and notes.
- Uses MuseScore Studio's own controls and spacing, and follows the app's
  light/dark theme and accent color.
- One MuseScore undo step per edit.
- Unit tests (Node) and integration tests that run inside MuseScore.
