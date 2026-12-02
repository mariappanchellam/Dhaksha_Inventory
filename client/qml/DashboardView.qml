import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Inventory head dashboard: KPIs, trends, top parts, customers, low stock, activity.
Item {
    id: view
    property var d: null
    signal pendingChanged(int n)
    signal pendingUsersChanged(int n)
    signal openRequests(var preset)
    signal openTab(int index)

    function load() {
        if (!Backend.loggedIn) return
        Backend.call("GET", "/api/dashboard", null, function (ok, data, error) {
            if (!ok) return
            d = data
            pendingChanged(data.statusCounts.PENDING)
            pendingUsersChanged(data.kpi.pendingUsers)
        })
    }
    function bars(list, valueKey, subFn) {
        var out = []
        for (var i = 0; i < list.length; i++)
            out.push({ name: list[i].name, value: list[i][valueKey], sub: subFn ? subFn(list[i]) : "", raw: list[i] })
        return out
    }
    Component.onCompleted: load()
    onVisibleChanged: if (visible) load()
    Timer { interval: 15000; repeat: true; running: view.visible && Backend.loggedIn; onTriggered: view.load() }

    readonly property int cols: width >= 1200 ? 4 : width >= 700 ? 2 : 1
    readonly property real dailyMax: {
        var m = 1
        if (d) for (var i = 0; i < d.daily.length; i++) m = Math.max(m, d.daily[i].received, d.daily[i].sent)
        return m
    }

    BusyIndicator { anchors.centerIn: parent; running: view.d === null }

    Flickable {
        id: flick
        anchors.fill: parent
        visible: view.d !== null
        contentHeight: col.implicitHeight + 40
        clip: true
        flickDeceleration: 2200
        maximumFlickVelocity: 9000
        ScrollBar.vertical: ScrollBar {}
        SmoothWheel { flick: flick }

        ColumnLayout {
            id: col
            x: 16; y: 16; width: parent.width - 32
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    spacing: 0
                    Text { text: "Inventory dashboard"; color: Theme.text; font.pixelSize: 22; font.bold: true }
                    Text { text: "Live overview of every customer request and everything sent from the store"; color: Theme.muted; font.pixelSize: 13 }
                }
                Item { Layout.fillWidth: true }
                Button { text: "Refresh"; flat: true; onClicked: view.load() }
            }

            Rectangle {
                visible: view.d && view.d.kpi.pendingUsers > 0
                Layout.fillWidth: true
                implicitHeight: 64; radius: 14
                color: "#FFF4E5"; border.color: Theme.accent
                RowLayout {
                    anchors.fill: parent; anchors.margins: 16; spacing: 14
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.text; font.pixelSize: 15; font.bold: true
                        text: view.d ? view.d.kpi.pendingUsers + " new customer account(s) are waiting for your approval" : "" }
                    Button { text: "Review"; highlighted: true; onClicked: view.openTab(4) }
                }
            }
            // shown until the spares price list has been loaded
            Rectangle {
                visible: view.d && view.d.kpi.parts === 0
                Layout.fillWidth: true
                implicitHeight: 84; radius: 14
                color: "#FFF4E5"; border.color: Theme.accent
                RowLayout {
                    anchors.fill: parent; anchors.margins: 18; spacing: 14
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { text: "The spares list is empty"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.muted; font.pixelSize: 13
                            text: "Customers cannot request anything yet. Load your Excel price list (.xlsx) - it takes a few seconds." }
                    }
                    Button { text: "Load the price list…"; highlighted: true; onClicked: view.openTab(3) }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: view.cols
                columnSpacing: 14; rowSpacing: 14
                StatCard { Layout.fillWidth: true; title: "Pending requests"; tint: Theme.statusColor("PENDING"); clickable: true
                    value: view.d ? view.d.statusCounts.PENDING : 0
                    hint: view.d && view.d.kpi.oldestPendingDays >= 1 ? "oldest waiting " + Math.floor(view.d.kpi.oldestPendingDays) + " day(s)" : "tap to open the list"
                    onClicked: view.openRequests({ status: "PENDING" }) }
                StatCard { Layout.fillWidth: true; title: "Being processed"; tint: Theme.statusColor("PROCESSING"); clickable: true
                    value: view.d ? view.d.statusCounts.PROCESSING : 0; hint: "picked / packing"
                    onClicked: view.openRequests({ status: "PROCESSING" }) }
                StatCard { Layout.fillWidth: true; title: "Dispatched, awaiting delivery"; tint: Theme.statusColor("DISPATCHED"); clickable: true
                    value: view.d ? view.d.statusCounts.DISPATCHED : 0; hint: "in transit"
                    onClicked: view.openRequests({ status: "DISPATCHED" }) }
                StatCard { Layout.fillWidth: true; title: "Completed this month"; tint: Theme.statusColor("COMPLETED"); clickable: true
                    value: view.d ? view.d.kpi.completedThisMonth : 0; hint: view.d ? view.d.statusCounts.COMPLETED + " completed in total" : ""
                    onClicked: view.openRequests({ status: "COMPLETED" }) }
                StatCard { Layout.fillWidth: true; title: "Items sent from inventory"; tint: "#7A4CD0"; clickable: true
                    value: view.d ? view.d.kpi.itemsSent : 0; hint: view.d ? view.d.kpi.itemsSentThisMonth + " this month" : ""
                    onClicked: view.openTab(2) }
                StatCard { Layout.fillWidth: true; title: "Urgent and still open"; tint: Theme.bad; clickable: true
                    value: view.d ? view.d.kpi.urgentOpen : 0; hint: "needs attention first"
                    onClicked: view.openRequests({ status: "", priority: "Urgent" }) }
                StatCard { Layout.fillWidth: true; title: "Average turnaround"; tint: Theme.primary; decimals: 1; suffix: " h"
                    value: view.d ? view.d.kpi.avgTurnaroundHours : 0; hint: "submitted → completed" }
                StatCard { Layout.fillWidth: true; title: "New requests today"; tint: Theme.accent
                    value: view.d ? view.d.kpi.newToday : 0; hint: view.d ? view.d.kpi.customers + " customers · " + view.d.kpi.parts + " spares in the list" : "" }
                StatCard { Layout.fillWidth: true; title: "MRP value sent (₹)"; tint: "#7A4CD0"; clickable: true
                    value: view.d ? view.d.kpi.valueSent : 0; hint: view.d ? Theme.money(view.d.kpi.valueSentThisMonth) + " this month" : ""
                    onClicked: view.openTab(2) }
                StatCard { Layout.fillWidth: true; title: "MRP value waiting (₹)"; tint: Theme.statusColor("PENDING"); clickable: true
                    value: view.d ? view.d.kpi.valueOpen : 0; hint: "pending + processing requests"
                    onClicked: view.openRequests({ status: "PENDING" }) }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: view.width >= 1000 ? 3 : 1
                columnSpacing: 14; rowSpacing: 14

                // --- 14 day trend
                Card {
                    Layout.fillWidth: true
                    Layout.columnSpan: view.width >= 1000 ? 2 : 1
                    implicitHeight: 320
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 18; spacing: 10
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Last 14 days"; color: Theme.text; font.pixelSize: 16; font.bold: true; Layout.fillWidth: true }
                            Rectangle { width: 10; height: 10; radius: 2; color: Theme.accent }
                            Text { text: "requests received"; color: Theme.muted; font.pixelSize: 12 }
                            Rectangle { width: 10; height: 10; radius: 2; color: Theme.primary; Layout.leftMargin: 10 }
                            Text { text: "requests sent out"; color: Theme.muted; font.pixelSize: 12 }
                        }
                        Row {
                            id: chart
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Repeater {
                                model: view.d ? view.d.daily : []
                                Item {
                                    id: day
                                    required property var modelData
                                    required property int index
                                    width: chart.width / 14; height: chart.height
                                    readonly property real plot: height - 40
                                    Rectangle { x: 0; y: day.plot + 18; width: parent.width; height: 1; color: Theme.line }
                                    Repeater {
                                        model: [{ v: day.modelData.received, c: Theme.accent }, { v: day.modelData.sent, c: Theme.primary }]
                                        Rectangle {
                                            id: bar
                                            required property var modelData
                                            required property int index
                                            readonly property real barW: Math.min(16, day.width * 0.3)
                                            x: day.width / 2 - barW - 1 + index * (barW + 2)
                                            width: barW; radius: 3
                                            color: modelData.c
                                            height: 0
                                            y: day.plot + 18 - height
                                            Component.onCompleted: height = Qt.binding(() => bar.modelData.v / view.dailyMax * day.plot)
                                            Behavior on height { NumberAnimation { duration: 700 + day.index * 30; easing.type: Easing.OutCubic } }
                                            Text {
                                                visible: bar.modelData.v > 0
                                                anchors.bottom: parent.top; anchors.bottomMargin: 2
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: bar.modelData.v; color: Theme.muted; font.pixelSize: 10
                                            }
                                        }
                                    }
                                    Text {
                                        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                        visible: chart.width > 620 || day.index % 2 === 1
                                        text: day.modelData.label; color: Theme.muted; font.pixelSize: 10
                                    }
                                }
                            }
                        }
                    }
                }

                // --- status split
                Card {
                    Layout.fillWidth: true
                    implicitHeight: 320
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 18; spacing: 12
                        Text { text: "All requests by status"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        Row {
                            id: split
                            Layout.fillWidth: true
                            height: 16; spacing: 2
                            Repeater {
                                model: Theme.statuses
                                Rectangle {
                                    required property string modelData
                                    height: 16; radius: 4
                                    color: Theme.statusColor(modelData)
                                    width: view.d && view.d.statusCounts.ALL > 0 ? (split.width - 8) * view.d.statusCounts[modelData] / view.d.statusCounts.ALL : 0
                                    Behavior on width { NumberAnimation { duration: 800; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                        Repeater {
                            model: Theme.statuses
                            RowLayout {
                                id: st
                                required property string modelData
                                Layout.fillWidth: true
                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.statusColor(st.modelData) }
                                Text { text: Theme.statusLabel(st.modelData); color: Theme.text; font.pixelSize: 14; Layout.fillWidth: true }
                                Text { text: view.d ? view.d.statusCounts[st.modelData] : 0; color: Theme.text; font.pixelSize: 14; font.bold: true }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: view.openRequests({ status: st.modelData }) }
                            }
                        }
                        Item { Layout.fillHeight: true }
                        Text { text: view.d ? view.d.statusCounts.ALL + " requests in total" : ""; color: Theme.muted; font.pixelSize: 12 }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: view.width >= 1000 ? 3 : 1
                columnSpacing: 14; rowSpacing: 14
                Card {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    implicitHeight: c1.implicitHeight + 36
                    ColumnLayout { id: c1; x: 18; y: 18; width: parent.width - 36; spacing: 12
                        Text { text: "Most sent parts"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        HBarList { Layout.fillWidth: true; tint: "#7A4CD0"; emptyText: "Nothing has been dispatched yet"
                            rows: view.d ? view.bars(view.d.topParts, "qty", (r) => r.partNo) : [] }
                    }
                }
                Card {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    implicitHeight: c2.implicitHeight + 36
                    ColumnLayout { id: c2; x: 18; y: 18; width: parent.width - 36; spacing: 12
                        Text { text: "Waiting demand (open requests)"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        HBarList { Layout.fillWidth: true; tint: Theme.accent; emptyText: "No open requests"
                            rows: view.d ? view.bars(view.d.mostRequested, "qty", (r) => r.partNo) : [] }
                    }
                }
                Card {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    implicitHeight: c3.implicitHeight + 36
                    ColumnLayout { id: c3; x: 18; y: 18; width: parent.width - 36; spacing: 12
                        Text { text: "Requests by customer"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        HBarList { Layout.fillWidth: true; tint: Theme.primary; emptyText: "No requests yet"
                            rows: view.d ? view.bars(view.d.byCustomer, "requests", (r) => r.pending > 0 ? r.pending + " pending" : "") : []
                            onRowClicked: (row) => view.openRequests({ status: "", customerId: row.raw.customerId }) }
                        Text { text: "By customer type"; color: Theme.text; font.pixelSize: 16; font.bold: true; Layout.topMargin: 8 }
                        HBarList { Layout.fillWidth: true; tint: Theme.good; emptyText: "No requests yet"
                            rows: view.d ? view.bars(view.d.byCustomerType, "requests") : [] }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: view.width >= 1000 ? 2 : 1
                columnSpacing: 14; rowSpacing: 14
                Card {
                    visible: view.d && view.d.trackStock
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    implicitHeight: c4.implicitHeight + 36
                    ColumnLayout { id: c4; x: 18; y: 18; width: parent.width - 36; spacing: 8
                        Text { text: "Low stock"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        Text { visible: view.d && view.d.lowStock.length === 0; text: "All parts are above their re-order level."; color: Theme.muted; font.pixelSize: 13 }
                        Repeater {
                            model: view.d ? view.d.lowStock : []
                            RowLayout {
                                id: low
                                required property var modelData
                                Layout.fillWidth: true; spacing: 10
                                PartImage { Layout.preferredWidth: 44; Layout.preferredHeight: 34; radius: 6; partId: low.modelData.partId; version: low.modelData.partUpdatedAt }
                                Text { Layout.fillWidth: true; text: low.modelData.name; color: Theme.text; font.pixelSize: 13; elide: Text.ElideRight }
                                Text { text: low.modelData.stockQty + " left"; color: low.modelData.stockQty === 0 ? Theme.bad : Theme.accent; font.pixelSize: 13; font.bold: true }
                                Text { text: "re-order at " + low.modelData.reorderLevel; color: Theme.muted; font.pixelSize: 11 }
                            }
                        }
                    }
                }
                Card {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    implicitHeight: c5.implicitHeight + 36
                    ColumnLayout { id: c5; x: 18; y: 18; width: parent.width - 36; spacing: 10
                        Text { text: "Recent activity"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        Text { visible: view.d && view.d.recent.length === 0; text: "Nothing has happened yet."; color: Theme.muted; font.pixelSize: 13 }
                        Repeater {
                            model: view.d ? view.d.recent : []
                            RowLayout {
                                id: act
                                required property var modelData
                                Layout.fillWidth: true; spacing: 10
                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.statusColor(act.modelData.toStatus) }
                                Text {
                                    Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.text; font.pixelSize: 13
                                    textFormat: Text.StyledText
                                    text: "<b>" + act.modelData.requestNo + "</b> " + Theme.statusLabel(act.modelData.toStatus).toLowerCase()
                                          + " · " + act.modelData.customerName
                                }
                                Text { text: Theme.fmtDateTime(act.modelData.at); color: Theme.muted; font.pixelSize: 11 }
                            }
                        }
                    }
                }
            }
        }
    }
}
