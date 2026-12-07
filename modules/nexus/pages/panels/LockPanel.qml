pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property bool isHyprlock: GlobalConfig.lock.backend === LockBackend.Hyprlock

    readonly property list<MenuItem> backendItems: [
        MenuItem {
            text: Tr.tr("Caelestia")
            icon: "lock"
            value: LockBackend.Caelestia
        },
        MenuItem {
            text: Tr.tr("Hyprlock")
            icon: "palette"
            value: LockBackend.Hyprlock
        }
    ]

    readonly property list<MenuItem> backgroundModeItems: [
        MenuItem {
            text: Tr.tr("Follow theme")
            icon: "auto_awesome"
            value: HyprlockBackgroundMode.FollowTheme
        },
        MenuItem {
            text: Tr.tr("Always wallpaper")
            icon: "wallpaper"
            value: HyprlockBackgroundMode.Wallpaper
        },
        MenuItem {
            text: Tr.tr("Always screenshot")
            icon: "screenshot_monitor"
            value: HyprlockBackgroundMode.Screenshot
        }
    ]

    readonly property list<MenuItem> animationPresetItems: [
        MenuItem {
            text: Tr.tr("Caelestia Expressive")
            icon: "animation"
            value: HyprlockAnimationPreset.Expressive
        },
        MenuItem {
            text: Tr.tr("Snappy")
            icon: "bolt"
            value: HyprlockAnimationPreset.Snappy
        },
        MenuItem {
            text: Tr.tr("Theme default")
            icon: "tune"
            value: HyprlockAnimationPreset.ThemeDefault
        }
    ]

    readonly property var builtinEntries: ({
            logout: Tr.tr("Log out"),
            shutdown: Tr.tr("Shut down"),
            sleep: Tr.tr("Sleep"),
            reboot: Tr.tr("Reboot")
        })

    Component.onCompleted: HyprlockThemes.refreshThemes()

    title: Tr.tr("Lock screen")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Backend
        SectionHeader {
            first: true
            text: Tr.tr("Backend")
        }

        SelectRow {
            z: 2
            first: true
            last: true
            // SEARCH: lockscreen hyprlock caelestia backend switcher
            label: Tr.tr("Lock screen")
            subtext: Tr.tr("Choose between Caelestia's built-in lock screen or Hyprlock")
            menuItems: root.backendItems
            active: root.backendItems.find(m => m.value === GlobalConfig.lock.backend) ?? root.backendItems[0]
            onSelected: item => GlobalConfig.lock.backend = item.value
        }

        ColumnLayout {
            id: caelestiaSettings

            visible: !root.isHyprlock
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall / 2

            // Clock
            SectionHeader {
                text: Tr.tr("Clock")
            }

        ToggleRow {
            first: true
            last: true
            text: Tr.tr("Analogue clock")
            subtext: Tr.tr("Show an analogue dial instead of the digital readout")
            checked: GlobalConfig.lock.analogueClock
            onToggled: GlobalConfig.lock.analogueClock = checked
        }

        // Background
        SectionHeader {
            text: Tr.tr("Background")
        }

        // NOTE(fork): the setting already existed but had no way to reach it short of editing
        // the config by hand, which matters more now that the UI above it can fade away and
        // leave the background filling the screen on its own
        ToggleRow {
            first: true
            last: true
            text: Tr.tr("Use the wallpaper")
            subtext: Tr.tr("Show the wallpaper rather than a capture of the session behind it")
            checked: Config.lock.useWallpaper
            onToggled: GlobalConfig.lock.useWallpaper = checked
        }

        // Idle
        SectionHeader {
            text: Tr.tr("Idle")
        }

        ToggleRow {
            first: true
            // SEARCH: timeout dim away afk
            text: Tr.tr("Hide when idle")
            subtext: Tr.tr("Fade everything but the background away until the screen is touched again")
            checked: Config.lock.hideIdle
            onToggled: GlobalConfig.lock.hideIdle = checked
        }

        StepperRow {
            last: true
            visible: Config.lock.hideIdle
            label: Tr.tr("Hide after")
            subtext: Tr.tr("Seconds without input before it hides")
            value: Config.lock.hideIdleDelay
            from: 5
            to: 300
            stepSize: 5
            onMoved: v => GlobalConfig.lock.hideIdleDelay = v
        }

        // Profile picture
        SectionHeader {
            text: Tr.tr("Profile picture")
        }

        // Opens a grid dialog with a rendered preview of every shape, instead of the bare text
        // dropdown this used to be (the list was unreadably long and gave no visual cues)
        ProfileShapePicker {
            first: true
            rootParent: root.flickable
        }

        SectionHeader {
            text: Tr.tr("Greeting")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("Shown above the password field. Available pieces: {icon} (time-of-day icon), {weather_icon} (current weather icon), {greeting} (the wording below) and {user}. Anything else you type stays exactly where you put it, spaces included, so this is what controls the order and spacing too.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        TextFieldRow {
            first: true
            last: true
            label: Tr.tr("Layout")
            value: LockGreeting.format
            placeholderText: LockGreeting.defaultFormat
            onEditingFinished: value => LockGreeting.setFormat(value)
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("Wording for {greeting} by time of day. Leave one blank to use its default - the username is never part of these, only the format above.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        TextFieldRow {
            first: true
            label: Tr.tr("Morning")
            subtext: Tr.tr("05:00–11:59")
            value: LockGreeting.morning
            placeholderText: Tr.tr("Good morning")
            onEditingFinished: value => LockGreeting.set("morning", value)
        }

        TextFieldRow {
            label: Tr.tr("Afternoon")
            subtext: Tr.tr("12:00–16:59")
            value: LockGreeting.afternoon
            placeholderText: Tr.tr("Good afternoon")
            onEditingFinished: value => LockGreeting.set("afternoon", value)
        }

        TextFieldRow {
            label: Tr.tr("Evening")
            subtext: Tr.tr("17:00–20:59")
            value: LockGreeting.evening
            placeholderText: Tr.tr("Good evening")
            onEditingFinished: value => LockGreeting.set("evening", value)
        }

        TextFieldRow {
            last: true
            label: Tr.tr("Night")
            subtext: Tr.tr("21:00–04:59")
            value: LockGreeting.night
            placeholderText: Tr.tr("Good night")
            onEditingFinished: value => LockGreeting.set("night", value)
        }

        // Session controls
        SectionHeader {
            text: Tr.tr("Session controls")
        }

        ToggleRow {
            first: true
            last: true
            text: Tr.tr("Reveal on the lock screen")
            subtext: Tr.tr("Show the buttons below when hovering the lock screen")
            checked: GlobalConfig.lock.enableSessionControls
            onToggled: GlobalConfig.lock.enableSessionControls = checked
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("What the revealed controls offer, left to right, and in what order. Switch one off to keep it from showing.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        ListEditor {
            function labelFor(item: var): string {
                return root.builtinEntries[item.id] ?? item.id;
            }

            function toggledFor(item: var): bool {
                return item.enabled;
            }

            z: 1
            first: true
            values: GlobalConfig.lock.entries.values
            onItemMoved: (from, to) => GlobalConfig.lock.entries.move(from, to)
            onItemRemoved: index => GlobalConfig.lock.entries.remove(index)
            onItemToggled: (index, checked) => GlobalConfig.lock.entries.at(index).enabled = checked
        }

        DialogSelectButton {
            id: addItemContainer

            rootParent: root.flickable
            icon: "add"
            label: Tr.tr("Add entry")
            header: Tr.tr("Add new entry")
            acceptLabel: Tr.trCtx("Add", "button")

            model: Object.keys(root.builtinEntries).map(k => ({
                        id: k,
                        label: root.builtinEntries[k]
                    }))

            onAccepted: {
                if (!selectedItem)
                    return;

                GlobalConfig.lock.entries.insert({
                    id: selectedItem,
                    enabled: true
                });
            }
        }

        // Side widgets
        SectionHeader {
            text: Tr.tr("Widgets")
        }

        NavRow {
            first: true
            last: true
            icon: "widgets"
            text: Tr.tr("Widgets")
            subtext: Tr.tr("Reorder, resize and show or hide what's on the side columns")
            onClicked: root.nState.openSubPage(17)
        }

        // Dino game
        SectionHeader {
            text: Tr.tr("Notifications")
        }

            ToggleRow {
                first: true
                last: true
                text: Tr.tr("Dino game")
                subtext: Tr.tr("Play the Chrome dino game by clicking the empty notifications dock")
                checked: Config.lock.dinoGame
                onToggled: GlobalConfig.lock.dinoGame = checked
            }
        }

        ColumnLayout {
            id: hyprlockSettings

            visible: root.isHyprlock
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall / 2

            ConnectedRect {
                visible: HyprlockThemes.hyprlockChecked && !HyprlockThemes.hyprlockAvailable
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.medium
                first: true
                last: true
                color: Colours.palette.m3errorContainer
                implicitHeight: missingLayout.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: missingLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: "warning"
                        color: Colours.palette.m3onErrorContainer
                        fontStyle: Tokens.font.icon.medium
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            text: Tr.tr("Hyprlock is not installed")
                            color: Colours.palette.m3onErrorContainer
                            font: Tokens.font.title.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Tr.tr("Install the hyprlock package to enable external locking. Caelestia's built-in lock screen will be used automatically as a fallback until hyprlock is available.")
                            color: Colours.palette.m3onErrorContainer
                            font: Tokens.font.label.small
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            SectionHeader {
                text: Tr.tr("Hyprlock")
            }

            SelectRow {
                first: true
                // SEARCH: hyprlock wallpaper screenshot blur background mode
                label: Tr.tr("Background mode")
                subtext: Tr.tr("Override how the lock background is sourced across themes")
                menuItems: root.backgroundModeItems
                active: root.backgroundModeItems.find(m => m.value === GlobalConfig.lock.hyprlockBackgroundMode) ?? root.backgroundModeItems[0]
                onSelected: item => GlobalConfig.lock.hyprlockBackgroundMode = item.value
            }

            SelectRow {
                // SEARCH: hyprlock animation bezier expressive spring snappy smooth
                label: Tr.tr("Animation style")
                subtext: Tr.tr("Apply Caelestia's Material 3 Expressive springs or keep each theme's original curves")
                menuItems: root.animationPresetItems
                active: root.animationPresetItems.find(m => m.value === GlobalConfig.lock.hyprlockAnimation) ?? root.animationPresetItems[0]
                onSelected: item => GlobalConfig.lock.hyprlockAnimation = item.value
            }

            ToggleRow {
                // SEARCH: hyprlock intro outro lock badge transition animation blur
                text: Tr.tr("Caelestia lock transitions")
                subtext: Tr.tr("Animate Caelestia's lock squircle and blur bridge when locking or unlocking")
                checked: Config.lock.hyprlockTransitions
                onToggled: GlobalConfig.lock.hyprlockTransitions = checked
            }

            ToggleRow {
                // SEARCH: hyprlock sync colours colors palette material theme
                text: Tr.tr("Sync Caelestia colours")
                subtext: Tr.tr("Automatically recolour themes and dotfiles using Caelestia's active Material palette and fonts")
                checked: Config.lock.hyprlockSyncColours
                onToggled: GlobalConfig.lock.hyprlockSyncColours = checked
            }

            TextFieldRow {
                // SEARCH: hyprlock dotfiles themes folder directory path
                label: Tr.tr("Themes folder")
                subtext: Tr.tr("Place community Hyprlock dotfile folders here")
                value: GlobalConfig.lock.hyprlockThemesDir
                placeholderText: "~/.config/caelestia/hyprlock-themes"
                onEditingFinished: value => GlobalConfig.lock.hyprlockThemesDir = value.trim() || "~/.config/caelestia/hyprlock-themes"
            }

            InfoRow {
                // SEARCH: hyprlock generated config output cache path
                label: Tr.tr("Generated config")
                value: Paths.shortenHome(HyprlockThemes.outputConfigPath)
                subtext: {
                    if (HyprlockThemes.lastError)
                        return HyprlockThemes.lastError;
                    if (HyprlockThemes.lastWarnings.length > 0)
                        return HyprlockThemes.lastWarnings[0];
                    return Tr.tr("Active theme: %1").arg(HyprlockThemes.activeThemeName);
                }
                icon: HyprlockThemes.lastError ? "error" : "description"
                iconColour: HyprlockThemes.lastError ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            }

            RowButton {
                // SEARCH: open hyprlock themes folder dotfiles
                icon: "folder_open"
                text: Tr.tr("Open themes folder")
                subtext: Paths.shortenHome(HyprlockThemes.userThemesDir)
                onClicked: HyprlockThemes.openThemesFolder()
            }

            RowButton {
                // SEARCH: refresh reload rescan hyprlock themes
                icon: "refresh"
                text: Tr.tr("Refresh themes")
                subtext: Tr.tr("Rescan custom dotfile folders and regenerate hyprlock.conf")
                onClicked: {
                    HyprlockThemes.refreshThemes();
                    HyprlockThemes.generateNow();
                }
            }

            RowButton {
                last: true
                // SEARCH: test preview hyprlock lock screen now
                icon: "lock"
                text: Tr.tr("Test lock screen")
                subtext: HyprlockThemes.hyprlockAvailable ? Tr.tr("Lock the session now to preview the active Hyprlock config") : Tr.tr("Preview locks with Caelestia fallback until hyprlock is installed")
                onClicked: HyprlockThemes.requestTestLock()
            }

            SectionHeader {
                text: Tr.tr("Themes")
            }

            StyledText {
                Layout.fillWidth: true
                Layout.bottomMargin: Tokens.spacing.small
                text: Tr.tr("Choose a built-in layout or any custom dotfiles folder from your themes directory. Custom themes keep their layout while adapting to your Caelestia palette.")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                uniformCellWidths: true
                columnSpacing: Tokens.spacing.medium
                rowSpacing: Tokens.spacing.medium

                Repeater {
                    model: HyprlockThemes.themes

                    StyledRect {
                        id: themeCard

                        required property var modelData
                        readonly property bool selected: modelData.id === (GlobalConfig.lock.hyprlockTheme || "caelestia")

                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: cardCol.implicitHeight + Tokens.padding.small * 2
                        radius: Tokens.rounding.large
                        color: selected ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
                        border.width: selected ? 2 : 1
                        border.color: selected ? Colours.palette.m3primary : Colours.palette.m3outlineVariant

                        StateLayer {
                            onClicked: HyprlockThemes.selectTheme(themeCard.modelData.id)
                        }

                        ColumnLayout {
                            id: cardCol

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Tokens.padding.small
                            spacing: Tokens.spacing.small

                            ClipRect {
                                id: previewBox

                                Layout.fillWidth: true
                                implicitHeight: Math.max(108, Math.round(width * 9 / 16))
                                radius: Tokens.rounding.medium
                                color: Colours.tPalette.m3surfaceContainerLow

                                Image {
                                    id: previewImg

                                    anchors.fill: parent
                                    asynchronous: true
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 480
                                    source: themeCard.modelData.previewPath ? `file://${themeCard.modelData.previewPath}` : ""
                                    visible: source !== "" && status === Image.Ready
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    visible: !previewImg.visible
                                    spacing: Tokens.spacing.extraSmall

                                    MaterialIcon {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: "lock_clock"
                                        color: Colours.palette.m3onSurfaceVariant
                                        fontStyle: Tokens.font.icon.large
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: Tr.tr("No preview image")
                                        color: Colours.palette.m3outline
                                        font: Tokens.font.label.small
                                    }
                                }

                                StyledRect {
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: Tokens.padding.small
                                    radius: Tokens.rounding.full
                                    color: Colours.tPalette.m3surfaceContainerHigh
                                    implicitWidth: sourceTag.implicitWidth + Tokens.padding.medium
                                    implicitHeight: sourceTag.implicitHeight + Tokens.padding.extraSmall

                                    StyledText {
                                        id: sourceTag

                                        anchors.centerIn: parent
                                        text: themeCard.modelData.source === "user" ? Tr.tr("Custom") : Tr.tr("Built-in")
                                        color: Colours.palette.m3onSurfaceVariant
                                        font: Tokens.font.label.small
                                    }
                                }

                                StyledRect {
                                    visible: themeCard.selected
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.margins: Tokens.padding.small
                                    radius: Tokens.rounding.full
                                    color: Colours.palette.m3primary
                                    implicitWidth: 26
                                    implicitHeight: 26

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: "check"
                                        color: Colours.palette.m3onPrimary
                                        fontStyle: Tokens.font.icon.small
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: Tokens.padding.extraSmall
                                Layout.rightMargin: Tokens.padding.extraSmall
                                Layout.bottomMargin: Tokens.padding.extraSmall
                                spacing: 2

                                StyledText {
                                    Layout.fillWidth: true
                                    text: themeCard.modelData.name
                                    color: themeCard.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                                    font: Tokens.font.title.small
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: themeCard.modelData.description
                                    color: themeCard.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3outline
                                    font: Tokens.font.label.small
                                    maximumLineCount: 2
                                    wrapMode: Text.WordWrap
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
