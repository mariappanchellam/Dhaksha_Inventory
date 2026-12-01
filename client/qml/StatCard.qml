import QtQuick
import QtQuick.Layouts

// Dashboard KPI tile with an animated number.
Card {
    id: root
    property string title
    property real value: 0
    property string suffix: ""
    property string hint: ""
    property int decimals: 0
    property color tint: Theme.primary
    property bool clickable: false
    signal clicked()

    property real shown: 0
    onValueChanged: shown = value
    Component.onCompleted: shown = value
    Behavior on shown { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }

    implicitHeight: 118
    scale: clickable && tap.pressed ? 0.97 : (clickable && hover.hovered ? 1.02 : 1)
    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    Rectangle { x: 16; y: 18; width: 4; height: 34; radius: 2; color: root.tint }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        anchors.leftMargin: 30
        spacing: 2
        Text { text: root.title; color: Theme.muted; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
        Text {
            text: Number(root.shown.toFixed(root.decimals)).toLocaleString(Qt.locale("en_IN"), "f", root.decimals) + root.suffix
            color: Theme.text; font.pixelSize: root.shown >= 1000000 ? 24 : 32; font.bold: true
        }
        Text { text: root.hint; color: root.tint; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
        Item { Layout.fillHeight: true }
    }
    HoverHandler { id: hover; enabled: root.clickable; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: root.clickable; onTapped: root.clicked() }
}
