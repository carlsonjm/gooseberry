// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami

// A window's stuck notes, shown over it after a tap on the dot in its title
// bar. The surface lies exactly over the window and follows it; each note
// stands where Robin last let it go, kept in proportion when the window is
// resized, and one never placed starts at the top-right, the newest on top.
// A note held and moved stays where it is let go; a tap on it types on it
// where it stands, never in a popup, and its words can be selected and
// copied there. The notes stay up until Robin taps the dot again; a press
// anywhere else reaches the window underneath, as if the notes were not
// there and ends the typing, and the notes stay open beside the work. Folded
// into a small dot where the top one stands, a tap on that dot opens them
// again, the top note ready to type.
Window {
    id: root

    required property QtObject shell
    readonly property QtObject stuck: shell ? shell.stuck : null
    readonly property var notes: stuck ? stuck.shownNotes : []
    // The note typed on where it stands, and where its cursor was, so a note
    // made anew under the words, as when it is moved, keeps its place.
    readonly property string writingId: stuck && stuck.writingId ? stuck.writingId : ""
    property int writingCursor: -1
    // The same size on every window, smaller only on a narrow one.
    readonly property real noteWidth: Math.min(220, Math.max(140, width * 0.3))
    // Clear of the title bar, where an unplaced note starts.
    readonly property real topClear: 44
    // Folded, the notes are one dot at the top note's top-right corner: a
    // 44 px target, drawn as the title bar draws its dot.
    readonly property bool folded: stuck !== null && stuck.folded === true
    readonly property real dotTarget: 44
    property point dotAt: Qt.point(0, 0)

    objectName: "stuckNotesWindow"
    title: Qt.application.displayName
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: false

    // The surface takes presses only on the notes; it is told
    // where they are whenever one moves.
    function tellPressable() {
        if (!root.stuck) {
            return;
        }
        const rects = [];
        if (root.folded) {
            if (dot.visible) {
                rects.push(Qt.rect(dot.x, dot.y, dot.width, dot.height));
            }
            root.stuck.setPressable(rects);
            return;
        }
        for (let i = 0; i < notesRepeater.count; ++i) {
            const item = notesRepeater.itemAt(i);
            if (item) {
                rects.push(Qt.rect(item.x, item.y, item.width, item.height + 3));
                // Its corner, which reaches past the paper.
                rects.push(item.gripRect);
            }
        }
        root.stuck.setPressable(rects);
    }

    // Words selected on a note, or Copy offered on one, while the surface
    // holds the keys; told to the shell whenever that changes.
    property bool takesKeys: false

    function tellKeys() {
        let wanted = false;
        for (let i = 0; i < notesRepeater.count; ++i) {
            const item = notesRepeater.itemAt(i);
            if (item && (item.selecting || item.offerCopy || item.writing)) {
                wanted = true;
            }
        }
        if (wanted !== takesKeys && root.stuck) {
            takesKeys = wanted;
            root.stuck.setTakesKeys(wanted);
        }
    }

    // A press on the window underneath, or the notes going away, lets go of
    // whatever words were selected.
    function letGoAll() {
        for (let i = 0; i < notesRepeater.count; ++i) {
            const item = notesRepeater.itemAt(i);
            if (item) {
                item.letGo();
            }
        }
        tellKeys();
    }

    // The note typed on takes the cursor, and the on-screen keys come up for
    // it, once the surface is drawn and holds the keys.
    function focusWriting() {
        for (let i = 0; i < notesRepeater.count; ++i) {
            const item = notesRepeater.itemAt(i);
            if (item && item.writing) {
                item.takeCursor();
            }
        }
    }

    onWritingIdChanged: {
        writingCursor = -1;
        Qt.callLater(root.tellKeys);
        Qt.callLater(root.focusWriting);
    }

    onActiveChanged: {
        if (active) {
            Qt.callLater(root.focusWriting);
        } else {
            letGoAll();
            // A press on the window underneath, or the keys going to it,
            // ends the typing, kept, and folds the notes.
            if (root.visible && root.stuck) {
                root.stuck.keysLeft();
            }
        }
    }

    onFoldedChanged: pressableLater.restart()
    onDotAtChanged: pressableLater.restart()

    Timer {
        id: pressableLater
        interval: 0
        onTriggered: root.tellPressable()
    }

    onWidthChanged: pressableLater.restart()
    onHeightChanged: pressableLater.restart()
    onVisibleChanged: {
        pressableLater.restart();
        if (!visible) {
            letGoAll();
        } else {
            Qt.callLater(root.focusWriting);
        }
    }

    Repeater {
        id: notesRepeater
        model: root.notes
        onCountChanged: {
            pressableLater.restart();
            Qt.callLater(root.tellKeys);
            Qt.callLater(root.focusWriting);
        }

        Rectangle {
            id: note

            required property var modelData
            required property int index
            readonly property bool placed: modelData.x >= 0 && modelData.y >= 0
            readonly property real freeX: Math.max(0, root.width - width)
            readonly property real freeY: Math.max(0, root.height - height)
            readonly property bool selecting: body.selectedText.length > 0 || touchSelect.selecting
            // Typed on where it stands.
            readonly property bool writing: root.writingId !== "" && root.writingId === modelData.id
            // A checklist shows its boxes, read or typed on: typed on, each
            // line is written in where it stands, Return starts the next box
            // and Backspace in an empty one takes it away.
            readonly property bool boxes: writing ? root.stuck.writingLines !== undefined && root.stuck.writingLines.length > 0
                                                  : modelData.checklist === true
            readonly property var boxLines: writing ? root.stuck.writingLines : (modelData.lines || [])
            // The line a tap landed on, to type in when typing begins.
            property int tappedLine: -1
            onBoxLinesChanged: syncBoxes()
            Component.onCompleted: {
                syncBoxes();
                if (writing) {
                    Qt.callLater(root.focusWriting);
                }
            }

            // The lines kept row by row, only added or taken at the end, so
            // the line being written in stays as it is while the list changes
            // round it.
            function syncBoxes() {
                const lines = boxes ? boxLines : [];
                while (boxRows.count > lines.length) {
                    boxRows.remove(boxRows.count - 1);
                }
                for (let i = 0; i < lines.length; ++i) {
                    const line = lines[i];
                    if (i >= boxRows.count) {
                        boxRows.append({lineText: line.text, item: line.item === true, checked: line.checked === true});
                        continue;
                    }
                    const row = boxRows.get(i);
                    if (row.lineText !== line.text) boxRows.setProperty(i, "lineText", line.text);
                    if (row.item !== (line.item === true)) boxRows.setProperty(i, "item", line.item === true);
                    if (row.checked !== (line.checked === true)) boxRows.setProperty(i, "checked", line.checked === true);
                }
            }
            ListModel {
                id: boxRows
            }

            function focusLine(line, at) {
                const row = boxRepeater.itemAt(Math.max(0, Math.min(line, boxRepeater.count - 1)));
                if (row) {
                    row.focusAt(at);
                }
            }
            function nextBox(line) {
                root.stuck.addWritingItemAfter(line);
                Qt.callLater(note.focusLine, line + 1, 0);
            }
            function dropBox(line) {
                root.stuck.removeWritingLine(line);
                Qt.callLater(note.focusLine, Math.max(0, line - 1), -1);
            }
            function tappedAt(position) {
                tappedLine = -1;
                if (boxes) {
                    const p = note.mapToItem(boxList, position.x, position.y);
                    for (let i = 0; i < boxRepeater.count; ++i) {
                        const row = boxRepeater.itemAt(i);
                        if (row && p.y >= row.y && p.y < row.y + row.height) {
                            tappedLine = i;
                        }
                    }
                }
                tapped();
            }
            // Under the pointer, for the pop-out corner to show.
            readonly property bool pointed: noteHover.hovered

            HoverHandler {
                id: noteHover
            }

            // The pop-out corner, while the note is pointed at or typed on:
            // the note opens as a Card of its own, as Open as Card does on
            // the quick note.
            Rectangle {
                objectName: "stuckPopOut-" + note.modelData.id
                visible: (note.pointed || note.writing) && !note.resizing && root.shell.openStuckAsCard !== undefined
                z: 3
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: 6
                anchors.topMargin: 6
                width: 28
                height: 28
                radius: 14
                color: popPress.pressed ? "#3A3A3A" : "#1A1A1A"
                Accessible.role: Accessible.Button
                Accessible.name: i18n("Open as Card")
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    source: Qt.resolvedUrl("icons/suite/shuffle-pop-out.svg")
                    color: "#FFFFFF"
                    isMask: true
                }
                // Taller and wider than drawn, for a finger.
                MouseArea {
                    id: popPress
                    anchors.centerIn: parent
                    width: 44
                    height: 44
                    onClicked: root.shell.openStuckAsCard(note.modelData.id)
                }
            }
            readonly property real wordsHeight: boxes ? boxList.implicitHeight : body.implicitHeight
            // Resized by its corner, a note keeps that size; otherwise it is
            // as wide as every note and as tall as its words.
            readonly property bool sized: modelData.width > 0 && modelData.height > 0
            readonly property real toolsRoom: tools.visible ? tools.height + 6 : fixes.visible ? fixes.height + 6 : 0
            // Typed on, with the cursor in a word the dictionary does not
            // know: what it might have been is offered along its foot.
            readonly property bool fixing: writing && bodySpelling.word.length > 0 && !selecting && !offerCopy
            readonly property real fitHeight: Math.min(root.noteWidth, wordsHeight + 28) + toolsRoom
            // The size while the corner is held, and as it was let go until
            // the note comes back with it kept.
            property bool resizing: false
            property real liveWidth: -1
            property real liveHeight: -1
            // Where the note stood as its corner was taken, held there while
            // it grows, so it grows toward the hand and nowhere else.
            property real liveX: -1
            property real liveY: -1
            // A note on the right of its window is resized by its left
            // corner, toward the middle, where there is room to grow.
            readonly property bool gripLeft: x + width / 2 > root.width / 2
            readonly property rect gripRect: Qt.rect(x + grip.x, y + grip.y, grip.width, grip.height)
            // Once the place comes back kept, or the window changes size, the
            // note stands where its kept place says, in proportion again.
            readonly property point kept: Qt.point(modelData.x, modelData.y)
            onKeptChanged: releasePlace()
            function releasePlace() {
                if (!resizing) {
                    liveX = -1;
                    liveY = -1;
                }
            }
            Connections {
                target: root
                function onWidthChanged() { note.releasePlace(); }
                function onHeightChanged() { note.releasePlace(); }
            }
            // When the corner was last let go: the lift that ends a resize is
            // not a tap on the note.
            property real resizedAt: 0
            property bool offerCopy: false
            property bool copied: false

            function placeIf(active) {
                if (!active && root.width > 0 && root.height > 0) {
                    root.stuck.place(modelData.id, x / root.width, y / root.height);
                }
            }

            function copy() {
                if (body.selectedText.length > 0) {
                    body.copy();
                } else {
                    body.selectAll();
                    body.copy();
                    body.deselect();
                }
                copied = true;
                copiedFor.restart();
            }

            // Whether words were selected as the press began, before the
            // press itself could let go of them.
            property bool heldWords: false

            // A fix put in place, the cursor after it, or the word kept as
            // it is. Here rather than on the fix, which goes as it is taken.
            function takeFix(fix) {
                if (fix.name === "fix") {
                    const end = bodySpelling.replace(fix.label);
                    if (end >= 0) {
                        body.cursorPosition = end;
                    }
                } else {
                    bodySpelling.learn();
                }
            }

            function pressedWith(pressed) {
                if (pressed) {
                    heldWords = selecting || offerCopy;
                }
            }

            function tapped() {
                if (resizing || Date.now() - resizedAt < 400) {
                    return;
                }
                if (heldWords) {
                    letGo();
                } else if (!writing) {
                    root.stuck.write(modelData.id);
                }
            }

            // The words as they are kept, the cursor where it was, and the
            // keys; on a touch screen the on-screen keys come up with them.
            function takeCursor() {
                if (!writing) {
                    return;
                }
                if (boxes) {
                    for (let i = 0; i < boxRepeater.count; ++i) {
                        const row = boxRepeater.itemAt(i);
                        if (row && row.typing) {
                            return;
                        }
                    }
                    focusLine(tappedLine >= 0 ? tappedLine : boxRepeater.count - 1, -1);
                    tappedLine = -1;
                    Qt.inputMethod.show();
                    return;
                }
                if (body.text !== root.stuck.writingText) {
                    body.text = root.stuck.writingText;
                }
                if (!body.activeFocus) {
                    body.forceActiveFocus();
                    body.cursorPosition = root.writingCursor >= 0 ? Math.min(root.writingCursor, body.length)
                                                                  : body.length;
                }
                Qt.inputMethod.show();
            }

            onWritingChanged: {
                if (!writing) {
                    body.deselect();
                    body.focus = false;
                }
                syncBoxes();
            }

            function startResize() {
                liveX = x;
                liveY = y;
                resizing = true;
            }

            function resizeBy(fromX, fromWidth, fromHeight, dx, dy) {
                if (gripLeft) {
                    const right = fromX + fromWidth;
                    liveWidth = Math.max(120, Math.min(right, fromWidth - dx));
                    liveX = right - liveWidth;
                } else {
                    liveWidth = Math.max(120, Math.min(root.width - fromX, fromWidth + dx));
                }
                liveHeight = Math.max(80, Math.min(root.height - liveY, fromHeight + dy));
            }

            function resized() {
                if (!resizing) {
                    return;
                }
                resizing = false;
                resizedAt = Date.now();
                if (liveWidth > 0 && liveHeight > 0) {
                    root.stuck.resize(modelData.id, liveWidth, liveHeight);
                }
                placeIf(false);
            }

            function letGo() {
                body.deselect();
                offerCopy = false;
                copied = false;
            }

            objectName: "stuck-" + modelData.id
            visible: !root.folded
            width: Math.min(root.width, liveWidth > 0 ? liveWidth : sized ? modelData.width : root.noteWidth)
            height: Math.min(root.height, liveHeight > 0 ? liveHeight : sized ? modelData.height : fitHeight)
            radius: 10
            color: modelData.colourHex
            // The newest note is first in the list and lies on top.
            z: root.notes.length - index
            x: liveX >= 0 ? liveX
                : placed ? Math.min(freeX, modelData.x * root.width) : Math.max(0, root.width - width - 24 - index * 14)
            y: liveY >= 0 ? liveY
                : placed ? Math.min(freeY, modelData.y * root.height) : Math.min(freeY, root.topClear + index * 30)
            Accessible.role: Accessible.Button
            Accessible.name: modelData.title
            onXChanged: pressableLater.restart()
            onYChanged: pressableLater.restart()
            onWidthChanged: pressableLater.restart()
            onHeightChanged: pressableLater.restart()
            onGripLeftChanged: pressableLater.restart()
            onSelectingChanged: Qt.callLater(root.tellKeys)
            onOfferCopyChanged: Qt.callLater(root.tellKeys)

            // The top note's top-right corner is where the notes fold to.
            Binding {
                target: root
                property: "dotAt"
                when: note.index === 0
                value: Qt.point(Math.max(0, Math.min(root.width - root.dotTarget, note.x + note.width - root.dotTarget)),
                                Math.max(0, Math.min(root.height - root.dotTarget, note.y)))
                restoreMode: Binding.RestoreNone
            }

            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 3
                z: -1
                radius: parent.radius
                color: "#33000000"
            }

            // The words, selectable as on any page: dragged across with a
            // mouse, or held with a finger and slid along. Selected, Copy
            // shows on the note; Ctrl+C works too. More words than the note
            // holds scroll: a finger slides them, a wheel turns them.
            Flickable {
                id: words
                objectName: "stuckScroll-" + note.modelData.id
                x: 14
                y: 14
                width: parent.width - 28
                height: note.sized || note.liveHeight > 0 ? Math.max(0, note.height - 28 - note.toolsRoom)
                                                          : Math.min(note.wordsHeight, root.noteWidth - 28)
                contentWidth: width
                contentHeight: note.boxes ? boxList.implicitHeight : body.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                readonly property bool overflows: note.wordsHeight > height + 1
                // Scrolled only by the handlers below, so a finger's hold
                // still selects: a finger slides the words, a mouse keeps its
                // drag to select them and turns the wheel to scroll.
                interactive: false

                function scrollTo(y) {
                    contentY = Math.max(0, Math.min(contentHeight - height, y));
                }

                // The cursor stays in sight as words are typed below the fold.
                function keepInSight(r) {
                    if (r.y < contentY) {
                        contentY = r.y;
                    } else if (r.y + r.height > contentY + height) {
                        contentY = Math.min(contentHeight - height, r.y + r.height - height);
                    }
                }

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    enabled: words.overflows
                    target: null
                    // A notch scrolls 80 pixels, as on the note card.
                    onWheel: event => {
                        const step = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 120 * 80;
                        words.scrollTo(words.contentY - step);
                    }
                }

                // The checklist's lines, a box before each item; a tap on a
                // box ticks it, a tap on the words types on the note.
                Column {
                    id: boxList
                    objectName: "stuckChecklist-" + note.modelData.id
                    visible: note.boxes
                    width: words.width
                    Repeater {
                        id: boxRepeater
                        model: boxRows
                        delegate: Item {
                            id: line
                            required property string lineText
                            required property bool item
                            required property bool checked
                            required property int index
                            width: boxList.width
                            // An empty title stays out of the way while the
                            // note is read, and says Title while typed on.
                            readonly property bool emptyTitle: !item && index === 0 && lineText.length === 0
                            visible: !emptyTitle || note.writing
                            height: visible ? Math.max(item ? 30 : 0, lineWords.implicitHeight + (item ? 8 : 4)) : 0

                            readonly property bool typing: lineWords.activeFocus
                            function focusAt(at) {
                                lineWords.forceActiveFocus();
                                lineWords.cursorPosition = at < 0 ? lineWords.length : Math.min(at, lineWords.length);
                            }

                            Rectangle {
                                id: tick
                                objectName: "stuckTick-" + note.modelData.id + "-" + line.index
                                visible: line.item
                                x: 0
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                height: 16
                                radius: 4
                                color: line.checked ? "#1A1A1A" : "transparent"
                                border.width: line.checked ? 0 : 1.5
                                border.color: Qt.rgba(0.1, 0.1, 0.1, tickPress.pressed ? 0.9 : 0.6)
                                Accessible.role: Accessible.CheckBox
                                Accessible.checked: line.checked
                                Accessible.name: line.lineText
                                Text {
                                    anchors.centerIn: parent
                                    visible: line.checked
                                    text: "✓" // not translated: a tick
                                    color: note.modelData.colourHex
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }
                                // Taller and wider than drawn, for a finger.
                                MouseArea {
                                    id: tickPress
                                    anchors.centerIn: parent
                                    width: 36
                                    height: 36
                                    onClicked: root.stuck.setLineChecked(note.modelData.id, line.index, !line.checked)
                                }
                            }
                            TextEdit {
                                id: lineWords
                                objectName: "stuckLine-" + note.modelData.id + "-" + line.index
                                cursorDelegate: Component {
                                    InkCursor { ink: "#1A1A1A" }
                                }
                                x: line.item ? 26 : 0
                                width: parent.width - x
                                anchors.verticalCenter: parent.verticalCenter
                                text: line.lineText
                                // Read, a tap passes through to the note,
                                // which starts typing on it.
                                enabled: note.writing
                                readOnly: !note.writing
                                color: "#1A1A1A"
                                opacity: line.checked ? 0.5 : 1
                                selectionColor: Qt.rgba(0, 0, 0, 0.2)
                                selectedTextColor: "#1A1A1A"
                                font.pixelSize: 14
                                font.weight: line.item ? Font.Medium : Font.Bold
                                font.strikeout: line.checked
                                wrapMode: TextEdit.Wrap
                                textFormat: TextEdit.PlainText
                                selectByMouse: true
                                onTextChanged: {
                                    if (note.writing && activeFocus && text !== line.lineText) {
                                        root.stuck.setWritingLine(line.index, text);
                                    }
                                }
                                onCursorRectangleChanged: {
                                    if (note.writing && activeFocus) {
                                        words.keepInSight(Qt.rect(cursorRectangle.x, line.y + y + cursorRectangle.y,
                                                                  cursorRectangle.width, cursorRectangle.height));
                                    }
                                }
                                Keys.onEscapePressed: root.stuck.stopWriting()
                                // The list changes after the key is answered,
                                // so this line is never taken while it answers.
                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        event.accepted = true;
                                        Qt.callLater(note.nextBox, line.index);
                                    } else if (event.key === Qt.Key_Backspace && lineWords.text.length === 0
                                               && boxRows.count > 1) {
                                        event.accepted = true;
                                        Qt.callLater(note.dropBox, line.index);
                                    }
                                }
                                KeysOnTap {
                                    anchors.fill: parent
                                    target: lineWords
                                }
                                Text {
                                    visible: line.emptyTitle && lineWords.text.length === 0
                                    text: i18n("Title")
                                    color: Qt.rgba(0.1, 0.1, 0.1, 0.4)
                                    font: lineWords.font
                                }
                            }
                        }
                    }
                }

                TextEdit {
                    id: body
                    objectName: "stuckWords-" + note.modelData.id
                    cursorDelegate: Component {
                        InkCursor { ink: "#1A1A1A" }
                    }
                    visible: !note.boxes
                    width: words.width
                    height: Math.max(implicitHeight, words.height)
                    color: "#1A1A1A"
                    selectionColor: Qt.rgba(0, 0, 0, 0.2)
                    selectedTextColor: "#1A1A1A"
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    // Typed on only while it is the note written on; otherwise
                    // its words are read and copied where it stands.
                    readOnly: !note.writing
                    selectByMouse: true
                    persistentSelection: true
                    clip: true
                    Accessible.ignored: true

                    // Its words come from the bus while it is not typed on; while
                    // it is, from the person, each change kept as the quick note
                    // keeps it.
                    Binding {
                        target: body
                        property: "text"
                        value: note.modelData.text
                        when: !note.writing
                        restoreMode: Binding.RestoreNone
                    }
                    onTextChanged: {
                        if (note.writing && root.stuck && text !== root.stuck.writingText) {
                            root.stuck.setWritingText(text);
                        }
                    }
                    onCursorPositionChanged: {
                        if (note.writing && activeFocus) {
                            root.writingCursor = cursorPosition;
                        }
                    }
                    onCursorRectangleChanged: {
                        if (note.writing && activeFocus) {
                            words.keepInSight(cursorRectangle);
                        }
                    }
                    Keys.onEscapePressed: root.stuck.stopWriting()

                    Connections {
                        target: note.writing ? root.stuck : null
                        // Words changed elsewhere while typed on, kept by the
                        // same rules as on the quick note.
                        function onWritingTextChanged() {
                            if (body.text !== root.stuck.writingText) {
                                body.text = root.stuck.writingText;
                            }
                        }
                    }

                    // The words keep a press on them, a mouse's to select; a tap
                    // on them types on the note, or lets go of what is selected.
                    TapHandler {
                        onPressedChanged: note.pressedWith(pressed)
                        onTapped: note.tapped()
                    }

                    TapHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        acceptedButtons: Qt.RightButton
                        onTapped: note.offerCopy = true
                    }

                    // A finger's tap on the words while they are typed on.
                    KeysOnTap {
                        objectName: "stuckKeys-" + note.modelData.id
                        anchors.fill: parent
                        target: body
                    }

                    // Only while typed on: a note resting on its window shows
                    // no red lines.
                    Spelling {
                        id: bodySpelling
                        document: body.textDocument
                        cursorPosition: body.cursorPosition
                        active: note.writing
                        color: "#B3261E"
                    }
                }
            }

            // A tap types on the note where it stands, unless words are
            // selected: then it lets them go. A finger moves the note from
            // anywhere on it; a mouse moves it from anywhere but the words,
            // which keep a press that starts on them to select.
            TapHandler {
                onPressedChanged: note.pressedWith(pressed)
                onTapped: eventPoint => note.tappedAt(eventPoint.position)
            }

            TapHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
                acceptedButtons: Qt.RightButton
                onTapped: note.offerCopy = true
            }

            // Moved, the note stands where the hand leaves it, and in
            // proportion again once that place comes back kept. Dragged on
            // words that overflow, a finger slides the words instead; the
            // note moves from its edges then.
            DragHandler {
                id: noteDrag
                target: null
                enabled: !touchSelect.selecting && !note.resizing
                property point from
                property bool sliding: false
                onActiveChanged: {
                    if (noteDrag.active) {
                        const at = noteDrag.centroid.pressPosition;
                        noteDrag.sliding = words.overflows && at.x >= words.x && at.x < words.x + words.width
                            && at.y >= words.y && at.y < words.y + words.height;
                        noteDrag.from = noteDrag.sliding ? Qt.point(0, words.contentY) : Qt.point(note.x, note.y);
                    }
                    if (!noteDrag.sliding) {
                        note.placeIf(noteDrag.active);
                    }
                }
                onActiveTranslationChanged: {
                    if (!noteDrag.active) {
                        return;
                    }
                    if (noteDrag.sliding) {
                        words.scrollTo(noteDrag.from.y - noteDrag.activeTranslation.y);
                    } else {
                        note.liveX = Math.max(0, Math.min(note.freeX, noteDrag.from.x + noteDrag.activeTranslation.x));
                        note.liveY = Math.max(0, Math.min(note.freeY, noteDrag.from.y + noteDrag.activeTranslation.y));
                    }
                }
            }

            TouchSelect {
                id: touchSelect
                x: words.x
                y: words.y
                width: words.width
                height: words.height
                target: body
                onSelected: body.forceActiveFocus()
            }

            // Copy, and Select all, along the note's foot while words are
            // selected or after a right-click.
            Row {
                id: tools
                objectName: "stuckTools-" + note.modelData.id
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: 26
                anchors.bottomMargin: 6
                spacing: 4
                visible: note.selecting || note.offerCopy

                Repeater {
                    model: [
                        { name: "copy", label: note.copied ? i18n("Copied") : body.selectedText.length > 0 ? i18n("Copy") : i18n("Copy all") },
                        { name: "selectAll", label: i18n("Select all") }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        objectName: "stuck-" + modelData.name
                        width: Math.max(44, word.implicitWidth + 20)
                        height: 30
                        radius: 15
                        color: press.pressed ? "#3A3A3A" : "#1A1A1A"
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.label

                        Text {
                            id: word
                            anchors.centerIn: parent
                            text: parent.modelData.label
                            color: "#FFFFFF"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        // Taller than drawn, for a finger.
                        MouseArea {
                            id: press
                            anchors.fill: parent
                            anchors.topMargin: -7
                            anchors.bottomMargin: -7
                            onClicked: {
                                if (parent.modelData.name === "copy") {
                                    note.copy();
                                } else {
                                    body.selectAll();
                                    note.offerCopy = true;
                                }
                            }
                        }
                    }
                }
            }

            // What a word the dictionary does not know might have been, then
            // keeping it as it is, along the note's foot as Copy is.
            Flow {
                id: fixes
                objectName: "stuckFixes-" + note.modelData.id
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 14
                anchors.rightMargin: 26
                anchors.bottomMargin: 6
                spacing: 4
                visible: note.fixing

                Repeater {
                    model: note.fixing ? bodySpelling.suggestions.map(fix => ({ name: "fix", label: fix }))
                                             .concat([{ name: "learn", label: i18n("Add to dictionary") }])
                                       : []
                    delegate: Rectangle {
                        required property var modelData
                        objectName: "stuck-" + modelData.name
                        width: Math.max(44, fixWord.implicitWidth + 20)
                        height: 30
                        radius: 15
                        color: modelData.name === "learn" ? (fixPress.pressed ? Qt.rgba(0, 0, 0, 0.16) : "transparent")
                             : fixPress.pressed ? "#3A3A3A" : "#1A1A1A"
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.label

                        Text {
                            id: fixWord
                            anchors.centerIn: parent
                            text: parent.modelData.label
                            color: parent.modelData.name === "learn" ? Qt.rgba(0.1, 0.1, 0.1, 0.7) : "#FFFFFF"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        // Taller than drawn, for a finger.
                        MouseArea {
                            id: fixPress
                            anchors.fill: parent
                            anchors.topMargin: -7
                            anchors.bottomMargin: -7
                            onClicked: note.takeFix(parent.modelData)
                        }
                    }
                }
            }

            // The corner that resizes the note, by finger or pointer; the note
            // keeps the size it is let go at, on this window and any other.
            // Half of it reaches past the paper, so it is big enough for a
            // finger without covering the words: a hold on the last line
            // selects, whichever corner the grip is on.
            Item {
                id: grip
                objectName: "stuckResize-" + note.modelData.id
                readonly property real hang: 22
                x: note.gripLeft ? -hang : parent.width - width + hang
                y: parent.height - height + hang
                width: 44
                height: 44
                Accessible.role: Accessible.Grip
                Accessible.name: i18n("Resize")

                property real fromX: 0
                property real fromWidth: 0
                property real fromHeight: 0

                Canvas {
                    x: note.gripLeft ? grip.hang + 6 : parent.width - grip.hang - width - 6
                    y: parent.height - grip.hang - height - 6
                    width: 12
                    height: 12
                    // Drawn again when the corner changes sides.
                    readonly property bool fromLeft: note.gripLeft
                    onFromLeftChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.strokeStyle = "rgba(26, 26, 26, 0.45)";
                        ctx.lineWidth = 1.5;
                        ctx.lineCap = "round";
                        ctx.beginPath();
                        if (fromLeft) {
                            ctx.moveTo(1, 1);
                            ctx.lineTo(width - 1, height - 1);
                            ctx.moveTo(1, height / 2);
                            ctx.lineTo(width / 2, height - 1);
                        } else {
                            ctx.moveTo(width - 1, 1);
                            ctx.lineTo(1, height - 1);
                            ctx.moveTo(width - 1, height / 2);
                            ctx.lineTo(width / 2, height - 1);
                        }
                        ctx.stroke();
                    }
                }

                // Pressed here, a mouse resizes rather than selects.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    preventStealing: true
                    cursorShape: note.gripLeft ? Qt.SizeBDiagCursor : Qt.SizeFDiagCursor
                    property point from
                    onPressed: mouse => {
                        // Measured against the window, which stays put
                        // while the note grows under the hand.
                        from = mapToItem(root.contentItem, mouse.x, mouse.y);
                        grip.fromX = note.x;
                        grip.fromWidth = note.width;
                        grip.fromHeight = note.height;
                        note.startResize();
                    }
                    onPositionChanged: mouse => {
                        const at = mapToItem(root.contentItem, mouse.x, mouse.y);
                        note.resizeBy(grip.fromX, grip.fromWidth, grip.fromHeight, at.x - from.x, at.y - from.y);
                    }
                    onReleased: note.resized()
                    onCanceled: note.resized()
                }
            }

            Timer {
                id: copiedFor
                interval: 1500
                onTriggered: note.copied = false
            }
        }
    }

    // The notes folded: a dot in the top note's colour with the count in it
    // when there are several, as in the title bar, and the notes' own shadow,
    // so it reads over light and dark windows alike. A tap opens the notes.
    Item {
        id: dot

        readonly property var topNote: root.notes.length > 0 ? root.notes[0] : null
        readonly property color colour: topNote ? topNote.colourHex : "#F2D98A"
        // Dark figures on a light note, light on a dark one.
        readonly property bool light: 0.2126 * colour.r + 0.7152 * colour.g + 0.0722 * colour.b > 0.55

        objectName: "stuckDot"
        // A panel that shows folded notes as its island leaves none here.
        visible: root.folded && topNote !== null && !root.stuck.dotElsewhere
        // Dragged, the dot takes the notes with it: where it is let go, the
        // notes stand, in the same order, its corner on their top one's.
        readonly property point moved: dotDrag.active ? dotDrag.activeTranslation : Qt.point(0, 0)
        x: Math.max(0, Math.min(root.width - width, root.dotAt.x + moved.x))
        y: Math.max(0, Math.min(root.height - height, root.dotAt.y + moved.y))
        onXChanged: pressableLater.restart()
        onYChanged: pressableLater.restart()
        width: root.dotTarget
        height: root.dotTarget
        Accessible.role: Accessible.Button
        Accessible.name: i18np("Show the note", "Show the %1 notes", root.notes.length)
        onVisibleChanged: pressableLater.restart()

        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 2
            width: 18
            height: 18
            radius: 9
            color: "#33000000"
        }

        Rectangle {
            anchors.centerIn: parent
            width: 18
            height: 18
            radius: 9
            color: dot.colour
            border.width: 1
            border.color: Qt.rgba(0, 0, 0, 0.27)

            Text {
                anchors.centerIn: parent
                visible: root.notes.length > 1
                text: root.notes.length > 9 ? i18nc("more than nine notes", "9+") : root.notes.length
                color: dot.light ? "#1A1A1A" : "#FFFFFF"
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }

        TapHandler {
            onTapped: root.stuck.unfold()
        }

        DragHandler {
            id: dotDrag
            target: null
            // How far it went, kept for the moment it is let go.
            property point last: Qt.point(0, 0)
            onActiveTranslationChanged: {
                if (active) {
                    last = activeTranslation;
                }
            }
            onActiveChanged: {
                if (active) {
                    last = Qt.point(0, 0);
                    return;
                }
                const x = Math.max(0, Math.min(root.width - dot.width, root.dotAt.x + last.x));
                const y = Math.max(0, Math.min(root.height - dot.height, root.dotAt.y + last.y));
                root.moveNotesBy(x - root.dotAt.x, y - root.dotAt.y);
            }
        }
    }

    // Every note over the window moved by the same amount, each kept in it,
    // and each place kept as a note dragged by hand keeps its own.
    function moveNotesBy(dx, dy) {
        if (!root.stuck || root.width <= 0 || root.height <= 0 || (dx === 0 && dy === 0)) {
            return;
        }
        for (let i = 0; i < notesRepeater.count; ++i) {
            const item = notesRepeater.itemAt(i);
            if (!item) {
                continue;
            }
            const x = Math.max(0, Math.min(item.freeX, item.x + dx));
            const y = Math.max(0, Math.min(item.freeY, item.y + dy));
            item.liveX = x;
            item.liveY = y;
            root.stuck.place(item.modelData.id, x / root.width, y / root.height);
        }
    }
}
