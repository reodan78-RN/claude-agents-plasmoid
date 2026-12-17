import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

// Eine Session als Agent: Figur plus Infos, je nach Layout und Detailtiefe.
// Die Karte bleibt über Aktualisierungen hinweg bestehen (nur "session" ändert sich),
// damit die Animationen nicht jedes Mal neu starten.
//
// Wichtig: Theme-Farben nie in ein Repeater-Model schreiben (Absturz in Kirigami).
Rectangle {
    id: card

    property var session: ({})
    property real now: 0
    property string layoutMode: "office"   // office | list | mini
    property int detailLevel: 1            // 0 minimal | 1 normal | 2 ausführlich
    property bool opened: false            // per Klick aufgeklappt
    property string character: "robot"
    property string palette: "status"      // status | colorful | mono
    property int figureSize: 80
    property bool animate: true
    property bool showDesk: true
    signal toggled()

    readonly property int level: opened ? 2 : detailLevel
    readonly property bool mini: layoutMode === "mini"
    readonly property bool office: layoutMode === "office"
    readonly property var plan: session.plan || []
    readonly property var jobs: session.jobs || []
    readonly property var subs: session.subagents || []
    readonly property int runningJobs: jobs.filter(j => j.status === "running").length
    readonly property var shownJobs: jobs.filter(j => j.status === "running" || level >= 2)
    readonly property int planDone: plan.filter(p => p.status === "completed").length
    readonly property var planCurrent: plan.find(p => p.status === "in_progress")

    readonly property color statusColor: session.status === "busy" ? Kirigami.Theme.positiveTextColor
        : session.status === "waiting" ? Kirigami.Theme.neutralTextColor
        : session.status === "idle" ? Kirigami.Theme.disabledTextColor
        : Kirigami.Theme.highlightColor
    readonly property string statusText: ({ busy: "arbeitet", waiting: "wartet auf dich", idle: "untätig" })[session.status]
        || session.status || ""
    readonly property color figureColor: {
        if (palette === "mono") return session.status === "busy" ? "#9aa5ad" : "#6e777e"
        if (palette === "colorful") {
            const id = session.sessionId || ""
            let h = 0
            for (let i = 0; i < id.length; i++) h = (h * 31 + id.charCodeAt(i)) % 360
            return Qt.hsla(h / 360, session.status === "idle" ? 0.25 : 0.65, 0.55, 1)
        }
        return statusColor
    }
    readonly property string pose: session.status === "waiting" ? "wait"
        : session.status === "idle" ? (runningJobs > 0 ? "watch" : "sleep")
        : (session.kind || "think")

    function dur(ts) {
        const d = Math.max(0, Math.round(now - ts))
        return d < 60 ? d + " s" : d < 3600 ? Math.round(d / 60) + " min"
             : d < 86400 ? Math.round(d / 3600) + " h" : Math.round(d / 86400) + " d"
    }
    function faint(a) {
        const c = Kirigami.Theme.textColor
        return Qt.rgba(c.r, c.g, c.b, a)
    }

    implicitHeight: content.implicitHeight + Kirigami.Units.smallSpacing * 2
    radius: Kirigami.Units.cornerRadius
    color: faint(hover.hovered ? 0.09 : 0.04)
    border.width: session.status === "waiting" ? 2 : 0
    border.color: Kirigami.Theme.neutralTextColor

    HoverHandler { id: hover }
    TapHandler { onTapped: card.toggled() }

    PlasmaComponents.ToolTip.visible: card.mini && !card.opened && hover.hovered
    PlasmaComponents.ToolTip.text: (session.name || "") + "\n" + statusText + "\n" + (session.activity || "")

    GridLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Kirigami.Units.smallSpacing
        // Büro und Mini: Figur oben. Liste: Figur links.
        columns: card.layoutMode === "list" ? 2 : 1
        columnSpacing: Kirigami.Units.largeSpacing
        rowSpacing: Kirigami.Units.smallSpacing

        // ---------- Figur samt Helfern (Subagenten) ----------
        ColumnLayout {
            Layout.alignment: Qt.AlignTop | Qt.AlignHCenter
            spacing: 0

            AgentFigure {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: card.figureSize
                Layout.preferredHeight: card.figureSize
                pose: card.pose
                character: card.character
                bodyColor: card.figureColor
                inkColor: Kirigami.Theme.textColor
                animate: card.animate
                showDesk: card.showDesk
            }
            Row {
                Layout.alignment: Qt.AlignHCenter
                visible: card.subs.length > 0
                spacing: 2
                Repeater {
                    model: Math.min(card.subs.length, 4)
                    AgentFigure {
                        readonly property var sub: card.subs[index] || ({})
                        width: card.figureSize * 0.42
                        height: width
                        pose: sub.kind || "think"
                        character: card.character
                        bodyColor: Qt.lighter(card.figureColor, 1.25)
                        inkColor: Kirigami.Theme.textColor
                        animate: card.animate
                        showDesk: false
                    }
                }
            }
        }

        // ---------- Infos ----------
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: 2

            PlasmaComponents.Label {
                Layout.fillWidth: true
                horizontalAlignment: card.layoutMode === "list" ? Text.AlignLeft : Text.AlignHCenter
                text: card.session.name || ""
                font.bold: !card.mini
                font.pointSize: card.mini ? Kirigami.Theme.smallFont.pointSize : Kirigami.Theme.defaultFont.pointSize
                elide: Text.ElideRight
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                visible: !card.mini || card.opened
                horizontalAlignment: card.layoutMode === "list" ? Text.AlignLeft : Text.AlignHCenter
                text: card.statusText
                      + (card.runningJobs > 0 ? " · " + card.runningJobs + (card.runningJobs === 1 ? " Job" : " Jobs") : "")
                      + (card.subs.length > 0 ? " · " + card.subs.length + (card.subs.length === 1 ? " Helfer" : " Helfer") : "")
                color: card.statusColor
                font: Kirigami.Theme.smallFont
                elide: Text.ElideRight
            }

            // ----- ab "normal" -----
            PlasmaComponents.Label {
                Layout.fillWidth: true
                visible: card.level >= 1 && (!card.mini || card.opened)
                horizontalAlignment: card.layoutMode === "list" ? Text.AlignLeft : Text.AlignHCenter
                text: card.session.activity
                      ? card.session.activity + " · vor " + card.dur(card.session.activityTs) : "—"
                wrapMode: card.office ? Text.Wrap : Text.NoWrap
                maximumLineCount: card.office ? 2 : 1
                elide: Text.ElideRight
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                visible: card.level >= 1 && card.session.context > 0 && (!card.mini || card.opened)
                horizontalAlignment: card.layoutMode === "list" ? Text.AlignLeft : Text.AlignHCenter
                text: "Kontext " + Math.round((card.session.context || 0) / 1000) + " k"
                font: Kirigami.Theme.smallFont
                color: card.session.context >= 150000 ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.textColor
                opacity: card.session.context >= 150000 ? 1 : 0.6
                elide: Text.ElideRight
            }
            RowLayout {
                Layout.fillWidth: true
                visible: card.level >= 1 && card.plan.length > 0 && (!card.mini || card.opened)
                spacing: Kirigami.Units.smallSpacing
                Row {
                    id: segments
                    Layout.fillWidth: true
                    spacing: 2
                    Repeater {
                        model: card.plan.length
                        Rectangle {
                            readonly property string state_: (card.plan[index] || {}).status || "pending"
                            width: Math.max(2, (segments.width - 2 * (card.plan.length - 1)) / card.plan.length)
                            height: Kirigami.Units.gridUnit * 0.35
                            radius: 2
                            color: state_ === "completed" ? Kirigami.Theme.positiveTextColor
                                 : state_ === "in_progress" ? Kirigami.Theme.highlightColor
                                 : card.faint(0.2)
                        }
                    }
                }
                PlasmaComponents.Label {
                    text: card.planDone + "/" + card.plan.length
                    font: Kirigami.Theme.smallFont
                    opacity: 0.8
                }
            }
            Repeater {
                model: card.level >= 1 && (!card.mini || card.opened) ? card.shownJobs.length : 0
                JobChip {
                    Layout.fillWidth: true
                    job: card.shownJobs[index] || ({ status: "done", title: "", start: 0 })
                    now: card.now
                }
            }

            // ----- nur "ausführlich" -----
            ColumnLayout {
                Layout.fillWidth: true
                visible: card.level >= 2
                spacing: 1

                Sparkline {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 1.2
                    values: card.session.spark || []
                    barColor: card.statusColor
                }
                Repeater {
                    model: card.level >= 2 ? card.subs.length : 0
                    PlasmaComponents.Label {
                        readonly property var sub: card.subs[index] || ({})
                        Layout.fillWidth: true
                        text: "↳ " + (sub.description || "") + (sub.activity ? " — " + sub.activity : "")
                        font: Kirigami.Theme.smallFont
                        elide: Text.ElideRight
                    }
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    visible: !!card.session.prompt
                    text: "Auftrag: " + (card.session.prompt || "")
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    font: Kirigami.Theme.smallFont
                    opacity: 0.75
                }
                Repeater {
                    model: card.level >= 2 ? card.plan.length : 0
                    PlasmaComponents.Label {
                        readonly property var step: card.plan[index] || ({})
                        Layout.fillWidth: true
                        text: (step.status === "completed" ? "✓ " : step.status === "in_progress" ? "▶ " : "○ ")
                              + (step.content || "")
                        font: Kirigami.Theme.smallFont
                        opacity: step.status === "pending" ? 0.55 : 0.9
                        elide: Text.ElideRight
                    }
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: (card.session.cwd || "")
                          + (card.session.model ? " · " + card.session.model.replace("claude-", "") : "")
                          + (card.session.agent === "codex" ? " · Codex" : " · PID " + (card.session.pid || "?"))
                          + " · seit " + card.dur(card.session.startedAt)
                    font: Kirigami.Theme.smallFont
                    wrapMode: Text.Wrap
                    opacity: 0.6
                }
            }
        }
    }
}
