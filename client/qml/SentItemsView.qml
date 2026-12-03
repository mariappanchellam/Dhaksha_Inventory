import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Ledger of every item that left the inventory (dispatched or completed requests).
Item {
    id: view
    property var rows: []
    property var byPart: []
    property var totals: ({ qty: 0, requests: 0, parts: 0, customers: 0, value: 0 })
    property var customers: [{ text: "All customers", value: 0 }]
    property bool summary: false
    readonly property var widths: [150, 130, 0, 180, 70, 110, 190, 120, 150]   // 0 = stretch

    function load() {
        if (!Backend.loggedIn) return
        Backend.call("GET", "/api/sent-items" + Theme.query({ search: search.text.trim(), from: fromDate.value, to: toDate.value, customerId: customerBox.currentValue }),
                     null, function (ok, data, error) {
            if (!ok) return
            rows = data.rows; byPart = data.byPart; totals = data.totals
        })
    }
    function loadCustomers() {
        Backend.call("GET", "/api/users", null, function (ok, data) {
            if (!ok) return
            var list = [{ text: "All customers", value: 0 }]
            for (var i = 0; i < data.users.length; i++)
                if (data.users[i].role === "customer") list.push({ text: data.users[i].fullName, value: data.users[i].id })
            customers = list
        })
    }
    function exportCsv() {
        var lines = ["Sent on,Request no,Status,Customer,Company,Part code,Description,Category,HSN,GST %,Qty,Unit,Warranty type,MRP (exc. GST),Value,Customer type,Ticket,Drone serial,Engineer,Location,Delivery address,Contact phone,Urgency,Courier,Tracking no"]
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i]
            lines.push([Theme.fmtDateTime(r.sentAt), r.requestNo, r.status, r.customerName, r.customerCompany, r.partNo, r.partName, r.category,
                        r.hsn, r.gstRate, r.qty, r.unit, r.warrantyType === "ZA" ? "ZA-FOC" : "ZB-Paid", r.unitPrice.toFixed(2), r.lineValue.toFixed(2),
                        r.customerType, r.crmTicket, r.droneSerial, r.serviceEngineer, r.location, r.deliveryAddress, r.contactPhone,
                        r.urgency, r.courier, r.trackingNo].map(Theme.csvCell).join(","))
        }
        Backend.saveTextFile("dhaksha-sent-items-" + Backend.today() + ".csv", lines.join("\r\n"))
    }
    Component.onCompleted: { loadCustomers(); load() }
    onVisibleChanged: if (visible) { loadCustomers(); load() }
    Timer { id: debounce; interval: 260; onTriggered: view.load() }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 0
                Text { text: "Items sent from inventory"; color: Theme.text; font.pixelSize: 22; font.bold: true }
                Text { color: Theme.muted; font.pixelSize: 13
                    text: view.totals.qty + " items · " + view.totals.parts + " different parts · " + view.totals.requests + " requests · " + view.totals.customers + " customers · MRP value " + Theme.money(view.totals.value) }
            }
            Item { Layout.fillWidth: true }
            Button { text: "Export CSV (Excel)"; highlighted: true; enabled: view.rows.length > 0; onClicked: view.exportCsv() }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 10
            TextField { id: search; width: 260; placeholderText: "Search part, ticket, drone serial, customer"; onTextChanged: debounce.restart() }
            ComboBox { id: customerBox; width: 220; model: view.customers; textRole: "text"; valueRole: "value"; onActivated: view.load() }
            DateField { id: fromDate; width: 160; label: "Sent from"; clearable: true; onValueChanged: debounce.restart() }
            DateField { id: toDate; width: 160; label: "Sent to"; clearable: true; onValueChanged: debounce.restart() }
            Chip { text: "Every shipment line"; selected: !view.summary; onClicked: view.summary = false }
            Chip { text: "Totals per part"; selected: view.summary; onClicked: view.summary = true }
        }

        Card {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            // ---- detailed ledger
            Flickable {
                id: hscroll
                anchors.fill: parent; anchors.margins: 1
                visible: !view.summary
                contentWidth: Math.max(width, 1460)
                flickableDirection: Flickable.HorizontalFlick
                clip: true
                ScrollBar.horizontal: ScrollBar {}

                component Cell: Text {
                    property int col: 0
                    property real total: hscroll.contentWidth - 32
                    width: view.widths[col] > 0 ? view.widths[col] : Math.max(180, total - 1100 - 9 * 12)
                    elide: Text.ElideRight
                    font.pixelSize: 13
                    color: Theme.text
                    verticalAlignment: Text.AlignVCenter
                    height: parent.height
                }
                Rectangle {
                    id: header
                    width: hscroll.contentWidth; height: 44; color: "#EFECE3"
                    Row {
                        x: 16; height: parent.height; spacing: 12
                        Repeater {
                            model: ["Sent on", "Request", "Part", "Customer", "Qty", "MRP value", "Ticket / drone", "Status", "Courier / tracking"]
                            Cell { required property string modelData; required property int index; col: index; text: modelData; color: Theme.muted; font.bold: true; font.pixelSize: 12 }
                        }
                    }
                }
                ListView {
                    id: list
                    y: header.height
                    width: hscroll.contentWidth
                    height: hscroll.height - header.height
                    clip: true
                    model: view.rows
                    flickDeceleration: 2200
                    maximumFlickVelocity: 9000
                    ScrollBar.vertical: ScrollBar {}
                    SmoothWheel { flick: list }
                    delegate: Rectangle {
                        id: line
                        required property var modelData
                        required property int index
                        width: list.width; height: 56
                        color: index % 2 ? "#FBFAF6" : "white"
                        Row {
                            x: 16; height: parent.height; spacing: 12
                            Cell { col: 0; text: Theme.fmtDateTime(line.modelData.sentAt); color: Theme.muted }
                            Cell { col: 1; text: line.modelData.requestNo; font.bold: true }
                            Row {
                                width: partCell.width; height: parent.height; spacing: 10
                                PartImage { width: 48; height: 38; radius: 6; anchors.verticalCenter: parent.verticalCenter; partId: line.modelData.partId; version: line.modelData.partUpdatedAt }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 58
                                    Text { width: parent.width; text: line.modelData.partName; color: Theme.text; font.pixelSize: 13; font.bold: true; elide: Text.ElideRight }
                                    Text { width: parent.width; text: line.modelData.partNo; color: Theme.muted; font.pixelSize: 11; elide: Text.ElideRight }
                                }
                                Cell { id: partCell; col: 2; visible: false }
                            }
                            Cell { col: 3; text: line.modelData.customerName + (line.modelData.customerCompany ? " · " + line.modelData.customerCompany : "") }
                            Cell { col: 4; text: line.modelData.qty + " " + line.modelData.unit; font.bold: true }
                            Cell { col: 5; text: line.modelData.warrantyType === "ZA" ? "ZA-FOC  ₹ 0" : Theme.money(line.modelData.lineValue)
                                color: line.modelData.warrantyType === "ZA" ? Theme.good : Theme.text }
                            Cell { col: 6; text: line.modelData.crmTicket + " · " + line.modelData.droneSerial; color: Theme.muted }
                            Item { width: view.widths[7]; height: parent.height
                                StatusBadge { anchors.verticalCenter: parent.verticalCenter; status: line.modelData.status } }
                            Cell { col: 8; text: (line.modelData.courier || "—") + (line.modelData.trackingNo ? " · " + line.modelData.trackingNo : ""); color: Theme.muted }
                        }
                    }
                }
            }

            // ---- totals per part
            Flickable {
                id: sumFlick
                anchors.fill: parent; anchors.margins: 20
                visible: view.summary
                contentHeight: sumList.implicitHeight
                clip: true
                ScrollBar.vertical: ScrollBar {}
                SmoothWheel { flick: sumFlick }
                HBarList {
                    id: sumList
                    width: parent.width - 12
                    tint: "#7A4CD0"
                    rows: {
                        var out = []
                        for (var i = 0; i < view.byPart.length; i++)
                            out.push({ name: view.byPart[i].partName + "   (" + view.byPart[i].partNo + ")", value: view.byPart[i].qty, sub: view.byPart[i].requests + " request(s) · " + Theme.money(view.byPart[i].value) })
                        return out
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: view.rows.length === 0
                text: "Nothing has been sent for these filters yet.\nItems appear here when a request is marked dispatched or completed."
                horizontalAlignment: Text.AlignHCenter; color: Theme.muted; font.pixelSize: 14
            }
        }
    }
}
