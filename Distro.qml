pragma Singleton
import QtQuick
import Quickshell.Io

// Which distro this is, for the bar's logo and the About page: a picture where
// the shell ships one, else the distro's Nerd Font glyph, else Tux.
QtObject {
    id: distro

    property string name: ""             // os-release ID, e.g. "gentoo"
    property var like: []
    readonly property var pictures: ({ gentoo: Qt.resolvedUrl("./gentoo-logo.png"), exherbo: Qt.resolvedUrl("./exherbo-logo.png"),
        cachyos: "file:///usr/share/icons/cachyos.svg" })       // from cachyos-settings; without it, Arch's glyph
    readonly property var portraits: ({ exherbo: Qt.resolvedUrl("./exherbo-zebrapig.png") })      // where there is room for more of it
    readonly property var glyphs: ({
        alpine: 0xF300, arch: 0xF303, artix: 0xF31F, centos: 0xF304, debian: 0xF306, devuan: 0xF307,
        elementary: 0xF309, endeavouros: 0xF322, fedora: 0xF30A, garuda: 0xF337, gentoo: 0xF30D,
        kali: 0xF327, linuxmint: 0xF30E, manjaro: 0xF312, nixos: 0xF313, opensuse: 0xF314,
        "opensuse-tumbleweed": 0xF314, "opensuse-leap": 0xF314, pop: 0xF32A, raspbian: 0xF315,
        rhel: 0xF316, rocky: 0xF32B, slackware: 0xF318, solus: 0xF32D, suse: 0xF314, ubuntu: 0xF31B,
        void: 0xF32E, zorin: 0xF32F
    })
    property var broken: []              // pictures that wouldn't load
    readonly property string picture: [ShellConfig.logo !== "" ? "file://" + ShellConfig.logo : "", String(pictures[name] ?? "")]
        .find(p => p !== "" && !broken.includes(p)) ?? ""
    readonly property string portrait: picture !== "" && picture === String(pictures[name]) ? (portraits[name] ?? picture) : picture
    // A derivative without its own glyph borrows its parent's.
    readonly property string glyph: String.fromCodePoint(glyphs[name] ?? glyphs[like.find(l => glyphs[l])] ?? 0xF31A)

    property FileView release: FileView {
        path: "/etc/os-release"
        blockLoading: true
        printErrors: false
        onLoaded: {
            const field = name => ((text().match(new RegExp("^" + name + "=(.*)$", "m")) ?? [])[1] ?? "").replace(/["']/g, "").trim()
            distro.like = field("ID_LIKE").split(/\s+/)
            distro.name = field("ID")
        }
    }
}
