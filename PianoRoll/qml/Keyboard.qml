// SPDX-License-Identifier: GPL-3.0-only
// Vertical piano keyboard on the left. Clicking a key plays it.
import QtQuick

Item {
    id: kb
    property var roll
    property real contentY: 0
    property int pressedPitch: -1
    clip: true

    function pitchAtY(y) {
        return roll.highestPitch - Math.floor((y + contentY) / roll.rowHeight);
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            if (!kb.roll) { return; }
            var rh = kb.roll.rowHeight;
            var top = kb.contentY;
            var first = Math.max(0, Math.floor(top / rh));
            var last = Math.min(kb.roll.highestPitch, Math.ceil((top + height) / rh));
            ctx.font = Theme.canvasFont(Math.min(Theme.smallFontSize, rh - 3));
            ctx.textBaseline = "middle";
            for (var row = first; row <= last; ++row) {
                var pitch = kb.roll.highestPitch - row;
                if (pitch < kb.roll.lowestPitch) { break; }
                var y = row * rh - top;
                var black = Theme.isBlack(pitch);
                ctx.fillStyle = pitch === kb.pressedPitch ? Theme.keyPressed : (black ? Theme.keyBlack : Theme.keyWhite);
                ctx.fillRect(0, y, black ? width * 0.62 : width, rh);
                if (black) {
                    ctx.fillStyle = Theme.keyWhite;
                    ctx.fillRect(width * 0.62, y, width * 0.38, rh);
                }
                ctx.fillStyle = Theme.keyLine;
                ctx.fillRect(0, Math.round(y + rh) - 1, width, 1);
                if (pitch % 12 === 0) {
                    ctx.fillStyle = Theme.keyLabel;
                    ctx.textAlign = "right";
                    ctx.fillText(Theme.pitchName(pitch), width - 4, y + rh / 2);
                    ctx.textAlign = "left";
                }
            }
            ctx.fillStyle = Theme.separator;
            ctx.fillRect(width - 1, 0, 1, height);
        }
    }

    MouseArea {
        anchors.fill: parent
        onPressed: function (mouse) {
            kb.roll.focusGrid();
            kb.pressedPitch = kb.pitchAtY(mouse.y);
            canvas.requestPaint();
            kb.roll.previewPitch(kb.pressedPitch, 0);
        }
        onReleased: { kb.pressedPitch = -1; canvas.requestPaint(); }
        onWheel: function (wheel) { kb.roll.gridScrollBy(0, -wheel.angleDelta.y); }
    }

    Connections {
        target: Theme
        function onSignatureChanged() { canvas.requestPaint(); }
    }
    Connections {
        target: kb.roll
        function onRowHeightChanged() { canvas.requestPaint(); }
    }
    onContentYChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()
}
