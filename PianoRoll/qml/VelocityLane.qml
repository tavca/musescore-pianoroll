// SPDX-License-Identifier: GPL-3.0-only
// Velocity editor under the grid. Drag a stem up or down; when the dragged
// note is selected, all selected notes get the new value.
// Velocity 0 means "automatic" (taken from dynamics) and is drawn hollow.
import QtQuick

Item {
    id: lane
    property var roll
    property real contentX: 0
    property bool dragging: false
    property var target: null
    property int liveValue: 0
    clip: true

    Rectangle { anchors.fill: parent; color: Theme.bg }

    function valueAt(y) {
        return Math.max(1, Math.min(127, Math.round((1 - (y - 6) / (height - 12)) * 127)));
    }
    function yFor(v) { return 6 + (1 - v / 127) * (height - 12); }

    function noteNear(x) {
        var best = null, bestD = 9;
        var ns = roll.notes;
        for (var i = 0; i < ns.length; ++i) {
            var nx = ns[i].start * roll.pxPerTick - contentX;
            var d = Math.abs(nx - x);
            if (d < bestD || (d === bestD && roll.isSelected(ns[i]))) { best = ns[i]; bestD = d; }
        }
        return best;
    }

    // playback position (continues the line in the grid)
    Rectangle {
        visible: lane.roll && lane.roll.playTick >= 0
        x: (lane.roll ? lane.roll.playTick * lane.roll.pxPerTick : 0) - lane.contentX - 1
        width: 2
        height: lane.height
        color: Theme.playhead
        opacity: lane.roll && lane.roll.playing ? 1 : 0.6
    }

    Repeater {
        model: lane.roll ? lane.roll.notes : []
        delegate: Item {
            readonly property var n: modelData
            readonly property bool sel: lane.roll.selectedKeys[n.key] === true
            readonly property bool live: lane.dragging && lane.target
                                         && (lane.target.key === n.key || (sel && lane.roll.isSelected(lane.target)))
            readonly property int v: live ? lane.liveValue : (n.velocity || 0)
            readonly property real stemTop: lane.yFor(v || 80)
            x: n.start * lane.roll.pxPerTick - lane.contentX - 3
            y: 0
            width: 7
            height: lane.height
            visible: x > -10 && x < lane.width + 10
            Rectangle {
                x: 3; width: 1
                y: parent.stemTop
                height: lane.height - 6 - parent.stemTop
                color: parent.v ? (Theme.voiceColors[parent.n.voice] || "white") : Theme.textDim
            }
            Rectangle {
                x: 0; y: parent.stemTop - 3
                width: 7; height: 7; radius: 3.5
                color: parent.v ? (Theme.voiceColors[parent.n.voice] || "white") : "transparent"
                border.color: parent.sel ? Theme.selected : (parent.v ? Qt.darker(color, 1.5) : Theme.textDim)
                border.width: parent.sel ? 2 : 1
            }
        }
    }

    Text {
        visible: lane.dragging
        x: 8; y: 4
        color: Theme.text
        font.pixelSize: Theme.smallFontSize
        font.family: Theme.fontFamily
        text: "Velocity " + lane.liveValue
    }

    MouseArea {
        anchors.fill: parent
        preventStealing: true
        onPressed: function (mouse) {
            lane.roll.focusGrid();
            var n = lane.noteNear(mouse.x);
            if (!n) { mouse.accepted = false; return; }
            lane.target = n;
            lane.liveValue = lane.valueAt(mouse.y);
            lane.dragging = true;
        }
        onPositionChanged: function (mouse) {
            if (lane.dragging) { lane.liveValue = lane.valueAt(mouse.y); }
        }
        onReleased: {
            if (!lane.dragging) { return; }
            var t = lane.target;
            var list = lane.roll.isSelected(t) ? lane.roll.selectedNotes() : [t];
            lane.dragging = false;
            lane.target = null;
            lane.roll.setVelocity(list, lane.liveValue);
        }
    }
}
