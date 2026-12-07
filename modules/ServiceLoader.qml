import QtQuick
import Quickshell
import Caelestia.Config
import qs.services
import qs.services.custom

Scope {
    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily

        CustomConfig;
        WallpaperPauser;
        DockService;
        LaunchTracker;
        WindowMode;
        BluetoothPower;
        IdleInhibitor;
        DiscordPresence;
        GameMode;
        InputSettings;
        WindowSettings;
        Monitors;
        Notifs;
        Clipboard;
        Players;
        Brightness;
        UpdateChecker;
        SpecialWorkspaceGuard;
        ResourceHistory;
        Weather.reload();

        if (GlobalConfig.utilities.vpn.enabled)
            VPN;

        // Starts kdeconnectd on shell start when the phone share card is enabled
        if (GlobalConfig.utilities.cards.phoneShare)
            KdeConnect;
    }
}
