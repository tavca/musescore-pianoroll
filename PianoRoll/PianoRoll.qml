// SPDX-License-Identifier: GPL-3.0-only
//
// Piano Roll for MuseScore Studio 4.7+
//
// A DAW-style piano roll that edits the current score. The roll and the
// score stay in sync both ways: edits in the roll are written to the score
// right away (one undo step each), and changes made in the score (note
// input, undo, palette, ...) show up in the roll within a fraction of a
// second.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import MuseScore 3.0
import "js/model.js" as Model
import "js/scoreReader.js" as Reader
import "js/scoreWriter.js" as Writer
import "js/shortcuts.js" as Shortcuts
import "js/playback.js" as Playback
import "qml"

MuseScore {
    id: root
    title: "Piano Roll"
    description: "DAW-style piano roll editor that stays in sync with the score."
    version: "0.1.0"
    pluginType: "dialog"
    requiresScore: true
    categoryCode: "composing-arranging-tools"
    thumbnailName: "pianoroll.png"

    // Window size. The host opens plugin windows with a fixed size taken
    // from implicitWidth/Height (minimum = maximum size), which breaks the
    // window's maximize button. So once the window is shown the roll lifts
    // those limits again (see unlockWindowSize) and follows the real window
    // size; the grip in the bottom right corner resizes it too.
    // savedWidth/Height are what is remembered between sessions: the last
    // size while the window was not maximized.
    property int savedWidth: 1100
    property int savedHeight: 640
    property int rollWidth: savedWidth
    property int rollHeight: savedHeight
    readonly property int minRollWidth: 640
    readonly property int minRollHeight: 360
    implicitWidth: rollWidth
    implicitHeight: rollHeight
    width: implicitWidth
    height: implicitHeight

    // ----------------------------------------------------------------- state
    property int staffIdx: 0        // top staff shown
    property var viewStaves: [0]    // staff indices shown, top to bottom
    property bool combineStaves: true // show all staves of piano-like parts together
    property var staves: []
    property var notes: []          // roll notes of the staves shown
    property var measures: []
    property var selectedKeys: ({}) // key -> true
    property string fingerprintValue: ""
    property string scoreSelSig: ""
    property var lastScore: null
    property bool staffPitched: true

    property int snapTicks: 120
    property int lastLength: 480
    property int fixedLength: 0     // 0 = use lastLength
    property real pxPerTick: 0.12
    property int rowHeight: 14
    property bool followScore: true
    property bool previewOn: true
    property string status: ""

    readonly property int lowestPitch: 0
    readonly property int highestPitch: 127

    // ------------------------------------------------------------- helpers
    function env() {
        return {
            score: curScore,
            Element: Element,
            fraction: function (n, d) { return fraction(n, d); },
            cmd: function (name) { cmd(name); },
            removeElement: function (el) { removeElement(el); }
        };
    }

    function setStatus(s) { status = s; statusTimer.restart(); }

    function noteLength() { return fixedLength > 0 ? fixedLength : lastLength; }

    function isSelected(n) { return !!selectedKeys[n.key]; }

    function selectedNotes() {
        var out = [];
        for (var i = 0; i < notes.length; ++i) { if (selectedKeys[notes[i].key]) { out.push(notes[i]); } }
        return out;
    }

    function setSelection(list, pushToScore) {
        var m = {};
        for (var i = 0; i < list.length; ++i) { m[list[i].key] = true; }
        selectedKeys = m;
        if (pushToScore !== false) { pushSelectionToScore(); }
    }

    function scoreEndTick() { return Model.scoreEnd(measures); }

    // ------------------------------------------------------- score -> roll
    function refresh(force) {
        if (!curScore) {
            notes = [];
            measures = [];
            fingerprintValue = "";
            return;
        }
        if (!lastScore || !curScore.is(lastScore)) {
            lastScore = curScore;
            selectedKeys = {};
            force = true;
            staves = Reader.staffList(env());
            applyView(viewFor(0));
            centerOnContent = true;
        }
        if (viewStaves[viewStaves.length - 1] >= curScore.nstaves) {
            staves = Reader.staffList(env());
            applyView(viewFor(0));
            force = true;
        }

        var t0 = Date.now();
        var res = Reader.readStaves(env(), viewStaves);
        var fp = Model.fingerprint(res.notes) + "|" + res.measures.length;
        if (force || fp !== fingerprintValue) {
            fingerprintValue = fp;
            notes = res.notes;
            measures = res.measures;
            if (curScore.nstaves !== staves.length) { staves = Reader.staffList(env()); }
            staffPitched = viewStaves.every(function (s) { return !staves[s] || staves[s].pitched; });
            // drop selection keys that no longer exist
            var keep = {};
            for (var i = 0; i < notes.length; ++i) { if (selectedKeys[notes[i].key]) { keep[notes[i].key] = true; } }
            selectedKeys = keep;
            if (centerOnContent) { centerOnContent = false; grid.centerOnNotes(); }
        }
        // adapt the polling rate to the cost of reading big scores
        if (!playing) { tempoMap = Playback.tempoMap(Reader.readTempos(env())); }
        var cost = Date.now() - t0;
        pollTimer.interval = Math.min(1500, Math.max(300, cost * 6));
        syncSelectionFromScore();
    }
    property bool centerOnContent: true

    function syncSelectionFromScore() {
        if (!curScore || grid.dragging) { return; }
        var keys = Reader.selectedKeys(env(), viewStaves);
        var sig = Object.keys(keys).sort().join(",");
        if (sig === scoreSelSig) { return; }
        scoreSelSig = sig;
        if (!followScore) { return; }
        if (sig === "") {
            // follow the score to another staff if a note is selected there
            var other = selectedNoteStaff();
            if (other >= 0 && viewStaves.indexOf(other) < 0) { switchStaff(other); }
            return;
        }
        selectedKeys = keys;
        grid.ensureKeysVisible(keys);
    }

    function selectedNoteStaff() {
        var els = curScore.selection.elements;
        for (var i = 0; i < els.length && i < 50; ++i) {
            if (els[i] && els[i].type === Element.NOTE) {
                var ch = els[i].parent;
                if (ch) { return Math.floor(ch.track / 4); }
            }
        }
        return -1;
    }

    // Staves to show for `idx`: all staves of its part when the part has
    // several (piano, organ, harp) and combineStaves is on.
    function viewFor(idx) {
        var st = staves[idx];
        if (!st || !combineStaves || st.partCount < 2) { return [idx]; }
        var out = [];
        for (var i = 0; i < st.partCount; ++i) { out.push(st.partFirst + i); }
        return out;
    }

    function applyView(list) {
        viewStaves = list;
        staffIdx = list[0];
    }

    // "p:<first staff>" shows a whole part, "s:<staff>" one staff
    readonly property string viewKey: (viewStaves.length > 1 ? "p:" : "s:") + viewStaves[0]

    function selectView(key) {
        var idx = parseInt(key.slice(2), 10);
        combineStaves = key.charAt(0) === "p";
        switchStaff(idx);
    }

    function switchStaff(idx) {
        if (idx < 0 || idx >= staves.length) { return; }
        applyView(viewFor(idx));
        selectedKeys = {};
        scoreSelSig = "";
        centerOnContent = true;
        refresh(true);
    }

    // ------------------------------------------------------- roll -> score
    function pushSelectionToScore() {
        if (!curScore) { return; }
        var sel = selectedNotes();
        var s = curScore.selection;
        s.clear();
        var first = null;
        for (var i = 0; i < sel.length; ++i) {
            var n = Writer.findNote(env(), sel[i].track, sel[i].start, sel[i].pitch);
            if (n) {
                s.select(n, i > 0);
                if (!first) { first = n; }
            }
        }
        if (first && followScore) { curScore.showElementInScore(first, Model.staffOfTrack(sel[0].track)); }
        scoreSelSig = Object.keys(Reader.selectedKeys(env(), viewStaves)).sort().join(",");
    }

    function afterEdit(selectWhere, result) {
        refresh(true);
        if (selectWhere) {
            var sel = [];
            for (var i = 0; i < notes.length; ++i) {
                var n = notes[i];
                for (var j = 0; j < selectWhere.length; ++j) {
                    if (selectWhere[j].start === n.start && selectWhere[j].pitch === n.pitch) { sel.push(n); break; }
                }
            }
            setSelection(sel, true);
        }
        if (result && result.overflow && result.overflow.length) {
            setStatus(result.overflow.length + " note(s) did not fit: a staff has at most 4 voices.");
        } else if (result && result.broken) {
            setStatus(result.broken + " triplet note(s) cross a barline and could not be tied (add the tie in the score).");
        }
    }

    function lockedCopy(list) {
        return list.map(function (n) { var c = Model.cloneNote(n); c.locked = true; delete c.ref; return c; });
    }

    function addNote(pitch, start, dur) {
        if (!curScore || !staffPitched) { return; }
        var nn = { pitch: pitch, start: start, dur: dur, voice: 0, velocity: 0,
                   track: Model.staffForPitch(pitch, viewStaves) * 4 };
        var after = lockedCopy(notes);
        after.push(nn);
        var res = Writer.rewrite(env(), viewStaves, notes, after, start, start + dur, "Piano Roll: add note");
        lastLength = dur;
        afterEdit([nn], res);
    }

    // Copy the given notes dp semitones up/down (same staff, start, length,
    // velocity) in one edit and select the copies. Copies that would leave
    // the pitch range or land on an existing note are skipped.
    function duplicateNotes(list, dp) {
        if (!curScore || !staffPitched || !list.length) { return; }
        var taken = {};
        notes.forEach(function (n) { taken[n.track + ":" + n.start + ":" + n.pitch] = true; });
        var copies = [];
        var from = Infinity, to = 0;
        list.forEach(function (n) {
            var p = n.pitch + dp;
            var k = n.track + ":" + n.start + ":" + p;
            if (p < lowestPitch || p > highestPitch || taken[k]) { return; }
            taken[k] = true;
            copies.push({ pitch: p, start: n.start, dur: n.dur, voice: 0, velocity: n.velocity, track: n.track });
            from = Math.min(from, n.start);
            to = Math.max(to, Model.noteEnd(n));
        });
        if (!copies.length) { setStatus("Nothing to duplicate: the copies would land on existing notes or outside the range."); return; }
        var after = lockedCopy(notes).concat(copies);
        var res = Writer.rewrite(env(), viewStaves, notes, after, from, to, "Piano Roll: duplicate notes");
        afterEdit(copies, res);
    }

    // Voice of the selected notes: 0-3, -1 = nothing selected, -2 = mixed.
    readonly property int selectionVoice: {
        var v = -1;
        for (var i = 0; i < notes.length; ++i) {
            if (!selectedKeys[notes[i].key]) { continue; }
            if (v === -1) { v = notes[i].voice; } else if (v !== notes[i].voice) { return -2; }
        }
        return v;
    }

    // Put the given notes into voice v (0-3) of their staff, in one edit.
    // All other notes keep their voice. A note that overlaps a note of a
    // different length in voice v cannot go there; MuseScore would need a
    // tie or split, so it stays in a voice it fits in and we say so.
    function setVoice(list, v) {
        if (!curScore || !staffPitched || v < 0 || v > 3) { return; }
        var keys = {};
        list.forEach(function (n) { keys[n.key] = true; });
        var plan = Model.voiceChange(notes, keys, v);
        if (!plan) { return; }
        var res = Writer.rewrite(env(), viewStaves, notes, plan.after, plan.from, plan.to, "Piano Roll: voice " + (v + 1));
        afterEdit(list, res);
        var missed = selectedNotes().filter(function (n) { return n.voice !== v; }).length;
        if (missed && !(res && res.overflow && res.overflow.length)) {
            setStatus(missed + " note(s) could not go to voice " + (v + 1)
                      + ": it has an overlapping note of a different length there.");
        }
    }

    // moved: [{from: rollNote, to: {pitch, start, dur, track (optional: move to another staff)}}]
    function applyMoves(moved, label) {
        if (!curScore || !moved.length) { return; }
        var pitchOnly = true;
        var movedKeys = {};
        for (var i = 0; i < moved.length; ++i) {
            var m = moved[i];
            movedKeys[m.from.key] = true;
            if (m.to.start !== m.from.start || m.to.dur !== m.from.dur) { pitchOnly = false; }
            if (m.to.track !== undefined && m.to.track !== m.from.track) { pitchOnly = false; }
        }
        if (pitchOnly) {
            // fast path unless a moved note would land on an existing note
            // of the same chord
            for (var a = 0; a < moved.length && pitchOnly; ++a) {
                for (var b = 0; b < notes.length; ++b) {
                    var o = notes[b];
                    if (movedKeys[o.key]) { continue; }
                    if (o.track === moved[a].from.track && o.start === moved[a].from.start && o.pitch === moved[a].to.pitch) {
                        pitchOnly = false; break;
                    }
                }
            }
        }
        var targets = moved.map(function (m) { return m.to; });
        if (pitchOnly) {
            Writer.transpose(env(), moved.map(function (m) { return { note: m.from, delta: m.to.pitch - m.from.pitch }; }));
            afterEdit(targets, null);
            return;
        }
        var after = [];
        var from = Infinity, to = 0;
        for (var k = 0; k < notes.length; ++k) {
            if (!movedKeys[notes[k].key]) { after.push(lockedCopy([notes[k]])[0]); }
        }
        for (var q = 0; q < moved.length; ++q) {
            var f = moved[q].from, t = moved[q].to;
            var c = Model.cloneNote(f);
            delete c.ref;
            c.pitch = t.pitch; c.start = t.start; c.dur = t.dur; c.locked = false;
            if (t.track !== undefined && t.track !== f.track) { c.track = t.track; c.voice = 0; }
            after.push(c);
            from = Math.min(from, f.start, t.start);
            to = Math.max(to, Model.noteEnd(f), t.start + t.dur);
        }
        var res = Writer.rewrite(env(), viewStaves, notes, after, from, to, label || "Piano Roll: move notes");
        afterEdit(targets, res);
    }

    // Moves the selected notes to the staff above (dir -1) or below (+1)
    // among the staves shown.
    function moveToStaff(dir) {
        var sel = selectedNotes();
        if (!sel.length) { return; }
        if (viewStaves.length < 2) {
            setStatus("Pick a part with several staves (e.g. \"Piano (both staves)\") to move notes between staves.");
            return;
        }
        var list = [];
        for (var i = 0; i < sel.length; ++i) {
            var pos = viewStaves.indexOf(Model.staffOfTrack(sel[i].track)) + dir;
            if (pos < 0 || pos >= viewStaves.length) {
                setStatus(dir < 0 ? "Selected notes are already on the top staff." : "Selected notes are already on the bottom staff.");
                return;
            }
            list.push({ from: sel[i], to: { pitch: sel[i].pitch, start: sel[i].start, dur: sel[i].dur,
                                            track: viewStaves[pos] * 4 } });
        }
        applyMoves(list, "Piano Roll: move to staff");
    }

    // index of a note's staff among the staves shown (0 = top)
    function staffRank(n) { return viewStaves.indexOf(Model.staffOfTrack(n.track)); }

    function deleteNotes(list) {
        if (!curScore || !list.length) { return; }
        Writer.deleteNotes(env(), staffIdx, list, measures);
        selectedKeys = {};
        afterEdit(null, null);
    }

    function setVelocity(list, vel) {
        if (!curScore || !list.length) { return; }
        Writer.setVelocities(env(), list.map(function (n) { return { note: n, velocity: vel }; }));
        afterEdit(null, null);
    }

    function previewPitch(pitch, tick) {
        if (!previewOn || !curScore || !staffPitched) { return; }
        Writer.preview(env(), staffIdx, pitch, tick);
    }

    function gridScrollBy(dx, dy) { grid.scrollBy(dx, dy); }
    function focusGrid() { if (!shortcutsOpen) { grid.forceActiveFocus(); } }
    function popupOpen() { return toolbar.popupOpen || shortcutsOpen; }

    // ------------------------------------------------------ shortcuts
    // user changes as JSON (only actions that differ from the defaults)
    property string shortcutsJson: ""
    readonly property var shortcutBindings: Shortcuts.resolve(shortcutsJson)
    readonly property var shortcutMap: Shortcuts.buildMap(shortcutBindings)
    property bool shortcutsOpen: false
    onShortcutsOpenChanged: if (!shortcutsOpen) { Qt.callLater(focusGrid); }

    function shortcutText(id) { return Shortcuts.text(shortcutBindings, id); }

    function storeShortcuts(result) {
        shortcutsJson = Shortcuts.serialize(result.bindings);
        if (result.stolenFrom.length) {
            setStatus("Removed that key from: " + result.stolenFrom.map(Shortcuts.labelOf).join(", "));
        }
    }
    function setShortcut(id, slot, seq) { storeShortcuts(Shortcuts.assign(shortcutBindings, id, slot, seq)); }
    function resetShortcut(id) { storeShortcuts(Shortcuts.reset(shortcutBindings, id)); }
    function resetAllShortcuts() { shortcutsJson = ""; setStatus("All shortcuts are back to the defaults."); }

    function undo() { cmd("action://notation/undo"); refresh(true); }
    function redo() { cmd("action://notation/redo"); refresh(true); }

    // ----------------------------------------------------------------- UI
    Rectangle {
        anchors.fill: parent
        color: Theme.bg

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Toolbar {
                id: toolbar
                Layout.fillWidth: true
                roll: root
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Ruler {
                    id: ruler
                    x: keyboard.width
                    y: 0
                    width: parent.width - keyboard.width
                    height: 24
                    roll: root
                    contentX: grid.contentX
                }

                Keyboard {
                    id: keyboard
                    x: 0
                    y: ruler.height
                    width: 64
                    height: grid.height
                    roll: root
                    contentY: grid.contentY
                }

                NoteGrid {
                    id: grid
                    x: keyboard.width
                    y: ruler.height
                    width: parent.width - keyboard.width
                    height: parent.height - ruler.height - velocityLane.height - 1
                    roll: root
                }

                // corner above the keyboard
                Rectangle {
                    x: 0; y: 0
                    width: keyboard.width; height: ruler.height
                    color: Theme.panel
                }

                // left header of the velocity lane
                Rectangle {
                    x: 0; y: velocityLane.y
                    width: keyboard.width; height: velocityLane.height
                    color: Theme.panel
                    Text {
                        x: 8; y: 6
                        text: "Velocity"
                        color: Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.smallFontSize
                    }
                }

                Rectangle {
                    x: 0; y: ruler.height - 1
                    width: parent.width; height: 1
                    color: Theme.separator
                }
                Rectangle {
                    x: keyboard.width - 1; y: 0
                    width: 1; height: parent.height
                    color: Theme.separator
                }
                Rectangle {
                    x: 0; y: grid.y + grid.height
                    width: parent.width; height: 1
                    color: Theme.separator
                }

                VelocityLane {
                    id: velocityLane
                    x: keyboard.width
                    y: parent.height - height
                    width: parent.width - keyboard.width
                    height: 76
                    roll: root
                    contentX: grid.contentX
                }

                Rectangle {
                    anchors.centerIn: grid
                    visible: !curScore || !root.staffPitched
                    color: Theme.panel
                    border.color: Theme.separator
                    radius: 4
                    width: msg.implicitWidth + 48
                    height: msg.implicitHeight + 32
                    Text {
                        id: msg
                        anchors.centerIn: parent
                        color: Theme.text
                        font: Theme.bodyFont
                        text: !curScore ? "Open a score to use the piano roll."
                                        : "This staff is not a pitched staff (drums or tablature).\nPick another staff above."
                        horizontalAlignment: Text.AlignHCenter
                    }
                }

                // status messages (cleared after a few seconds by statusTimer)
                Rectangle {
                    anchors.horizontalCenter: grid.horizontalCenter
                    anchors.bottom: grid.bottom
                    anchors.bottomMargin: 20
                    visible: root.status !== "" && !root.shortcutsOpen
                    width: Math.min(statusText.implicitWidth + 32, grid.width - 32)
                    height: statusText.implicitHeight + 16
                    radius: 4
                    color: Theme.panel
                    border.color: Theme.accent
                    Text {
                        id: statusText
                        anchors.centerIn: parent
                        width: parent.width - 32
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        color: Theme.text
                        font: Theme.bodyFont
                        text: root.status
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.status = ""
                    }
                }
            }
        }
    }

    ShortcutSettings {
        anchors.fill: parent
        z: 50
        visible: root.shortcutsOpen
        roll: root
    }

    Settings {
        category: "PianoRollPlugin"
        property alias rollWidth: root.savedWidth
        property alias rollHeight: root.savedHeight
        property alias snapTicks: root.snapTicks
        property alias fixedLength: root.fixedLength
        property alias pxPerTick: root.pxPerTick
        property alias rowHeight: root.rowHeight
        property alias followScore: root.followScore
        property alias previewOn: root.previewOn
        property alias combineStaves: root.combineStaves
        property alias shortcuts: root.shortcutsJson
    }

    // resize grip
    Rectangle {
        width: 16; height: 16
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        color: "transparent"
        z: 100
        Canvas {
            anchors.fill: parent
            Connections {
                target: Theme
                function onSignatureChanged() { gripCanvas.requestPaint(); }
            }
            id: gripCanvas
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                ctx.strokeStyle = Theme.textDim;
                ctx.beginPath();
                for (var i = 4; i < 16; i += 4) { ctx.moveTo(16, i); ctx.lineTo(i, 16); }
                ctx.stroke();
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.SizeFDiagCursor
            property point startPos
            property int startW
            property int startH
            onPressed: function (mouse) {
                startPos = mapToGlobal(mouse.x, mouse.y);
                startW = root.rollWidth; startH = root.rollHeight;
            }
            onPositionChanged: function (mouse) {
                var p = mapToGlobal(mouse.x, mouse.y);
                root.rollWidth = Math.max(root.minRollWidth, Math.round(startW + p.x - startPos.x));
                root.rollHeight = Math.max(root.minRollHeight, Math.round(startH + p.y - startPos.y));
                root.rememberSize();
            }
        }
    }

    // ------------------------------------------------------ playback position
    // The host's playback toolbar model reports the playback time and the
    // measure/beat being played; Playback.playTick turns that into a tick.
    // Created at run time so that a host without it still loads the roll.
    property var playModel: null
    property real playTick: -1            // -1 = unknown
    property bool playing: false
    property var tempoMap: Playback.tempoMap([])
    property var playAnchor: null
    property real lastPlaySec: -1

    function createPlayModel() {
        if (playModel) { return; }
        try {
            playModel = Qt.createQmlObject("import MuseScore.Playback\nPlaybackToolBarModel {}", root, "playModel");
            playModel.load();
        } catch (e) {
            playModel = null;
        }
    }

    function playTotalSec() { return playModel ? Playback.dateSeconds(playModel.maxPlayTime) : 0; }

    function updatePlayPosition() {
        if (!playModel || !curScore || !measures.length) { playTick = -1; return; }
        var sec = playModel.playPosition * playTotalSec();
        var info = { measure: playModel.measureNumber, beat: playModel.beatNumber, beats: playModel.maxBeatNumber };
        var r = Playback.playTick(tempoMap, measures, sec, info, playAnchor);
        playAnchor = r.anchor;
        if (lastPlaySec >= 0 && sec !== lastPlaySec) { playing = true; playStopTimer.restart(); }
        lastPlaySec = sec;
        playTick = r.tick;
        if (playing && followScore) { grid.followPlayhead(playTick); }
    }

    // Move the playback position (clicks on the ruler). Exact without
    // repeats; with repeats it lands in the first pass.
    function seekTo(tick) {
        var total = playTotalSec();
        if (!playModel || total <= 0) { return; }
        var t = Math.max(0, Math.min(tick, Model.scoreEnd(measures)));
        playModel.playPosition = Math.min(1, Playback.tickToSec(tempoMap, t) / total);
        playAnchor = null;
        updatePlayPosition();
    }

    Timer {
        id: playTimer
        interval: 30
        repeat: true
        running: root.visible && root.playModel !== null
        onTriggered: root.updatePlayPosition()
    }
    Timer {
        id: playStopTimer
        interval: 300
        onTriggered: root.playing = false
    }

    Timer {
        id: pollTimer
        interval: 350
        repeat: true
        running: root.visible && !grid.dragging && !velocityLane.dragging
        onTriggered: root.refresh(false)
    }

    Timer {
        id: statusTimer
        interval: 6000
        onTriggered: root.status = ""
    }

    // ------------------------------------------------------- window size
    readonly property var ownWindow: root.Window.window

    function unlockWindowSize() {
        var w = ownWindow;
        if (!w) { return; }
        if (w.minimumWidth !== minRollWidth) { w.minimumWidth = minRollWidth; }
        if (w.minimumHeight !== minRollHeight) { w.minimumHeight = minRollHeight; }
        if (w.maximumWidth !== 16777215) { w.maximumWidth = 16777215; }
        if (w.maximumHeight !== 16777215) { w.maximumHeight = 16777215; }
    }

    // The window was resized (maximize, restore, dragging its frame): fill
    // it. Content and window size then match, so the host leaves the window
    // alone.
    function followWindowSize() {
        var w = ownWindow;
        if (!w || w.width <= 0 || w.height <= 0) { return; }
        if (w.width !== rollWidth) { rollWidth = w.width; }
        if (w.height !== rollHeight) { rollHeight = w.height; }
        rememberSize();
    }

    function rememberSize() {
        var w = ownWindow;
        var normal = !w || (w.visibility !== Window.Maximized && w.visibility !== Window.FullScreen);
        if (!normal) { return; }
        if (savedWidth !== rollWidth) { savedWidth = rollWidth; }
        if (savedHeight !== rollHeight) { savedHeight = rollHeight; }
    }

    Connections {
        target: root.ownWindow
        ignoreUnknownSignals: true
        // the host sets minimum = maximum whenever it applies our size
        function onMinimumWidthChanged() { Qt.callLater(root.unlockWindowSize); }
        function onMinimumHeightChanged() { Qt.callLater(root.unlockWindowSize); }
        function onMaximumWidthChanged() { Qt.callLater(root.unlockWindowSize); }
        function onMaximumHeightChanged() { Qt.callLater(root.unlockWindowSize); }
        function onWidthChanged() { Qt.callLater(root.followWindowSize); }
        function onHeightChanged() { Qt.callLater(root.followWindowSize); }
        function onVisibleChanged() { Qt.callLater(root.unlockWindowSize); }
        function onActiveChanged() { if (root.ownWindow && root.ownWindow.active) { root.focusGrid(); } }
    }

    onOwnWindowChanged: Qt.callLater(unlockWindowSize)

    onRun: {
        createPlayModel();
        Qt.callLater(unlockWindowSize);
        refresh(true);
        grid.forceActiveFocus();
    }

    Component.onCompleted: {
        createPlayModel();
        if (curScore) { refresh(true); }
    }
}
