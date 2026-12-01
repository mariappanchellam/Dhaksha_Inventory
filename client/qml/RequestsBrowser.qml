import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Filterable list of requests. Customers see only their own, the officer sees everything.
Item {
    id: view
    property bool officer: false
    property string status: officer ? "PENDING" : ""
    property var counts: ({})
    property var customers: [{ text: "All customers", value: 0 }]
    property var customerTypes: ["All customer types"]
    property bool loading: false
    property bool loadedOnce: false
    signal countsUpdated(var counts)

    ListModel { id: model }

    function applyPreset(preset) { // used by the dashboard to jump here with a filter
        clearFilters(false)
        status = preset.status !== undefined ? preset.status : ""
        if (preset.customerId) for (var i = 0; i < customers.length; i++) if (customers[i].value === preset.customerId) customerBox.currentIndex = i
        if (preset.priority) priorityBox.currentIndex = priorityBox.model.indexOf(preset.priority)
        reload()
    }
    function clearFilters(doReload) {
        search.text = ""; engineer.text = ""; fromDate.value = ""; toDate.value = ""
        customerBox.currentIndex = 0; typeBox.currentIndex = 0; priorityBox.currentIndex = 0; sortBox.currentIndex = 0
        if (doReload !== false) reload()
    }
    readonly property bool filtered: search.text !== "" || engineer.text !== "" || fromDate.value !== "" || toDate.value !== ""
                                     || customerBox.currentIndex > 0 || typeBox.currentIndex > 0 || priorityBox.currentIndex > 0

    function loadLookups() {
        Backend.call("GET", "/api/meta", null, function (ok, data) {
            if (ok) customerTypes = ["All customer types"].concat(data.customerTypes)
        })
        if (!officer) return
        Backend.call("GET", "/api/users", null, function (ok, data) {
            if (!ok) return
            var list = [{ text: "All customers", value: 0 }]
            for (var i = 0; i < data.users.length; i++) {
                var u = data.users[i]
                if (u.role === "customer") list.push({ text: u.fullName + (u.company ? " — " + u.company : ""), value: u.id })
            }
            var keep = customerBox.currentValue
            customers = list
            for (var j = 0; j < list.length; j++) if (list[j].value === keep) customerBox.currentIndex = j
        })
    }
    function reload() {
        if (!Backend.loggedIn) return
        loading = true
        var params = {
            status: status, search: search.text.trim(), engineer: engineer.text.trim(),
            from: fromDate.value, to: toDate.value,
            customerId: officer ? customerBox.currentValue : 0,
            customerType: typeBox.currentIndex > 0 ? typeBox.currentText : "",
            priority: priorityBox.currentIndex > 0 ? priorityBox.currentText : "",
            sort: ["newest", "oldest", "date", "priority", "status", "customer"][sortBox.currentIndex]
        }
        Backend.call("GET", "/api/requests" + Theme.query(params), null, function (ok, data, error) {
            loading = false
            if (!ok) { if (Backend.loggedIn && !loadedOnce) Theme.error(error); return }
            loadedOnce = true
            counts = data.counts
            countsUpdated(data.counts)
            sync(data.rows)
        })
    }
    // Update rows in place when the set is unchanged, so scrolling is not disturbed by auto-refresh.
    function sync(rows) {
        var same = rows.length === model.count
        for (var i = 0; same && i < rows.length; i++) same = rows[i].id === model.get(i).requestId
        if (!same) model.clear()
        for (var j = 0; j < rows.length; j++) {
            var r = rows[j]
            var row = { requestId: r.id, requestNo: r.requestNo, requestDate: r.requestDate, serviceEngineer: r.serviceEngineer,
                        customerType: r.customerType, crmTicket: r.crmTicket, priority: r.urgency, status: r.status,
                        droneSerial: r.droneSerial || "", location: r.location || "", totalValue: r.totalValue !== undefined ? r.totalValue : -1,
                        customerName: r.customerName, customerCompany: r.customerCompany, itemCount: r.itemCount,
                        totalQty: r.totalQty, itemSummary: r.itemSummary || "", createdAt: r.createdAt,
                        trackingNo: r.trackingNo || "" }
            if (same) model.set(j, row); else model.append(row)
        }
    }

    Component.onCompleted: { loadLookups(); reload() }
    onVisibleChanged: if (visible) { loadLookups(); reload() }
    Timer { interval: 12000; repeat: true; running: view.visible && Backend.loggedIn && !detail.visible; onTriggered: view.reload() }
    Timer { id: debounce; interval: 260; onTriggered: view.reload() }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 0
                Text { text: view.officer ? "Requests from customers" : "My requests"; color: Theme.text; font.pixelSize: 22; font.bold: true }
                Text { text: model.count + " shown" + (view.filtered ? " (filtered)" : "") + " · updates automatically"; color: Theme.muted; font.pixelSize: 13 }
            }
            Item { Layout.fillWidth: true }
            BusyIndicator { running: view.loading; implicitWidth: 32; implicitHeight: 32; opacity: running ? 1 : 0 }
            Button { text: "Clear filters"; flat: true; visible: view.filtered; onClicked: view.clearFilters() }
        }

        // status chips with live counters
        ListView {
            Layout.fillWidth: true
            implicitHeight: 40
            orientation: ListView.Horizontal
            spacing: 8; clip: true
            model: ["", "PENDING", "PROCESSING", "DISPATCHED", "COMPLETED", "REJECTED"]
            delegate: Chip {
                required property string modelData
                text: Theme.statusLabel(modelData === "" ? "ALL" : modelData)
                tint: modelData === "" ? Theme.navy : Theme.statusColor(modelData)
                count: view.counts[modelData === "" ? "ALL" : modelData] !== undefined ? view.counts[modelData === "" ? "ALL" : modelData] : -1
                selected: view.status === modelData
                onClicked: { view.status = modelData; view.reload() }
            }
        }

        // every filter
        Flow {
            Layout.fillWidth: true
            spacing: 10
            TextField { id: search; width: 250; placeholderText: view.officer ? "Search ticket, drone serial, customer, part" : "Search ticket, drone serial, part"; onTextChanged: debounce.restart() }
            ComboBox {
                id: customerBox
                visible: view.officer
                width: 240
                model: view.customers; textRole: "text"; valueRole: "value"
                onActivated: view.reload()
            }
            ComboBox { id: typeBox; width: 210; model: view.customerTypes; onActivated: view.reload() }
            TextField { id: engineer; width: 190; placeholderText: "Service engineer"; onTextChanged: debounce.restart() }
            ComboBox { id: priorityBox; width: 160; model: ["All urgencies", "Normal", "Urgent"]; onActivated: view.reload() }
            DateField { id: fromDate; width: 160; label: "From date"; clearable: true; onValueChanged: debounce.restart() }
            DateField { id: toDate; width: 160; label: "To date"; clearable: true; onValueChanged: debounce.restart() }
            ComboBox {
                id: sortBox; width: 200
                model: ["Newest first", "Oldest first", "By request date", "Urgent first", "By status"].concat(view.officer ? ["By customer"] : [])
                onActivated: view.reload()
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            model: model
            cacheBuffer: 800
            flickDeceleration: 2200
            maximumFlickVelocity: 9000
            ScrollBar.vertical: ScrollBar {}
            SmoothWheel { flick: list }

            add: Transition {
                id: addTrans
                SequentialAnimation {
                    PropertyAction { property: "opacity"; value: 0 }
                    PauseAnimation { duration: Math.min(addTrans.ViewTransition.index, 12) * 30 }
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 260 }
                        NumberAnimation { property: "x"; from: 30; to: 0; duration: 340; easing.type: Easing.OutCubic }
                    }
                }
            }
            displaced: Transition { NumberAnimation { properties: "y"; duration: 280; easing.type: Easing.OutCubic } }

            delegate: Card {
                id: rowCard
                required property var model
                width: list.width - 12
                height: 108
                border.color: rowHover.hovered ? "#B9CCC0" : Theme.line
                scale: rowTap.pressed ? 0.992 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }

                Rectangle { x: 1; y: 14; width: 4; height: parent.height - 28; radius: 2; color: Theme.statusColor(rowCard.model.status) }
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14; anchors.leftMargin: 20
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        Text { text: rowCard.model.requestNo; color: Theme.text; font.pixelSize: 16; font.bold: true }
                        Rectangle {
                            visible: rowCard.model.priority !== "Normal"
                            width: prioText.implicitWidth + 16; height: 22; radius: 11
                            color: Theme.priorityColor(rowCard.model.priority)
                            Text { id: prioText; anchors.centerIn: parent; text: rowCard.model.priority; color: "white"; font.pixelSize: 11; font.bold: true }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: view.officer ? rowCard.model.customerName + (rowCard.model.customerCompany ? "  ·  " + rowCard.model.customerCompany : "") : ""
                            color: Theme.primary; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight
                        }
                        StatusBadge { status: rowCard.model.status }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "Ticket " + rowCard.model.crmTicket + "   ·   Drone " + rowCard.model.droneSerial + "   ·   " + rowCard.model.location
                              + "   ·   Engineer: " + rowCard.model.serviceEngineer + "   ·   " + rowCard.model.customerType
                              + "   ·   " + Theme.fmtDate(rowCard.model.requestDate)
                        color: Theme.muted; font.pixelSize: 13; elide: Text.ElideRight
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        Text { Layout.fillWidth: true; text: rowCard.model.itemSummary; color: Theme.text; font.pixelSize: 13; elide: Text.ElideRight }
                        Text { text: rowCard.model.itemCount + " parts · qty " + rowCard.model.totalQty + (rowCard.model.totalValue >= 0 ? " · " + Theme.money(rowCard.model.totalValue) : ""); color: Theme.text; font.pixelSize: 12; font.bold: true }
                        Text { text: Theme.fmtDateTime(rowCard.model.createdAt); color: Theme.muted; font.pixelSize: 12 }
                    }
                }
                HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: rowTap; onTapped: detail.show(rowCard.model.requestId) }
            }

            Column {
                anchors.centerIn: parent
                visible: model.count === 0 && view.loadedOnce
                spacing: 6
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: view.filtered || view.status !== "" ? "No requests match these filters" : "No requests yet"; color: Theme.text; font.pixelSize: 17; font.bold: true }
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: Theme.muted; font.pixelSize: 13
                    text: view.officer ? "New customer requests appear here automatically." : "Create one from the “Spares request” tab." }
            }
        }
    }

    RequestDetail { id: detail; officer: view.officer; onChanged: view.reload() }
}
