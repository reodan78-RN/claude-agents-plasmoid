import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

PlasmaComponents.ItemDelegate {
    id: del

    property var session
    property real now
    property color statusColor
    property string statusText
    property var agoFn
    property bool showDetails: session.status === "busy"

    readonly property var plan: session.plan || []
    readonly property int planDone: plan.filter(p => p.status === "completed").length
    readonly property var planCurrent: plan.find(p => p.status === "in_progress")

    onClicked: showDetails = !showDetails

    contentItem: RowLayout {
        spacing: Kirigami.Units.largeSpacing

        // Statuspunkt
        Rectangle {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Kirigami.Units.smallSpacing
            width: Kirigami.Units.gridUnit * 0.7
            height: width
            radius: width / 2
            color: del.statusColor

            SequentialAnimation on scale {
                running: del.session.status === "busy"
                loops: Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { to: 1.35; duration: 700; easing.type: Easing.InOutQuad }
                NumberAnimation { to: 1.0; duration: 700; easing.type: Easing.InOutQuad }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: del.session.name
                    font.bold: true
                    elide: Text.ElideRight
                }
                Sparkline {
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 1.2
                    values: del.session.spark || []
                    barColor: del.statusColor
                    PlasmaComponents.ToolTip { text: "Werkzeugaufrufe pro Minute, letzte 30 min" }
                }
                PlasmaComponents.Label {
                    text: del.statusText
                    color: del.statusColor
                    font: Kirigami.Theme.smallFont
                }
            }

            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: del.session.activity
                      ? del.session.activity + "  ·  " + del.agoFn(del.session.activityTs)
                      : "—"
                elide: Text.ElideRight
                opacity: 0.85
            }

            // Plan-Fortschritt
            RowLayout {
                Layout.fillWidth: true
                visible: del.plan.length > 0
                Row {
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                    spacing: 2
                    Repeater {
                        model: del.plan
                        delegate: Rectangle {
                            width: (Kirigami.Units.gridUnit * 6 - 2 * (del.plan.length - 1)) / del.plan.length
                            height: Kirigami.Units.gridUnit * 0.4
                            radius: 2
                            color: modelData.status === "completed" ? Kirigami.Theme.positiveTextColor
                                 : modelData.status === "in_progress" ? Kirigami.Theme.highlightColor
                                 : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.2)
                            SequentialAnimation on opacity {
                                running: modelData.status === "in_progress" && del.session.status === "busy"
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.4; duration: 700 }
                                NumberAnimation { to: 1.0; duration: 700 }
                            }
                        }
                    }
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: del.planDone + "/" + del.plan.length
                          + (del.planCurrent ? " · " + del.planCurrent.content : "")
                    font: Kirigami.Theme.smallFont
                    elide: Text.ElideRight
                    opacity: 0.8
                }
            }

            // Hintergrundjobs
            Repeater {
                model: (del.session.jobs || []).filter(j => j.status === "running" || del.showDetails)
                delegate: JobChip {
                    Layout.fillWidth: true
                    job: modelData
                    now: del.now
                    agoFn: del.agoFn
                }
            }

            // Subagenten
            Repeater {
                model: del.session.subagents || []
                delegate: RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Kirigami.Icon {
                        source: "view-process-tree"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                        Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: modelData.description
                              + (modelData.activity ? " — " + modelData.activity : "")
                        font: Kirigami.Theme.smallFont
                        elide: Text.ElideRight
                    }
                }
            }

            // Details (aufklappbar)
            ColumnLayout {
                Layout.fillWidth: true
                visible: del.showDetails
                spacing: 1

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    visible: !!del.session.prompt
                    text: "Auftrag: " + del.session.prompt
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    font: Kirigami.Theme.smallFont
                    opacity: 0.75
                }
                Repeater {
                    model: del.plan
                    delegate: PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: (modelData.status === "completed" ? "✓ "
                               : modelData.status === "in_progress" ? "▶ " : "○ ")
                              + modelData.content
                        font: Kirigami.Theme.smallFont
                        opacity: modelData.status === "pending" ? 0.55 : 0.9
                        elide: Text.ElideRight
                    }
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: del.session.cwd
                          + (del.session.model ? "  ·  " + del.session.model.replace("claude-", "") : "")
                          + "  ·  PID " + del.session.pid
                          + "  ·  gestartet " + del.agoFn(del.session.startedAt)
                    font: Kirigami.Theme.smallFont
                    elide: Text.ElideMiddle
                    opacity: 0.6
                }
            }
        }
    }
}
