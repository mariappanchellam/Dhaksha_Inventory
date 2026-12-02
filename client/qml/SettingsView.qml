import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Officer: drop-down lists used in the customer form, and the officer setup code.
Item {
    id: view
    property string inviteCode: ""

    function load() {
        if (!Backend.loggedIn) return
        Backend.call("GET", "/api/meta", null, function (ok, data) {
            if (!ok) return
            types.text = data.customerTypes.join("\n")
            engineers.text = data.serviceEngineers.join("\n")
            inviteCode = data.officerInviteCode || ""
            trackStock.checked = data.trackStock
            approval.checked = data.requireApproval
            showMrp.checked = data.showMrpToCustomers
        })
    }
    function lines(text) { return text.split("\n").map((s) => s.trim()).filter((s) => s !== "") }
    function save(extra) {
        var body = { customerTypes: lines(types.text), serviceEngineers: lines(engineers.text),
                     trackStock: trackStock.checked, showMrpToCustomers: showMrp.checked,
                     requireApproval: approval.checked }
        if (extra) body.rotateInviteCode = true
        Backend.call("PUT", "/api/meta", body, function (ok, data, error) {
            if (!ok) { Theme.error(error); return }
            Theme.notify("Settings saved")
            load()
        })
    }
    Component.onCompleted: load()
    onVisibleChanged: if (visible) load()

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.implicitHeight + 40
        clip: true
        ScrollBar.vertical: ScrollBar {}
        SmoothWheel { flick: flick }
        ColumnLayout {
            id: col
            x: 16; y: 16; width: Math.min(parent.width - 32, 980)
            spacing: 14
            Text { text: "Settings"; color: Theme.text; font.pixelSize: 22; font.bold: true }
            GridLayout {
                Layout.fillWidth: true
                columns: view.width >= 760 ? 2 : 1
                columnSpacing: 14; rowSpacing: 14
                Card {
                    Layout.fillWidth: true; implicitHeight: 330
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 18; spacing: 8
                        Text { text: "Customer types"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        Text { text: "One per line. Shown in the customer's request form."; color: Theme.muted; font.pixelSize: 12 }
                        ScrollView { Layout.fillWidth: true; Layout.fillHeight: true; TextArea { id: types; wrapMode: TextEdit.NoWrap } }
                    }
                }
                Card {
                    Layout.fillWidth: true; implicitHeight: 330
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 18; spacing: 8
                        Text { text: "Service engineers"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        Text { Layout.fillWidth: true; wrapMode: Text.Wrap; text: "One per line. Leave empty to let customers type the engineer's name freely."; color: Theme.muted; font.pixelSize: 12 }
                        ScrollView { Layout.fillWidth: true; Layout.fillHeight: true; TextArea { id: engineers; wrapMode: TextEdit.NoWrap } }
                    }
                }
            }
            Card {
                Layout.fillWidth: true
                implicitHeight: opt.implicitHeight + 28
                ColumnLayout {
                    id: opt
                    x: 18; y: 14; width: parent.width - 36; spacing: 0
                    Text { text: "Options"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                    CheckBox { id: approval; text: "New customer accounts need my approval before they can sign in (recommended on the internet)" }
                    CheckBox { id: showMrp; text: "Show the MRP (excl. GST) to customers. Dealer prices are never shown to them." }
                    CheckBox { id: trackStock; text: "Track stock quantities (reduce stock when a request is dispatched, show low-stock warnings)" }
                }
            }
            Button { text: "Save settings"; highlighted: true; onClicked: view.save(false) }

            Card {
                Layout.fillWidth: true
                implicitHeight: sec.implicitHeight + 36
                ColumnLayout {
                    id: sec
                    x: 18; y: 18; width: parent.width - 36; spacing: 8
                    Text { text: "Security"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                    Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 13
                        text: "Your public key fingerprint:  " + Backend.keyFingerprint }
                    Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 13
                        text: "Officer setup code (needed to create another inventory officer account):" }
                    RowLayout {
                        spacing: 12
                        Rectangle {
                            width: codeText.implicitWidth + 28; height: 40; radius: 8; color: "#EFECE3"
                            TextEdit { id: codeText; anchors.centerIn: parent; readOnly: true; selectByMouse: true; text: view.inviteCode; font.pixelSize: 16; font.bold: true; color: Theme.navy }
                        }
                        Button { text: "Generate a new code"; flat: true; onClicked: view.save(true) }
                    }
                    Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted; font.pixelSize: 12
                        text: "Share this code only with people who should have full inventory access. Generate a new one after each use." }
                }
            }
        }
    }
}
