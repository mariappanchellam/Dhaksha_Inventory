import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Application header: brand, navigation tabs, signed-in user, sign out.
Rectangle {
    id: bar
    property var tabs: []
    property int currentIndex: 0
    property var badges: ({})          // tab index -> number shown in a bubble
    readonly property bool compact: width < 980
    signal selected(int index)

    implicitHeight: compact ? 108 : 64
    color: Theme.navy

    RowLayout {
        id: top
        x: 18; width: parent.width - 30; height: 64
        spacing: 12
        Rectangle {
            width: 36; height: 36; radius: 10; color: Theme.accent
            Text { anchors.centerIn: parent; text: "D"; color: "white"; font.pixelSize: 20; font.bold: true }
        }
        Text { text: "Dhaksha Inventory"; color: "white"; font.pixelSize: 18; font.bold: true }
        Item { id: inlineSlot; Layout.fillWidth: true; Layout.fillHeight: true; Layout.leftMargin: 18 }
        Column {
            visible: bar.width > 560
            Text { anchors.right: parent.right; text: Backend.user.fullName || ""; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold }
            Text {
                anchors.right: parent.right
                text: (Backend.isOfficer ? "Inventory Officer" : (Backend.user.company || "Customer")) + "  ·  key " + Backend.keyFingerprint
                color: "#A9C2B5"; font.pixelSize: 11
            }
        }
        Button {
            text: "Sign out"
            flat: true
            Material.foreground: "white"
            onClicked: Backend.logout()
        }
    }

    ListView {
        id: tabList
        parent: bar.compact ? bar : inlineSlot
        x: bar.compact ? 12 : 0
        y: bar.compact ? 64 : 0
        width: bar.compact ? bar.width - 24 : inlineSlot.width
        height: bar.compact ? 44 : inlineSlot.height
        orientation: ListView.Horizontal
        clip: true
        spacing: 4
        model: bar.tabs
        delegate: Item {
            id: tab
            required property string modelData
            required property int index
            readonly property bool current: bar.currentIndex === index
            readonly property int badge: bar.badges[index] || 0
            width: tabRow.implicitWidth + 28
            height: tabList.height
            Rectangle {
                anchors.centerIn: parent
                width: parent.width; height: 38; radius: 10
                color: tab.current ? "#26FFFFFF" : (tabHover.hovered ? "#14FFFFFF" : "transparent")
                Behavior on color { ColorAnimation { duration: 160 } }
            }
            Row {
                id: tabRow
                anchors.centerIn: parent
                spacing: 8
                Text {
                    text: tab.modelData
                    color: tab.current ? "white" : "#BFD3C8"
                    font.pixelSize: 14; font.weight: tab.current ? Font.Bold : Font.Medium
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    visible: tab.badge > 0
                    width: Math.max(20, badgeText.implicitWidth + 10); height: 20; radius: 10; color: Theme.accent
                    anchors.verticalCenter: parent.verticalCenter
                    Text { id: badgeText; anchors.centerIn: parent; text: tab.badge; color: "white"; font.pixelSize: 11; font.bold: true }
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                width: tab.current ? parent.width - 24 : 0; height: 3; radius: 2; color: Theme.accent
                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            }
            HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: bar.selected(tab.index) }
        }
    }
}
