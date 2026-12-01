import QtQuick

// Part photo (or the generated illustration) with a soft fade-in.
Rectangle {
    id: root
    property var partId: 0
    property string version: ""
    color: "#E9E5DA"
    radius: 10
    clip: true

    Rectangle { // loading shimmer
        visible: img.status !== Image.Ready
        width: parent.width * 0.5; height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#00FFFFFF" }
            GradientStop { position: 0.5; color: "#88FFFFFF" }
            GradientStop { position: 1; color: "#00FFFFFF" }
        }
        NumberAnimation on x { from: -root.width * 0.5; to: root.width; duration: 1100; loops: Animation.Infinite; running: img.status !== Image.Ready }
    }
    Image {
        id: img
        anchors.fill: parent
        source: root.partId ? Backend.partImageUrl(root.partId, root.version) : ""
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 480
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
    }
}
