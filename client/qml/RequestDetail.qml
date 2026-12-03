import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Read-only view of one request (+ status actions for the inventory officer).
Dialog {
    id: dialog
    property bool officer: false
    property var req: null
    property bool saving: false
    property bool trackStock: false
    signal changed()

    // Plain-text version for WhatsApp / e-mail (same layout as the offline request page).
    function asText() {
        var r = req, lines = ["SPARES REQUEST " + r.requestNo, "Ticket: " + r.crmTicket, "Engineer: " + r.serviceEngineer,
                              "Drone Serial No: " + r.droneSerial, "Location: " + r.location,
                              "Delivery address: " + String(r.deliveryAddress).replace(/\n/g, ", "), "Contact phone: " + r.contactPhone, "Urgency: " + r.urgency,
                              "Customer type: " + r.customerType, "Date: " + Theme.fmtDate(r.requestDate), "Status: " + Theme.statusLabel(r.status), ""]
        for (var i = 0; i < r.items.length; i++)
            lines.push((i + 1) + ". " + r.items[i].partNo + " - " + r.items[i].partName + " x " + r.items[i].qty + "  [" + warrantyLabel(r.items[i].warrantyType) + "]")
        if (r.remarks) lines.push("", "Remarks: " + r.remarks)
        return lines.join("\n")
    }
    function asCsv() {
        var r = req, rows = [["Request no", "Ticket", "Drone serial", "Engineer", "Location", "Urgency", "Customer type", "Date", "Status", "Part code", "Description", "Qty", "Warranty type", "Delivery address", "Contact phone", "Remarks"]]
        for (var i = 0; i < r.items.length; i++)
            rows.push([r.requestNo, r.crmTicket, r.droneSerial, r.serviceEngineer, r.location, r.urgency, r.customerType, r.requestDate, r.status,
                       r.items[i].partNo, r.items[i].partName, r.items[i].qty, warrantyLabel(r.items[i].warrantyType),
                       r.deliveryAddress, r.contactPhone, r.remarks])
        return rows.map(function (x) { return x.map(Theme.csvCell).join(",") }).join("\r\n")
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent.width - 24, 880)
    height: Math.min(parent.height - 24, 800)
    modal: true
    padding: 0
    topPadding: 0
    bottomPadding: 0
    background: Rectangle { radius: 16; color: Theme.card }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 }
        NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 260; easing.type: Easing.OutCubic }
    }

    // Fetches the request again without closing or scrolling the dialog.
    function reload() {
        Backend.call("GET", "/api/requests/" + req.id, null, function (ok, data, error) {
            if (ok) req = data.request
        })
    }
    readonly property bool warrantyEditable: officer && req !== null && req.status !== "COMPLETED" && req.status !== "REJECTED"
    function warrantyLabel(t) { return t === "ZA" ? "ZA-FOC" : "ZB-Paid" }
    // partId 0 = every line of the request
    function setWarranty(partId, type) {
        Backend.call("POST", "/api/requests/" + req.id + "/warranty", { partId: partId, type: type }, function (ok, data, error) {
            if (!ok) { Theme.error(error); return }
            dialog.reload()
            dialog.changed()
        })
    }
    function show(id) {
        req = null
        note.text = ""; courier.text = ""; tracking.text = ""
        open()
        Backend.call("GET", "/api/meta", null, function (ok, data) { if (ok) trackStock = data.trackStock })
        Backend.call("GET", "/api/requests/" + id, null, function (ok, data, error) {
            if (!ok) { Theme.error(error); close(); return }
            req = data.request
            courier.text = req.courier; tracking.text = req.trackingNo
        })
    }
    function setStatus(status) {
        saving = true
        Backend.call("POST", "/api/requests/" + req.id + "/status",
                     { status: status, note: note.text, courier: courier.text, trackingNo: tracking.text },
                     function (ok, data, error) {
            saving = false
            if (!ok) { Theme.error(error); return }
            Theme.notify(req.requestNo + " is now " + Theme.statusLabel(status).toLowerCase())
            note.text = ""
            dialog.changed()
            dialog.show(req.id)
        })
    }
    readonly property var nextStates: !req ? [] : req.status === "PENDING" ? ["PROCESSING", "DISPATCHED", "COMPLETED", "REJECTED"]
                                     : req.status === "PROCESSING" ? ["DISPATCHED", "COMPLETED", "REJECTED"]
                                     : req.status === "DISPATCHED" ? ["COMPLETED"] : []
    function actionLabel(s) {
        return s === "PROCESSING" ? "Start processing" : s === "DISPATCHED" ? "Mark dispatched"
             : s === "COMPLETED" ? "Mark delivered / completed" : "Reject"
    }

    contentItem: Item {
        BusyIndicator { anchors.centerIn: parent; running: dialog.req === null }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0
            visible: dialog.req !== null

            // header
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 76
                color: Theme.navy
                topLeftRadius: 16; topRightRadius: 16
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 24; anchors.rightMargin: 12; spacing: 14
                    ColumnLayout {
                        spacing: 0
                        Text { text: dialog.req ? dialog.req.requestNo : ""; color: "white"; font.pixelSize: 22; font.bold: true }
                        Text { text: dialog.req ? "Submitted " + Theme.fmtDateTime(dialog.req.createdAt) : ""; color: "#BFD3C8"; font.pixelSize: 12 }
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        radius: 15; implicitHeight: 30; implicitWidth: hb.implicitWidth + 4; color: "white"
                        StatusBadge { id: hb; anchors.centerIn: parent; status: dialog.req ? dialog.req.status : "" }
                    }
                    ToolButton { text: "✕"; Material.foreground: "white"; onClicked: dialog.close() }
                }
            }

            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: body.implicitHeight + 40
                clip: true
                flickDeceleration: 2200
                ScrollBar.vertical: ScrollBar {}
                SmoothWheel { flick: flick }

                ColumnLayout {
                    id: body
                    x: 24; y: 20; width: parent.width - 48
                    spacing: 18

                    // facts
                    GridLayout {
                        Layout.fillWidth: true
                        columns: dialog.width > 640 ? 3 : 2
                        columnSpacing: 20; rowSpacing: 14
                        Repeater {
                            model: !dialog.req ? [] : [
                                { k: "Customer", v: dialog.req.customerName + (dialog.req.customerCompany ? "\n" + dialog.req.customerCompany : "") },
                                { k: "Request date", v: Theme.fmtDate(dialog.req.requestDate) },
                                { k: "Ticket number", v: dialog.req.crmTicket },
                                { k: "Engineer name", v: dialog.req.serviceEngineer },
                                { k: "Drone serial no.", v: dialog.req.droneSerial || "—" },
                                { k: "Location", v: dialog.req.location || "—" },
                                { k: "Delivery address", v: dialog.req.deliveryAddress || "— (not given)" },
                                { k: "Contact phone at delivery", v: dialog.req.contactPhone || "—" },
                                { k: "Urgency", v: dialog.req.urgency },
                                { k: "Customer type", v: dialog.req.customerType },
                                { k: "Courier / tracking", v: (dialog.req.courier || "—") + (dialog.req.trackingNo ? "  ·  " + dialog.req.trackingNo : "") },
                                { k: "Handled by", v: dialog.req.handledBy || "—" }
                            ]
                            ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignTop
                                spacing: 2
                                Text { text: parent.modelData.k; color: Theme.muted; font.pixelSize: 12 }
                                Text { Layout.fillWidth: true; text: parent.modelData.v; color: Theme.text; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.Wrap }
                            }
                        }
                    }
                    Rectangle {
                        visible: dialog.req && dialog.req.remarks !== ""
                        Layout.fillWidth: true; radius: 10; color: "#F7F5EF"
                        implicitHeight: remarksText.implicitHeight + 24
                        Text { id: remarksText; x: 14; y: 12; width: parent.width - 28; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 13
                            text: dialog.req ? "Customer remarks:  " + dialog.req.remarks : "" }
                    }
                    Rectangle {
                        visible: dialog.req && dialog.req.officerNote !== ""
                        Layout.fillWidth: true; radius: 10; color: "#FFF6EA"
                        implicitHeight: noteText.implicitHeight + 24
                        Text { id: noteText; x: 14; y: 12; width: parent.width - 28; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 13
                            text: dialog.req ? "Note from Dhaksha inventory:  " + dialog.req.officerNote : "" }
                    }

                    // items
                    RowLayout {
                        visible: dialog.warrantyEditable
                        Layout.fillWidth: true; spacing: 8
                        Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted; font.pixelSize: 12
                            text: "Warranty type per item:  ZA-FOC = free of cost (₹ 0)  ·  ZB-Paid = charged at the list price" }
                        Button { text: "All ZA-FOC"; flat: true; onClicked: dialog.setWarranty(0, "ZA") }
                        Button { text: "All ZB-Paid"; flat: true; onClicked: dialog.setWarranty(0, "ZB") }
                    }
                    Text { text: dialog.req ? "Spares requested  (" + dialog.req.itemCount + " parts · qty " + dialog.req.totalQty + (dialog.req.totalValue !== undefined ? " · MRP value " + Theme.money(dialog.req.totalValue) : "") + ")" : ""; color: Theme.text; font.pixelSize: 16; font.bold: true }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Repeater {
                            model: dialog.req ? dialog.req.items : []
                            Rectangle {
                                id: item
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 68; radius: 12; color: "#F7F5EF"
                                RowLayout {
                                    anchors.fill: parent; anchors.margins: 8; spacing: 12
                                    PartImage { Layout.preferredWidth: 70; Layout.preferredHeight: 52; partId: item.modelData.partId; version: item.modelData.partUpdatedAt }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 0
                                        Text { Layout.fillWidth: true; text: item.modelData.partName; color: Theme.text; font.pixelSize: 14; font.bold: true; elide: Text.ElideRight }
                                        Text { text: item.modelData.partNo + (item.modelData.hsn ? "  ·  HSN " + item.modelData.hsn : ""); color: Theme.muted; font.pixelSize: 12 }
                                    }
                                    Text {
                                        visible: item.modelData.unitPrice !== undefined
                                        text: !visible ? "" : item.modelData.warrantyType === "ZA" ? Theme.money(0)
                                              : Theme.money(item.modelData.unitPrice * item.modelData.qty)
                                        color: item.modelData.warrantyType === "ZA" ? Theme.good : Theme.text; font.pixelSize: 13; font.bold: true
                                    }
                                    Row {
                                        visible: dialog.warrantyEditable
                                        spacing: 4
                                        Repeater {
                                            model: ["ZA", "ZB"]
                                            Chip {
                                                required property string modelData
                                                implicitHeight: 30
                                                text: dialog.warrantyLabel(modelData)
                                                tint: modelData === "ZA" ? Theme.good : Theme.primary
                                                selected: item.modelData.warrantyType === modelData
                                                onClicked: if (!selected) dialog.setWarranty(item.modelData.partId, modelData)
                                            }
                                        }
                                    }
                                    Rectangle {
                                        visible: !dialog.warrantyEditable
                                        implicitWidth: wt.implicitWidth + 16; implicitHeight: 24; radius: 12
                                        color: item.modelData.warrantyType === "ZA" ? "#E3F5EC" : "#E7F0EB"
                                        Text { id: wt; anchors.centerIn: parent; text: dialog.warrantyLabel(item.modelData.warrantyType)
                                            color: item.modelData.warrantyType === "ZA" ? Theme.good : Theme.primary; font.pixelSize: 11; font.bold: true }
                                    }
                                    Text {
                                        visible: dialog.officer && dialog.trackStock
                                        text: "stock " + item.modelData.stockQty
                                        color: item.modelData.stockQty >= item.modelData.qty ? Theme.good : Theme.bad; font.pixelSize: 12
                                    }
                                    Text { text: item.modelData.qty + " " + item.modelData.unit; color: Theme.text; font.pixelSize: 16; font.bold: true; Layout.rightMargin: 8 }
                                }
                            }
                        }
                    }

                    // digital signature
                    Rectangle {
                        Layout.fillWidth: true; radius: 12
                        readonly property bool valid: dialog.req && dialog.req.signatureValid
                        color: valid ? "#EAF7F0" : "#FDECEC"
                        border.color: valid ? "#BFE5D0" : "#F3BDBD"
                        implicitHeight: sigCol.implicitHeight + 24
                        Column {
                            id: sigCol
                            x: 14; y: 12; width: parent.width - 28; spacing: 3
                            Text {
                                text: parent.parent.valid ? "✓  Digital signature verified" : "✕  SIGNATURE CHECK FAILED - the stored request does not match what the customer signed"
                                color: parent.parent.valid ? Theme.good : Theme.bad; font.pixelSize: 14; font.bold: true
                                width: parent.width; wrapMode: Text.Wrap
                            }
                            Text {
                                width: parent.width; wrapMode: Text.WrapAnywhere; color: Theme.muted; font.pixelSize: 11
                                text: dialog.req ? "Signed by " + dialog.req.customerUsername + " · public key " + dialog.req.keyFingerprint
                                                   + "\nSignature " + dialog.req.signatureHex.substring(0, 48) + "…" : ""
                            }
                        }
                    }

                    // history
                    Text { text: "History"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Repeater {
                            model: dialog.req ? dialog.req.events : []
                            RowLayout {
                                id: ev
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 12
                                Item {
                                    Layout.preferredWidth: 16; Layout.fillHeight: true
                                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 2; height: parent.height; color: Theme.line
                                        visible: ev.index < dialog.req.events.length - 1; y: 10 }
                                    Rectangle { y: 4; width: 14; height: 14; radius: 7; color: Theme.statusColor(ev.modelData.toStatus); x: 1 }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; Layout.bottomMargin: 14; spacing: 1
                                    Text { text: Theme.statusLabel(ev.modelData.toStatus) + "  ·  " + ev.modelData.actor; color: Theme.text; font.pixelSize: 13; font.bold: true }
                                    Text { text: Theme.fmtDateTime(ev.modelData.at); color: Theme.muted; font.pixelSize: 11 }
                                    Text { visible: text !== ""; Layout.fillWidth: true; text: ev.modelData.note; color: Theme.text; font.pixelSize: 13; wrapMode: Text.Wrap }
                                }
                            }
                        }
                    }
                }
            }

            // footer
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: footCol.implicitHeight + 28
                color: "#F7F5EF"
                bottomLeftRadius: 16; bottomRightRadius: 16
                Rectangle { width: parent.width; height: 1; color: Theme.line }
                ColumnLayout {
                    id: footCol
                    x: 20; y: 14; width: parent.width - 40
                    spacing: 10
                    Text {
                        visible: !dialog.officer
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        text: "Submitted requests are locked and cannot be edited. Contact Dhaksha inventory if something needs to change."
                        color: Theme.muted; font.pixelSize: 12
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Button { text: "Copy request"; flat: true; onClicked: { Backend.copyText(dialog.asText()); Theme.notify("Copied. Paste it into WhatsApp or e-mail.") } }
                        Button { text: "Download CSV"; flat: true; onClicked: Backend.saveTextFile("spares_" + dialog.req.requestNo + ".csv", dialog.asCsv()) }
                        Item { Layout.fillWidth: true }
                    }
                    RowLayout {
                        visible: dialog.officer && dialog.nextStates.length > 0
                        Layout.fillWidth: true; spacing: 10
                        TextField { id: note; Layout.fillWidth: true; placeholderText: "Note to the customer (required when rejecting)"; maximumLength: 500 }
                        TextField { id: courier; Layout.preferredWidth: 150; placeholderText: "Courier"; maximumLength: 80 }
                        TextField { id: tracking; Layout.preferredWidth: 170; placeholderText: "Tracking / docket no."; maximumLength: 80 }
                    }
                    Flow {
                        visible: dialog.officer
                        Layout.fillWidth: true
                        spacing: 10
                        layoutDirection: Qt.RightToLeft
                        Repeater {
                            model: dialog.nextStates
                            Button {
                                required property string modelData
                                text: dialog.actionLabel(modelData)
                                highlighted: modelData !== "REJECTED"
                                flat: modelData === "REJECTED"
                                Material.accent: Theme.statusColor(modelData)
                                Material.foreground: modelData === "REJECTED" ? Theme.bad : undefined
                                enabled: !dialog.saving
                                onClicked: dialog.setStatus(modelData)
                            }
                        }
                        Text {
                            visible: dialog.nextStates.length === 0
                            text: "This request is closed."
                            color: Theme.muted; font.pixelSize: 13
                        }
                    }
                }
            }
        }
    }
}
