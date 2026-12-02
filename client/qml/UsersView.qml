import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Officer: everyone who can sign in, with their public-key fingerprint.
Item {
    id: view
    property var users: []
    signal openRequests(var preset)
    signal pendingChanged(int n)

    function load() {
        if (!Backend.loggedIn) return
        Backend.call("GET", "/api/users", null, function (ok, data) {
            if (!ok) return
            users = data.users
            var n = 0
            for (var i = 0; i < users.length; i++) if (!users[i].approved && users[i].status === "active") n++
            pendingChanged(n)
        })
    }
    function setStatus(user, status) {
        Backend.call("POST", "/api/users/" + user.id + "/status", { status: status }, function (ok, data, error) {
            if (!ok) { Theme.error(error); return }
            Theme.notify(user.fullName + (status === "blocked" ? " has been blocked" : " can sign in again"))
            load()
        })
    }
    Component.onCompleted: load()
    onVisibleChanged: if (visible) load()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12
        ColumnLayout {
            spacing: 0
            Text { text: "Users"; color: Theme.text; font.pixelSize: 22; font.bold: true }
            Text { text: view.users.length + " accounts · the server stores only each user's public key · compare the key fingerprint with the customer before approving"; color: Theme.muted; font.pixelSize: 13 }
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            model: view.users
            flickDeceleration: 2200
            ScrollBar.vertical: ScrollBar {}
            SmoothWheel { flick: list }
            delegate: Card {
                id: row
                required property var modelData
                width: list.width - 12
                height: 84
                RowLayout {
                    anchors.fill: parent; anchors.margins: 14; spacing: 14
                    Rectangle {
                        width: 48; height: 48; radius: 24
                        color: row.modelData.role === "officer" ? Theme.navy : Theme.primary
                        Text { anchors.centerIn: parent; text: row.modelData.fullName.charAt(0).toUpperCase(); color: "white"; font.pixelSize: 20; font.bold: true }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        RowLayout {
                            spacing: 8
                            Text { text: row.modelData.fullName; color: Theme.text; font.pixelSize: 15; font.bold: true }
                            Rectangle {
                                width: roleText.implicitWidth + 14; height: 20; radius: 10
                                color: row.modelData.role === "officer" ? "#E7F0EB" : "#E7F0EB"
                                Text { id: roleText; anchors.centerIn: parent; text: row.modelData.role === "officer" ? "Inventory officer" : "Customer"; color: Theme.navy; font.pixelSize: 10; font.bold: true }
                            }
                            Rectangle {
                                visible: !row.modelData.approved
                                width: waitText.implicitWidth + 14; height: 20; radius: 10; color: "#FFF4E5"
                                Text { id: waitText; anchors.centerIn: parent; text: "Waiting for approval"; color: Theme.accent; font.pixelSize: 10; font.bold: true }
                            }
                            Rectangle {
                                visible: row.modelData.status === "blocked"
                                width: 62; height: 20; radius: 10; color: "#FDECEC"
                                Text { anchors.centerIn: parent; text: "Blocked"; color: Theme.bad; font.pixelSize: 10; font.bold: true }
                            }
                        }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.muted; font.pixelSize: 12
                            text: "@" + row.modelData.username + (row.modelData.company ? "  ·  " + row.modelData.company : "") + (row.modelData.email ? "  ·  " + row.modelData.email : "") + (row.modelData.phone ? "  ·  " + row.modelData.phone : "") }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.muted; font.pixelSize: 11
                            text: "Public key " + row.modelData.keyFingerprint + "  ·  joined " + Theme.fmtDateTime(row.modelData.createdAt) }
                    }
                    Text {
                        visible: row.modelData.role === "customer" && list.width > 700
                        text: row.modelData.requestCount + " requests" + (row.modelData.pendingCount > 0 ? " · " + row.modelData.pendingCount + " pending" : "")
                        color: Theme.text; font.pixelSize: 13
                    }
                    Button {
                        visible: !row.modelData.approved
                        text: "Approve"; highlighted: true
                        onClicked: Backend.call("POST", "/api/users/" + row.modelData.id + "/approve", {}, function (ok, data, error) {
                            if (!ok) { Theme.error(error); return }
                            Theme.notify(row.modelData.fullName + " can sign in now")
                            view.load()
                        })
                    }
                    Button { visible: row.modelData.role === "customer" && row.modelData.approved; text: "View requests"; flat: true
                        onClicked: view.openRequests({ status: "", customerId: row.modelData.id }) }
                    Button {
                        visible: row.modelData.id !== Backend.user.id
                        text: row.modelData.status === "blocked" ? "Unblock" : "Block"
                        flat: true
                        Material.foreground: row.modelData.status === "blocked" ? Theme.good : Theme.bad
                        onClicked: view.setStatus(row.modelData, row.modelData.status === "blocked" ? "active" : "blocked")
                    }
                }
            }
        }
    }
}
