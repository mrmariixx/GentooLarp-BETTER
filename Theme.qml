pragma Singleton
import QtQuick
import Quickshell.Io

QtObject {
    id: root

    // fallback
  property var colors: ({
    bg: "#2f682c", bgDark: "#2f4f2c", fg: "#dce8d5", muted: "#008f66",
    cyan: "#0db9d7", purple: "#ad8ee6", red: "#f7768e", yellow: "#e0af68",
    blue: "#7aa2f7", teal: "#00a466", gray: "#a8dbca",
    barAccent: "#4e832c", glowPurple: "#b075c9", textPrimary: "#d4e8ff",
    textSecondary: "#6b8fc4", dividerColor: "#ffffff", wsExists: "#7a9fd4",
    skyBlue: "#4fc3f7", darkText: "#111111", critRed: "#d60404",
    warnYellow: "#faff00", goodGreen: "#00d916", pillTeal: "#73daca",
    volumeBlue: "#008ee3", mutedGray1: "#444444", mutedGray2: "#666666"
})
    
    property FileView fv: FileView {
        path: Qt.resolvedUrl("./colors.json")
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                root.colors = JSON.parse(text())
            } catch (e) {
                console.log("Theme.qml: failed to parse colors.json:", e)
            }
        }
    }
}
