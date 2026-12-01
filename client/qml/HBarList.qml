import QtQuick
import QtQuick.Layouts

// Ranked horizontal bars: [{name, value, sub}]
ColumnLayout {
    id: root
    property var rows: []
    property color tint: Theme.primary
    property string emptyText: "No data yet"
    signal rowClicked(var row)
    spacing: 10

    readonly property real maxValue: {
        var m = 1
        for (var i = 0; i < rows.length; i++) m = Math.max(m, rows[i].value)
        return m
    }
    Text { visible: root.rows.length === 0; text: root.emptyText; color: Theme.muted; font.pixelSize: 13 }
    Repeater {
        model: root.rows
        delegate: Item {
            id: bar
            required property var modelData
            required property int index
            Layout.fillWidth: true
            implicitHeight: 38
            RowLayout {
                width: parent.width
                Text { text: bar.modelData.name; color: Theme.text; font.pixelSize: 13; elide: Text.ElideRight; Layout.fillWidth: true }
                Text { text: bar.modelData.sub || ""; color: Theme.muted; font.pixelSize: 11 }
                Text { text: bar.modelData.value; color: Theme.text; font.pixelSize: 13; font.bold: true }
            }
            Rectangle {
                y: 24; width: parent.width; height: 8; radius: 4; color: "#ECE8DD"
                Rectangle {
                    height: parent.height; radius: 4; color: root.tint
                    opacity: 1 - bar.index * 0.07
                    width: 0
                    Component.onCompleted: width = Qt.binding(() => parent.width * bar.modelData.value / root.maxValue)
                    Behavior on width { NumberAnimation { duration: 800; easing.type: Easing.OutCubic } }
                }
            }
            TapHandler { onTapped: root.rowClicked(bar.modelData) }
        }
    }
}
