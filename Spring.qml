import QtQuick

// Damped spring stepped once per rendered frame, so motion stays smooth at any
// refresh rate and keeps its velocity when the target changes mid-flight.
QtObject {
    id: spring

    property real target: 0
    property real value: 0
    property real velocity: 0
    property real omega: 16   // stiffness (rad/s) — higher is faster
    property real zeta: 0.8   // damping ratio — below 1 overshoots slightly

    // Jump straight to the target without animating.
    function snap() {
        value = target
        velocity = 0
    }

    property FrameAnimation driver: FrameAnimation {
        running: Math.abs(spring.target - spring.value) > 0.0004 || Math.abs(spring.velocity) > 0.004
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            const steps = Math.max(1, Math.ceil(dt / 0.004))
            const h = dt / steps
            var x = spring.value
            var v = spring.velocity
            for (var i = 0; i < steps; i++) {
                v += (spring.omega * spring.omega * (spring.target - x) - 2 * spring.zeta * spring.omega * v) * h
                x += v * h
            }
            // Land exactly on the target so `running` drops on its own.
            const resting = Math.abs(spring.target - x) <= 0.0004 && Math.abs(v) <= 0.004
            spring.velocity = resting ? 0 : v
            spring.value = resting ? spring.target : x
        }
    }
}
