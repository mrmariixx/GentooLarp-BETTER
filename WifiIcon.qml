import QtQuick
import Quickshell.Networking

// The connection on the bar. Click it for the networks around.
StatusIcon {
    id: icon

    readonly property var devices: Networking.devices.values
    readonly property var wifi: devices.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property bool wired: devices.some(d => d.type === DeviceType.Wired && d.connected)
    readonly property var network: wifi?.networks.values.find(n => n.connected) ?? null
    readonly property bool there: Networking.backend !== NetworkBackendType.None && devices.length > 0

    fontFamily: SettingsUi.iconFont
    hint: network ? network.name : wired ? Lang.t("Wired") : Lang.t("Not connected")
    icon: SettingsUi.glyph(network ? [0xF091F, 0xF0922, 0xF0925, 0xF0928][Math.max(0, Math.min(3, Math.ceil(network.signalStrength * 4) - 1))]
        : wired ? 0xF0200 : 0xF092D)
    tint: network || wired ? Theme.colors.goodGreen : Theme.colors.critRed
}
