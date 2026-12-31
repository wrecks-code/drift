import QtQuick
import Quickshell
import qs.bar
import "kit/qs"
import "kit/services"
import "parts/wifi" as Wifi
import "parts/bluetooth" as Bt
import "parts/sound" as Sound
import "parts/input" as Input

SurfaceShell {
    Bar {
        id: surface
    }

    // NetworkManager's secret agent and the Wi-Fi password prompt (drift · Wi-Fi).
    Wifi.SecretPrompt {}
    // BlueZ's pairing agent and the pairing prompt (drift · Bluetooth).
    Bt.PairPrompt {}
    // Bluetooth headphones that connect become the output, and back (drift · Sound).
    Sound.BluetoothSwitch {}
    // The picked apps go silent while another one records (drift · Sound).
    Sound.QuietMics {}
    // The pointer leaves on one outer edge and comes back on the other (drift · Keyboard & Mouse).
    Input.PointerWrap {}
    // settings.json or session.json broken at start: one notification says so.
    StoreNotice {}
    // `drift apply` on every change of settings.json, whoever made it.
    SettingsApply {
        syncs: true
    }

    SurfaceIpc {
        target: "bar"
        // Opens (or closes again) a widget's popout in the bar of the focused monitor, by the
        // widget's id as the bar's layout names it, or notifications for the list (Super+N): for
        // scripts, such as the checks in tests/showcase.
        function popout(id: string): void {
            surface.popout(id);
        }
        // Super+N's fallback when no monitor is under the pointer (core.lua `shortcut`): the list.
        function notifications(): void {
            surface.popout("notifications");
        }
        // Deafens you in the Discord call and back (Voice Call, needs the widget in the bar): for a key.
        function deafen(): void {
            DiscordCall.toggleDeaf();
        }
        // Mutes you in the Discord call, and takes only that mute back (Voice Call, needs the widget
        // in the bar): for Home Assistant and scripts.
        function mute(): void {
            DiscordCall.order(true);
        }
        function unmute(): void {
            DiscordCall.order(false);
        }
        // Closes the popout that is open, on whatever monitor.
        function close(): void {
            surface.popoutOpened(null);
        }
    }
}
