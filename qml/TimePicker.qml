// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Pick a time, on one line, the same with a mouse as with a finger: the day
// stepped with ‹ and ›, then the hour, the minutes in quarters and, where the
// desktop's clock reads in twelve hours, AM or PM, each a box rolled by the
// mouse wheel, by its small arrows, by a finger swiped up or down on it, or
// by typing; quick times under them for the usual ones. One button says what
// it will do and does it. A time already gone cannot be set.
ColumnLayout {
    id: picker

    property date chosen: new Date()
    // Where the desktop's short time reads in twelve hours.
    readonly property string timeFormat: Qt.locale().timeFormat(Locale.ShortFormat).replace(/[:.]ss/, "")
    readonly property bool twelve: /a/i.test(timeFormat.replace(/'[^']*'/g, ""))
    // How far ahead a day can be stepped: a year.
    readonly property int lastDay: 365
    readonly property int dayOffset: daysFromToday(chosen)
    readonly property bool later: chosen > new Date()
    // Set while the wheels are turned to the chosen time, not by a finger.
    property bool syncing: false

    signal picked(date time)
    signal backRequested()

    spacing: 10

    // Where the choosing starts: the next whole hour.
    function reset() {
        const start = new Date();
        start.setHours(start.getHours() + 1, 0, 0, 0);
        chosen = start;
        syncWheels();
    }

    function daysFromToday(day) {
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const that = new Date(day.getTime());
        that.setHours(0, 0, 0, 0);
        return Math.round((that - today) / 86400000);
    }

    // The day in words: Today or Tomorrow, then the date.
    function dayName(day) {
        const days = daysFromToday(day);
        if (days === 0) return i18n("Today");
        if (days === 1) return i18n("Tomorrow");
        return Qt.locale().toString(day, "dddd");
    }
    function dayDate(day) {
        return Qt.locale().toString(day, daysFromToday(day) < 2 ? "ddd d MMM" : "d MMM");
    }

    // What Set will do, in words.
    function buttonWords() {
        const time = Qt.locale().toString(chosen, timeFormat);
        if (!later) return i18n("Pick a later time");
        const days = daysFromToday(chosen);
        if (days === 0) return i18nc("a reminder's button: the time", "Remind today at %1", time);
        if (days === 1) return i18nc("a reminder's button: the time", "Remind tomorrow at %1", time);
        const day = days < 7 ? Qt.locale().toString(chosen, "dddd") : Qt.locale().toString(chosen, "ddd d MMMM");
        return i18nc("a reminder's button: the day, then the time", "Remind %1 at %2", day, time);
    }

    // A day earlier or later, never before today.
    function stepDay(by) {
        const offset = Math.max(0, Math.min(lastDay, dayOffset + by));
        const next = new Date();
        next.setHours(0, 0, 0, 0);
        next.setDate(next.getDate() + offset);
        next.setHours(chosen.getHours(), chosen.getMinutes(), 0, 0);
        chosen = next;
    }

    // A quick time on the chosen day.
    function chooseHour(hour) {
        const next = new Date(chosen.getTime());
        next.setHours(hour, 0, 0, 0);
        chosen = next;
        syncWheels();
    }

    // The time the wheels stand on, on the chosen day.
    function readWheels() {
        if (syncing) return;
        const hour = twelve ? (hours.currentIndex + 1) % 12 + 12 * halfDay.currentIndex : hours.currentIndex;
        const next = new Date(chosen.getTime());
        next.setHours(hour, 15 * minutes.currentIndex, 0, 0);
        chosen = next;
    }

    function syncWheels() {
        syncing = true;
        const hour = chosen.getHours();
        hours.currentIndex = twelve ? (hour % 12 === 0 ? 11 : hour % 12 - 1) : hour;
        minutes.currentIndex = Math.floor(chosen.getMinutes() / 15) % 4;
        halfDay.currentIndex = hour >= 12 ? 1 : 0;
        syncing = false;
    }

    Component.onCompleted: syncWheels()

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        QQC2.AbstractButton {
            objectName: "pickBack"
            implicitWidth: 44
            implicitHeight: 44
            focusPolicy: Qt.NoFocus
            Accessible.name: i18n("Back to the quick times")
            onClicked: picker.backRequested()
            background: Rectangle {
                radius: height / 2
                color: Qt.alpha(Kirigami.Theme.textColor, parent.down ? 0.16 : parent.hovered ? 0.12 : 0)
            }
            contentItem: Item {
                QQC2.Label {
                    anchors.centerIn: parent
                    text: "‹" // not translated: an arrow
                    font.pixelSize: 24
                }
            }
        }
        QQC2.Label {
            Layout.fillWidth: true
            text: i18n("Pick a time")
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
    }


    // The day, a step at a time.
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 40
        radius: 20
        color: Qt.alpha(Kirigami.Theme.textColor, 0.07)
        RowLayout {
            anchors.fill: parent
            spacing: 0
            Step {
                objectName: "pickDayBack"
                glyph: "‹" // not translated: an arrow
                enabled: picker.dayOffset > 0
                Accessible.name: i18n("A day earlier")
                onClicked: picker.stepDay(-1)
            }
            Item {
                Layout.fillWidth: true
                implicitHeight: 40
                Row {
                    objectName: "pickDay"
                    anchors.centerIn: parent
                    spacing: 6
                    QQC2.Label {
                        text: picker.dayName(picker.chosen)
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    QQC2.Label {
                        text: "· " + picker.dayDate(picker.chosen) // not translated: a separator
                        font.pixelSize: 15
                        opacity: 0.6
                    }
                }
            }
            Step {
                objectName: "pickDayNext"
                glyph: "›" // not translated: an arrow
                enabled: picker.dayOffset < picker.lastDay
                Accessible.name: i18n("A day later")
                onClicked: picker.stepDay(1)
            }
        }
    }

    // A round step button, 40 high, for the day's arrows.
    component Step: QQC2.AbstractButton {
        id: step
        property string glyph
        implicitWidth: 40
        implicitHeight: 40
        focusPolicy: Qt.NoFocus
        background: Rectangle {
            radius: 20
            color: Qt.alpha(Kirigami.Theme.textColor, step.down ? 0.16 : step.hovered ? 0.1 : 0)
        }
        contentItem: QQC2.Label {
            text: step.glyph
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 22
            opacity: step.enabled ? 1 : 0.3
        }
    }

    // One part of the time in a box. The mouse wheel rolls it; under the
    // pointer, or once tapped, small arrows above and below step it; a finger
    // swiped up or down rolls it a step every 24 pixels; the up and down keys
    // step it; typed digits or letters choose the first entry they begin.
    component Segment: Rectangle {
        id: segment
        property var model: []
        property int currentIndex: 0
        property bool wrap: true
        property string typed: ""
        readonly property bool showArrows: pointer.hovered || activeFocus
        implicitWidth: 60
        implicitHeight: 52
        radius: 12
        color: Qt.alpha(Kirigami.Theme.textColor, showArrows ? 0.14 : 0.07)
        activeFocusOnTab: true
        Accessible.role: Accessible.SpinBox
        Accessible.description: model.length > 0 ? model[currentIndex] : ""

        function stepBy(by) {
            const count = model.length;
            if (count === 0) return;
            let next = currentIndex + by;
            next = wrap ? (next % count + count) % count : Math.max(0, Math.min(count - 1, next));
            currentIndex = next;
        }

        HoverHandler {
            id: pointer
        }
        WheelHandler {
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property real gathered: 0
            onWheel: event => {
                gathered += event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y * 4;
                while (gathered >= 120) { segment.stepBy(-1); gathered -= 120; }
                while (gathered <= -120) { segment.stepBy(1); gathered += 120; }
            }
        }
        DragHandler {
            target: null
            xAxis.enabled: false
            acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus
            property int stepped: 0
            onActiveChanged: stepped = 0
            onTranslationChanged: {
                const steps = Math.trunc(-translation.y / 24);
                if (steps !== stepped) {
                    segment.stepBy(steps - stepped);
                    stepped = steps;
                }
            }
        }
        TapHandler {
            onTapped: segment.forceActiveFocus()
        }
        Timer {
            id: typedGoes
            interval: 1000
            onTriggered: segment.typed = ""
        }
        Keys.onUpPressed: stepBy(1)
        Keys.onDownPressed: stepBy(-1)
        Keys.onPressed: event => {
            if (event.text.length !== 1 || !/[0-9a-z]/i.test(event.text)) return;
            event.accepted = true;
            const want = (typed + event.text).toLowerCase();
            let at = -1;
            for (let i = 0; i < model.length && at < 0; ++i) {
                const entry = String(model[i]).toLowerCase();
                if (entry === want || entry.replace(/^0/, "") === want) at = i;
            }
            for (let i = 0; i < model.length && at < 0; ++i) {
                if (String(model[i]).toLowerCase().startsWith(want)) at = i;
            }
            if (at >= 0) {
                currentIndex = at;
                typed = want;
            } else {
                typed = "";
            }
            typedGoes.restart();
        }

        QQC2.Label {
            anchors.centerIn: parent
            text: segment.model.length > 0 ? segment.model[segment.currentIndex] : ""
            font.pixelSize: 26
            font.weight: Font.Bold
            font.features: ({ "tnum": 1 })
        }
        // Small arrows, each with a finger-sized place to tap.
        Repeater {
            model: [1, -1]
            delegate: QQC2.AbstractButton {
                id: arrow
                required property int modelData
                objectName: segment.objectName + (modelData > 0 ? "-up" : "-down")
                visible: segment.showArrows
                x: 0
                // Above and below the number, leaving its middle to a tap
                // that takes the keys for typing.
                y: modelData > 0 ? -12 : 34
                width: segment.width
                height: 30
                focusPolicy: Qt.NoFocus
                Accessible.name: modelData > 0 ? i18n("Up") : i18n("Down")
                onClicked: {
                    segment.stepBy(modelData);
                    segment.forceActiveFocus();
                }
                background: null
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: arrow.modelData > 0 ? 14 : 2
                        width: 14
                        height: 14
                        source: Qt.resolvedUrl(arrow.modelData > 0 ? "icons/lucide/chevron-up.svg" : "icons/lucide/chevron-down.svg")
                        color: Kirigami.Theme.textColor
                        isMask: true
                        opacity: arrow.down ? 1 : 0.8
                    }
                }
            }
        }
    }

    // The time, on one line.
    Row {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        spacing: 6
        Segment {
            id: hours
            objectName: "hours"
            onCurrentIndexChanged: picker.readWheels()
            Accessible.name: i18n("Hour")
            model: picker.twelve ? ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12"] // not translated: numbers
                                 : Array.from({length: 24}, (_, hour) => String(hour).padStart(2, "0"))
        }
        QQC2.Label {
            height: 52
            text: ":" // not translated: the clock's separator
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 26
            font.weight: Font.Bold
        }
        Segment {
            id: minutes
            objectName: "minutes"
            onCurrentIndexChanged: picker.readWheels()
            Accessible.name: i18n("Minutes")
            model: ["00", "15", "30", "45"] // not translated: numbers
        }
        Segment {
            id: halfDay
            objectName: "halfDay"
            implicitWidth: 68
            onCurrentIndexChanged: picker.readWheels()
            visible: picker.twelve
            Accessible.name: i18n("Morning or afternoon")
            model: [Qt.locale().amText, Qt.locale().pmText]
        }
    }

    // The usual times, on the chosen day.
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: [9, 12, 15, 18]
            delegate: QQC2.AbstractButton {
                id: quickTime
                required property int modelData
                objectName: "quick-" + modelData
                Layout.fillWidth: true
                implicitHeight: 44
                focusPolicy: Qt.NoFocus
                text: {
                    if (modelData === 12) return i18n("Noon");
                    const words = Qt.locale().toString(new Date(2000, 0, 1, modelData, 0), picker.timeFormat);
                    return picker.twelve ? words.replace(/[:.]00/, "") : words;
                }
                Accessible.name: text
                onClicked: picker.chooseHour(modelData)
                background: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width
                        height: 32
                        radius: 16
                        color: Qt.alpha(Kirigami.Theme.textColor, quickTime.down ? 0.16 : quickTime.hovered ? 0.11 : 0.07)
                    }
                }
                contentItem: QQC2.Label {
                    text: quickTime.text
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.pixelSize: 14
                }
            }
        }
    }

    QQC2.AbstractButton {
        objectName: "setTime"
        Layout.fillWidth: true
        implicitHeight: 44
        focusPolicy: Qt.NoFocus
        enabled: picker.later
        text: picker.buttonWords()
        Accessible.name: text
        onClicked: picker.picked(picker.chosen)
        background: Rectangle {
            radius: 22
            color: parent.enabled ? (parent.down ? "#DCDCE6" : "#F8F8FF") : Qt.alpha(Kirigami.Theme.textColor, 0.12)
        }
        contentItem: QQC2.Label {
            text: parent.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 15
            font.weight: Font.DemiBold
            color: parent.enabled ? "#171C28" : Qt.alpha(Kirigami.Theme.textColor, 0.6)
        }
    }
}
