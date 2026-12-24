import QtQuick
import Quickshell
import Quickshell.Io

// CPU, memory, CPU temperature and battery for the bar, read straight from
// /proc and /sys. The sensor and the battery are looked up by name once, since
// hwmon numbering changes between machines (and boots); without one, `hasTemp`
// or `hasBattery` stays false and the bar leaves that pill out.
Scope {
    id: stats

    property bool active: true
    property int interval: 2000

    property int cpu: 0                  // percent
    property real memoryUsed: 0          // GiB
    property real memoryTotal: 0
    readonly property int memory: memoryTotal > 0 ? Math.round(100 * memoryUsed / memoryTotal) : 0
    property int temperature: 0          // °C
    property bool hasTemp: false
    property int battery: 0              // percent
    property string batteryState: ""     // "Charging", "Discharging", "Full", …
    property bool hasBattery: false
    readonly property bool charging: batteryState === "Charging" || batteryState === "Full" || batteryState === "Not charging"

    property real lastIdle: 0
    property real lastTotal: 0

    Timer {
        interval: stats.interval
        running: stats.active
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            cpuFile.reload()
            memoryFile.reload()
            if (tempFile.path !== "") tempFile.reload()
        }
    }
    Timer {
        interval: 10000
        running: capacityFile.path !== ""       // also while a reading fails (waking up, battery swapped)
        repeat: true
        onTriggered: { capacityFile.reload(); statusFile.reload() }
    }

    FileView {
        id: cpuFile
        path: "/proc/stat"
        printErrors: false
        onLoaded: {
            const t = text().split("\n", 1)[0].trim().split(/\s+/).slice(1, 9).map(Number)
            if (t.length < 5) return
            const idle = t[3] + t[4]
            const total = t.reduce((a, b) => a + b, 0)
            if (stats.lastTotal > 0 && total > stats.lastTotal)
                stats.cpu = Math.max(0, Math.min(100, Math.round(100 * (1 - (idle - stats.lastIdle) / (total - stats.lastTotal)))))
            stats.lastIdle = idle
            stats.lastTotal = total
        }
    }
    FileView {
        id: memoryFile
        path: "/proc/meminfo"
        printErrors: false
        onLoaded: {
            const kb = name => parseInt((text().match(new RegExp("^" + name + ":\\s+(\\d+)", "m")) ?? [])[1]) || 0
            const total = kb("MemTotal")
            stats.memoryUsed = (total - kb("MemAvailable")) / 1048576
            stats.memoryTotal = total / 1048576
        }
    }
    FileView {
        id: tempFile
        printErrors: false
        onLoaded: {
            const t = parseInt(text())
            if (isNaN(t)) return
            stats.temperature = Math.round(t / 1000)
            stats.hasTemp = true
        }
        onLoadFailed: stats.hasTemp = false
    }
    FileView {
        id: capacityFile
        printErrors: false
        onLoaded: {
            const c = parseInt(text())
            if (isNaN(c)) return
            stats.battery = Math.min(100, c)
            stats.hasBattery = true
        }
        onLoadFailed: stats.hasBattery = false
    }
    FileView {
        id: statusFile
        printErrors: false
        onLoaded: stats.batteryState = text().trim()
    }

    // SHELL_SYSFS points this at another tree, for trying out a laptop's battery on a desktop.
    Process {
        running: true
        command: ["sh", "-c", 'r=${SHELL_SYSFS:-/sys}; '
            + 'for want in k10temp zenpower coretemp cpu_thermal; do for d in "$r"/class/hwmon/hwmon*; do '
            + '[ "$(cat "$d/name" 2>/dev/null)" = "$want" ] && [ -r "$d/temp1_input" ] && echo "temp $d/temp1_input" && break 2; done; done; '
            + 'for want in x86_pkg_temp cpu-thermal acpitz; do for d in "$r"/class/thermal/thermal_zone*; do '
            + '[ "$(cat "$d/type" 2>/dev/null)" = "$want" ] && [ -r "$d/temp" ] && echo "zone $d/temp" && break 2; done; done; '
            // scope "Device" is a mouse's or headset's battery
            + 'for d in "$r"/class/power_supply/*; do [ "$(cat "$d/type" 2>/dev/null)" = Battery ] && [ -r "$d/capacity" ] '
            + '&& [ "$(cat "$d/scope" 2>/dev/null)" != Device ] && echo "battery $d" && break; done; :']
        stdout: StdioCollector {
            onStreamFinished: {
                const found = {}
                for (const line of text.split("\n")) {
                    const space = line.indexOf(" ")
                    if (space > 0) found[line.slice(0, space)] = line.slice(space + 1)
                }
                if (found.temp || found.zone) tempFile.path = found.temp ?? found.zone
                if (found.battery) {
                    capacityFile.path = found.battery + "/capacity"
                    statusFile.path = found.battery + "/status"
                }
            }
        }
    }
}
