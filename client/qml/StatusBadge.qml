import QtQuick

Rectangle {
    id: badge
    property string status
    readonly property color tint: Theme.statusColor(status)
    implicitWidth: label.implicitWidth + 30
    implicitHeight: 26
    radius: 13
    color: Qt.rgba(tint.r, tint.g, tint.b, 0.13)
    Behavior on color { ColorAnimation { duration: 250 } }
    Rectangle {
        x: 10; width: 8; height: 8; radius: 4; color: badge.tint
        anchors.verticalCenter: parent.verticalCenter
        SequentialAnimation on opacity {
            running: badge.status === "PENDING" || badge.status === "PROCESSING"
            loops: Animation.Infinite
            NumberAnimation { to: 0.3; duration: 800 }
            NumberAnimation { to: 1; duration: 800 }
        }
    }
    Text {
        id: label
        x: 23
        anchors.verticalCenter: parent.verticalCenter
        text: Theme.statusLabel(badge.status)
        color: badge.tint
        font.pixelSize: 12; font.bold: true
    }
}
