import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

// Verbrauch im Kopfbereich: Kennzahlen, Verlauf über 24 h, Modellanteile, Tipps.
// Wichtig: Theme-Farben nie in ein Repeater-Model schreiben (Absturz in Kirigami).
ColumnLayout {
    id: panel

    property var usage: null
    property var quota: null
    property bool showTips: true
    property bool allTips: false

    readonly property var five: usage ? usage.fiveHours : ({})
    readonly property var tips: usage ? usage.tips : []

    function num(n) {
        n = n || 0
        if (n >= 1e6) return (n / 1e6).toLocaleString(Qt.locale(), "f", 1) + " M"
        if (n >= 1e3) return Math.round(n / 1e3) + " k"
        return String(Math.round(n))
    }

    spacing: Kirigami.Units.smallSpacing

    component Tile: ColumnLayout {
        property string value
        property string label
        property string hint
        spacing: 0
        PlasmaComponents.Label {
            text: parent.value
            font.bold: true
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
        }
        PlasmaComponents.Label {
            text: parent.label
            font: Kirigami.Theme.smallFont
            opacity: 0.7
        }
        HoverHandler { id: tileHover }
        PlasmaComponents.ToolTip.visible: tileHover.hovered && hint !== ""
        PlasmaComponents.ToolTip.text: hint
    }

    function remaining(ts) {
        const s = Math.max(0, ts - Date.now() / 1000)
        const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60)
        return d > 0 ? d + " d " + h + " h" : h > 0 ? h + " h " + m + " min" : m + " min"
    }

    // Eine Zeile je Anbieter: Name, Balken für 5-h-Fenster und Woche
    component QuotaRow: RowLayout {
        id: row
        property string title
        property var info: null        // {primary, secondary, plan, asOf} oder null
        property string missing: ""
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents.Label {
            text: row.title
            font.bold: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 3.2
        }
        PlasmaComponents.Label {
            visible: !row.info
            Layout.fillWidth: true
            text: row.missing
            font: Kirigami.Theme.smallFont
            opacity: 0.6
            elide: Text.ElideRight
        }
        QuotaBar { visible: !!row.info && !!row.info.primary; Layout.fillWidth: true; caption: "5 h"; win: row.info ? row.info.primary : null }
        QuotaBar { visible: !!row.info && !!row.info.secondary; Layout.fillWidth: true; caption: "Woche"; win: row.info ? row.info.secondary : null }
    }

    component QuotaBar: ColumnLayout {
        id: qb
        property string caption
        property var win: null
        readonly property real used: win ? Math.min(100, win.used) : 0
        spacing: 1
        RowLayout {
            Layout.fillWidth: true
            PlasmaComponents.Label { text: qb.caption + " · " + Math.round(qb.used) + " %"; font: Kirigami.Theme.smallFont }
            Item { Layout.fillWidth: true }
            PlasmaComponents.Label {
                text: qb.win && qb.win.resetsAt ? "↻ " + panel.remaining(qb.win.resetsAt) : ""
                font: Kirigami.Theme.smallFont
                opacity: 0.6
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.round(Kirigami.Units.gridUnit * 0.4)
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Kirigami.Theme.textColor
                opacity: 0.15
            }
            Rectangle {
                width: parent.width * qb.used / 100
                height: parent.height
                radius: height / 2
                color: qb.used >= 90 ? Kirigami.Theme.negativeTextColor
                     : qb.used >= 70 ? Kirigami.Theme.neutralTextColor
                     : Kirigami.Theme.positiveTextColor
            }
        }
        HoverHandler { id: qbHover }
        PlasmaComponents.ToolTip.visible: qbHover.hovered && !!qb.win
        PlasmaComponents.ToolTip.text: qb.win ? Math.round(qb.win.used) + " % verbraucht, Zurücksetzung in "
                                                + panel.remaining(qb.win.resetsAt) : ""
    }

    QuotaRow {
        Layout.fillWidth: true
        visible: !!panel.quota
        title: "Claude"
        info: panel.quota ? panel.quota.claude : null
        missing: "Kontingent unbekannt – Statusline-Helper einrichten (siehe README)"
    }
    QuotaRow {
        Layout.fillWidth: true
        visible: !!panel.quota
        title: "Codex"
        info: panel.quota ? panel.quota.codex : null
        missing: "keine Codex-Daten gefunden"
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        Tile {
            value: panel.num(panel.five.weighted)
            label: "Verbrauch 5 h"
            hint: "Gewichtete Tokens (Schätzung): Eingabe 1×, Cache schreiben 1,25–2×,\nCache lesen 0,1×, Ausgabe 5×. Nicht dein Plan-Limit."
        }
        Tile {
            value: panel.num(panel.usage ? panel.usage.day.weighted : 0)
            label: "24 h"
            hint: "Gewichtete Tokens der letzten 24 Stunden"
        }
        Tile {
            value: panel.num(panel.five.output)
            label: "Ausgabe 5 h"
            hint: panel.num(panel.five.cacheRead) + " aus dem Cache gelesen, "
                  + panel.num(panel.five.cacheWrite) + " in den Cache geschrieben"
        }
        Tile {
            value: Math.round((panel.five.cacheHit || 0) * 100) + " %"
            label: "Cache-Treffer"
            hint: "Anteil der Eingabe, der günstig aus dem Cache kam (letzte 5 h)"
        }
        Sparkline {
            Layout.fillWidth: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 1.8
            values: panel.usage ? panel.usage.hours : []
            HoverHandler { id: sparkHover }
            PlasmaComponents.ToolTip.visible: sparkHover.hovered
            PlasmaComponents.ToolTip.text: "Verbrauch je Stunde, letzte 24 h"
        }
    }

    PlasmaComponents.Label {
        Layout.fillWidth: true
        visible: text !== ""
        text: panel.usage && panel.usage.models.length
              ? panel.usage.models.map(m => m.model + " " + Math.round(m.share * 100) + " %").join(" · ")
                + (panel.usage.subagentShare > 0.005
                   ? "  —  davon Subagenten " + Math.round(panel.usage.subagentShare * 100) + " %" : "")
              : ""
        font: Kirigami.Theme.smallFont
        opacity: 0.7
        elide: Text.ElideRight
    }

    // ---------- Tipps ----------
    Repeater {
        model: panel.showTips ? (panel.allTips ? panel.tips.length : Math.min(1, panel.tips.length)) : 0
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing
            Kirigami.Icon {
                source: "help-hint"
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                Layout.preferredWidth: 1   // Umbruch statt Verbreitern des Popups
                text: panel.tips[index] || ""
                wrapMode: Text.Wrap
                font: Kirigami.Theme.smallFont
            }
        }
    }
    PlasmaComponents.Label {
        visible: panel.showTips && panel.tips.length > 1
        text: panel.allTips ? "weniger anzeigen" : "+ " + (panel.tips.length - 1) + " weitere Tipps"
        font: Kirigami.Theme.smallFont
        color: Kirigami.Theme.linkColor
        TapHandler { onTapped: panel.allTips = !panel.allTips }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
    PlasmaComponents.Label {
        visible: panel.showTips && !!panel.usage && panel.tips.length === 0
        text: "✓ Keine Auffälligkeiten beim Verbrauch"
        font: Kirigami.Theme.smallFont
        opacity: 0.7
    }
}
