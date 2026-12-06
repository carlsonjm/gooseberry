// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// The text cursor in the note's own ink, blinking as the desktop's does, so
// it matches the note's colour instead of the desktop's accent.
Rectangle {
    id: cursor
    // The ink, given by the note.
    property color ink: "#1A1A1A"
    // The text field it stands in: blinks only while that has the keys.
    property Item field: parent
    width: 2
    color: ink
    opacity: blink.shown && field && field.activeFocus ? 1 : 0

    QtObject {
        id: blink
        property bool shown: true
    }
    Timer {
        interval: Qt.styleHints.cursorFlashTime > 0 ? Qt.styleHints.cursorFlashTime / 2 : 0
        running: interval > 0 && cursor.field && cursor.field.activeFocus
        repeat: true
        onRunningChanged: blink.shown = true
        onTriggered: blink.shown = !blink.shown
    }
    // Typing shows it at once.
    Connections {
        target: cursor.field
        ignoreUnknownSignals: true
        function onCursorPositionChanged() { blink.shown = true; }
    }
}
