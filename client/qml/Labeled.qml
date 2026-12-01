import QtQuick
import QtQuick.Layouts

// Small caption above a form control.
ColumnLayout {
    property string label
    default property alias content: holder.data
    spacing: 4
    Text { text: parent.label; color: Theme.muted; font.pixelSize: 12; font.weight: Font.Medium }
    Item {
        id: holder
        Layout.fillWidth: true
        implicitHeight: children.length ? children[0].implicitHeight : 0
        implicitWidth: children.length ? children[0].implicitWidth : 0
        onChildrenChanged: if (children.length) { children[0].anchors.left = holder.left; children[0].anchors.right = holder.right }
    }
}
