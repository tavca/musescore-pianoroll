// SPDX-License-Identifier: GPL-3.0-only
// Settings page for the roll's keyboard shortcuts. Covers the roll while
// open. Click a shortcut, then press the new keys; a key that is already in
// use moves here. Each action has two slots.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Muse.Ui
import Muse.UiComponents
import "../js/shortcuts.js" as Shortcuts

Rectangle {
    id: page
    property var roll
    color: Theme.bg

    // the slot waiting for a key ("" = not recording)
    property string recId: ""
    property int recSlot: 0

    function startRecording(id, slot) {
        if (recId === id && recSlot === slot) { recId = ""; }
        else { recId = id; recSlot = slot; }
        keyCatcher.forceActiveFocus();
    }

    function close() { recId = ""; roll.shortcutsOpen = false; }

    onVisibleChanged: {
        recId = "";
        if (visible) { keyCatcher.forceActiveFocus(); }
    }

    // swallow clicks so nothing below reacts; a click outside a slot stops recording
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: { page.recId = ""; keyCatcher.forceActiveFocus(); }
        onWheel: function (wheel) { wheel.accepted = true; }
    }

    // Takes the keys while the page is open. While recording it claims every
    // key (including the host's own shortcuts) so it can be bound.
    Item {
        id: keyCatcher
        focus: true
        Keys.onShortcutOverride: function (event) {
            event.accepted = page.recId !== "" || event.key === Qt.Key_Escape;
        }
        Keys.onPressed: function (event) {
            event.accepted = true;
            if (page.recId === "") {
                if (event.key === Qt.Key_Escape) { page.close(); }
                return;
            }
            var seq = Shortcuts.sequence(event.key, event.modifiers);
            if (!seq) { return; }     // a modifier on its own: wait for the key
            var id = page.recId, slot = page.recSlot;
            page.recId = "";
            page.roll.setShortcut(id, slot, seq);
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            color: Theme.panel

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 8

                StyledTextLabel {
                    text: "Keyboard shortcuts"
                    font.bold: true
                }
                StyledTextLabel {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    horizontalAlignment: Text.AlignLeft
                    elide: Text.ElideRight
                    readonly property string status: page.roll ? page.roll.status : ""
                    color: page.recId === "" && status !== "" ? Theme.accent : Theme.textDim
                    text: page.recId !== ""
                          ? "Press the new keys for “" + Shortcuts.labelOf(page.recId) + "” (click elsewhere to cancel)"
                          : (status !== "" ? status
                             : "Click a shortcut, then press the new keys. A key already in use moves here.")
                }
                FlatButton {
                    text: "Reset all"
                    onClicked: { page.recId = ""; page.roll.resetAllShortcuts(); keyCatcher.forceActiveFocus(); }
                }
                FlatButton {
                    text: "Done"
                    accentButton: true
                    onClicked: page.close()
                }
            }
            SeparatorLine {
                anchors.bottom: parent.bottom
                orientation: Qt.Horizontal
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: Shortcuts.ACTIONS
            ScrollBar.vertical: StyledScrollBar {}

            delegate: Rectangle {
                id: row
                readonly property var action: modelData
                readonly property var keys: page.roll ? page.roll.shortcutBindings[action.id] : ["", ""]
                readonly property bool changed: keys[0] !== action.keys[0] || keys[1] !== action.keys[1]
                width: list.width
                height: 40
                color: index % 2 ? Theme.bg : Theme.panel

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 6

                    StyledTextLabel {
                        Layout.preferredWidth: 240
                        horizontalAlignment: Text.AlignLeft
                        elide: Text.ElideRight
                        text: row.action.label
                    }

                    Repeater {
                        model: 2
                        delegate: RowLayout {
                            id: slotRow
                            readonly property int slot: index
                            readonly property bool recording: page.recId === row.action.id && page.recSlot === slot
                            spacing: 0
                            FlatButton {
                                Layout.preferredWidth: 160
                                text: slotRow.recording ? "Press keys…" : (row.keys[slotRow.slot] || "—")
                                accentButton: slotRow.recording
                                toolTipTitle: slotRow.slot === 0 ? "Shortcut" : "Second shortcut"
                                onClicked: page.startRecording(row.action.id, slotRow.slot)
                            }
                            FlatButton {
                                icon: IconCode.CLOSE_X_ROUNDED
                                transparent: true
                                enabled: row.keys[slotRow.slot] !== ""
                                opacity: enabled ? 1 : 0
                                toolTipTitle: "Remove this shortcut"
                                onClicked: {
                                    page.recId = "";
                                    page.roll.setShortcut(row.action.id, slotRow.slot, "");
                                    keyCatcher.forceActiveFocus();
                                }
                            }
                        }
                    }

                    FlatButton {
                        text: "Reset"
                        enabled: row.changed
                        toolTipTitle: "Default: " + (row.action.keys.filter(function (k) { return k; }).join(" / ") || "none")
                        onClicked: {
                            page.recId = "";
                            page.roll.resetShortcut(row.action.id);
                            keyCatcher.forceActiveFocus();
                        }
                    }

                    Item { Layout.fillWidth: true }
                }
            }
        }
    }
}
