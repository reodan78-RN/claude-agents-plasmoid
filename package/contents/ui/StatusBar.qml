import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

// Gestapelter Balken über alle Sessions: arbeitet / wartet / untätig, dazu Jobzähler
ColumnLayout {
    id: bar
    property int busy: 0
    property int waiting: 0
    property int idle: 0
    property int jobs: 0
    readonly property int total: busy + waiting + idle

    spacing: Kirigami.Units.smallSpacing

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.gridUnit * 0.6
        radius: height / 2
        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.12)
        clip: true

        Row {
            anchors.fill: parent
            Rectangle {
                width: bar.total ? parent.width * bar.busy / bar.total : 0
                height: parent.height
                color: Kirigami.Theme.positiveTextColor
                Behavior on width { NumberAnimation { duration: 300 } }
            }
            Rectangle {
                width: bar.total ? parent.width * bar.waiting / bar.total : 0
                height: parent.height
                color: Kirigami.Theme.neutralTextColor
                Behavior on width { NumberAnimation { duration: 300 } }
            }
            Rectangle {
                width: bar.total ? parent.width * bar.idle / bar.total : 0
                height: parent.height
                color: Kirigami.Theme.disabledTextColor
                Behavior on width { NumberAnimation { duration: 300 } }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing
        Repeater {
            model: [
                { n: bar.busy, label: "arbeiten", c: Kirigami.Theme.positiveTextColor },
                { n: bar.waiting, label: "warten", c: Kirigami.Theme.neutralTextColor },
                { n: bar.idle, label: "untätig", c: Kirigami.Theme.disabledTextColor }
            ]
            delegate: RowLayout {
                spacing: 4
                Rectangle { width: 8; height: 8; radius: 4; color: modelData.c }
                PlasmaComponents.Label {
                    text: modelData.n + " " + modelData.label
                    font: Kirigami.Theme.smallFont
                }
            }
        }
        Item { Layout.fillWidth: true }
        RowLayout {
            spacing: 4
            Kirigami.Icon {
                source: "system-run"
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
            }
            PlasmaComponents.Label {
                text: bar.jobs + " Hintergrundjobs"
                font: Kirigami.Theme.smallFont
            }
        }
    }
}
