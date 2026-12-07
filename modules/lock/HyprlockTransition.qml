pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// Transient overlay bridging the moment before hyprlock grabs the display and the moment after it unlocks,
// recreating Caelestia's native Material 3 squircle spin-in lock animation and clean unlock dissolve.
Scope {
    id: root

    // "idle" | "locking" | "unlocking"
    property string phase: "idle"
    readonly property bool active: phase !== "idle"
    readonly property string namespaceMatch: "caelestia-hyprlock-transition"

    property bool _rulesApplied: false

    signal readyToLock()

    function ensureRules(): void {
        if (_rulesApplied)
            return;
        _rulesApplied = true;

        let rule, on;
        if (Hypr.usingLua) {
            rule = `eval hl.layer_rule({ match = { namespace = "${namespaceMatch}" }, %1 = %2 })`;
            on = true;
        } else {
            rule = `keyword layerrule %1 %2, match:namespace ${namespaceMatch}`;
            on = 1;
        }
        Hypr.extras.batchMessage([rule.arg("blur").arg(on), rule.arg("ignore_alpha").arg(0.02), rule.arg("animation").arg(Hypr.usingLua ? '"fade"' : "fade")]);
    }

    function playLockIntro(): void {
        ensureRules();
        launchTimer.stop();
        cleanupTimer.stop();
        phase = "locking";
        launchTimer.restart();
        cleanupTimer.interval = PowerSaving.animations ? 1100 : 120;
        cleanupTimer.restart();
    }

    function playUnlockOutro(): void {
        if (!PowerSaving.animations) {
            cancel();
            return;
        }
        ensureRules();
        launchTimer.stop();
        cleanupTimer.stop();
        phase = "unlocking";
        cleanupTimer.interval = 480;
        cleanupTimer.restart();
    }

    function cancel(): void {
        launchTimer.stop();
        cleanupTimer.stop();
        phase = "idle";
    }

    Connections {
        function onConfigReloaded(): void {
            root._rulesApplied = false;
            if (root.active)
                root.ensureRules();
        }

        target: Hypr
    }

    Timer {
        id: launchTimer

        interval: PowerSaving.animations ? 300 : 10
        onTriggered: root.readyToLock()
    }

    Timer {
        id: cleanupTimer

        interval: 1100
        onTriggered: root.phase = "idle"
    }

    Variants {
        model: Quickshell.screens.filter(s => s && s.name !== "")

        Loader {
            id: screenLoader

            required property ShellScreen modelData

            active: root.active

            sourceComponent: StyledWindow {
                id: win

                screen: screenLoader.modelData
                name: "hyprlock-transition"

                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }

                function triggerPhase(targetPhase: string): void {
                    lockIntroAnim.stop();
                    unlockOutroAnim.stop();
                    if (targetPhase === "locking") {
                        scrim.opacity = 0;
                        badge.scale = 0;
                        badge.rotation = 180;
                        badge.opacity = 1;
                        lockIcon.rotation = 0;
                        lockIcon.text = "lock";
                        lockIntroAnim.restart();
                    } else if (targetPhase === "unlocking") {
                        scrim.opacity = 0;
                        badge.scale = 0.72;
                        badge.rotation = -18;
                        badge.opacity = 0;
                        lockIcon.rotation = 0;
                        lockIcon.text = "lock_open";
                        unlockOutroAnim.restart();
                    }
                }

                Component.onCompleted: triggerPhase(root.phase)

                Connections {
                    target: root

                    function onPhaseChanged(): void {
                        if (root.active)
                            win.triggerPhase(root.phase);
                    }
                }

                Item {
                    id: scrim

                    anchors.fill: parent
                    opacity: 0

                    Rectangle {
                        anchors.fill: parent
                        color: Qt.alpha(Colours.palette.m3scrim, 0.28)
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Qt.alpha(Colours.palette.m3surface, 0.48)
                    }
                }

                Item {
                    id: badge

                    readonly property int size: lockIcon.implicitHeight + Tokens.padding.large * 4
                    readonly property real baseRadius: size / 4 * Tokens.rounding.scale
                    readonly property bool isUnlocking: root.phase === "unlocking"

                    anchors.centerIn: parent
                    implicitWidth: size
                    implicitHeight: size
                    scale: 0
                    rotation: 180
                    opacity: 1

                    StyledRect {
                        anchors.fill: parent
                        radius: badge.baseRadius
                        color: badge.isUnlocking ? Colours.palette.m3primaryContainer : Colours.palette.m3surface
                        opacity: Colours.transparency.enabled ? Colours.transparency.base : 1

                        layer.enabled: width > 0 && height > 0
                        layer.effect: MultiEffect {
                            shadowEnabled: true
                            blurMax: 15
                            shadowColor: Qt.alpha(Colours.palette.m3shadow, 0.7)
                        }
                    }

                    MaterialIcon {
                        id: lockIcon

                        anchors.centerIn: parent
                        text: "lock"
                        color: badge.isUnlocking ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                        fontStyle: Tokens.font.icon.builders.extraLarge.scale(4).weight(Font.Bold).build()
                        rotation: 0
                    }
                }

                ParallelAnimation {
                    id: lockIntroAnim

                    Anim {
                        target: scrim
                        property: "opacity"
                        to: 1
                        type: Anim.StandardLarge
                    }

                    SequentialAnimation {
                        ParallelAnimation {
                            Anim {
                                target: badge
                                property: "scale"
                                to: 1
                                type: Anim.FastSpatial
                            }
                            Anim {
                                target: badge
                                property: "rotation"
                                to: 360
                                duration: Tokens.anim.durations.expressiveFastSpatial
                                easing: Tokens.anim.standardAccel
                            }
                        }
                        PauseAnimation {
                            duration: 140
                        }
                        ParallelAnimation {
                            Anim {
                                target: badge
                                property: "scale"
                                to: 1.14
                                type: Anim.DefaultEffects
                            }
                            Anim {
                                target: badge
                                property: "opacity"
                                to: 0
                                type: Anim.DefaultEffects
                            }
                        }
                    }
                }

                SequentialAnimation {
                    id: unlockOutroAnim

                    ParallelAnimation {
                        Anim {
                            target: badge
                            property: "scale"
                            to: 1
                            duration: 170
                            type: Anim.FastSpatial
                        }
                        Anim {
                            target: badge
                            property: "rotation"
                            to: 0
                            duration: 170
                            type: Anim.FastSpatial
                        }
                        Anim {
                            target: badge
                            property: "opacity"
                            to: 1
                            duration: 120
                            type: Anim.FastEffects
                        }
                    }
                    PauseAnimation {
                        duration: 90
                    }
                    ParallelAnimation {
                        Anim {
                            target: badge
                            property: "scale"
                            to: 0.35
                            type: Anim.DefaultEffects
                        }
                        Anim {
                            target: badge
                            property: "opacity"
                            to: 0
                            type: Anim.DefaultEffects
                        }
                    }
                }
            }
        }
    }
}
