// SPDX-License-Identifier: GPL-3.0-only
// The editable grid: rows are pitches, x is time.
//
// Mouse:
//   click/drag on empty space  draw a note (drag sets its length)
//   drag a note                move (time and pitch); all selected notes move
//   drag a note's right edge   resize
//   shift+click a note         add/remove from selection
//   shift+drag on empty space  rubber-band selection
//   right-click / double-click delete
//   alt while dragging         no grid snapping
//   wheel / shift+wheel        scroll vertically / horizontally
//   middle-drag                pan (up/down/left/right)
//   ctrl+wheel / alt+wheel     zoom horizontally / vertically
//
// Keys: see js/shortcuts.js (defaults; the user can change them).
import QtQuick
import QtQuick.Controls
import Muse.UiComponents
import "../js/model.js" as Model
import "../js/shortcuts.js" as Shortcuts

Flickable {
    id: grid
    property var roll
    readonly property var gridSelf: grid
    clip: true
    interactive: false
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: Math.max(width, (roll ? roll.scoreEndTick() + 1920 * 4 : 0) * (roll ? roll.pxPerTick : 0.1))
    contentHeight: 128 * (roll ? roll.rowHeight : 14)
    focus: true
    activeFocusOnTab: true

    ScrollBar.horizontal: StyledScrollBar { policy: ScrollBar.AlwaysOn }
    ScrollBar.vertical: StyledScrollBar { policy: ScrollBar.AlwaysOn }

    // ------------------------------------------------------------ drag state
    property string mode: ""          // "", "move", "resize", "draw", "band", "pan"
    readonly property bool dragging: mode !== ""
    property int dTick: 0
    property int dPitch: 0
    property int dDur: 0
    property var anchorNote: null
    property real pressTick: 0
    property int pressPitch: 0
    property real pressX: 0
    property real pressY: 0
    property bool moved: false
    property bool freeSnap: false
    property var drawNote: null
    property int lastPreviewPitch: -1
    property real bandX1: 0
    property real bandY1: 0
    property real bandX2: 0
    property real bandY2: 0

    function gridStep() { return freeSnap ? 30 : roll.snapTicks; }
    function tickAt(x) { return x / roll.pxPerTick; }
    function pitchAt(y) {
        return Math.max(roll.lowestPitch, Math.min(roll.highestPitch, roll.highestPitch - Math.floor(y / roll.rowHeight)));
    }

    // ------------------------------------------------------------ scrolling
    function clampX(x) { return Math.max(0, Math.min(x, contentWidth - width)); }
    function clampY(y) { return Math.max(0, Math.min(y, contentHeight - height)); }
    function scrollBy(dx, dy) {
        contentX = clampX(contentX + dx);
        contentY = clampY(contentY + dy);
    }

    function zoomX(factor, anchorX) {
        var tick = (contentX + anchorX) / roll.pxPerTick;
        roll.pxPerTick = Math.max(0.02, Math.min(1.5, roll.pxPerTick * factor));
        contentX = clampX(tick * roll.pxPerTick - anchorX);
    }

    function zoomY(factor, anchorY) {
        var row = (contentY + anchorY) / roll.rowHeight;
        roll.rowHeight = Math.max(6, Math.min(32, Math.round(roll.rowHeight * factor)));
        contentY = clampY(row * roll.rowHeight - anchorY);
    }

    function centerOnNotes() {
        var ns = roll.notes;
        var pitch = 60, tick = 0;
        if (ns.length) {
            var ps = ns.map(function (n) { return n.pitch; }).sort(function (a, b) { return a - b; });
            pitch = ps[Math.floor(ps.length / 2)];
            tick = ns[0].start;
        }
        contentY = clampY((roll.highestPitch - pitch) * roll.rowHeight - height / 2);
        contentX = clampX(tick * roll.pxPerTick - 40);
    }

    // Keep the playback line in view while playing: page forward when it
    // reaches the right edge (or jumps out of view, e.g. after a repeat).
    function followPlayhead(tick) {
        if (dragging) { return; }
        var x = tick * roll.pxPerTick;
        if (x < contentX || x > contentX + width - 24) { contentX = clampX(x - width * 0.1); }
    }

    function ensureKeysVisible(keys) {
        var ns = roll.notes;
        for (var i = 0; i < ns.length; ++i) {
            if (!keys[ns[i].key]) { continue; }
            var x = ns[i].start * roll.pxPerTick;
            var y = (roll.highestPitch - ns[i].pitch) * roll.rowHeight;
            if (x < contentX || x > contentX + width - 40) { contentX = clampX(x - width / 3); }
            if (y < contentY || y > contentY + height - roll.rowHeight) { contentY = clampY(y - height / 2); }
            return;
        }
    }

    // --------------------------------------------------------- note dragging
    function beginNote(note, cx, cy, edge, modifiers) {
        forceActiveFocus();
        if (modifiers & Qt.ShiftModifier) {
            var sel = roll.selectedNotes().filter(function (n) { return n.key !== note.key; });
            if (!roll.isSelected(note)) { sel.push(note); }
            roll.setSelection(sel, true);
            return;
        }
        if (!roll.isSelected(note)) { roll.setSelection([note], true); }
        anchorNote = note;
        pressTick = tickAt(cx);
        pressPitch = pitchAt(cy);
        pressX = cx; pressY = cy;
        dTick = 0; dPitch = 0; dDur = 0;
        moved = false;
        freeSnap = !!(modifiers & Qt.AltModifier);
        mode = edge ? "resize" : "move";
        lastPreviewPitch = note.pitch;
        roll.previewPitch(note.pitch, note.start);
    }

    function updateNote(cx, cy, modifiers) {
        if (mode !== "move" && mode !== "resize") { return; }
        if (!moved && Math.abs(cx - pressX) < 3 && Math.abs(cy - pressY) < 3) { return; }
        moved = true;
        freeSnap = !!(modifiers & Qt.AltModifier);
        var g = gridStep();
        var sel = roll.selectedNotes();
        var raw = tickAt(cx) - pressTick;
        if (mode === "move") {
            var newStart = Model.snap(anchorNote.start + raw, g);
            var dt = newStart - anchorNote.start;
            var dp = pitchAt(cy) - pressPitch;
            for (var i = 0; i < sel.length; ++i) {
                dt = Math.max(dt, -sel[i].start);
                dp = Math.max(dp, roll.lowestPitch - sel[i].pitch);
                dp = Math.min(dp, roll.highestPitch - sel[i].pitch);
            }
            dTick = dt;
            if (dp !== dPitch) {
                dPitch = dp;
                var p = anchorNote.pitch + dp;
                if (p !== lastPreviewPitch) { lastPreviewPitch = p; roll.previewPitch(p, anchorNote.start); }
            }
        } else {
            var end = Model.snap(Model.noteEnd(anchorNote) + raw, g);
            dDur = Math.max(g, end - anchorNote.start) - anchorNote.dur;
        }
    }

    function endNote() {
        var m = mode;
        mode = "";
        if (!anchorNote || !moved) { return; }
        if (m === "move" && !dTick && !dPitch) { return; }
        if (m === "resize" && !dDur) { return; }
        var g = gridStep();
        var sel = roll.selectedNotes();
        var list = sel.map(function (n) {
            if (m === "move") {
                return { from: n, to: { pitch: n.pitch + dPitch, start: n.start + dTick, dur: n.dur } };
            }
            return { from: n, to: { pitch: n.pitch, start: n.start, dur: Math.max(g, n.dur + dDur) } };
        });
        if (m === "resize") { roll.lastLength = Math.max(g, anchorNote.dur + dDur); }
        dTick = 0; dPitch = 0; dDur = 0;
        roll.applyMoves(list, m === "move" ? "Piano Roll: move notes" : "Piano Roll: resize notes");
    }

    // ------------------------------------------------------------ keyboard
    function moveSelection(dt, dp) {
        var sel = roll.selectedNotes();
        if (!sel.length) { return; }
        for (var i = 0; i < sel.length; ++i) {
            if (sel[i].start + dt < 0) { return; }
            var p = sel[i].pitch + dp;
            if (p < roll.lowestPitch || p > roll.highestPitch) { return; }
        }
        roll.applyMoves(sel.map(function (n) {
            return { from: n, to: { pitch: n.pitch + dp, start: n.start + dt, dur: n.dur } };
        }), dp ? "Piano Roll: transpose" : "Piano Roll: move notes");
        if (dp && sel.length === 1) { roll.previewPitch(sel[0].pitch + dp, sel[0].start + dt); }
    }

    // Lengthen (d > 0) or shorten the selected notes by d ticks. A note never
    // gets shorter than one step; notes already at the minimum stay as they are.
    function resizeSelection(d) {
        var step = Math.abs(d);
        var list = [];
        roll.selectedNotes().forEach(function (n) {
            var dur = Math.max(step, n.dur + d);
            if (dur !== n.dur) { list.push({ from: n, to: { pitch: n.pitch, start: n.start, dur: dur } }); }
        });
        if (!list.length) { return; }
        if (list.length === 1) { roll.lastLength = list[0].to.dur; }
        roll.applyMoves(list, "Piano Roll: resize notes");
    }

    // What each shortcut action does (ids from js/shortcuts.js).
    function runAction(id) {
        switch (id) {
        case "pitchUp": moveSelection(0, 1); break;
        case "pitchDown": moveSelection(0, -1); break;
        case "octaveUp": moveSelection(0, 12); break;
        case "octaveDown": moveSelection(0, -12); break;
        case "moveLeft": moveSelection(-roll.snapTicks, 0); break;
        case "moveRight": moveSelection(roll.snapTicks, 0); break;
        case "shorten": resizeSelection(-roll.snapTicks); break;
        case "lengthen": resizeSelection(roll.snapTicks); break;
        case "shortenFine": resizeSelection(-30); break;
        case "lengthenFine": resizeSelection(30); break;
        case "dupUp": roll.duplicateNotes(roll.selectedNotes(), 1); break;
        case "dupDown": roll.duplicateNotes(roll.selectedNotes(), -1); break;
        case "dupOctaveUp": roll.duplicateNotes(roll.selectedNotes(), 12); break;
        case "dupOctaveDown": roll.duplicateNotes(roll.selectedNotes(), -12); break;
        case "staffUp": roll.moveToStaff(-1); break;
        case "staffDown": roll.moveToStaff(1); break;
        case "voice1": roll.setVoice(roll.selectedNotes(), 0); break;
        case "voice2": roll.setVoice(roll.selectedNotes(), 1); break;
        case "voice3": roll.setVoice(roll.selectedNotes(), 2); break;
        case "voice4": roll.setVoice(roll.selectedNotes(), 3); break;
        case "deleteNotes": roll.deleteNotes(roll.selectedNotes()); break;
        case "selectAll": roll.setSelection(roll.notes.slice(), true); break;
        case "clearSelection": roll.setSelection([], true); break;
        case "undo": roll.undo(); break;
        case "redo": roll.redo(); break;
        }
    }

    // The action bound to a key event (roll.shortcutMap, editable in the
    // shortcut settings), or "". These keys are also the host's own
    // shortcuts, which apply app-wide, so the grid claims them in
    // onShortcutOverride (see below).
    function keyAction(event) {
        if (roll.popupOpen()) { return ""; }
        return roll.shortcutMap[Shortcuts.sequence(event.key, event.modifiers)] || "";
    }

    // Accepting the override keeps the host's app-wide shortcut from taking
    // the key (it would be dropped anyway, since the roll window is not the
    // score view); the key then arrives in onPressed.
    Keys.onShortcutOverride: function (event) {
        event.accepted = keyAction(event) !== "";
    }

    Keys.onPressed: function (event) {
        var id = keyAction(event);
        if (!id) { return; }
        event.accepted = true;
        runAction(id);
    }

    WheelHandler {
        target: null
        acceptedModifiers: Qt.KeyboardModifierMask
        onWheel: function (event) {
            var d = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
            if (event.modifiers & Qt.ControlModifier) {
                grid.zoomX(d > 0 ? 1.15 : 1 / 1.15, event.x);
            } else if (event.modifiers & Qt.AltModifier) {
                grid.zoomY(d > 0 ? 1.15 : 1 / 1.15, event.y);
            } else if ((event.modifiers & Qt.ShiftModifier) || event.angleDelta.x !== 0) {
                grid.scrollBy(-d, 0);
            } else {
                grid.scrollBy(0, -d);
            }
        }
    }

    // ---------------------------------------------------------- background
    Canvas {
        id: bg
        x: grid.contentX
        y: grid.contentY
        width: grid.width
        height: grid.height
        renderStrategy: Canvas.Cooperative

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            if (!grid.roll) { return; }
            var rh = grid.roll.rowHeight;
            var ppt = grid.roll.pxPerTick;
            var top = grid.contentY, left = grid.contentX;

            // rows
            var first = Math.max(0, Math.floor(top / rh));
            var last = Math.min(127, Math.ceil((top + height) / rh));
            for (var row = first; row <= last; ++row) {
                var pitch = grid.roll.highestPitch - row;
                var y = row * rh - top;
                ctx.fillStyle = Theme.isBlack(pitch) ? Theme.rowBlack : (pitch % 12 === 0 ? Theme.rowC : Theme.rowWhite);
                ctx.fillRect(0, y, width, rh);
                if (pitch % 12 === 0) {
                    ctx.fillStyle = Theme.lineOctave;
                    ctx.fillRect(0, Math.round(y + rh) - 1, width, 1);
                }
            }

            // vertical lines: sub-grid, beats, bars
            var ms = grid.roll.measures;
            var step = grid.roll.snapTicks;
            var showSub = step * ppt >= 6;
            for (var i = 0; i < ms.length; ++i) {
                var mx = ms[i].tick * ppt - left;
                var mw = ms[i].ticks * ppt;
                if (mx + mw < 0) { continue; }
                if (mx > width) { break; }
                if (showSub) {
                    ctx.fillStyle = Theme.lineSub;
                    for (var s = step; s < ms[i].ticks; s += step) {
                        if (s % 480 === 0) { continue; }
                        ctx.fillRect(Math.round(mx + s * ppt), 0, 1, height);
                    }
                }
                ctx.fillStyle = Theme.lineBeat;
                for (var b = 480; b < ms[i].ticks; b += 480) {
                    ctx.fillRect(Math.round(mx + b * ppt), 0, 1, height);
                }
                ctx.fillStyle = Theme.lineBar;
                ctx.fillRect(Math.round(mx), 0, 1, height);
            }
            // split point for new notes when several staves are shown
            if (grid.roll.viewStaves.length > 1) {
                var sy = (grid.roll.highestPitch - Model.SPLIT_PITCH + 1) * rh - top;
                if (sy > -2 && sy < height + 2) {
                    ctx.fillStyle = Theme.accent;
                    for (var dx = 0; dx < width; dx += 8) { ctx.fillRect(dx, Math.round(sy) - 1, 4, 2); }
                }
            }
            // end of score
            var endX = grid.roll.scoreEndTick() * ppt - left;
            if (endX < width) {
                ctx.fillStyle = Theme.outOfScore;
                ctx.fillRect(Math.max(0, endX), 0, width - Math.max(0, endX), height);
            }
        }
    }

    onContentXChanged: bg.requestPaint()
    onContentYChanged: bg.requestPaint()
    onWidthChanged: bg.requestPaint()
    onHeightChanged: bg.requestPaint()
    Connections {
        target: Theme
        function onSignatureChanged() { bg.requestPaint(); }
    }
    Connections {
        target: grid.roll
        function onMeasuresChanged() { bg.requestPaint(); }
        function onPxPerTickChanged() { bg.requestPaint(); }
        function onRowHeightChanged() { bg.requestPaint(); }
        function onSnapTicksChanged() { bg.requestPaint(); }
        function onViewStavesChanged() { bg.requestPaint(); }
    }

    // ------------------------------------------------- empty-area interaction
    MouseArea {
        id: area
        width: grid.contentWidth
        height: grid.contentHeight
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        preventStealing: true
        cursorShape: grid.mode === "pan" ? Qt.ClosedHandCursor : Qt.ArrowCursor

        // middle-drag panning works in global coordinates, since this area
        // moves with the content while it scrolls
        property point panFrom
        property real panX: 0
        property real panY: 0

        onPressed: function (mouse) {
            grid.forceActiveFocus();
            if (mouse.button === Qt.MiddleButton) {
                panFrom = mapToGlobal(mouse.x, mouse.y);
                panX = grid.contentX;
                panY = grid.contentY;
                grid.mode = "pan";
                return;
            }
            if (grid.mode === "pan") { return; }
            if (mouse.button === Qt.RightButton) {
                grid.roll.setSelection([], true);
                return;
            }
            if (mouse.modifiers & Qt.ShiftModifier) {
                grid.mode = "band";
                grid.bandX1 = grid.bandX2 = mouse.x;
                grid.bandY1 = grid.bandY2 = mouse.y;
                return;
            }
            if (!grid.roll.staffPitched) { return; }
            grid.freeSnap = !!(mouse.modifiers & Qt.AltModifier);
            var g = grid.gridStep();
            var start = Model.snap(grid.tickAt(mouse.x), g, "floor");
            var pitch = grid.pitchAt(mouse.y);
            grid.drawNote = { pitch: pitch, start: start, dur: grid.roll.noteLength() };
            grid.pressX = mouse.x;
            grid.moved = false;
            grid.mode = "draw";
            grid.roll.setSelection([], false);
            grid.roll.previewPitch(pitch, start);
        }
        onPositionChanged: function (mouse) {
            if (grid.mode === "pan") {
                var p = mapToGlobal(mouse.x, mouse.y);
                grid.contentX = grid.clampX(panX - (p.x - panFrom.x));
                grid.contentY = grid.clampY(panY - (p.y - panFrom.y));
            } else if (grid.mode === "band") {
                grid.bandX2 = mouse.x;
                grid.bandY2 = mouse.y;
            } else if (grid.mode === "draw") {
                if (!grid.moved && Math.abs(mouse.x - grid.pressX) < 4) { return; }
                grid.moved = true;
                grid.freeSnap = !!(mouse.modifiers & Qt.AltModifier);
                var g = grid.gridStep();
                var end = Model.snap(grid.tickAt(mouse.x), g, "ceil");
                var d = Math.max(g, end - grid.drawNote.start);
                grid.drawNote = { pitch: grid.drawNote.pitch, start: grid.drawNote.start, dur: d };
            }
        }
        onReleased: function (mouse) {
            if (grid.mode === "pan") {
                if (mouse.button === Qt.MiddleButton) { grid.mode = ""; }
            } else if (grid.mode === "band") {
                var x1 = Math.min(grid.bandX1, grid.bandX2), x2 = Math.max(grid.bandX1, grid.bandX2);
                var y1 = Math.min(grid.bandY1, grid.bandY2), y2 = Math.max(grid.bandY1, grid.bandY2);
                var t1 = grid.tickAt(x1), t2 = grid.tickAt(x2);
                var p1 = grid.pitchAt(y2), p2 = grid.pitchAt(y1);
                var sel = grid.roll.notes.filter(function (n) {
                    return n.start < t2 && Model.noteEnd(n) > t1 && n.pitch >= p1 && n.pitch <= p2;
                });
                grid.mode = "";
                grid.roll.setSelection(sel, true);
            } else if (grid.mode === "draw") {
                var dn = grid.drawNote;
                grid.mode = "";
                grid.drawNote = null;
                grid.roll.addNote(dn.pitch, dn.start, dn.dur);
            }
        }
    }

    // ------------------------------------------------------ playback line
    Rectangle {
        id: playhead
        z: 20
        visible: grid.roll && grid.roll.playTick >= 0
        x: (grid.roll ? grid.roll.playTick * grid.roll.pxPerTick : 0) - width / 2
        y: 0
        width: 2
        height: grid.contentHeight
        color: Theme.playhead
        opacity: grid.roll && grid.roll.playing ? 1 : 0.6
    }

    // ------------------------------------------------------------- notes
    Repeater {
        model: grid.roll ? grid.roll.notes : []
        // (the delegate has its own "grid"/"roll" properties, so go through gridSelf)
        delegate: NoteItem {
            note: modelData
            grid: gridSelf
            roll: gridSelf.roll
        }
    }

    // note being drawn
    Rectangle {
        visible: grid.mode === "draw" && grid.drawNote !== null
        x: grid.drawNote ? grid.drawNote.start * grid.roll.pxPerTick : 0
        y: grid.drawNote ? (grid.roll.highestPitch - grid.drawNote.pitch) * grid.roll.rowHeight + 1 : 0
        width: grid.drawNote ? Math.max(3, grid.drawNote.dur * grid.roll.pxPerTick - 1) : 0
        height: grid.roll ? grid.roll.rowHeight - 1 : 0
        radius: 2
        color: Theme.ghost
        opacity: 0.8
    }

    // rubber band
    Rectangle {
        visible: grid.mode === "band"
        x: Math.min(grid.bandX1, grid.bandX2)
        y: Math.min(grid.bandY1, grid.bandY2)
        width: Math.abs(grid.bandX2 - grid.bandX1)
        height: Math.abs(grid.bandY2 - grid.bandY1)
        color: Theme.band
        border.color: Theme.ghost
    }
}
