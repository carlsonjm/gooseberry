// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQml
import org.kde.kirigami as Kirigami

// A note as a Card of its own: an ordinary Gooseberry window, so the desktop
// places it as it places any window, beside or stacked with the work. It
// writes the same note file the quick card writes, with its own writing.
// It has no title bar: the note's paper runs to the top edge, and a strip
// along the top holds, at its right, Put back (to the quick card on the same
// note), Minimize, Full screen and Close, in the note's ink. The rest of the
// strip moves the Card as a title bar does, and its edges resize it.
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
    flags: Qt.Window | Qt.FramelessWindowHint
    color: note.paper
    background: Rectangle {
        color: note.paper
    }
    readonly property bool fullScreen: visibility === Window.FullScreen
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None
    pageStack.interactive: false

    pageStack.initialPage: Kirigami.Page {
        padding: 0
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None
        background: null

        // The strip along the top, in the note's ink: a drag on it moves the
        // Card, as a title bar's does, so Cards carries it like any other.
        Item {
            id: strip
            objectName: "cardStrip"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 52
            z: 1
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false
            Kirigami.Theme.textColor: note.ink

            DragHandler {
                target: null
                grabPermissions: PointerHandler.CanTakeOverFromAnything
                onActiveChanged: {
                    if (active) {
                        root.startSystemMove();
                    }
                }
            }
            TapHandler {
                // Twice on the strip: full screen and back, as a title bar.
                onDoubleTapped: root.toggleFullScreen()
            }

            // The note's colour, in the corner across from the controls,
            // where a title bar's icon would be; a tap opens the colours.
            QQC2.AbstractButton {
                id: cardColour
                objectName: "cardColourDot"
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 44
                implicitHeight: 44
                focusPolicy: Qt.NoFocus
                enabled: !root.capture.readOnly
                Accessible.name: i18n("Colour")
                QQC2.ToolTip.text: i18n("Colour")
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                onClicked: note.chooseColour()
                background: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        width: 32
                        height: 32
                        radius: 16
                        color: Qt.alpha(note.ink, cardColour.down ? 0.16 : (cardColour.hovered || note.choosingColour) ? 0.12 : 0)
                    }
                }
                contentItem: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        radius: 11
                        // A shade deeper than the paper, so it reads as the
                        // colour itself and not as a box to tick.
                        color: note.lightPaper ? Qt.darker(note.paper, 1.18) : Qt.lighter(note.paper, 1.35)
                        border.width: 2
                        border.color: Qt.alpha(note.ink, 0.55)
                    }
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                IconButton {
                    objectName: "backToQuickNote"
                    glyph: "shuffle-put-back"
                    text: i18n("Back to quick note")
                    ink: Qt.alpha(note.ink, 0.8)
                    faceSize: 32
                    onClicked: root.shell.backToQuickNote(root)
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: 20
                    color: Qt.alpha(note.ink, 0.3)
                }
                IconButton {
                    objectName: "minimizeCard"
                    glyph: "shuffle-minimize"
                    text: i18n("Minimize")
                    ink: Qt.alpha(note.ink, 0.8)
                    faceSize: 32
                    onClicked: root.showMinimized()
                }
                IconButton {
                    objectName: "fullScreenCard"
                    glyph: root.fullScreen ? "shuffle-restore" : "shuffle-fullscreen"
                    text: root.fullScreen ? i18n("Restore size") : i18n("Full screen")
                    ink: Qt.alpha(note.ink, 0.8)
                    faceSize: 32
                    onClicked: root.toggleFullScreen()
                }
                IconButton {
                    objectName: "closeCard"
                    glyph: "shuffle-close"
                    text: i18n("Close")
                    tip: i18n("Close. The note is already kept.")
                    ink: Qt.alpha(note.ink, 0.8)
                    faceSize: 32
                    onClicked: root.close()
                }
            }
        }

        QuickNote {
            id: note
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.top: strip.bottom
            capture: root.capture
            title: root.shell.applicationName()
            words: root.shell.reminderLabel !== undefined ? root.shell : null
            asCard: true
            onBoardRequested: root.shell.showBoard()
            Component.onCompleted: note.focusText()
        }
    }

    function toggleFullScreen() {
        if (fullScreen) {
            showNormal();
        } else {
            showFullScreen();
        }
    }

    // Its edges resize it, as a window border's would; on a side and in a
    // corner the pointer says which way.
    component Edge: MouseArea {
        property int edges
        z: 2
        hoverEnabled: true
        visible: !root.fullScreen
        onPressed: root.startSystemResize(edges)
    }
    Edge {
        edges: Qt.LeftEdge
        parent: root.contentItem
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 6
        cursorShape: Qt.SizeHorCursor
    }
    Edge {
        edges: Qt.RightEdge
        parent: root.contentItem
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 6
        cursorShape: Qt.SizeHorCursor
    }
    Edge {
        edges: Qt.BottomEdge
        parent: root.contentItem
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 6
        cursorShape: Qt.SizeVerCursor
    }
    Edge {
        edges: Qt.TopEdge
        parent: root.contentItem
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 4
        cursorShape: Qt.SizeVerCursor
    }
    Edge {
        edges: Qt.BottomEdge | Qt.RightEdge
        parent: root.contentItem
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 16
        height: 16
        cursorShape: Qt.SizeFDiagCursor
    }
    Edge {
        edges: Qt.BottomEdge | Qt.LeftEdge
        parent: root.contentItem
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: 16
        height: 16
        cursorShape: Qt.SizeBDiagCursor
    }

    // Closed, from Close or the desktop: what was written is kept.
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
