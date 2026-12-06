// SPDX-License-Identifier: GPL-2.0-or-later
import QtQml
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami

// The quick note's surface: the whole display, with the note on a card the
// size of the desktop search's, centred: one size on every display, 840 by
// at most 704, trimmed only by a smaller screen. With the on-screen keys up the card
// rises only as far as it must to stay above them, then shortens. All notes
// opens the board as Gooseberry's own window and the card goes. A note opened
// here from a search's Notes has a bar on top leading back there. The card
// stays up while the person works around it: presses beside it reach the
// work (Shell::pressOnlyOnCard), and the keyboard goes where they press. Only
// its close button, Esc, or Notes' own button while the card is in use puts
// it away; the note is already kept. In Kadunce's Spread the card is drawn
// where Kadunce gives it Spread's centre, and goes with Spread.
Window {
    id: root

    required property QtObject shell

    property bool shown: false
    // Where the card may stand: the whole surface, as the desktop's search.
    property rect area: Qt.rect(0, 0, width, height)
    // Shuffle's Context Bar along the top, which the card keeps a gutter
    // below as it keeps one above the keys; 0 without one.
    readonly property real barHeight: shell.contextBar ? shell.contextBar.height : 0
    // Holding Kadunce's Spread centre, and the place Kadunce gives it.
    readonly property QtObject guest: shell.guest !== undefined ? shell.guest : null
    readonly property bool asGuest: guest !== null && guest.placed
    readonly property rect guestRect: asGuest ? guest.rect : Qt.rect(0, 0, 0, 0)
    // Where the on-screen keys lie over this window, as the compositor reports
    // them to the focused window; empty while they are down. The keys hold no
    // room of their own, so the card keeps above them itself.
    property rect keysRect: Qt.inputMethod.visible ? Qt.inputMethod.keyboardRectangle : Qt.rect(0, 0, 0, 0)
    readonly property bool keysUp: keysRect.width > 0 && keysRect.height > 0 && keysRect.y < height
    // How far up from the window's bottom the card keeps clear.
    property real keysReach: keysUp ? height - keysRect.y + 10 : 0
    // How long the card takes to move, at Plasma's animation speed: Instant,
    // which Plasma also reports as reduced motion, moves it at once.
    readonly property int travelDuration: Math.round(220 * Math.max(0, Kirigami.Units.longDuration) / 200)
    Behavior on keysReach {
        NumberAnimation {
            id: keysMotion
            duration: root.travelDuration
            easing.type: Easing.OutCubic
        }
    }

    readonly property alias card: card
    readonly property alias note: note
    // The words of the way back, empty when there is none.
    readonly property string backLabel: shell.backLabel !== undefined ? shell.backLabel : ""

    // Why the card goes, told with the desktop's own lines (Log.h).
    LoggingCategory {
        id: log
        name: "gooseberry.desktop"
        defaultLogLevel: LoggingCategory.Info
    }

    objectName: "quickNoteWindow"
    title: Qt.application.displayName
    color: "transparent"
    visible: false

    // How far the card has come in as it opens, 0 to 1. It opens in one
    // motion, as the desktop's search does: the card, already as it will
    // rest, fades in as it rises the last 12 pixels into place. Only its
    // opacity and place move, and the motion starts from the window's first
    // frame on screen, so the time it takes to show is not taken out of it.
    property real arrival: 1
    readonly property bool reducedMotion: Kirigami.Units.longDuration <= 1

    function open() {
        hideTimer.stop();
        settling.restart();
        leaving.stop();
        if (!visible) {
            arriving.stop();
            arrival = 0;
        }
        if (arrival < 1) {
            firstFrame.enabled = true;
            arrivalWait.restart();
        }
        visible = true;
        shown = true;
        note.choosingReminder = false;
        note.pickingTime = false;
        requestActivate();
        Qt.callLater(note.focusText);
    }

    function putAway() {
        if (!shown) {
            return;
        }
        shown = false;
        settling.stop();
        firstFrame.enabled = false;
        arrivalWait.stop();
        arriving.stop();
        leaving.start();
        Qt.inputMethod.hide();
        hideTimer.restart();
    }

    function allNotes() {
        Qt.inputMethod.hide();
        shell.boardFromCard();
    }

    // Esc steps back as the search does: anything open on the note, then
    // back to whoever opened it, or away.
    function back() {
        if (note.closeOpen()) {
            return;
        } else if (backLabel.length > 0) {
            shell.goBack();
        } else {
            console.info(log, "Esc: the card goes away");
            shell.capture.finish();
        }
    }

    function arrive() {
        firstFrame.enabled = false;
        arrivalWait.stop();
        if (!arriving.running && arrival < 1) {
            arriving.start();
        }
    }
    Connections {
        id: firstFrame
        target: root
        enabled: false
        function onFrameSwapped() {
            root.arrive();
        }
    }
    // A window that draws no frame of its own still opens.
    Timer {
        id: arrivalWait
        interval: 120
        onTriggered: root.arrive()
    }
    NumberAnimation {
        id: arriving
        target: root
        property: "arrival"
        to: 1
        duration: root.reducedMotion ? 1 : 180
        easing.type: Easing.OutCubic
    }
    // Put away, it fades and settles back the way it came.
    NumberAnimation {
        id: leaving
        target: root
        property: "arrival"
        to: 0
        duration: Kirigami.Units.longDuration
        easing.type: Easing.OutCubic
    }

    Timer {
        id: hideTimer
        interval: Kirigami.Units.longDuration
        onTriggered: root.visible = false
    }

    Rectangle {
        id: card
        objectName: "card"

        // Floating, as Search floats: as wide as Search and as tall as Search
        // with both its sections, never scaled up with a large display.
        readonly property real universalWidth: 840
        readonly property real universalHeight: 704
        readonly property real restHeight: root.asGuest ? root.guestRect.height
            : Math.min(universalHeight, root.area.height - 40)
        readonly property real keysLine: root.height - root.keysReach
        // In Spread the card keeps the place Kadunce gave it and only shortens.
        readonly property real highest: root.asGuest ? root.guestRect.y
            : Math.max(root.area.y, root.barHeight) + Math.min(10, Math.round((root.area.height - restHeight) / 2))

        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false

        width: root.asGuest ? root.guestRect.width
             : Math.min(root.area.width - 40, universalWidth)
        height: Math.max(Math.min(restHeight, 160), Math.min(restHeight, keysLine - highest))
        x: root.asGuest ? root.guestRect.x : root.area.x + (root.area.width - width) / 2
        y: root.asGuest ? root.guestRect.y
           : Math.max(highest, Math.min(keysLine - height, root.area.y + Math.round((root.area.height - height) / 2)))
        Behavior on x {
            enabled: root.asGuest
            NumberAnimation {
                duration: root.travelDuration
                easing.type: Easing.OutCubic
            }
        }
        Behavior on y {
            enabled: root.asGuest
            NumberAnimation {
                duration: root.travelDuration
                easing.type: Easing.OutCubic
            }
        }
        Behavior on width {
            NumberAnimation {
                duration: root.travelDuration
                easing.type: Easing.OutCubic
            }
        }
        // The keys' own easing already moves the card; chasing it would lag.
        Behavior on height {
            enabled: !keysMotion.running
            NumberAnimation {
                duration: root.travelDuration
                easing.type: Easing.OutCubic
            }
        }

        radius: 10
        // The note's paper, edge to edge, as the note gives it.
        color: note.paper
        border.width: 1
        border.color: Qt.alpha(note.ink, 0.2)
        clip: true
        opacity: root.arrival
        transform: Translate {
            y: root.asGuest || root.reducedMotion ? 0 : (1 - root.arrival) * 12
        }

        // The way back to whoever opened the note here, as the search's own
        // note page has.
        Item {
            id: backBar
            objectName: "backBar"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: visible ? 56 : 0
            visible: root.backLabel.length > 0
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false
            Kirigami.Theme.textColor: note.ink

            Pill {
                objectName: "back"
                x: 16
                y: 12
                iconName: Qt.resolvedUrl("icons/suite/shuffle-back.svg")
                text: root.backLabel
                onClicked: root.shell.goBack()
            }
        }

        QuickNote {
            id: note
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: backBar.bottom
            anchors.bottom: parent.bottom
            capture: root.shell.capture
            title: root.shell.applicationName()
            words: root.shell.reminderLabel !== undefined ? root.shell : null
            paperRadius: card.radius
            closable: true
            onBoardRequested: root.allNotes()
            onCardRequested: root.shell.openAsCard()
            onCloseRequested: {
                console.info(log, "close button: the card goes away");
                root.shell.capture.finish();
            }
        }
    }

    // Just opened, the card can lose the keyboard to whatever opened it as
    // that goes: a search's Notes closes as the note comes up here, and the
    // desktop hands the keyboard back to the window under it. For that
    // moment a lost keyboard is asked back rather than taken as the person
    // turning to the work.
    Timer {
        id: settling
        interval: 1000
    }

    // Where the keyboard moves to the work, the card stays up beside it, the
    // note as it was. In Spread it goes with Spread, whose centre it held.
    onActiveChanged: {
        if (active || !shown) {
            return;
        }
        if (settling.running) {
            requestActivate();
        } else if (asGuest) {
            console.info(log, "the keyboard left the card in Spread: the card goes away");
            shell.capture.finish();
        }
    }

    Shortcut {
        sequence: "Esc"
        onActivated: root.back()
    }

    Connections {
        target: root.shell.capture
        function onFinished() {
            root.putAway();
        }
    }
}
