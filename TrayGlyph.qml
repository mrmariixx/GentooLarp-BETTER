import QtQuick
import QtQuick.Effects
import Quickshell.Widgets

// One tray icon with its glow: a soft accent halo (so dark icons still read),
// the icon itself blown up and blurred (so it glows in its own colours), and a
// breathing accent ring + dot when the app wants attention. Apps without a
// usable icon get their initial in a little accent disc.
Item {
    id: glyph

    property string source: ""
    property string initial: ""
    property color accent: "white"
    property bool hovered: false
    property bool attention: false
    property bool halo: true                 // accent glow behind the icon (off inside dropdowns)
    property int size: 18

    width: size
    height: size

    Rectangle {
        anchors.centerIn: parent
        width: glyph.size + 6
        height: width
        radius: width / 2
        color: glyph.accent
        visible: glyph.halo
        opacity: glyph.hovered ? 0.42 : 0.2
        Behavior on opacity { NumberAnimation { duration: 180 } }
        layer.enabled: true
        layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 16 }
    }

    IconImage {
        anchors.centerIn: parent
        implicitSize: Math.round(glyph.size * 1.45)
        source: glyph.source
        asynchronous: true
        opacity: glyph.hovered ? 0.85 : 0.45
        Behavior on opacity { NumberAnimation { duration: 180 } }
        layer.enabled: true
        layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 20; saturation: 0.4; brightness: 0.1 }
    }

    Rectangle {
        id: ring
        anchors.centerIn: parent
        width: glyph.size + 10
        height: width
        radius: width / 2
        color: glyph.accent
        visible: opacity > 0.01
        property real level: 0.3
        opacity: glyph.attention ? level : 0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        layer.enabled: true
        layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 16 }
        SequentialAnimation {
            running: glyph.attention
            loops: Animation.Infinite
            NumberAnimation { target: ring; property: "level"; to: 0.75; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { target: ring; property: "level"; to: 0.25; duration: 900; easing.type: Easing.InOutSine }
        }
    }

    Rectangle {
        anchors.centerIn: parent
        visible: glyph.source === ""
        width: glyph.size
        height: width
        radius: width / 2
        color: Qt.alpha(glyph.accent, 0.35)
        border.width: 1
        border.color: Qt.alpha(glyph.accent, 0.9)
        Text {
            anchors.centerIn: parent
            text: glyph.initial
            color: Theme.colors.textPrimary ?? "#ffffff"
            font.pixelSize: Math.round(glyph.size * 0.55)
            font.bold: true
        }
    }

    IconImage {
        anchors.centerIn: parent
        implicitSize: glyph.size
        source: glyph.source
        asynchronous: true
        mipmap: true
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.bottom
        anchors.topMargin: 1
        width: 4
        height: 4
        radius: 2
        color: glyph.accent
        scale: glyph.attention ? 1 : 0
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 3 } }
    }
}
