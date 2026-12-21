// SPDX-License-Identifier: GPL-3.0-only
// Measure numbers and beat ticks above the grid, and the playback
// position. Click or drag on the ruler to move the playback position.
import QtQuick

Item {
    id: ruler
    property var roll
    property real contentX: 0
    clip: true

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = Theme.panel;
            ctx.fillRect(0, 0, width, height);
            if (!ruler.roll) { return; }
            var ms = ruler.roll.measures;
            var ppt = ruler.roll.pxPerTick;
            var x0 = ruler.contentX;
            ctx.font = Theme.canvasFont(Theme.smallFontSize);
            ctx.textBaseline = "middle";
            for (var i = 0; i < ms.length; ++i) {
                var mx = ms[i].tick * ppt - x0;
                var mw = ms[i].ticks * ppt;
                if (mx + mw < 0) { continue; }
                if (mx > width) { break; }
                // beats (quarter notes)
                ctx.strokeStyle = Theme.lineBeat;
                ctx.beginPath();
                for (var b = 480; b < ms[i].ticks; b += 480) {
                    var bx = Math.round(mx + b * ppt) + 0.5;
                    ctx.moveTo(bx, height - 6);
                    ctx.lineTo(bx, height);
                }
                ctx.stroke();
                ctx.strokeStyle = Theme.lineBar;
                ctx.beginPath();
                var px = Math.round(mx) + 0.5;
                ctx.moveTo(px, 0);
                ctx.lineTo(px, height);
                ctx.stroke();
                ctx.fillStyle = Theme.textDim;
                ctx.fillText(String(i + 1), mx + 5, height / 2);
            }
        }
    }

    // playback position marker
    Item {
        id: marker
        visible: ruler.roll && ruler.roll.playTick >= 0
        x: (ruler.roll ? ruler.roll.playTick * ruler.roll.pxPerTick : 0) - ruler.contentX - width / 2
        y: 0
        width: 12
        height: ruler.height
        Canvas {
            id: markerCanvas
            anchors.fill: parent
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                ctx.fillStyle = Theme.playhead;
                ctx.beginPath();
                ctx.moveTo(0, height - 8);
                ctx.lineTo(width, height - 8);
                ctx.lineTo(width / 2, height);
                ctx.closePath();
                ctx.fill();
                ctx.fillRect(width / 2 - 1, 0, 2, height);
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        function seek(mx) {
            var r = ruler.roll;
            if (!r) { return; }
            var step = r.snapTicks > 0 ? r.snapTicks : 120;
            r.seekTo(Math.max(0, Math.round((mx + ruler.contentX) / r.pxPerTick / step) * step));
        }
        onPressed: function (mouse) { seek(mouse.x); }
        onPositionChanged: function (mouse) { if (pressed) { seek(mouse.x); } }
    }

    Connections {
        target: Theme
        function onSignatureChanged() { markerCanvas.requestPaint(); }
    }
    Connections {
        target: Theme
        function onSignatureChanged() { canvas.requestPaint(); }
    }
    Connections {
        target: ruler.roll
        function onMeasuresChanged() { canvas.requestPaint(); }
        function onPxPerTickChanged() { canvas.requestPaint(); }
    }
    onContentXChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
}
