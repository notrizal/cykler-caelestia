import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Multimedia
import Caelestia.Shaders
import Caelestia.State
import qs.services
import qs.services.custom

Item {
    id: root

    readonly property transitionShader shader: {
        CUtils.dependency(Config.background.wallpaperTransition);
        let transition = CUtils.enumToString(Config.background, "wallpaperTransition");
        if (!transition)
            return Shaders.crossfade;

        transition = transition[0].toLowerCase() + transition.slice(1);
        return Shaders[transition] ?? Shaders.crossfade;
    }

    property ShellScreen screen: null
    property string source: Wallpapers.current
    property ShaderEffectSource currentCapture: capture1
    property Item transitionFrom: null
    property real transitionProgress: 1

    onSourceChanged: {
        transitionAnim.stop();

        if (transitionProgress < 1) {
            currentCapture = currentCapture === capture1 ? capture2 : capture1;
            currentCapture.sourceItem = transitionLoader.item ?? live;
        } else {
            currentCapture.sourceItem = live;
        }

        currentCapture.visible = true;
        currentCapture.scheduleUpdate();
    }

    Component.onCompleted: live.source = source

    NumberAnimation on transitionProgress {
        id: transitionAnim

        running: false
        duration: root.shader.duration * Tokens.anim.durations.scale
        easing: root.shader.easing
        to: 1
    }

    ShaderEffectSource {
        id: capture1

        anchors.fill: parent
        live: false
        visible: false

        onScheduledUpdateCompleted: {
            visible = false;
            root.transitionFrom = this;
            root.transitionProgress = 0;
            live.source = root.source;
            if (live.ready)
                transitionAnim.start();
        }
    }

    ShaderEffectSource {
        id: capture2

        anchors.fill: parent
        live: false
        visible: false

        onScheduledUpdateCompleted: {
            visible = false;
            root.transitionFrom = this;
            root.transitionProgress = 0;
            live.source = root.source;
            if (live.ready)
                transitionAnim.start();
        }
    }

    Visual {
        id: live

        anchors.fill: parent
        playing: root.screen ? !WallpaperPauser.isPausedFor(root.screen) : PersistentState.wallpaperPlaying
        animate: false
        layer.enabled: root.transitionProgress < 1

        onReadyChanged: {
            if (ready && source === root.source)
                transitionAnim.start();
        }
    }

    Loader {
        id: transitionLoader

        anchors.fill: parent
        active: root.transitionProgress < 1

        sourceComponent: ShaderEffect {
            property Item from: root.transitionFrom
            property Item to: live
            property real progress: root.transitionProgress

            vertexShader: Shaders.passthrough
            fragmentShader: root.shader.url
        }
    }
}
