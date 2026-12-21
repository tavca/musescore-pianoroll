// SPDX-License-Identifier: GPL-3.0-only
// Top bar: staff picker, grid, note length, voice, zoom and options.
// Built from the host's own UI components so it looks like the rest of
// the application (and follows its theme and accent color).
import QtQuick
import QtQuick.Layouts
import Muse.Ui
import Muse.UiComponents

Rectangle {
    id: bar
    property var roll
    // a dropdown list is open: the grid leaves the keys to it
    readonly property bool popupOpen: staffDrop.isOpened || snapDrop.isOpened || lengthDrop.isOpened
    implicitHeight: 48
    color: Theme.panel

    readonly property var snapOptions: [
        { text: "1/4", value: 480 },
        { text: "1/8", value: 240 },
        { text: "1/16", value: 120 },
        { text: "1/32", value: 60 },
        { text: "1/8 triplet", value: 160 },
        { text: "1/16 triplet", value: 80 },
        { text: "Off", value: 30 }
    ]
    readonly property var lengthOptions: [
        { text: "Last used", value: 0 },
        { text: "Whole", value: 1920 },
        { text: "Half", value: 960 },
        { text: "Quarter", value: 480 },
        { text: "Eighth", value: 240 },
        { text: "16th", value: 120 }
    ]
    // one entry per staff, plus one for the whole part when it has several
    // staves (piano, organ, harp): those are edited together
    readonly property var staffOptions: {
        var out = [];
        var list = bar.roll ? bar.roll.staves : [];
        for (var i = 0; i < list.length; ++i) {
            var s = list[i];
            if (s.partCount > 1 && s.inPart === 0) {
                out.push({ text: s.partName + (s.partCount === 2 ? " (both staves)" : " (all staves)"), value: "p:" + s.index });
            }
            out.push({ text: s.name, value: "s:" + s.index });
        }
        return out;
    }

    function indexOfValue(list, value, fallback) {
        for (var i = 0; i < list.length; ++i) { if (list[i].value === value) { return i; } }
        return fallback;
    }

    component FieldLabel: StyledTextLabel {
        Layout.alignment: Qt.AlignVCenter
        horizontalAlignment: Text.AlignLeft
    }

    component ToolSeparator: SeparatorLine {
        orientation: Qt.Vertical
        Layout.fillHeight: false
        Layout.preferredHeight: 28
        Layout.alignment: Qt.AlignVCenter
        Layout.leftMargin: 4
        Layout.rightMargin: 4
    }

    component IconButton: FlatButton {
        Layout.alignment: Qt.AlignVCenter
        transparent: true
    }

    // Undo, redo and the settings button stay at the right edge. When the
    // window is too narrow, the rest is clipped and can be scrolled sideways
    // (drag or mouse wheel); the most used controls come first.
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 8

        Flickable {
            id: scroller
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: controls.implicitWidth
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds

            WheelHandler {
                onWheel: function (event) {
                    var d = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                    var max = Math.max(0, scroller.contentWidth - scroller.width);
                    scroller.contentX = Math.max(0, Math.min(max, scroller.contentX - d));
                }
            }

            RowLayout {
                id: controls
                height: scroller.height
                spacing: 8

                FieldLabel { text: "Staff" }
                StyledDropdown {
                    id: staffDrop
                    Layout.preferredWidth: 180
                    model: bar.staffOptions
                    currentIndex: bar.indexOfValue(bar.staffOptions, bar.roll ? bar.roll.viewKey : "", 0)
                    onActivated: function (index, value) { bar.roll.selectView(value); bar.roll.focusGrid(); }
                }

                ToolSeparator {}

                FieldLabel { text: "Grid" }
                StyledDropdown {
                    id: snapDrop
                    Layout.preferredWidth: 120
                    model: bar.snapOptions
                    currentIndex: bar.indexOfValue(bar.snapOptions, bar.roll ? bar.roll.snapTicks : 120, 2)
                    onActivated: function (index, value) { bar.roll.snapTicks = value; bar.roll.focusGrid(); }
                }

                FieldLabel { text: "Length"; Layout.leftMargin: 4 }
                StyledDropdown {
                    id: lengthDrop
                    Layout.preferredWidth: 110
                    model: bar.lengthOptions
                    currentIndex: bar.indexOfValue(bar.lengthOptions, bar.roll ? bar.roll.fixedLength : 0, 0)
                    onActivated: function (index, value) { bar.roll.fixedLength = value; bar.roll.focusGrid(); }
                }

                ToolSeparator {}

                // voice of the selected notes; click to move them to another voice
                FieldLabel { text: "Voice" }
                Repeater {
                    model: 4
                    delegate: FlatButton {
                        id: voiceButton
                        readonly property int voice: index
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 28
                        text: String(voice + 1)
                        enabled: bar.roll ? bar.roll.selectionVoice !== -1 : false
                        accentButton: bar.roll ? bar.roll.selectionVoice === voice : false
                        toolTipTitle: "Put in voice " + (voice + 1)
                        toolTipDescription: "Moves the selected notes to voice " + (voice + 1) + " of their staff"
                        toolTipShortcut: bar.roll ? bar.roll.shortcutText("voice" + (voice + 1)) : ""
                        onClicked: { bar.roll.setVoice(bar.roll.selectedNotes(), voice); bar.roll.focusGrid(); }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 3
                            width: parent.width - 12
                            height: 3
                            radius: 1.5
                            color: Theme.voiceColors[voiceButton.voice]
                        }
                    }
                }

                // moving notes between the staves of a part (piano left/right hand)
                ToolSeparator { visible: staffUp.visible }
                IconButton {
                    id: staffUp
                    visible: bar.roll ? bar.roll.viewStaves.length > 1 : false
                    icon: IconCode.ARROW_UP
                    toolTipTitle: "Move to staff above"
                    toolTipDescription: "Moves the selected notes to the staff above"
                    toolTipShortcut: bar.roll ? bar.roll.shortcutText("staffUp") : ""
                    onClicked: { bar.roll.moveToStaff(-1); bar.roll.focusGrid(); }
                }
                IconButton {
                    visible: staffUp.visible
                    icon: IconCode.ARROW_DOWN
                    toolTipTitle: "Move to staff below"
                    toolTipDescription: "Moves the selected notes to the staff below"
                    toolTipShortcut: bar.roll ? bar.roll.shortcutText("staffDown") : ""
                    onClicked: { bar.roll.moveToStaff(1); bar.roll.focusGrid(); }
                }

                ToolSeparator {}

                IconButton {
                    icon: IconCode.ZOOM_OUT
                    toolTipTitle: "Zoom out"
                    toolTipShortcut: "Ctrl+Wheel"
                    onClicked: { bar.roll.pxPerTick = Math.max(0.02, bar.roll.pxPerTick / 1.25); bar.roll.focusGrid(); }
                }
                IconButton {
                    icon: IconCode.ZOOM_IN
                    toolTipTitle: "Zoom in"
                    toolTipShortcut: "Ctrl+Wheel"
                    onClicked: { bar.roll.pxPerTick = Math.min(1.5, bar.roll.pxPerTick * 1.25); bar.roll.focusGrid(); }
                }

                ToolSeparator {}

                CheckBox {
                    Layout.alignment: Qt.AlignVCenter
                    text: "Follow score"
                    checked: bar.roll ? bar.roll.followScore : true
                    onClicked: { bar.roll.followScore = !checked; bar.roll.focusGrid(); }
                }
                CheckBox {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 8
                    text: "Preview"
                    checked: bar.roll ? bar.roll.previewOn : true
                    onClicked: { bar.roll.previewOn = !checked; bar.roll.focusGrid(); }
                }
            }
        }

        IconButton {
            icon: IconCode.UNDO
            toolTipTitle: "Undo"
            toolTipShortcut: bar.roll ? bar.roll.shortcutText("undo") : ""
            onClicked: { bar.roll.undo(); bar.roll.focusGrid(); }
        }
        IconButton {
            icon: IconCode.REDO
            toolTipTitle: "Redo"
            toolTipShortcut: bar.roll ? bar.roll.shortcutText("redo") : ""
            onClicked: { bar.roll.redo(); bar.roll.focusGrid(); }
        }
        IconButton {
            icon: IconCode.SETTINGS_COG
            toolTipTitle: "Keyboard shortcuts"
            toolTipDescription: "Change the keys the piano roll uses"
            onClicked: bar.roll.shortcutsOpen = true
        }
    }

    SeparatorLine {
        anchors.bottom: parent.bottom
        orientation: Qt.Horizontal
    }
}
