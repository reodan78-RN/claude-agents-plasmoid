import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

// Eine Zeile pro Hintergrundjob: Status-Symbol, Titel, Laufzeit, letzte Ausgabe
Rectangle {
    id: chip
    property var job
    property real now
    property var agoFn

    readonly property color col: job.status === "running" ? Kirigami.Theme.highlightColor
        : job.status === "done" ? Kirigami.Theme.positiveTextColor
        : job.status === "failed" ? Kirigami.Theme.negativeTextColor
        : Kirigami.Theme.disabledTextColor
    function dur(s) {
        s = Math.max(0, Math.round(s))
        return s < 60 ? s + " s" : s < 3600 ? Math.floor(s / 60) + " min" : (s / 3600).toFixed(1) + " h"
    }

    implicitHeight: row.implicitHeight + Kirigami.Units.smallSpacing * 2
    radius: Kirigami.Units.cornerRadius
    color: Qt.rgba(col.r, col.g, col.b, 0.12)
    border.width: 1
    border.color: Qt.rgba(col.r, col.g, col.b, 0.45)

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        Item {
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            Kirigami.Icon {
                anchors.fill: parent
                source: chip.job.status === "running" ? (chip.job.kind === "monitor" ? "view-visible" : "system-run")
                      : chip.job.status === "done" ? "emblem-ok-symbolic"
                      : chip.job.status === "failed" ? "emblem-error" : "media-playback-stop"
                color: chip.col
                RotationAnimator on rotation {
                    running: chip.job.status === "running" && chip.job.kind !== "monitor"
                    from: 0; to: 360; duration: 3000; loops: Animation.Infinite
                }
                SequentialAnimation on opacity {
                    running: chip.job.status === "running" && chip.job.kind === "monitor"
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.3; duration: 800 }
                    NumberAnimation { to: 1.0; duration: 800 }
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: chip.job.title
                font: Kirigami.Theme.smallFont
                elide: Text.ElideRight
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                visible: !!chip.job.lastOutput && chip.job.status === "running"
                text: "› " + chip.job.lastOutput
                font: Kirigami.Theme.smallFont
                opacity: 0.6
                elide: Text.ElideRight
            }
        }
        PlasmaComponents.Label {
            text: chip.job.status === "running" ? chip.dur(chip.now - chip.job.start)
                                                : chip.dur((chip.job.end || chip.now) - chip.job.start)
            font: Kirigami.Theme.smallFont
            color: chip.col
        }
    }
}
