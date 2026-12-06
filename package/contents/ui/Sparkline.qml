import QtQuick
import org.kde.kirigami as Kirigami

// Balkendiagramm: Werkzeugaufrufe pro Minute (älteste links, neueste rechts)
Item {
    id: spark
    property var values: []
    property color barColor: Kirigami.Theme.highlightColor
    readonly property real maxValue: Math.max(3, Math.max.apply(null, values.length ? values : [0]))

    implicitWidth: Kirigami.Units.gridUnit * 6
    implicitHeight: Kirigami.Units.gridUnit * 1.4

    Row {
        anchors.fill: parent
        spacing: 1
        Repeater {
            model: spark.values
            delegate: Item {
                width: (spark.width - (spark.values.length - 1)) / Math.max(1, spark.values.length)
                height: spark.height
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: modelData > 0 ? Math.max(2, parent.height * modelData / spark.maxValue) : 1
                    radius: 1
                    color: spark.barColor
                    opacity: modelData > 0 ? (0.45 + 0.55 * index / spark.values.length) : 0.2
                }
            }
        }
    }
}
