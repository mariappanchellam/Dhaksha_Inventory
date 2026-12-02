import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Sign-in / sign-up screen with the two separate logins.
Item {
    id: page
    property string role: "customer"        // "customer" | "officer"
    property bool registering: false
    readonly property bool wide: width >= 900

    function submit() {
        errorText.text = ""
        // use the address exactly as it is typed now (not only after Enter was pressed in the field)
        if (Backend.serverUrlEditable) Backend.serverUrl = serverField.text
        if (registering) {
            if (password.text !== password2.text) { errorText.text = "The two passwords do not match."; return }
            Backend.registerAccount({
                username: username.text, fullName: fullName.text, company: company.text,
                email: email.text, phone: phone.text, role: page.role, inviteCode: invite.text
            }, password.text)
        } else {
            Backend.login(username.text, password.text, page.role)
        }
    }

    Connections {
        target: Backend
        function onLoginFailed(message) { errorText.text = message; shake.restart() }
        function onRegistered(name, pendingApproval, keyFingerprint) {
            page.registering = false
            if (pendingApproval) {
                pendingDialog.fingerprint = keyFingerprint
                pendingDialog.open()
                return
            }
            Theme.notify("Account created. Signing you in…")
            Backend.login(name, password.text, page.role)
        }
    }

    Dialog {
        id: pendingDialog
        property string fingerprint
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 460)
        modal: true
        title: "Waiting for approval"
        standardButtons: Dialog.Ok
        contentItem: Column {
            spacing: 12
            Text { width: parent.width; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 14; lineHeight: 1.25
                text: "Dhaksha inventory has to approve your account before you can sign in. Tell them this key fingerprint so they can be sure the account is really yours:" }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: fpText.implicitWidth + 32; height: 44; radius: 8; color: "#E7F0EB"
                TextEdit { id: fpText; anchors.centerIn: parent; readOnly: true; selectByMouse: true; text: pendingDialog.fingerprint; color: Theme.navy; font.pixelSize: 18; font.bold: true }
            }
            Text { width: parent.width; wrapMode: Text.Wrap; color: Theme.muted; font.pixelSize: 12
                text: "After approval sign in with the user name and password you just chose." }
        }
    }

    // ---- brand panel ---------------------------------------------------------
    Rectangle {
        id: brand
        visible: page.wide
        width: page.wide ? Math.min(parent.width * 0.46, 620) : 0
        height: parent.height
        clip: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.navy }
            GradientStop { position: 1; color: "#1F6B4F" }
        }
        Repeater { // slow floating circles
            model: 5
            Rectangle {
                id: bubble
                required property int index
                width: 180 + index * 70; height: width; radius: width / 2
                color: "white"; opacity: 0.045
                x: (index * 137) % Math.max(1, brand.width) - 60
                y: (index * 211) % Math.max(1, brand.height) - 80
                SequentialAnimation on y {
                    loops: Animation.Infinite
                    NumberAnimation { to: bubble.y - 40; duration: 5000 + bubble.index * 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: bubble.y; duration: 5000 + bubble.index * 900; easing.type: Easing.InOutSine }
                }
            }
        }
        ColumnLayout {
            anchors.left: parent.left; anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: 56
            spacing: 18
            Rectangle {
                width: 64; height: 64; radius: 18; color: Theme.accent
                Text { anchors.centerIn: parent; text: "D"; color: "white"; font.pixelSize: 36; font.bold: true }
            }
            Text { text: "Dhaksha\nInventory"; color: "white"; font.pixelSize: 46; font.bold: true; lineHeight: 0.95 }
            Text {
                Layout.fillWidth: true
                text: "Request spare parts from anywhere in the world and follow every request until it is delivered."
                color: "#CFE3D8"; font.pixelSize: 17; wrapMode: Text.Wrap; lineHeight: 1.25
            }
            Item { implicitHeight: 12 }
            Repeater {
                model: ["Pick parts from the illustrated catalogue",
                        "Every request is digitally signed with your private key",
                        "Live status: pending → dispatched → completed"]
                RowLayout {
                    required property string modelData
                    spacing: 12
                    Rectangle { width: 22; height: 22; radius: 11; color: "#2BFFFFFF"
                        Text { anchors.centerIn: parent; text: "✓"; color: "white"; font.pixelSize: 12 } }
                    Text { text: parent.modelData; color: "white"; font.pixelSize: 15 }
                }
            }
        }
    }

    // ---- form ----------------------------------------------------------------
    Flickable {
        anchors.left: brand.right; anchors.right: parent.right
        anchors.top: parent.top; anchors.bottom: parent.bottom
        contentHeight: Math.max(height, form.implicitHeight + 64)
        clip: true
        ScrollBar.vertical: ScrollBar {}

        Card {
            id: form
            width: Math.min(parent.width - 32, 440)
            implicitHeight: col.implicitHeight + 64
            anchors.centerIn: parent
            transform: Translate { id: shakeX }
            SequentialAnimation {
                id: shake
                NumberAnimation { target: shakeX; property: "x"; to: -10; duration: 50 }
                NumberAnimation { target: shakeX; property: "x"; to: 10; duration: 80 }
                NumberAnimation { target: shakeX; property: "x"; to: -6; duration: 70 }
                NumberAnimation { target: shakeX; property: "x"; to: 0; duration: 60 }
            }

            ColumnLayout {
                id: col
                anchors.fill: parent
                anchors.margins: 32
                spacing: 14

                Text {
                    visible: !page.wide
                    text: "Dhaksha Inventory"; color: Theme.navy; font.pixelSize: 24; font.bold: true
                }
                Text {
                    text: page.registering ? "Create your account" : "Sign in"
                    color: Theme.text; font.pixelSize: 26; font.bold: true
                }

                // two different logins
                Rectangle {
                    Layout.fillWidth: true
                    height: 46; radius: 12; color: "#ECE8DD"
                    Rectangle {
                        width: parent.width / 2 - 4; height: parent.height - 8; y: 4; radius: 9
                        x: page.role === "customer" ? 4 : parent.width / 2
                        color: page.role === "customer" ? Theme.primary : Theme.navy
                        Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 260 } }
                    }
                    Row {
                        anchors.fill: parent
                        Repeater {
                            model: [{ key: "customer", label: "Customer" }, { key: "officer", label: "Inventory Officer" }]
                            Item {
                                required property var modelData
                                width: parent.width / 2; height: parent.height
                                Text {
                                    anchors.centerIn: parent
                                    text: parent.modelData.label
                                    color: page.role === parent.modelData.key ? "white" : Theme.muted
                                    font.pixelSize: 14; font.weight: Font.DemiBold
                                    Behavior on color { ColorAnimation { duration: 200 } }
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { page.role = parent.modelData.key; errorText.text = "" } }
                            }
                        }
                    }
                }

                TextField { id: fullName; visible: page.registering; Layout.fillWidth: true; placeholderText: "Full name"; maximumLength: 80 }
                TextField { id: company; visible: page.registering; Layout.fillWidth: true; placeholderText: page.role === "officer" ? "Department (optional)" : "Company / organisation"; maximumLength: 120 }
                RowLayout {
                    visible: page.registering
                    Layout.fillWidth: true
                    spacing: 10
                    TextField { id: email; Layout.fillWidth: true; placeholderText: "Email"; maximumLength: 120; inputMethodHints: Qt.ImhEmailCharactersOnly }
                    TextField { id: phone; Layout.preferredWidth: 150; placeholderText: "Phone"; maximumLength: 30; inputMethodHints: Qt.ImhDialableCharactersOnly }
                }
                TextField {
                    id: username
                    Layout.fillWidth: true
                    placeholderText: "User name"
                    text: Backend.lastUsername
                    maximumLength: 32
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onAccepted: password.forceActiveFocus()
                }
                TextField {
                    id: password
                    Layout.fillWidth: true
                    placeholderText: page.registering ? "Password (10+ characters)" : "Password"
                    echoMode: TextInput.Password
                    onAccepted: page.registering ? password2.forceActiveFocus() : page.submit()
                }
                TextField {
                    id: password2
                    visible: page.registering
                    Layout.fillWidth: true
                    placeholderText: "Repeat password"
                    echoMode: TextInput.Password
                    onAccepted: page.submit()
                }
                TextField {
                    id: invite
                    visible: page.registering && page.role === "officer"
                    Layout.fillWidth: true
                    placeholderText: "Officer setup code (shown by the server)"
                }
                Text {
                    visible: page.registering
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: Theme.muted; font.pixelSize: 12; lineHeight: 1.2
                    text: "Your password never leaves this device. It is turned into a private key here; the server only receives the matching public key. There is no password reset, so keep it safe."
                }
                Text {
                    id: errorText
                    visible: text !== ""
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: Theme.bad; font.pixelSize: 13
                }
                Button {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    highlighted: true
                    Material.accent: page.role === "customer" ? Theme.primary : Theme.navy
                    text: page.registering ? "Create account" : (page.role === "customer" ? "Sign in as customer" : "Sign in as inventory officer")
                    font.pixelSize: 15
                    enabled: !Backend.busy
                    onClicked: page.submit()
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: page.registering ? "Already have an account?  <b>Sign in</b>" : "New here?  <b>Create an account</b>"
                    textFormat: Text.StyledText
                    color: Theme.primary; font.pixelSize: 14
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { page.registering = !page.registering; errorText.text = "" } }
                }
                TextField {
                    id: serverField
                    visible: Backend.serverUrlEditable
                    Layout.fillWidth: true
                    placeholderText: "Server address, e.g. http://15.0.0.1:8090"
                    text: Backend.serverUrl
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onEditingFinished: Backend.serverUrl = text
                }
            }
        }
    }
}
