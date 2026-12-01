import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Date input with a calendar popup. value is "" or "yyyy-MM-dd".
Item {
    id: root
    property string value: ""
    property string label: "Date"
    property bool clearable: false
    implicitWidth: 170
    implicitHeight: field.implicitHeight

    function pad(n) { return n < 10 ? "0" + n : "" + n }

    TextField {
        id: field
        anchors.fill: parent
        readOnly: true
        placeholderText: root.label
        text: Theme.fmtDate(root.value)
        rightPadding: root.clearable && root.value ? 40 : 12
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            var d = root.value ? root.value.split("-") : null
            var now = new Date()
            grid.year = d ? parseInt(d[0], 10) : now.getFullYear()
            grid.month = d ? parseInt(d[1], 10) - 1 : now.getMonth()
            popup.open()
        }
    }
    ToolButton {
        visible: root.clearable && root.value !== ""
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        text: "✕"; font.pixelSize: 12
        width: 36; height: 36
        onClicked: root.value = ""
    }

    Popup {
        id: popup
        y: root.height + 4
        padding: 12
        modal: false
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150 } }
        contentItem: ColumnLayout {
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                ToolButton { text: "‹"; font.pixelSize: 20; onClicked: { if (grid.month === 0) { grid.month = 11; grid.year-- } else grid.month-- } }
                Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: grid.title
                    font.bold: true
                }
                ToolButton { text: "›"; font.pixelSize: 20; onClicked: { if (grid.month === 11) { grid.month = 0; grid.year++ } else grid.month++ } }
            }
            DayOfWeekRow {
                Layout.fillWidth: true
                locale: grid.locale
                delegate: Label {
                    required property string shortName
                    text: shortName
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.muted; font.pixelSize: 11
                }
            }
            MonthGrid {
                id: grid
                Layout.fillWidth: true
                locale: Qt.locale("en_GB")
                delegate: Rectangle {
                    id: cell
                    required property var model
                    readonly property string iso: model.year + "-" + root.pad(model.month + 1) + "-" + root.pad(model.day)
                    readonly property bool inMonth: model.month === grid.month
                    implicitWidth: 36; implicitHeight: 34; radius: 17
                    color: iso === root.value ? Theme.primary : (cellHover.hovered && inMonth ? "#E6EEF9" : "transparent")
                    border.color: model.today && iso !== root.value ? Theme.accent : "transparent"
                    Label {
                        anchors.centerIn: parent
                        text: cell.model.day
                        opacity: cell.inMonth ? 1 : 0.3
                        color: cell.iso === root.value ? "white" : Theme.text
                        font.pixelSize: 13
                    }
                    HoverHandler { id: cellHover }
                    TapHandler { onTapped: { root.value = cell.iso; popup.close() } }
                }
            }
        }
    }
}
