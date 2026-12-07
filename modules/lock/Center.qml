import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.lock.center

ColumnLayout {
    id: root

    required property var lock
    property real rootHeight: 0
    readonly property real effectiveHeight: rootHeight > 0 ? rootHeight : Math.max(0, (lock?.screen?.height ?? 1440) * Tokens.sizes.lock.heightMult - Tokens.padding.extraLargeIncreased)
    readonly property real centerScale: Math.min(1, (lock?.screen?.height ?? 1440) / 1440, effectiveHeight > 0 ? effectiveHeight / 976 : 1)
    readonly property int centerWidth: Math.round(Tokens.sizes.lock.centerWidth * centerScale)
    readonly property real pfpTopMargin: Math.round(Tokens.spacing.extraExtraLarge * root.centerScale)
    readonly property real pfpBottomMargin: Math.round(Tokens.spacing.extraLarge * root.centerScale)
    readonly property real clockTopMargin: Math.round(Tokens.padding.large * root.centerScale)
    readonly property real fixedContentHeight: {
        const clkH = (Config.lock.analogueClock ? analogueClock.implicitHeight : digitalClock.implicitHeight) + clockTopMargin;
        const msgH = Math.max(stateMessage.implicitHeight, Tokens.font.body.small.pointSize * 2);
        return clkH + dateText.implicitHeight + pfpTopMargin + pfpBottomMargin + greeting.implicitHeight + passwordInput.implicitHeight + msgH + spacing * 5;
    }
    readonly property int maxPfpSize: Math.max(64, Math.floor(effectiveHeight - fixedContentHeight))

    Layout.preferredWidth: centerWidth
    Layout.maximumWidth: centerWidth
    Layout.minimumWidth: 0
    Layout.fillWidth: false
    Layout.fillHeight: true
    Layout.preferredHeight: effectiveHeight
    Layout.maximumHeight: effectiveHeight
    Layout.minimumHeight: 0
    clip: true

    spacing: Math.round(Tokens.spacing.largeIncreased * root.centerScale)

    Clock {
        id: digitalClock

        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: root.clockTopMargin
        centerScale: root.centerScale
        visible: !Config.lock.analogueClock
    }

    AnalogueClock {
        id: analogueClock

        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: root.clockTopMargin
        centerScale: root.centerScale
        visible: Config.lock.analogueClock
    }

    StyledText {
        id: dateText

        Layout.alignment: Qt.AlignHCenter
        Layout.maximumWidth: root.centerWidth

        text: Time.format("dddd • d MMM").toUpperCase()
        color: Colours.palette.m3onSurface
        font: Tokens.font.title.builders.medium.weight(Font.DemiBold).build()
        elide: Text.ElideRight
    }

    ProfilePic {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: root.pfpTopMargin
        Layout.bottomMargin: root.pfpBottomMargin
        centerWidth: root.centerWidth
        maxSize: root.maxPfpSize
    }

    Greeting {
        id: greeting

        Layout.alignment: Qt.AlignHCenter
        Layout.maximumWidth: root.centerWidth
    }

    PasswordInput {
        id: passwordInput

        Layout.alignment: Qt.AlignHCenter
        centerScale: Math.max(0.8, root.centerScale)
        centerWidth: root.centerWidth
        lock: root.lock
    }

    StateMessage {
        id: stateMessage

        Layout.fillWidth: true
        pam: root.lock.pam
    }
}
