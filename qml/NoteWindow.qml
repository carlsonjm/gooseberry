// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQml
import org.kde.kirigami as Kirigami

// A note as a Card of its own: an ordinary Gooseberry window, so the desktop
// places it as it places any window, beside or stacked with the work. It
// writes the same note file the quick card writes, with its own writing; its
// top right goes back to the quick card on the same note.
Kirigami.ApplicationWindow {
    id: root

    required property QtObject shell
    required property QtObject capture

    objectName: "noteWindow"
    // The note's first line names the window, as a document's name does.
    readonly property string firstLine: capture.text.trim().split("\n")[0].replace(/^- (\[[ xX]\] )?/, "")
    title: firstLine.length > 0 ? i18nc("a note's window: its first line, then the application", "%1 — %2", firstLine, Qt.application.displayName)
                                : Qt.application.displayName
    width: 560
    height: 640
    minimumWidth: 360
    minimumHeight: 320
    visible: false
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None
    pageStack.interactive: false

    pageStack.initialPage: Kirigami.Page {
        padding: 0
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None

        QuickNote {
            id: note
            anchors.fill: parent
            capture: root.capture
            title: root.shell.applicationName()
            words: root.shell.reminderLabel !== undefined ? root.shell : null
            asCard: true
            onBoardRequested: root.shell.showBoard()
            onBackRequested: root.shell.backToQuickNote(root)
            Component.onCompleted: note.focusText()
        }
    }

    // Closed from its title bar: what was written is kept.
    onClosing: root.shell.cardClosed(root)

    // Tucked away or removed from More, the note has nowhere to stand here.
    Connections {
        target: root.capture
        function onFinished() {
            root.shell.cardClosed(root);
        }
    }

    Shortcut {
        sequence: "Esc"
        onActivated: note.closeOpen()
    }
}
