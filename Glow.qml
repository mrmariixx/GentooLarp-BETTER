import QtQuick
import QtQuick.Effects

// A soft halo in the shape of a rounded rectangle, worked out in one small shader. A blurred
// layer looks the same, but takes textures and several passes for every one of them.
RectangularShadow {
    property real soft: 16
    blur: soft
    spread: -soft * 0.22
    antialiasing: true
}
