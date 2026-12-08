import QtQuick

// Kleine Agentenfigur, die ihre Tätigkeit vorspielt.
// Gezeichnet auf einer 100x100-Fläche und auf die gewünschte Größe skaliert.
// Alle Bewegungen hängen an "phase" (0..1), also nur eine Animation pro Figur.
Item {
    id: fig

    // read, write, shell, search, web, plan, talk, think, delegate, tool, wait, sleep, watch
    property string pose: "think"
    property string character: "robot"   // robot | blob | cat
    property color bodyColor: "#3daee9"
    property color inkColor: "#232629"   // Requisiten vor dem Hintergrund (folgt dem Theme)
    readonly property color dark: "#232629"  // Linien auf hellen Flächen und Gesicht
    property color paperColor: "#fcfcfc"
    property bool animate: true
    property bool showDesk: true

    property real phase: 0.25
    readonly property real wave: Math.sin(phase * 2 * Math.PI)
    readonly property real fast: Math.sin(phase * 8 * Math.PI)
    readonly property bool typing: pose === "write" || pose === "shell" || pose === "tool"
    readonly property bool asleep: pose === "sleep"

    implicitWidth: 80
    implicitHeight: 80

    NumberAnimation on phase {
        from: 0; to: 1
        duration: fig.asleep ? 4200 : 1800
        loops: Animation.Infinite
        running: fig.animate && fig.visible
    }

    Item {
        width: 100; height: 100
        anchors.centerIn: parent
        scale: Math.min(fig.width, fig.height) / 100

        // ---------- Körper ----------
        Item {
            id: body
            width: 100; height: 100
            y: fig.asleep ? 5 + fig.wave * 1.2 : fig.wave * (fig.typing ? 0.8 : 1.6)

            // Antenne (Roboter)
            Rectangle {
                visible: fig.character === "robot"
                x: 49; y: 10; width: 2; height: 10; color: fig.inkColor
            }
            Rectangle {
                visible: fig.character === "robot"
                x: 46; y: 6; width: 8; height: 8; radius: 4
                color: fig.asleep ? fig.inkColor : Qt.lighter(fig.bodyColor, 1.35)
                opacity: fig.asleep ? 0.4 : 0.6 + 0.4 * Math.abs(fig.wave)
            }
            // Ohren (Katze)
            Repeater {
                model: 2
                Rectangle {
                    visible: fig.character === "cat"
                    x: index === 0 ? 32 : 52; y: 18
                    width: 16; height: 16; rotation: 45; radius: 2
                    color: fig.bodyColor
                }
            }
            // Rumpf
            Rectangle {
                x: 34; y: 50; width: 32; height: 30
                radius: fig.character === "robot" ? 6 : 15
                color: Qt.darker(fig.bodyColor, 1.2)
            }
            // Kopf
            Rectangle {
                id: head
                x: 28; y: 20; width: 44; height: 36
                radius: fig.character === "robot" ? 9 : 18
                color: fig.bodyColor
                rotation: fig.asleep ? 9 : fig.pose === "think" ? fig.wave * 5 : 0

                // Gesichtsfeld
                Rectangle {
                    visible: fig.character === "robot"
                    x: 5; y: 8; width: 34; height: 20; radius: 6
                    color: fig.dark
                }
                // Augen
                Repeater {
                    model: 2
                    Rectangle {
                        readonly property real look: fig.pose === "read" || fig.pose === "search"
                            ? fig.wave * 3 : fig.pose === "watch" ? 4 : 0
                        readonly property bool blink: fig.phase > 0.92
                        x: (index === 0 ? 11 : 27) + look
                        width: 6
                        height: fig.asleep || blink ? 2 : 7
                        y: 18 - height / 2 + (fig.typing || fig.pose === "read" ? 2 : fig.pose === "think" ? -2 : 0)
                        radius: 2
                        color: fig.character === "robot" ? Qt.lighter(fig.bodyColor, 1.6) : fig.dark
                    }
                }
                // Mund
                Rectangle {
                    visible: fig.character !== "robot"
                    x: 18; y: 27; width: 8; radius: 3
                    height: fig.pose === "talk" ? 2 + 5 * Math.abs(fig.fast) : 2
                    color: fig.dark
                }
            }
        }

        // ---------- Schreibtisch ----------
        Rectangle {
            visible: fig.showDesk
            x: 8; y: 79; width: 84; height: 5; radius: 2
            color: fig.inkColor; opacity: 0.55
        }
        Repeater {
            model: 2
            Rectangle {
                visible: fig.showDesk
                x: index === 0 ? 14 : 83; y: 84; width: 3; height: 14
                color: fig.inkColor; opacity: 0.4
            }
        }

        // ---------- Arme / Hände ----------
        Rectangle { // links
            width: 10; height: 10; radius: 5; color: fig.bodyColor
            x: fig.typing ? 33 : 24
            y: fig.typing ? 68 + Math.max(0, fig.fast) * -5
              : fig.pose === "delegate" ? 55 : 68
        }
        Rectangle { // rechts
            width: 10; height: 10; radius: 5; color: fig.bodyColor
            x: fig.typing ? 57
              : fig.pose === "wait" ? 76 + fig.wave * 5
              : fig.pose === "delegate" ? 74 + fig.wave * 4
              : 66
            y: fig.typing ? 68 + Math.max(0, -fig.fast) * -5
              : fig.pose === "wait" ? 30
              : fig.pose === "delegate" ? 48 : 68
        }

        // ---------- Requisiten je Tätigkeit ----------

        // Tippen: Laptop (write), Terminal (shell), Zahnrad (tool)
        Item {
            visible: fig.typing
            Rectangle {
                x: 31; y: 74; width: 38; height: 5; radius: 2; color: fig.inkColor
            }
            Rectangle {
                visible: fig.pose === "shell"
                x: 66; y: 44; width: 32; height: 27; radius: 3
                color: fig.dark
                Repeater {
                    model: 3
                    Rectangle {
                        x: 4; y: 5 + index * 7; height: 2
                        width: 8 + ((index * 7 + Math.floor(fig.phase * 6) * 5) % 16)
                        color: "#5fd75f"
                    }
                }
            }
            Item { // Stift
                visible: fig.pose === "write"
                x: 70 + fig.fast * 3; y: 56
                rotation: 35
                Rectangle { width: 6; height: 20; color: "#f6b73c" }
                Rectangle { y: 20; x: 1.5; width: 3; height: 5; color: fig.inkColor }
            }
        }

        // Zahnrad für sonstige Werkzeuge und Beobachten von Hintergrundjobs
        Item {
            visible: fig.pose === "tool" || fig.pose === "watch"
            x: 74; y: 50; width: 22; height: 22
            rotation: fig.phase * 180
            Repeater {
                model: 4
                Rectangle { x: 8; width: 6; height: 22; radius: 1; rotation: index * 45; color: fig.inkColor }
            }
            Rectangle { x: 3; y: 3; width: 16; height: 16; radius: 8; color: fig.inkColor }
            Rectangle { x: 8; y: 8; width: 6; height: 6; radius: 3; color: fig.paperColor }
        }

        // Lesen und Planen: Blatt / Klemmbrett
        Rectangle {
            visible: fig.pose === "read" || fig.pose === "plan"
            x: 35; y: 62 + fig.wave; width: 30; height: 24; radius: 2
            color: fig.paperColor
            border.width: 2
            border.color: fig.pose === "plan" ? "#a0703c" : fig.dark
            Repeater {
                model: 3
                Item {
                    x: 5; y: 5 + index * 6
                    Rectangle {
                        visible: fig.pose === "plan"
                        width: 3; height: 3
                        color: fig.phase * 4 > index + 1 ? "#27ae60" : fig.dark
                    }
                    Rectangle {
                        x: fig.pose === "plan" ? 6 : 0
                        width: fig.pose === "plan" ? 14 : 20 - index * 3
                        height: 2; color: fig.dark; opacity: 0.6
                    }
                }
            }
        }

        // Suchen: Lupe
        Item {
            visible: fig.pose === "search"
            x: 56 + fig.wave * 14; y: 48 + Math.cos(fig.phase * 2 * Math.PI) * 6
            Rectangle {
                width: 22; height: 22; radius: 11
                color: "#553daee9"
                border.width: 3; border.color: fig.inkColor
            }
            Rectangle { x: 17; y: 18; width: 5; height: 14; rotation: -45; color: fig.inkColor }
        }

        // Web: drehende Weltkugel
        Rectangle {
            visible: fig.pose === "web"
            x: 68; y: 46; width: 28; height: 28; radius: 14
            color: "#2980b9"
            Rectangle { x: 0; y: 13; width: 28; height: 2; color: fig.paperColor; opacity: 0.7 }
            Rectangle {
                anchors.centerIn: parent
                width: Math.max(2, 26 * Math.abs(fig.wave)); height: 26; radius: width / 2
                color: "transparent"; border.width: 2; border.color: "#ccffffff"
            }
        }

        // Sprechblase (talk), Gedankenblase (think), Fragezeichen (wait)
        Rectangle {
            visible: fig.pose === "talk" || fig.pose === "think" || fig.pose === "wait"
            x: 66; y: 2; width: 34; height: 22
            radius: fig.pose === "think" ? 11 : 5
            color: fig.paperColor
            border.width: 1.5; border.color: fig.dark
            Row {
                visible: fig.pose !== "wait"
                anchors.centerIn: parent
                spacing: 3
                Repeater {
                    model: 3
                    Rectangle {
                        width: 5; height: 5; radius: 2.5; color: fig.dark
                        opacity: fig.phase * 4 > index ? 1 : 0.15
                    }
                }
            }
            Text {
                visible: fig.pose === "wait"
                anchors.centerIn: parent
                text: "?"
                font.pixelSize: 18; font.bold: true
                color: fig.dark
            }
        }

        // Delegieren: Papier fliegt davon
        Rectangle {
            visible: fig.pose === "delegate"
            x: 76 + fig.phase * 18; y: 42 - fig.phase * 22
            width: 13; height: 16
            rotation: fig.phase * 40
            opacity: 1 - fig.phase * 0.8
            color: fig.paperColor
            border.width: 1.5; border.color: fig.dark
        }

        // Schlafen: aufsteigende Z
        Repeater {
            model: 3
            Text {
                readonly property real t: (fig.phase + index / 3) % 1
                visible: fig.asleep
                x: 68 + t * 18; y: 28 - t * 26
                text: "z"
                font.pixelSize: 10 + t * 10; font.bold: true
                color: fig.bodyColor
                opacity: 1 - t
            }
        }
    }
}
