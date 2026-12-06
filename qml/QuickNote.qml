// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// The quick note, inside its card, listening: the words with the cursor in
// them and the note's colour as a dot beside them. Words that ask for
// something offer it under the note: a day offers a reminder, lines begun
// with "- " a checklist, a #word a folder, each taken with a tap and then
// shown kept on the line below. One quiet line at the bottom says where the
// note is kept and what it is stuck to, with Checklist, Remind, More and All
// notes; what is rarely needed waits under More. What is written is kept from
// its first letter. The words take the room the card has; when the keys
// shorten the card past what all of it needs, the rest scrolls.
Item {
    id: quick

    // The note is written on paper in its own colour, as a note stuck over a
    // window is, with ink that reads on it: dark on a light colour, light on
    // a dark one. The lists that open over it keep the desktop's own colours.
    readonly property color paper: trying.length > 0 ? trying : capture.hexFor(capture.colour)
    readonly property bool lightPaper: 0.299 * paper.r + 0.587 * paper.g + 0.114 * paper.b > 0.55
    readonly property color ink: lightPaper ? "#1A1A1A" : "#F8F8FF"
    // The paper's corners, to match what holds the note.
    property real paperRadius: 0
    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false
    Kirigami.Theme.textColor: ink
    Kirigami.Theme.backgroundColor: paper

    Rectangle {
        objectName: "paper"
        anchors.fill: parent
        z: -1
        radius: quick.paperRadius
        color: quick.paper
    }

    required property QtObject capture
    // The application's name, as its desktop file gives it.
    property string title: Qt.application.displayName

    signal boardRequested()
    // A close button at the page's top right, where the card holding the
    // note can be put away; the note is already kept.
    property bool closable: false
    signal closeRequested()
    // On the quick card, Open as Card stands beside Close, once the note is
    // kept; in a Card of its own, the way back to the quick card stands in
    // Close's place.
    property bool asCard: false
    signal cardRequested()
    signal backRequested()
    // What the top right holds, for the words to keep clear of.
    // On the quick card, as on a Card, a strip along the top holds the
    // colour at its left and Open as Card and Close at its right, and the
    // words start under it at the page's edge.
    readonly property real stripHeight: closable && !asCard ? 48 : 0
    readonly property real cornerWidth: corner.visible && stripHeight === 0 ? corner.width + 4 : 0
    readonly property bool topStrip: stripHeight > 0 || asCard

    readonly property alias editor: area
    // The spelling of the words being written, on the page or a checklist's
    // line.
    readonly property QtObject spelling: capture.checklist ? checklistPad.spelling : pageSpelling
    readonly property Item spellingEditor: capture.checklist ? checklistPad.editing : area
    property bool choosingFolder: false
    property bool choosingWindow: false
    // The open windows Stuck to offers, read as it opens.
    property var windows: []
    // Words for reminders, what Remind offers and the open windows: the
    // shell, where there is one (Shell::reminderLabel,
    // Shell::reminderChoices, Shell::openWindows).
    property QtObject words: null
    property bool choosingReminder: false
    property bool pickingTime: false
    property var reminderChoices: []
    property bool choosingColour: false
    property bool showingMore: false
    // The colour field, open under the colours; the colour the ring stands
    // on while a finger drags it, shown on the dot before it is let go.
    property bool makingColour: false
    property string trying: ""
    // The person's own colours, read as the colours open.
    // The colour list, in the person's order, and whether it is being
    // arranged: dragged to reorder, × to remove.
    property var yours: []
    property bool editingColours: false

    function focusText() {
        closeSheets();
        if (capture.checklist) {
            checklistPad.focusLast();
        } else {
            area.forceActiveFocus();
            area.cursorPosition = area.length;
        }
        Qt.inputMethod.show();
    }

    // Closes whatever is open over or under the note, for Esc to step back
    // through before the card goes; true when something was open.
    function closeOpen() {
        const open = choosingFolder || choosingWindow || choosingColour || showingMore || choosingReminder;
        if (open) {
            focusText();
        }
        return open;
    }

    // Every short list put away.
    function closeSheets() {
        choosingFolder = false;
        choosingWindow = false;
        choosingColour = false;
        choosingReminder = false;
        pickingTime = false;
        makingColour = false;
        editingColours = false;
        trying = "";
        showingMore = false;
    }

    // A short list rises from the button that opens it, its left edge on
    // the button's, or its right edge on the button's right; kept inside
    // the card.
    function placeSheet(sheet, button, fromRight) {
        const at = button.mapToItem(quick, 0, 0);
        const left = fromRight ? at.x + button.width - sheet.width : at.x;
        sheet.x = Math.max(12, Math.min(quick.width - sheet.width - 12, left));
        sheet.reachesTo = at.y - 6;
    }

    function chooseReminder() {
        const opening = !choosingReminder;
        closeSheets();
        if (!opening) {
            return;
        }
        if (words) {
            reminderChoices = words.reminderChoices();
        }
        choosingReminder = true;
        placeSheet(remindSheet, remindButton, true);
    }

    function chooseColour() {
        const opening = !choosingColour;
        closeSheets();
        if (!opening) {
            return;
        }
        yours = capture.noteColours();
        editingColours = false;
        choosingColour = true;
    }

    // Where the field's ring stands, from 0 to 1 across and down: the hue
    // across, from light at the top to deep at the bottom, always soft
    // enough for the words to read on it.
    function fieldColour(across, down) {
        const hue = Math.max(0, Math.min(1, across));
        const light = 0.86 - 0.34 * Math.max(0, Math.min(1, down));
        return Qt.hsla(hue, 0.62, light, 1).toString().toUpperCase();
    }

    function tryColour(across, down) {
        trying = fieldColour(across, down);
        ring.across = across;
        ring.down = down;
    }

    function takeTried() {
        if (trying.length > 0) {
            capture.colour = trying;
        }
        trying = "";
    }

    // Surprise me: a colour anywhere along the hues, away from the field's
    // palest and deepest edges.
    function surprise() {
        tryColour(Math.random(), 0.15 + Math.random() * 0.6);
        takeTried();
    }

    function keepColour() {
        capture.keepOwnColour(capture.hexFor(capture.colour));
        yours = capture.noteColours();
        makingColour = false;
    }

    function remind(choice) {
        if (choice.kind === "pick") {
            timePicker.reset();
            pickingTime = true;
            return;
        }
        if (choice.kind === "opens") {
            capture.setRemindOnOpen();
        } else {
            capture.setRemindAt(choice.time);
        }
        choosingReminder = false;
        focusText();
    }

    function toggleChecklist() {
        if (capture.checklist) {
            capture.makePlain();
        } else {
            capture.makeChecklist();
        }
        Qt.callLater(focusText);
    }

    function chooseFolder() {
        const opening = !choosingFolder;
        closeSheets();
        if (opening) {
            showFolders();
        }
    }

    function showFolders() {
        choosingFolder = true;
        placeSheet(folderSheet, folderChip, false);
    }

    function chooseWindow() {
        const opening = !choosingWindow;
        closeSheets();
        if (!opening) {
            return;
        }
        choosingWindow = true;
        placeSheet(windowSheet, stuckChip, false);
        // The open windows, the one in front first; the note's own window
        // first of all when it is no longer open.
        const open = words && words.openWindows ? words.openWindows() : [];
        const list = [];
        const own = capture.window;
        if (own.length > 0 && !open.some(w => w.window === own && w.app === capture.app)) {
            list.push({ window: own, app: capture.app, appName: "", front: false });
        }
        windows = list.concat(open);
    }

    function windowLabel(entry) {
        return entry.appName && entry.appName !== entry.window ? i18nc("application · document", "%1 · %2", entry.appName, entry.window)
                                                               : entry.window;
    }

    function keepIn(name) {
        capture.setFolder(name);
        focusText();
    }

    function newFolder(name) {
        const problem = capture.makeFolder(name);
        if (problem.length > 0) {
            folderProblem.text = problem;
            return;
        }
        folderName.text = "";
        folderProblem.text = "";
        focusText();
    }

    // What the words ask for and the note does not have yet, each with its
    // words and what a tap does.
    readonly property var offers: {
        const text = capture.text;
        const found = [];
        if (capture.readOnly) {
            return found;
        }
        // A word the dictionary does not know, with the cursor in it: what it
        // might have been, then keeping it as it is.
        const spell = quick.spelling;
        if (spell && spell.word.length > 0) {
            for (const fix of spell.suggestions) {
                found.push({ kind: "spell", label: fix, word: fix });
            }
            found.push({ kind: "learn", label: i18n("Add to dictionary"), quiet: true });
        }
        const day = text.match(/\b(tonight|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b/i);
        if (day && !capture.hasReminder) {
            const at = quick.dayFor(day[1].toLowerCase());
            const label = words && words.reminderLabel ? words.reminderLabel(at, false)
                                                       : Qt.locale().toString(at, Locale.ShortFormat);
            found.push({ kind: "remind", label: i18nc("offer to remind at a time", "Remind %1", label), at: at });
        }
        if (!capture.checklist && /^\s*[-*] /m.test(text)) {
            found.push({ kind: "checklist", label: i18n("Make the lines a checklist") });
        }
        // Punctuation closing the sentence is not part of the folder's name.
        const tag = text.match(/(?:^|\s)#([^\s#]*[^\s#.,;:!?)\]])/);
        if (tag) {
            const name = tag[1].charAt(0).toUpperCase() + tag[1].slice(1);
            if (capture.folder !== name) {
                found.push({ kind: "folder", label: i18n("Keep in %1", name), name: name });
            }
        }
        return found;
    }

    // The time a day's word means: this evening at six, else nine in the
    // morning of the day named, the next one when it is today.
    function dayFor(word) {
        const at = new Date();
        at.setSeconds(0, 0);
        if (word === "tonight") {
            at.setHours(18, 0);
            return at;
        }
        at.setHours(9, 0);
        if (word === "tomorrow") {
            at.setDate(at.getDate() + 1);
            return at;
        }
        const names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];
        const ahead = (names.indexOf(word) - at.getDay() + 7) % 7;
        at.setDate(at.getDate() + (ahead === 0 ? 7 : ahead));
        return at;
    }

    function take(offer) {
        // The cursor stays in the word, where the writing was.
        if (offer.kind === "spell") {
            const editor = spellingEditor;
            const end = spelling.replace(offer.word);
            if (editor && end >= 0) {
                editor.cursorPosition = end;
            }
            return;
        }
        if (offer.kind === "learn") {
            spelling.learn();
            return;
        }
        if (offer.kind === "remind") {
            capture.setRemindAt(offer.at);
        } else if (offer.kind === "checklist") {
            // The lines' own "- " gives way to the checklist's boxes.
            capture.text = capture.text.replace(/^(\s*)[-*] (?!\[)/gm, "$1");
            capture.makeChecklist();
        } else if (offer.kind === "folder") {
            const problem = capture.makeFolder(offer.name);
            if (problem.length > 0) {
                folderProblem.text = problem;
                closeSheets();
                showFolders();
                return;
            }
        }
        Qt.callLater(focusText);
    }

    function stickTo(entry) {
        capture.setStuck(entry ? entry.window : "", entry ? entry.app : "");
        focusText();
    }


    // The card's own colour.
    // The lists' colour: the desktop's own, never the paper's.
    property color surface: desk.Kirigami.Theme.backgroundColor
    Item {
        id: desk
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false
    }
    readonly property color quiet: Qt.alpha(Kirigami.Theme.textColor, 0.68)

    // A row of More, its glyph and words.
    component MenuRow: QQC2.AbstractButton {
        id: menuRow
        property string glyph: ""
        property bool quietRow: false
        Layout.fillWidth: true
        implicitHeight: 44
        focusPolicy: Qt.NoFocus
        Accessible.name: text
        background: Rectangle {
            radius: 10
            color: Qt.alpha(Kirigami.Theme.textColor, menuRow.down ? 0.16 : menuRow.hovered ? 0.12 : 0)
        }
        contentItem: RowLayout {
            spacing: 12
            Item { implicitWidth: 0 }
            Kirigami.Icon {
                source: Qt.resolvedUrl("icons/" + menuRow.glyph)
                implicitWidth: 16
                implicitHeight: 16
                color: label.color
                isMask: true
            }
            QQC2.Label {
                id: label
                Layout.fillWidth: true
                text: menuRow.text
                elide: Text.ElideRight
                font.pixelSize: 14
                font.weight: Font.Medium
                color: menuRow.quietRow ? Qt.alpha(Kirigami.Theme.textColor, 0.68) : Kirigami.Theme.textColor
            }
            // The choice the note has now.
            Kirigami.Icon {
                visible: menuRow.checked
                source: Qt.resolvedUrl("icons/lucide/check.svg")
                implicitWidth: 16
                implicitHeight: 16
                color: Kirigami.Theme.textColor
                isMask: true
            }
            Item { implicitWidth: 4 }
        }
    }

    // A thin line between a list's choices and what it does besides.
    component SheetLine: Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
    }

    // A short list over the note, rising from the button that opened it,
    // as More's does; placed as it opens (placeSheet).
    component Sheet: Rectangle {
        id: sheet
        // Where its lower edge stands, just above its button.
        property real reachesTo: 0
        default property alias rows: sheetRows.data
        z: 2
        width: 280
        height: sheetRows.implicitHeight + 12
        y: Math.max(12, reachesTo - height)
        radius: 12
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false
        // The card's own colour, given where the sheet is placed.
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
        ColumnLayout {
            id: sheetRows
            anchors.fill: parent
            anchors.margins: 6
            spacing: 2
        }
    }

    // A long list of choices scrolls inside its sheet, six rows tall.
    component SheetChoices: Flickable {
        id: choicesFlick
        default property alias rows: choiceRows.data
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, 6 * 46)
        contentWidth: width
        contentHeight: choiceRows.implicitHeight
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ColumnLayout {
            id: choiceRows
            width: choicesFlick.width
            spacing: 2
        }
    }

    // A colour to tap in the colour list.
    component Swatch: QQC2.AbstractButton {
        id: swatch
        property color hex
        property bool chosen: false
        implicitWidth: 44
        implicitHeight: 44
        focusPolicy: Qt.NoFocus
        Accessible.role: Accessible.RadioButton
        Accessible.checked: chosen
        contentItem: Item {
            Rectangle {
                anchors.centerIn: parent
                visible: swatch.chosen
                width: 34
                height: 34
                radius: 17
                color: "transparent"
                border.width: 2
                border.color: Kirigami.Theme.textColor
            }
            Rectangle {
                anchors.centerIn: parent
                width: 26
                height: 26
                radius: 13
                color: swatch.hex
            }
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: column.y + column.height + 12
        // Still while a finger selects words on the page.
        interactive: contentHeight > height && !touchSelect.selecting
        boundsBehavior: Flickable.StopAtBounds
        // A wheel notch scrolls 80 pixels at Plasma's usual three lines per notch.
        Kirigami.WheelHandler { target: flick; verticalStepSize: Qt.styleHints.wheelScrollLines * 80 / 3 }

        ColumnLayout {
            id: column
            x: 12
            y: 12
            width: flick.width - 24
            height: Math.max(flick.height - y - 12, implicitHeight)
            spacing: 8

            Rectangle {
                id: page
                objectName: "page"
                // Where the words start, under the strip when there is one.
                readonly property real textTop: quick.stripHeight
                // The words sit in a centred writing column of a book's
                // measure, about 65 letters a line, so nobody types out to the
                // page's edge. On a wide note the margins grow either side;
                // a narrow one keeps a calm margin of its own. With no strip,
                // the colour dot takes the left and the corner the right.
                readonly property real measure: 680
                readonly property real leftRoom: quick.topStrip ? 0 : 52
                readonly property real room: width - leftRoom - quick.cornerWidth
                readonly property real sidePad: room > measure + 80 ? 40 : (room > 480 ? 28 : 12)
                readonly property real columnWidth: Math.max(120, Math.min(measure, room - 2 * sidePad))
                readonly property real columnX: leftRoom + (room - columnWidth) / 2
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 96
                // The page takes whatever room the rest leaves it.
                implicitHeight: 96
                radius: 10
                color: "transparent"
                clip: true

                // A tap in the margin beside the column still puts you in
                // the words.
                TapHandler {
                    enabled: !quick.capture.checklist && !quick.capture.readOnly
                    onTapped: area.forceActiveFocus()
                }

                ChecklistPad {
                    id: checklistPad
                    objectName: "checklistPad"
                    // The same writing column as the words, with the boxes'
                    // few pixels of their own.
                    x: page.columnX + 4
                    y: quick.stripHeight
                    width: page.columnWidth - 4
                    height: parent.height - y
                    visible: quick.capture.checklist
                    capture: quick.capture
                    ink: quick.ink
                }

                QQC2.ScrollView {
                    id: pageScroll
                    objectName: "writingColumn"
                    x: page.columnX
                    y: quick.stripHeight
                    width: page.columnWidth
                    height: parent.height - y
                    visible: !quick.capture.checklist
                    QQC2.TextArea {
                        id: area
                        text: quick.capture.text
                        cursorDelegate: Component {
                            InkCursor {
                                objectName: "noteCursor"
                                ink: quick.ink
                            }
                        }
                        onTextChanged: {
                            if (text !== quick.capture.text) {
                                quick.capture.text = text;
                            }
                        }
                        readOnly: quick.capture.readOnly
                        placeholderText: i18n("Write it down…")
                        placeholderTextColor: Qt.alpha(quick.ink, 0.5)
                        color: quick.ink
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        font.pixelSize: 20
                        font.weight: Font.Medium
                        // Beside the colour's dot, its first line on the dot's
                        // middle.
                        leftPadding: 0
                        rightPadding: 12
                        topPadding: 16
                        bottomPadding: 16
                        background: null
                        // Spelling is pageSpelling's alone. The desktop
                        // style's own checker would draw over it, turning a
                        // word red rather than underlining it, and mark keys
                        // and codes Notes leaves alone.
                        Kirigami.SpellCheck.enabled: false
                        // Selecting with a mouse or a touchpad stays on in
                        // tablet mode, where the desktop's style turns it off
                        // once the screen has been touched.
                        selectByMouse: true
                        Accessible.name: i18n("Note")

                        TouchSelect {
                            id: touchSelect
                            anchors.fill: parent
                            target: area
                        }

                        KeysOnTap {
                            objectName: "keysOnTap"
                            anchors.fill: parent
                            target: area
                        }

                        Spelling {
                            id: pageSpelling
                            document: area.textDocument
                            cursorPosition: area.cursorPosition
                            active: !quick.capture.readOnly
                            color: Kirigami.Theme.negativeTextColor
                        }
                    }
                }

                Binding {
                    target: pageScroll.contentItem
                    property: "interactive"
                    value: false
                    when: touchSelect.selecting
                }

                // Opposite the colour's dot: Open as Card and the way out,
                // which puts the card away as going back to the work does;
                // in a Card, the way back to the quick card.
                Row {
                    id: corner
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 4
                    spacing: 6
                    visible: quick.closable && !quick.asCard

                    IconButton {
                        objectName: "openAsCard"
                        visible: quick.closable && !quick.asCard && quick.capture.kept
                        glyph: "shuffle-pop-out"
                        text: i18n("Open as Card")
                        tip: i18n("Open as Card: the note in a window of its own, beside your apps")
                        faceSize: 32
                        onClicked: quick.cardRequested()
                    }
                    IconButton {
                        objectName: "closeNote"
                        visible: quick.closable && !quick.asCard
                        glyph: "shuffle-close"
                        text: i18n("Close")
                        tip: i18n("Close (Esc). The note is already kept.")
                        faceSize: 32
                        onClicked: quick.closeRequested()
                    }
                }

                // The note's colour, a dot beside the words; a tap lays the
                // five colours out beside it.
                QQC2.AbstractButton {
                    id: colourDot
                    objectName: "colourDot"
                    // A Card shows it in its top corner instead.
                    visible: !quick.asCard
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.topMargin: 4
                    implicitWidth: 44
                    implicitHeight: 44
                    focusPolicy: Qt.NoFocus
                    enabled: !quick.capture.readOnly
                    Accessible.name: i18n("Colour")
                    onClicked: quick.chooseColour()
                    contentItem: Item {
                        Rectangle {
                            anchors.centerIn: parent
                            width: 32
                            height: 32
                            radius: 16
                            visible: quick.choosingColour
                            color: Qt.alpha(Kirigami.Theme.textColor, 0.10)
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 22
                            height: 22
                            radius: 11
                            // A shade deeper than the paper, so it reads as the
                            // colour itself and not as a box to tick.
                            color: quick.lightPaper ? Qt.darker(quick.paper, 1.18) : Qt.lighter(quick.paper, 1.35)
                            border.width: 2
                            border.color: Qt.alpha(quick.ink, 0.55)
                        }
                    }
                }
            }

            // What the words offer, each taken with a tap.
            Flow {
                objectName: "offers"
                Layout.fillWidth: true
                visible: quick.offers.length > 0
                spacing: 8
                Repeater {
                    model: quick.offers
                    delegate: Pill {
                        required property var modelData
                        objectName: "offer-" + modelData.kind
                        text: modelData.label
                        quiet: modelData.quiet === true
                        onClicked: quick.take(modelData)
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
            }

            // One line under the page: where the note is kept and what it is
            // stuck to, already filled in, then the note's own controls.
            RowLayout {
                id: tray
                objectName: "tray"
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                spacing: 0

                IconButton {
                    id: folderChip
                    objectName: "folderChip"
                    glyph: "folder"
                    showText: true
                    horizontalPadding: 12
                    text: quick.capture.folderLabel
                    ink: quick.quiet
                    checked: quick.choosingFolder
                    enabled: !quick.capture.readOnly
                    Layout.minimumWidth: 44
                    Layout.maximumWidth: tray.width * 0.32
                    Accessible.name: i18n("Folder: %1", quick.capture.folderLabel)
                    tip: i18n("Choose the folder this note is kept in")
                    onClicked: quick.chooseFolder()
                }
                IconButton {
                    id: stuckChip
                    objectName: "stuckChip"
                    glyph: "shuffle-stick"
                    // Unstuck, the pin alone, with its words on a resting
                    // pointer; stuck, the window's name beside it.
                    showText: quick.capture.stuck
                    horizontalPadding: showText ? 12 : 0
                    text: quick.capture.stuck ? quick.capture.window : i18n("Stick to a window")
                    ink: quick.quiet
                    checked: quick.choosingWindow
                    enabled: !quick.capture.readOnly
                    Layout.minimumWidth: 44
                    Layout.maximumWidth: tray.width * 0.32
                    Accessible.name: quick.capture.stuck ? i18n("Stuck to %1", quick.capture.window) : i18n("Not stuck to a window")
                    tip: quick.capture.stuck ? i18n("Stuck to %1. Choose another window, or none", quick.capture.window)
                                             : i18n("Choose a window to stick this note to")
                    onClicked: quick.chooseWindow()
                }

                // Kept as it is written, which says nothing; only why it is
                // not shows here.
                RowLayout {
                    objectName: "status"
                    readonly property bool trouble: quick.capture.problem.length > 0 || quick.capture.readOnly
                    visible: trouble
                    Layout.leftMargin: 8
                    Layout.maximumWidth: tray.width * 0.3
                    spacing: 8
                    HoverHandler {
                        id: statusHover
                    }
                    QQC2.ToolTip.visible: statusHover.hovered
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    QQC2.ToolTip.text: trouble ? statusWords.text : i18n("Saved as you go")
                    Kirigami.Icon {
                        implicitWidth: 16
                        implicitHeight: 16
                        source: Qt.resolvedUrl(parent.trouble ? "icons/lucide/triangle-alert.svg" : "icons/lucide/check.svg")
                        color: parent.trouble ? Kirigami.Theme.negativeTextColor : Qt.alpha(Kirigami.Theme.textColor, 0.45)
                        isMask: true
                        Accessible.name: parent.trouble ? statusWords.text : i18n("Saved as you go")
                    }
                    QQC2.Label {
                        id: statusWords
                        visible: parent.trouble
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Kirigami.Theme.negativeTextColor
                        text: quick.capture.problem.length > 0 ? i18n("Not kept yet: %1", quick.capture.problem)
                            : i18n("Kept by a newer %1: read only", Qt.application.displayName)
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                // Words selected on the page, to copy with a tap as well as
                // with Ctrl+C or the right-click menu.
                IconButton {
                    objectName: "copy"
                    visible: area.selectedText.length > 0 && !quick.capture.checklist
                    glyph: "copy"
                    text: i18n("Copy")
                    onClicked: area.copy()
                }
                IconButton {
                    objectName: "checklist"
                    glyph: "list-checks"
                    text: i18n("Checklist")
                    checked: quick.capture.checklist
                    enabled: !quick.capture.readOnly
                    onClicked: quick.toggleChecklist()
                }
                IconButton {
                    id: remindButton
                    objectName: "remind"
                    glyph: "bell"
                    showText: quick.capture.hasReminder
                    text: quick.capture.hasReminder && quick.words
                          ? quick.words.reminderLabel(quick.capture.remindAt, quick.capture.remindOnOpen)
                          : i18n("Remind")
                    checked: quick.capture.hasReminder || quick.choosingReminder
                    enabled: !quick.capture.readOnly
                    onClicked: quick.chooseReminder()
                }
                IconButton {
                    objectName: "noReminder"
                    visible: quick.capture.hasReminder
                    glyph: "x"
                    text: i18n("No reminder")
                    onClicked: {
                        quick.capture.clearReminder();
                        quick.choosingReminder = false;
                    }
                }
                IconButton {
                    id: more
                    objectName: "more"
                    visible: quick.capture.kept && !quick.capture.readOnly
                    glyph: "shuffle-more"
                    text: i18n("More")
                    checked: quick.showingMore
                    onClicked: {
                        const opening = !quick.showingMore;
                        quick.closeSheets();
                        if (opening) {
                            const at = more.mapToItem(quick, more.width, 0);
                            moreMenu.x = Math.max(12, Math.min(quick.width - moreMenu.width - 12, at.x - moreMenu.width));
                            moreMenu.reachesTo = at.y - 6;
                            quick.showingMore = true;
                        }
                    }
                }
                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 20
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.2)
                }
                IconButton {
                    objectName: "allNotes"
                    glyph: "layout-grid"
                    text: i18n("All notes")
                    onClicked: quick.boardRequested()
                }
            }
        }
    }

    // What is rarely needed, over the note above More, placed as it opens.
    Rectangle {
        id: moreMenu
        objectName: "moreMenu"
        visible: quick.showingMore
        z: 2
        // Where its lower edge stands, just above More.
        property real reachesTo: 0
        width: 240
        height: moreRows.implicitHeight + 12
        y: Math.max(12, reachesTo - height)
        radius: 12
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false
        color: quick.surface
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)

        ColumnLayout {
            id: moreRows
            anchors.fill: parent
            anchors.margins: 8
            spacing: 2

            MenuRow {
                objectName: "copyAll"
                glyph: "lucide/copy.svg"
                text: i18n("Copy all")
                onClicked: {
                    area.selectAll();
                    area.copy();
                    area.deselect();
                    quick.focusText();
                }
            }
            MenuRow {
                objectName: "pin"
                visible: !quick.capture.readOnly && quick.capture.text.trim().length > 0
                glyph: "suite/shuffle-pin.svg"
                text: quick.capture.pinned
                    ? (quick.capture.insideShuffle ? i18n("Unpin from the Actions Panel") : i18n("Unpin from the panel"))
                    : (quick.capture.insideShuffle ? i18n("Pin to the Actions Panel") : i18n("Pin to the panel"))
                onClicked: {
                    quick.showingMore = false;
                    quick.capture.setPinned(!quick.capture.pinned);
                    quick.focusText();
                }
            }
            MenuRow {
                objectName: "tuckAway"
                glyph: "lucide/eye-off.svg"
                text: i18n("Tuck away")
                onClicked: {
                    quick.showingMore = false;
                    quick.capture.tuckAway();
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
            }
            MenuRow {
                objectName: "remove"
                glyph: "lucide/trash-2.svg"
                quietRow: true
                text: i18n("Remove")
                onClicked: {
                    quick.showingMore = false;
                    quick.capture.remove();
                }
            }
        }
    }

    // While a list is open, a tap anywhere else puts it away and goes back to
    // the words; the tap does nothing else.
    MouseArea {
        objectName: "sheetsAway"
        anchors.fill: parent
        z: 1
        visible: quick.choosingFolder || quick.choosingWindow || quick.choosingReminder
                 || quick.choosingColour || quick.showingMore
        onPressed: mouse => {
            mouse.accepted = true;
            quick.focusText();
        }
    }

    // Folder: where the note is kept, the chosen one ticked, and a line to
    // name a new one.
    Sheet {
        id: folderSheet
        objectName: "folderChoices"
        visible: quick.choosingFolder
        width: 300
        color: quick.surface

        SheetChoices {
            Repeater {
                model: quick.capture.folders
                delegate: MenuRow {
                    required property var modelData
                    objectName: "folder-" + (modelData.name.length > 0 ? modelData.name : "inbox")
                    text: modelData.workspace ? i18n("%1 · this workspace", modelData.label) : modelData.label
                    glyph: modelData.name.length > 0 ? "lucide/folder.svg" : "lucide/inbox.svg"
                    checked: modelData.chosen
                    onClicked: quick.keepIn(modelData.name)
                }
            }
        }
        SheetLine {}
        QQC2.TextField {
            id: folderName
            objectName: "folderName"
            Layout.fillWidth: true
            implicitHeight: 44
            placeholderText: i18n("New folder")
            placeholderTextColor: Qt.alpha(Kirigami.Theme.textColor, 0.68)
            Accessible.name: i18n("New folder")
            font.pixelSize: 14
            font.weight: Font.Medium
            leftPadding: 40
            rightPadding: 12
            onAccepted: {
                if (text.trim().length > 0) {
                    quick.newFolder(text);
                }
            }
            background: Rectangle {
                radius: 10
                color: folderName.activeFocus ? Qt.alpha(Kirigami.Theme.textColor, 0.07) : "transparent"
                border.width: folderName.activeFocus ? 1 : 0
                border.color: Kirigami.Theme.focusColor
                Kirigami.Icon {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    source: Qt.resolvedUrl("icons/lucide/plus.svg")
                    implicitWidth: 16
                    implicitHeight: 16
                    width: 16
                    height: 16
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.68)
                    isMask: true
                }
            }
        }
        QQC2.Label {
            id: folderProblem
            objectName: "folderProblem"
            visible: text.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 6
            wrapMode: Text.Wrap
            color: Kirigami.Theme.negativeTextColor
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
    }

    // Pin: the open windows, the one in front named so, and not stuck at
    // all, ticked while it is so.
    Sheet {
        id: windowSheet
        objectName: "windowChoices"
        visible: quick.choosingWindow
        width: 320
        color: quick.surface

        SheetChoices {
            Repeater {
                model: quick.windows
                delegate: MenuRow {
                    required property var modelData
                    required property int index
                    objectName: "window-" + index
                    text: modelData.front ? i18n("%1 · in front", quick.windowLabel(modelData)) : quick.windowLabel(modelData)
                    glyph: "lucide/app-window.svg"
                    checked: quick.capture.stuck && quick.capture.window === modelData.window && quick.capture.app === modelData.app
                    onClicked: quick.stickTo(modelData)
                }
            }
        }
        SheetLine {
            visible: quick.windows.length > 0
        }
        MenuRow {
            objectName: "dontStick"
            glyph: "lucide/pin-off.svg"
            text: i18n("Not stuck to a window")
            checked: !quick.capture.stuck
            onClicked: quick.stickTo(null)
        }
    }

    // Remind: the times it offers, then a time picked by hand, which turns
    // the list into the time picker.
    Sheet {
        id: remindSheet
        objectName: "reminderChoices"
        visible: quick.choosingReminder
        width: quick.pickingTime ? 320 : 280
        color: quick.surface
        onWidthChanged: if (visible) quick.placeSheet(remindSheet, remindButton, true)

        Repeater {
            model: quick.pickingTime ? [] : quick.reminderChoices
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 2
                SheetLine {
                    visible: modelData.kind === "pick"
                }
                MenuRow {
                    objectName: "remind-" + modelData.kind
                    text: modelData.label
                    glyph: modelData.kind === "pick" ? "lucide/calendar.svg"
                         : modelData.kind === "opens" ? "lucide/rotate-ccw.svg" : "lucide/clock.svg"
                    quietRow: modelData.kind === "pick"
                    onClicked: quick.remind(modelData)
                }
            }
        }
        TimePicker {
            id: timePicker
            objectName: "timePicker"
            visible: quick.pickingTime
            Layout.fillWidth: true
            onPicked: time => {
                quick.capture.setRemindAt(time);
                quick.closeSheets();
                quick.focusText();
            }
            onBackRequested: quick.pickingTime = false
        }
    }

    // Colour: the five, then the person's own with a + to make one; the +
    // opens a field to drag a ring over, or to be surprised by.
    Rectangle {
        id: colourSheet
        objectName: "colours"
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false
        visible: quick.choosingColour
        z: 2
        x: 8
        y: 62
        width: 340
        height: colourRows.implicitHeight + 16
        radius: 12
        color: quick.surface
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)

        ColumnLayout {
            id: colourRows
            anchors.fill: parent
            anchors.margins: 8
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                QQC2.Label {
                    Layout.fillWidth: true
                    text: quick.editingColours ? i18n("Drag to reorder, × to remove") : i18n("Colours")
                    font.pixelSize: 13
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.6)
                    elide: Text.ElideRight
                }
                QQC2.AbstractButton {
                    id: editColours
                    objectName: "editColours"
                    implicitWidth: editWords.implicitWidth + 20
                    implicitHeight: 32
                    focusPolicy: Qt.NoFocus
                    text: quick.editingColours ? i18n("Done") : i18n("Edit")
                    Accessible.name: text
                    onClicked: {
                        quick.editingColours = !quick.editingColours;
                        quick.makingColour = false;
                    }
                    background: Rectangle {
                        radius: 16
                        color: Qt.alpha(Kirigami.Theme.textColor, editColours.down ? 0.16 : editColours.hovered ? 0.1 : 0)
                    }
                    contentItem: QQC2.Label {
                        id: editWords
                        text: editColours.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                }
            }
            // One list: the colours to start with and the person's own, in
            // their order. Tapped, a colour is the note's; while arranged,
            // one dragged moves along the list and × takes it out. Emptied,
            // new notes take the desktop's accent.
            Flow {
                id: colourFlow
                Layout.fillWidth: true
                Repeater {
                    model: quick.yours
                    delegate: Swatch {
                        id: entry
                        required property string modelData
                        required property int index
                        objectName: "colour-" + modelData
                        hex: quick.capture.hexFor(modelData)
                        chosen: !quick.editingColours && quick.capture.colour.toUpperCase() === modelData.toUpperCase()
                        Accessible.name: modelData
                        z: entryDrag.active ? 2 : 0
                        onClicked: {
                            if (quick.editingColours) {
                                return;
                            }
                            quick.capture.colour = modelData;
                            quick.focusText();
                        }
                        DragHandler {
                            id: entryDrag
                            enabled: quick.editingColours
                            onActiveChanged: {
                                if (active) {
                                    return;
                                }
                                // Dropped: the place under its middle.
                                const across = Math.max(1, Math.floor(colourFlow.width / entry.width));
                                const column = Math.max(0, Math.min(across - 1, Math.floor((entry.x + entry.width / 2) / entry.width)));
                                const row = Math.max(0, Math.floor((entry.y + entry.height / 2) / entry.height));
                                const to = Math.min(quick.yours.length - 1, row * across + column);
                                quick.capture.moveColour(entry.index, to);
                                quick.yours = quick.capture.noteColours();
                            }
                        }
                        QQC2.AbstractButton {
                            objectName: "removeColour-" + entry.modelData
                            visible: quick.editingColours
                            x: entry.width - width + 4
                            y: -4
                            width: 28
                            height: 28
                            focusPolicy: Qt.NoFocus
                            Accessible.name: i18n("Remove this colour")
                            onClicked: {
                                quick.capture.forgetOwnColour(entry.modelData);
                                quick.yours = quick.capture.noteColours();
                            }
                            background: null
                            contentItem: Item {
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 16
                                    height: 16
                                    radius: 8
                                    color: Kirigami.Theme.textColor
                                    QQC2.Label {
                                        anchors.centerIn: parent
                                        text: "×" // not translated: a cross
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        color: quick.surface
                                    }
                                }
                            }
                        }
                    }
                }
                QQC2.AbstractButton {
                    id: makeColour
                    objectName: "makeColour"
                    implicitWidth: 44
                    implicitHeight: 44
                    focusPolicy: Qt.NoFocus
                    Accessible.name: i18n("Make a colour")
                    QQC2.ToolTip.text: i18n("Make a colour")
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    onClicked: quick.makingColour = !quick.makingColour
                    contentItem: Item {
                        Rectangle {
                            anchors.centerIn: parent
                            width: 28
                            height: 28
                            radius: 14
                            color: quick.makingColour ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent"
                            border.width: 1.5
                            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.5)
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: Qt.resolvedUrl("icons/lucide/plus.svg")
                                color: Kirigami.Theme.textColor
                                isMask: true
                            }
                        }
                    }
                }
            }

            // The field: every hue across, light at the top to deep at the
            // bottom, painted from fieldColour so the ring's colour is the
            // colour under it.
            Item {
                id: field
                objectName: "colourField"
                visible: quick.makingColour
                Layout.fillWidth: true
                Layout.preferredHeight: 150
                Layout.topMargin: 6
                Layout.leftMargin: 6
                Layout.rightMargin: 6

                Canvas {
                    id: fieldPaint
                    anchors.fill: parent
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.beginPath();
                        ctx.roundedRect(0, 0, width, height, 10, 10);
                        ctx.clip();
                        const step = 3;
                        for (let x = 0; x < width; x += step) {
                            for (let y = 0; y < height; y += step) {
                                ctx.fillStyle = quick.fieldColour(x / width, y / height);
                                ctx.fillRect(x, y, step, step);
                            }
                        }
                    }
                }

                Rectangle {
                    id: ring
                    objectName: "colourRing"
                    property real across: 0.5
                    property real down: 0.3
                    x: across * field.width - width / 2
                    y: down * field.height - height / 2
                    width: 28
                    height: 28
                    radius: 14
                    z: 1
                    color: quick.trying.length > 0 ? quick.trying : quick.fieldColour(across, down)
                    border.width: 3
                    border.color: "#F8F8FF"
                }

                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    onPressed: mouse => quick.tryColour(mouse.x / width, mouse.y / height)
                    onPositionChanged: mouse => quick.tryColour(Math.max(0, Math.min(1, mouse.x / width)),
                                                                Math.max(0, Math.min(1, mouse.y / height)))
                    onReleased: quick.takeTried()
                    onCanceled: quick.takeTried()
                }
            }

            // A colour typed as its hex, with or without the #; it colours
            // the note once it is six digits.
            QQC2.TextField {
                id: hexField
                objectName: "hexField"
                visible: quick.makingColour
                Layout.fillWidth: true
                Layout.topMargin: 6
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                implicitHeight: 44
                placeholderText: i18n("Hex, such as #8FC3F0")
                placeholderTextColor: Qt.alpha(Kirigami.Theme.textColor, 0.45)
                Accessible.name: i18n("Colour as hex")
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhPreferUppercase
                maximumLength: 7
                font.pixelSize: 14
                font.weight: Font.Medium
                leftPadding: 40
                rightPadding: 12
                // Shows the note's own colour while it is not typed in.
                Binding {
                    target: hexField
                    property: "text"
                    value: quick.capture.colour.startsWith("#") ? quick.capture.colour : ""
                    when: !hexField.activeFocus
                    restoreMode: Binding.RestoreNone
                }
                onTextEdited: {
                    const hex = (text.startsWith("#") ? text : "#" + text).toUpperCase();
                    if (/^#[0-9A-F]{6}$/.test(hex)) {
                        quick.capture.colour = hex;
                    }
                }
                // Return ends the typing but leaves the field open, so Keep it
                // is still there to tap.
                onAccepted: hexField.focus = false
                background: Rectangle {
                    radius: 10
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.07)
                    border.width: hexField.activeFocus ? 1 : 0
                    border.color: Kirigami.Theme.focusColor
                    Rectangle {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18
                        height: 18
                        radius: 9
                        color: quick.capture.hexFor(quick.capture.colour)
                    }
                }
            }

            RowLayout {
                visible: quick.makingColour
                Layout.fillWidth: true
                Layout.topMargin: 4
                IconButton {
                    objectName: "surprise"
                    glyph: "dices"
                    showText: true
                    text: i18n("Surprise me")
                    onClicked: quick.surprise()
                }
                Item {
                    Layout.fillWidth: true
                }
                IconButton {
                    objectName: "keepColour"
                    glyph: "check"
                    showText: true
                    checked: true
                    text: i18n("Keep it")
                    onClicked: quick.keepColour()
                }
            }
        }
    }
}
