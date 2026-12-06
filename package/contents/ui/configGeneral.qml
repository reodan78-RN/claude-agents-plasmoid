import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_interval: intervalSpin.value
    property alias cfg_showIdle: idleCheck.checked

    Kirigami.FormLayout {
        QQC2.SpinBox {
            id: intervalSpin
            Kirigami.FormData.label: "Aktualisierung (Sekunden):"
            from: 1; to: 60
        }
        QQC2.CheckBox {
            id: idleCheck
            Kirigami.FormData.label: "Untätige Sessions:"
            text: "anzeigen"
        }
    }
}
