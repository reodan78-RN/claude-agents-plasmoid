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
    property var usage: null
    property var quota: null
    property var byId: ({})          // sessionId -> Session
    property var visibleIds: []      // nur neu gesetzt, wenn sich Menge/Reihenfolge ändert
    property var openedIds: ({})     // per Klick aufgeklappte Karten
    readonly property int busyCount: sessions.filter(s => s.status === "busy").length
    readonly property int waitingCount: sessions.filter(s => s.status === "waiting").length
    readonly property int runningJobs: sessions.reduce((n, s) => n + (s.jobs || []).filter(j => j.status === "running").length, 0)
    readonly property bool showIdle: Plasmoid.configuration.showIdle
    onShowIdleChanged: refreshModel()

    function refreshModel() {
        const map = {}
        sessions.forEach(s => map[s.sessionId] = s)
        byId = map
        const ids = sessions.filter(s => showIdle || s.status !== "idle").map(s => s.sessionId)
        if (ids.join() !== visibleIds.join()) visibleIds = ids
    }
    function toggle(id) {
        const o = Object.assign({}, openedIds)
        o[id] = !o[id]
        openedIds = o
    }
    readonly property string scriptPath: Qt.resolvedUrl("../code/claude_status.py").toString().replace("file://", "")
    readonly property string command: "python3 '" + scriptPath + "'"

    Plasmoid.status: busyCount > 0 || waitingCount > 0 ? PlasmaCore.Types.ActiveStatus
                                                       : PlasmaCore.Types.PassiveStatus
    toolTipMainText: "Claude-Agenten"
    toolTipSubText: sessions.length === 0 ? "Keine aktiven Sessions"
        : busyCount + " arbeiten, " + waitingCount + " warten, "
          + (sessions.length - busyCount - waitingCount) + " untätig"
          + (runningJobs > 0 ? ", " + runningJobs + " Hintergrundjobs" : "")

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
                root.refreshModel()
                root.usage = res.usage || null
                root.quota = res.quota || null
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
        Layout.preferredHeight: Kirigami.Units.gridUnit * 34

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
                    visible: Plasmoid.configuration.showStatusBar
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.smallSpacing
                    Layout.rightMargin: Kirigami.Units.smallSpacing
                    busy: root.busyCount
                    waiting: root.waitingCount
                    idle: root.sessions.length - root.busyCount - root.waitingCount
                    jobs: root.runningJobs
                }
                Kirigami.Separator {
                    Layout.fillWidth: true
                    visible: usagePanel.visible
                }
                UsagePanel {
                    id: usagePanel
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.smallSpacing
                    Layout.rightMargin: Kirigami.Units.smallSpacing
                    visible: Plasmoid.configuration.showUsage
                    usage: root.usage
                    quota: Plasmoid.configuration.showQuota ? root.quota : null
                    showTips: Plasmoid.configuration.showTips
                }
            }
        }

        PlasmaComponents.ScrollView {
            id: scroll
            anchors.fill: parent
            contentWidth: availableWidth
            PlasmaComponents.ScrollBar.horizontal.policy: PlasmaComponents.ScrollBar.AlwaysOff

            Flow {
                id: floor
                width: scroll.availableWidth
                spacing: Kirigami.Units.smallSpacing
                padding: Kirigami.Units.smallSpacing

                readonly property string mode: Plasmoid.configuration.layoutMode
                readonly property real inner: width - 2 * padding
                // Mindestbreite je Karte, daraus ergibt sich die Spaltenzahl
                readonly property real minCard: mode === "list" ? inner
                    : mode === "mini" ? Plasmoid.configuration.figureSize + Kirigami.Units.gridUnit
                    : Math.max(Plasmoid.configuration.figureSize + Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 11)
                readonly property int columns: Math.max(1, Math.floor((inner + spacing) / (minCard + spacing)))
                readonly property real cardWidth: Math.floor((inner - (columns - 1) * spacing) / columns)

                Repeater {
                    model: root.visibleIds
                    AgentCard {
                        // aufgeklappte Mini-Karten nutzen die ganze Breite
                        width: floor.mode === "mini" && opened ? floor.inner : floor.cardWidth
                        session: root.byId[modelData] || ({})
                        now: root.now
                        layoutMode: floor.mode
                        detailLevel: Plasmoid.configuration.detailLevel
                        opened: !!root.openedIds[modelData]
                        character: Plasmoid.configuration.character
                        palette: Plasmoid.configuration.palette
                        figureSize: Plasmoid.configuration.figureSize
                        animate: Plasmoid.configuration.animate && (root.expanded || Plasmoid.formFactor === PlasmaCore.Types.Planar)
                        showDesk: Plasmoid.configuration.showDesk
                        onToggled: root.toggle(modelData)
                    }
                }
            }
        }

        PlasmaExtras.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 4
            visible: root.visibleIds.length === 0
            iconName: root.error ? "dialog-error" : "checkmark"
            text: root.error ? "Fehler beim Abrufen" : "Keine aktiven Claude-Sessions"
            explanation: root.error
        }
    }
}
