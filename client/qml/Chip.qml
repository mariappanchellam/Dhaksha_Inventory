import QtQuick

// Selectable pill used for filters. Optional counter bubble.
Rectangle {
    id: chip
    property string text
    property bool selected: false
    property int count: -1
    property color tint: Theme.primary
    signal clicked()

    implicitWidth: row.implicitWidth + 28
    implicitHeight: 36
    radius: 18
    color: selected ? tint : (hover.hovered ? Qt.rgba(tint.r, tint.g, tint.b, 0.10) : Theme.card)
    border.color: selected ? tint : Theme.line
    scale: tap.pressed ? 0.95 : 1
    Behavior on color { ColorAnimation { duration: 160 } }
    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8
        Text {
            text: chip.text
            color: chip.selected ? "white" : Theme.text
            font.pixelSize: 13
            font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
        }
        Rectangle {
            visible: chip.count >= 0
            width: Math.max(22, countText.implicitWidth + 12); height: 20; radius: 10
            color: chip.selected ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(chip.tint.r, chip.tint.g, chip.tint.b, 0.14)
            anchors.verticalCenter: parent.verticalCenter
            Text {
                id: countText
                anchors.centerIn: parent
                text: chip.count
                color: chip.selected ? "white" : chip.tint
                font.pixelSize: 11; font.bold: true
            }
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: chip.clicked() }
}
