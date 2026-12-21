// SPDX-License-Identifier: GPL-3.0-only
// One note in the grid. Colour shows the voice, brightness the velocity.
// When several staves are shown, notes of the lower staves are drawn as
// outlines with a light fill (e.g. the left hand of a piano).
import QtQuick

Rectangle {
    id: item
    property var note
    property var grid
    property var roll

    readonly property bool sel: roll.selectedKeys[note.key] === true
    readonly property bool moving: sel && grid.mode === "move"
    readonly property bool resizing: sel && grid.mode === "resize"
    readonly property int shownDur: resizing ? Math.max(grid.gridStep(), note.dur + grid.dDur) : note.dur
    readonly property int shownPitch: moving ? note.pitch + grid.dPitch : note.pitch
    readonly property bool lowerStaff: roll.staffRank(note) > 0
    readonly property color voiceColor: Theme.voiceColors[note.voice] || Theme.voiceColors[0]

    x: (note.start + (moving ? grid.dTick : 0)) * roll.pxPerTick
    y: (roll.highestPitch - shownPitch) * roll.rowHeight + 1
    width: Math.max(4, shownDur * roll.pxPerTick - 1)
    height: roll.rowHeight - 1
    radius: 2
    color: lowerStaff ? Theme.alpha(voiceColor, 0.35) : voiceColor
    opacity: (moving || resizing) ? 0.85 : 1
    border.width: sel || lowerStaff ? 2 : 1
    border.color: sel ? Theme.selected : (lowerStaff ? voiceColor : Qt.darker(voiceColor, 1.5))

    // velocity shading: darker for softer notes ("auto" velocity = 0 shows as full)
    Rectangle {
        anchors.fill: parent
        anchors.margins: item.border.width
        radius: 1
        color: "black"
        opacity: item.note.velocity ? 0.45 * (1 - item.note.velocity / 127) : 0
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        x: 4
        visible: item.width > 34 && item.height >= 10
        text: Theme.pitchName(item.shownPitch)
        color: item.lowerStaff ? Theme.text : "white"
        font.pixelSize: Math.min(10, item.height - 2)
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        preventStealing: true
        readonly property bool atEdge: mouseX > item.width - Math.min(8, item.width / 3)
        cursorShape: atEdge || item.resizing ? Qt.SizeHorCursor : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)

        onPressed: function (mouse) {
            if (mouse.button === Qt.RightButton) {
                item.roll.deleteNotes(item.sel ? item.roll.selectedNotes() : [item.note]);
                return;
            }
            var p = mapToItem(item.grid.contentItem, mouse.x, mouse.y);
            item.grid.beginNote(item.note, p.x, p.y, atEdge, mouse.modifiers);
        }
        onPositionChanged: function (mouse) {
            if (!pressed) { return; }
            var p = mapToItem(item.grid.contentItem, mouse.x, mouse.y);
            item.grid.updateNote(p.x, p.y, mouse.modifiers);
        }
        onReleased: item.grid.endNote()
        onDoubleClicked: function (mouse) {
            if (mouse.button === Qt.LeftButton) { item.roll.deleteNotes([item.note]); }
        }
    }
}
