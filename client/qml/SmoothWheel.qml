import QtQuick

// Gives mouse-wheel scrolling the same fluid, animated feel as touch flicking.
// Usage: put `SmoothWheel { flick: myListView }` inside any Flickable.
Item {
    id: root
    required property Flickable flick
    anchors.fill: parent

    NumberAnimation {
        id: glide
        target: root.flick
        property: "contentY"
        duration: 420
        easing.type: Easing.OutCubic
    }
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse
        onWheel: (event) => {
            var f = root.flick
            var min = f.originY - f.topMargin
            var max = Math.max(min, f.originY + f.contentHeight - f.height + f.bottomMargin)
            var from = glide.running ? glide.to : f.contentY
            var to = Math.max(min, Math.min(max, from - event.angleDelta.y * 1.3))
            glide.stop()
            glide.from = f.contentY
            glide.to = to
            glide.start()
        }
    }
}
