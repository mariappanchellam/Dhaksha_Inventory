import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// [-]  n  [+]
Rectangle {
    id: root
    property int value: 1
    property int maximum: 9999
    signal changed(int value)
    implicitWidth: 112; implicitHeight: 36
    radius: 18
    color: "#EAF1FB"
    Row {
        anchors.fill: parent
        RoundButton {
            width: 36; height: 36; padding: 0; flat: true; text: "−"; font.pixelSize: 18
            autoRepeat: true
            onClicked: root.changed(root.value - 1)
        }
        Text {
            width: parent.width - 72; height: parent.height
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            text: root.value; color: Theme.primary; font.pixelSize: 15; font.bold: true
        }
        RoundButton {
            width: 36; height: 36; padding: 0; flat: true; text: "+"; font.pixelSize: 18
            autoRepeat: true
            enabled: root.value < root.maximum
            onClicked: root.changed(root.value + 1)
        }
    }
}
