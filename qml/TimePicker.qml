// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Pick a time: a row of days to tap, today first, then wheels to flick for
// the hour, the minutes in quarters and, where the desktop's clock reads in
// twelve hours, AM or PM; one button says what it will do and does it. A time
// already gone cannot be set.
ColumnLayout {
    id: picker

    property date chosen: new Date()
    // Where the desktop's short time reads in twelve hours.
    readonly property string timeFormat: Qt.locale().timeFormat(Locale.ShortFormat).replace(/[:.]ss/, "")
    readonly property bool twelve: /a/i.test(timeFormat.replace(/'[^']*'/g, ""))
    // The days offered: today and the thirteen after it.
    readonly property var days: {
        const list = [];
        const day = new Date();
        day.setHours(0, 0, 0, 0);
        for (let i = 0; i < 14; ++i) {
            list.push(new Date(day.getTime()));
            day.setDate(day.getDate() + 1);
        }
        return list;
    }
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
        dayRow.positionViewAtBeginning();
    }

    function daysFromToday(day) {
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const that = new Date(day.getTime());
        that.setHours(0, 0, 0, 0);
        return Math.round((that - today) / 86400000);
    }

    function chipWords(day) {
        const days = daysFromToday(day);
        if (days === 0) return i18n("Today");
        if (days === 1) return i18n("Tomorrow");
        return Qt.locale().toString(day, "ddd d");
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

    function chooseDay(day) {
        const next = new Date(day.getTime());
        next.setHours(chosen.getHours(), chosen.getMinutes(), 0, 0);
        chosen = next;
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

    // The days, today first; a sideways swipe shows the rest of the
    // fortnight.
    ListView {
        id: dayRow
        objectName: "pickDays"
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        orientation: ListView.Horizontal
        spacing: 6
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: picker.days
        delegate: QQC2.AbstractButton {
            id: chip
            required property var modelData
            required property int index
            readonly property bool chosen: picker.daysFromToday(picker.chosen) === index
            objectName: "day-" + index
            height: 44
            implicitWidth: chipWords.implicitWidth + 28
            focusPolicy: Qt.NoFocus
            Accessible.role: Accessible.RadioButton
            Accessible.checked: chosen
            Accessible.name: chipWords.text
            onClicked: picker.chooseDay(modelData)
            background: Item {
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: 36
                    radius: 18
                    color: chip.chosen ? "#F8F8FF" : Qt.alpha(Kirigami.Theme.textColor, chip.down ? 0.16 : 0.07)
                }
            }
            contentItem: QQC2.Label {
                id: chipWords
                text: picker.chipWords(chip.modelData)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: 14
                font.weight: chip.chosen ? Font.DemiBold : Font.Normal
                color: chip.chosen ? "#171C28" : Kirigami.Theme.textColor
            }
        }
    }

    // A wheel's row: largest and clearest on the band, fainter away from it.
    component Wheel: QQC2.Tumbler {
        id: wheel
        implicitWidth: 70
        implicitHeight: 200
        visibleItemCount: 5
        focusPolicy: Qt.NoFocus
        background: null
        delegate: QQC2.Label {
            required property var modelData
            readonly property real away: Math.min(2, Math.abs(QQC2.Tumbler.displacement))
            text: modelData
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 26 - 5 * away
            font.weight: away < 0.5 ? Font.Bold : Font.Medium
            font.features: ({ "tnum": 1 })
            opacity: 1 - 0.41 * away
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 200

        // The band the chosen time stands on.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 40
            radius: 10
            color: Qt.alpha(Kirigami.Theme.textColor, 0.08)
        }
        Row {
            anchors.centerIn: parent
            Wheel {
                id: hours
                objectName: "hours"
                onCurrentIndexChanged: picker.readWheels()
                Accessible.name: i18n("Hour")
                model: picker.twelve ? ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12"] // not translated: numbers
                                     : Array.from({length: 24}, (_, hour) => String(hour).padStart(2, "0"))
            }
            QQC2.Label {
                width: 12
                height: 200
                text: ":" // not translated: the clock's separator
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: 26
                font.weight: Font.Bold
            }
            Wheel {
                id: minutes
                objectName: "minutes"
                onCurrentIndexChanged: picker.readWheels()
                Accessible.name: i18n("Minutes")
                model: ["00", "15", "30", "45"] // not translated: numbers
            }
            Wheel {
                id: halfDay
                objectName: "halfDay"
                onCurrentIndexChanged: picker.readWheels()
                visible: picker.twelve
                wrap: false
                Accessible.name: i18n("Morning or afternoon")
                model: [Qt.locale().amText, Qt.locale().pmText]
            }
        }
    }

    QQC2.AbstractButton {
        objectName: "setTime"
        Layout.fillWidth: true
        implicitHeight: 48
        focusPolicy: Qt.NoFocus
        enabled: picker.later
        text: picker.buttonWords()
        Accessible.name: text
        onClicked: picker.picked(picker.chosen)
        background: Rectangle {
            radius: 24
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
