import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property var sessions: []
    property real now: Date.now() / 1000
    property string error: ""
    readonly property int busyCount: sessions.filter(s => s.status === "busy").length
    readonly property int waitingCount: sessions.filter(s => s.status === "waiting").length
    readonly property int runningJobs: sessions.reduce((n, s) => n + (s.jobs || []).filter(j => j.status === "running").length, 0)
    readonly property var visibleSessions: Plasmoid.configuration.showIdle
        ? sessions : sessions.filter(s => s.status !== "idle")
    readonly property string scriptPath: Qt.resolvedUrl("../code/claude_status.py").toString().replace("file://", "")
    readonly property string command: "python3 '" + scriptPath + "'"

    Plasmoid.status: busyCount > 0 || waitingCount > 0 ? PlasmaCore.Types.ActiveStatus
                                                       : PlasmaCore.Types.PassiveStatus
    toolTipMainText: "Claude-Agenten"
    toolTipSubText: sessions.length === 0 ? "Keine aktiven Sessions"
        : busyCount + " arbeiten, " + waitingCount + " warten, "
          + (sessions.length - busyCount - waitingCount) + " untätig"
          + (runningJobs > 0 ? ", " + runningJobs + " Hintergrundjobs" : "")

    function statusColor(st) {
        if (st === "busy") return Kirigami.Theme.positiveTextColor
        if (st === "waiting") return Kirigami.Theme.neutralTextColor
        if (st === "idle") return Kirigami.Theme.disabledTextColor
        return Kirigami.Theme.negativeTextColor
    }
    function statusText(st) {
        return ({ busy: "arbeitet", waiting: "wartet auf Eingabe", idle: "untätig" })[st] || st
    }
    function ago(ts) {
        if (!ts) return ""
        const d = Math.max(0, Math.round(now - ts))
        if (d < 60) return "vor " + d + " s"
        if (d < 3600) return "vor " + Math.round(d / 60) + " min"
        if (d < 86400) return "vor " + Math.round(d / 3600) + " h"
        return "vor " + Math.round(d / 86400) + " d"
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source)
            if (data["exit code"] !== 0) {
                root.error = data["stderr"] || ("Exit-Code " + data["exit code"])
                return
            }
            try {
                const res = JSON.parse(data["stdout"])
                root.sessions = res.sessions
                root.now = res.now
                root.error = ""
            } catch (e) {
                root.error = "Ungültige Ausgabe: " + e
            }
        }
        function run() { connectSource(root.command) }
    }

    Timer {
        interval: Math.max(1, Plasmoid.configuration.interval) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: executable.run()
    }

    compactRepresentation: MouseArea {
        id: compact
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded

        Kirigami.Icon {
            id: icon
            anchors.fill: parent
            source: "code-context"
            active: compact.containsMouse
            opacity: root.busyCount > 0 ? 1 : 0.6
        }

        Rectangle {
            visible: root.busyCount + root.waitingCount > 0
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Math.max(height, badgeLabel.implicitWidth + 4)
            height: Math.max(Kirigami.Units.iconSizes.small * 0.8, parent.height * 0.45)
            radius: height / 2
            color: root.waitingCount > 0 ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.positiveTextColor

            SequentialAnimation on opacity {
                running: root.busyCount > 0
                loops: Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { to: 0.45; duration: 900; easing.type: Easing.InOutQuad }
                NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutQuad }
            }

            PlasmaComponents.Label {
                id: badgeLabel
                anchors.centerIn: parent
                text: root.busyCount + root.waitingCount
                color: "white"
                font.bold: true
                font.pixelSize: parent.height * 0.75
            }
        }
    }

    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 22
        Layout.preferredWidth: Kirigami.Units.gridUnit * 28
        Layout.minimumHeight: Kirigami.Units.gridUnit * 12
        Layout.preferredHeight: Kirigami.Units.gridUnit * 30

        header: PlasmaExtras.PlasmoidHeading {
            ColumnLayout {
                anchors.fill: parent
                spacing: Kirigami.Units.smallSpacing
                RowLayout {
                    Layout.fillWidth: true
                    Kirigami.Heading {
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.smallSpacing
                        level: 1
                        text: "Claude-Agenten"
                    }
                    PlasmaComponents.ToolButton {
                        icon.name: "view-refresh"
                        onClicked: executable.run()
                        PlasmaComponents.ToolTip { text: "Aktualisieren" }
                    }
                }
                StatusBar {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.smallSpacing
                    Layout.rightMargin: Kirigami.Units.smallSpacing
                    busy: root.busyCount
                    waiting: root.waitingCount
                    idle: root.sessions.length - root.busyCount - root.waitingCount
                    jobs: root.runningJobs
                }
            }
        }

        PlasmaComponents.ScrollView {
            anchors.fill: parent

            ListView {
                id: list
                model: root.visibleSessions
                spacing: Kirigami.Units.smallSpacing
                clip: true

                PlasmaExtras.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 4
                    visible: list.count === 0
                    iconName: root.error ? "dialog-error" : "checkmark"
                    text: root.error ? "Fehler beim Abrufen" : "Keine aktiven Claude-Sessions"
                    explanation: root.error
                }

                delegate: SessionDelegate {
                    width: list.width
                    session: modelData
                    now: root.now
                    statusColor: root.statusColor(modelData.status)
                    statusText: root.statusText(modelData.status)
                    agoFn: root.ago
                }
            }
        }
    }
}
