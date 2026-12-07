pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.components
import qs.services
import qs.services.custom
import qs.modules.nexus.common

ColumnLayout {
    id: root

    required property ShellScreen screen

    readonly property string statusText: {
        switch (WallpaperPauser.reasonFor(root.screen)) {
        case "":
            return Tr.tr("Playing");
        case "Manual":
            return Tr.tr("Paused (manual)");
        case "Battery":
            return Tr.tr("Paused (battery)");
        case "Fullscreen":
            return Tr.tr("Paused (fullscreen)");
        case "Multiple windows":
            return Tr.tr("Paused (multiple windows)");
        case "Window coverage":
            return Tr.tr("Paused (covered by window)");
        default:
            return Tr.tr("Paused");
        }
    }

    Layout.fillWidth: true
    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        text: Tr.tr("Live wallpaper")
    }

    ToggleRow {
        first: true
        text: Tr.tr("Play live wallpaper")
        subtext: Tr.tr("Master toggle for animated video wallpapers")
        checked: PersistentState.wallpaperPlaying
        onToggled: PersistentState.wallpaperPlaying = checked
    }

    ToggleRow {
        text: Tr.tr("Pause behind windows")
        subtext: Tr.tr("Unload video decoding automatically when windows cover the desktop")
        checked: CustomConfig.liveWallpaperPauseBehindWindows
        onToggled: CustomConfig.setLiveWallpaperPauseBehindWindows(checked)
    }

    ToggleRow {
        text: Tr.tr("Pause on battery")
        subtext: Tr.tr("Unload video decoding automatically while unplugged")
        checked: CustomConfig.liveWallpaperPauseOnBattery
        onToggled: CustomConfig.setLiveWallpaperPauseOnBattery(checked)
    }

    ToggleRow {
        enabled: CustomConfig.liveWallpaperPauseBehindWindows
        opacity: enabled ? 1 : 0.5
        text: Tr.tr("Pause with multiple windows")
        subtext: Tr.tr("Pause whenever two or more windows are open on the monitor's workspace")
        checked: CustomConfig.liveWallpaperPauseWithMultipleWindows
        onToggled: CustomConfig.setLiveWallpaperPauseWithMultipleWindows(checked)
    }

    SliderRow {
        enabled: CustomConfig.liveWallpaperPauseBehindWindows
        opacity: enabled ? 1 : 0.5
        icon: "aspect_ratio"
        label: Tr.tr("Window coverage threshold")
        valueLabel: `${Math.round(CustomConfig.liveWallpaperAreaThreshold * 100)}%`
        value: CustomConfig.liveWallpaperAreaThreshold
        from: 0.3
        to: 1.0
        stepSize: 0.05
        onMoved: v => CustomConfig.setLiveWallpaperAreaThreshold(v)
    }

    InfoRow {
        last: true
        icon: "smart_display"
        label: Tr.tr("Playback status")
        subtext: Tr.tr("Hardware decode: VA-API (via QT_FFMPEG_DECODING_HW_DEVICE_TYPES)")
        value: root.statusText
    }
}
