import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ApplicationWindow {
    id: window
    width: 1320
    height: 840
    minimumWidth: 360
    minimumHeight: 520
    visible: true
    title: "Dhaksha Inventory"
    color: Theme.bg

    Material.theme: Material.Light
    Material.primary: Theme.primary
    Material.accent: Theme.primary
    Material.containerStyle: Material.Filled

    // Swap login <-> role specific home with a soft cross-fade.
    StackView {
        id: stack
        anchors.fill: parent
        initialItem: loginPage
        replaceEnter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.985; to: 1; duration: 320; easing.type: Easing.OutCubic }
            }
        }
        replaceExit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 200 } }
    }
    Component { id: loginPage; LoginPage {} }
    Component { id: customerPage; CustomerPage {} }
    Component { id: officerPage; OfficerPage {} }

    Connections {
        target: Backend
        function onUserChanged() {
            stack.replace(null, !Backend.loggedIn ? loginPage : Backend.isOfficer ? officerPage : customerPage)
        }
        function onSessionExpired() { Theme.error("Your session has expired. Please sign in again.") }
    }

    // ---- toast -------------------------------------------------------------
    Connections {
        target: Theme
        function onToast(message, isError) {
            toastText.text = message
            toast.isError = isError
            toast.shown = true
            toastTimer.restart()
        }
    }
    Rectangle {
        id: toast
        property bool shown: false
        property bool isError: false
        z: 1000
        anchors.horizontalCenter: parent.horizontalCenter
        y: shown ? parent.height - height - 28 : parent.height + 10
        opacity: shown ? 1 : 0
        width: Math.min(parent.width - 32, toastText.implicitWidth + 48)
        height: toastText.implicitHeight + 26
        radius: 12
        color: isError ? Theme.bad : Theme.navy
        Behavior on y { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Text {
            id: toastText
            anchors.centerIn: parent
            width: parent.width - 40
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: "white"; font.pixelSize: 14
        }
        Timer { id: toastTimer; interval: 4200; onTriggered: toast.shown = false }
        TapHandler { onTapped: toast.shown = false }
    }

    // ---- busy overlay (key derivation / sign-in) ----------------------------
    Rectangle {
        anchors.fill: parent
        z: 900
        color: "#990D2440"
        visible: opacity > 0
        opacity: Backend.busy ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        Column {
            anchors.centerIn: parent
            spacing: 16
            BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: Backend.busy; Material.accent: "white" }
            Text { text: Backend.busyText; color: "white"; font.pixelSize: 16 }
        }
    }
}
