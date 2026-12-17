import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property string cfg_layoutMode
    property int cfg_detailLevel
    property string cfg_character
    property string cfg_palette
    property alias cfg_figureSize: sizeSlider.value
    property alias cfg_animate: animateCheck.checked
    property alias cfg_showDesk: deskCheck.checked
    property alias cfg_showStatusBar: barCheck.checked
    property alias cfg_showUsage: usageCheck.checked
    property alias cfg_showQuota: quotaCheck.checked
    property alias cfg_showTips: tipsCheck.checked
    property alias cfg_showIdle: idleCheck.checked
    property alias cfg_interval: intervalSpin.value

    // Auswahlfeld, das einen gespeicherten Wert (nicht den Index) hält
    component Choice: QQC2.ComboBox {
        property var current
        signal chosen(var value)
        textRole: "text"
        valueRole: "value"
        implicitContentWidthPolicy: QQC2.ComboBox.WidestText
        function sync() { currentIndex = indexOfValue(current) }
        onCurrentChanged: sync()
        Component.onCompleted: sync()
        onActivated: chosen(currentValue)
    }

    Kirigami.FormLayout {
        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: "Layout" }
        Choice {
            Kirigami.FormData.label: "Anordnung:"
            model: [
                { text: "Büro (Kacheln)", value: "office" },
                { text: "Liste", value: "list" },
                { text: "Mini (nur Figuren)", value: "mini" }
            ]
            current: page.cfg_layoutMode
            onChosen: value => page.cfg_layoutMode = value
        }
        Choice {
            Kirigami.FormData.label: "Detailtiefe:"
            model: [
                { text: "Minimal: Name und Status", value: 0 },
                { text: "Normal: dazu Tätigkeit, Plan, laufende Jobs", value: 1 },
                { text: "Ausführlich: alles", value: 2 }
            ]
            current: page.cfg_detailLevel
            onChosen: value => page.cfg_detailLevel = value
        }
        QQC2.CheckBox { id: barCheck; Kirigami.FormData.label: "Statusbalken:"; text: "im Kopf anzeigen" }
        QQC2.CheckBox { id: usageCheck; Kirigami.FormData.label: "Verbrauch:"; text: "im Kopf anzeigen" }
        QQC2.CheckBox { id: quotaCheck; Kirigami.FormData.label: "Kontingent:"; text: "Claude- und Codex-Limits anzeigen"; enabled: usageCheck.checked }
        QQC2.CheckBox { id: tipsCheck; Kirigami.FormData.label: "Spar-Tipps:"; text: "anzeigen"; enabled: usageCheck.checked }
        QQC2.CheckBox { id: idleCheck; Kirigami.FormData.label: "Untätige Sessions:"; text: "anzeigen" }

        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: "Design" }
        Choice {
            Kirigami.FormData.label: "Figur:"
            model: [
                { text: "Roboter", value: "robot" },
                { text: "Knubbel", value: "blob" },
                { text: "Katze", value: "cat" }
            ]
            current: page.cfg_character
            onChosen: value => page.cfg_character = value
        }
        Choice {
            Kirigami.FormData.label: "Farben:"
            model: [
                { text: "Nach Status (Theme)", value: "status" },
                { text: "Bunt (je Session)", value: "colorful" },
                { text: "Einfarbig grau", value: "mono" }
            ]
            current: page.cfg_palette
            onChosen: value => page.cfg_palette = value
        }
        RowLayout {
            Kirigami.FormData.label: "Figurengröße:"
            QQC2.Slider { id: sizeSlider; from: 48; to: 160; stepSize: 8 }
            QQC2.Label { text: sizeSlider.value + " px" }
        }
        QQC2.CheckBox { id: deskCheck; Kirigami.FormData.label: "Schreibtisch:"; text: "anzeigen" }
        QQC2.CheckBox { id: animateCheck; Kirigami.FormData.label: "Animationen:"; text: "Figuren bewegen" }

        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: "Daten" }
        QQC2.SpinBox {
            id: intervalSpin
            Kirigami.FormData.label: "Aktualisierung (Sekunden):"
            from: 1; to: 60
        }
    }
}
