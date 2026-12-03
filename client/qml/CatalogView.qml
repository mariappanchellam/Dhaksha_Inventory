import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// "Spares Request": ticket details on top, the master list of spares on the left,
// the selected spares on the right - the same flow as the offline request page.
Item {
    id: view
    signal submitted(var request)

    property var allParts: []
    property var categories: []
    property string category: ""
    property var meta: ({ customerTypes: [], serviceEngineers: [], urgencies: ["Normal", "Urgent"], trackStock: false, showMrpToCustomers: false })
    property int cartRevision: 0
    property string pendingUuid: Backend.newUuid()
    property bool submitting: false
    property string urgency: "Normal"
    property bool tiles: false
    property string problem: ""
    readonly property bool wide: width >= 900
    readonly property real panelHeight: wide ? Math.max(400, height - ticketCard.height - titleBlock.height - 74) : 460

    readonly property int cartQtyTotal: {
        cartRevision
        var n = 0
        for (var i = 0; i < cartModel.count; i++) n += cartModel.get(i).qty
        return n
    }

    ListModel { id: partsModel }
    ListModel { id: cartModel }

    function load() {
        Backend.call("GET", "/api/parts", null, function (ok, data, error) {
            if (!ok) { if (Backend.loggedIn) Theme.error(error); return }
            allParts = data.parts
            var seen = {}, cats = []
            for (var i = 0; i < allParts.length; i++)
                if (!seen[allParts[i].category]) { seen[allParts[i].category] = true; cats.push(allParts[i].category) }
            cats.sort()
            categories = cats
            applyFilter()
        })
        Backend.call("GET", "/api/meta", null, function (ok, data) { if (ok) meta = data })
    }
    // every typed word must appear in "code description" (same rule as the offline page)
    function applyFilter() {
        var words = search.text.trim().toLowerCase().split(/\s+/).filter(function (w) { return w !== "" })
        partsModel.clear()
        for (var i = 0; i < allParts.length; i++) {
            var p = allParts[i]
            if (category !== "" && p.category !== category) continue
            var hay = (p.partNo + " " + p.name).toLowerCase(), hit = true
            for (var w = 0; hit && w < words.length; w++) hit = hay.indexOf(words[w]) >= 0
            if (!hit) continue
            partsModel.append({ partId: p.id, partNo: String(p.partNo), name: p.name, category: p.category, unit: p.unit,
                                stockQty: p.stockQty, mrp: p.mrp !== undefined ? p.mrp : -1, version: p.updatedAt })
        }
        list.contentY = list.originY
        grid.contentY = grid.originY
    }
    function cartIndex(partId) {
        for (var i = 0; i < cartModel.count; i++) if (cartModel.get(i).partId === partId) return i
        return -1
    }
    function cartQty(partId) { cartRevision; var i = cartIndex(partId); return i < 0 ? 0 : cartModel.get(i).qty }
    function setQty(part, qty) {
        var i = cartIndex(part.partId)
        qty = Math.min(9999, qty)
        if (qty <= 0) { if (i >= 0) cartModel.remove(i) }
        else if (i >= 0) cartModel.setProperty(i, "qty", qty)
        else cartModel.append({ partId: part.partId, partNo: part.partNo, name: part.name, unit: part.unit, version: part.version, qty: qty })
        cartRevision++
        problem = ""
    }
    function engineerValue() { return meta.serviceEngineers.length ? engineerBox.currentText : engineerField.text.trim() }
    function validate() {
        if (ticket.text.trim() === "" || engineerValue() === "" || serial.text.trim() === "" || location.text.trim() === "")
            return "Enter ticket number, drone serial no., location and engineer name."
        if (customerType.currentIndex < 0) return "Choose the customer type."
        if (address.text.trim().length < 10)
            return "Enter the full delivery address (door no., street, area, city, state, PIN code) so the parts reach the right place."
        if (cartModel.count === 0) return "Add at least one spare."
        return ""
    }
    function clearAll() {
        cartModel.clear(); cartRevision++
        ticket.text = ""; serial.text = ""; location.text = ""; remarks.text = ""; address.text = ""
        urgency = "Normal"; problem = ""
    }
    function doSubmit() {
        var items = []
        for (var i = 0; i < cartModel.count; i++) items.push({ partId: cartModel.get(i).partId, qty: cartModel.get(i).qty })
        var request = {
            clientUuid: pendingUuid, requestDate: dateField.value, crmTicket: ticket.text.trim(),
            serviceEngineer: engineerValue(), droneSerial: serial.text.trim(), location: location.text.trim(),
            urgency: view.urgency, customerType: customerType.currentText, remarks: remarks.text.trim(),
            deliveryAddress: address.text.trim(), contactPhone: phone.text.trim(), items: items
        }
        submitting = true
        Backend.submitRequest(request, function (ok, data, error) {
            submitting = false
            if (!ok) { problem = error; Theme.error(error); return }
            Backend.remember("address", address.text.trim())   // most requests go to the same place
            clearAll()
            address.text = Backend.recall("address")
            pendingUuid = Backend.newUuid()
            doneDialog.requestNo = data.request.requestNo
            doneDialog.open()
            view.submitted(data.request)
        })
    }

    Component.onCompleted: load()
    onVisibleChanged: if (visible && allParts.length === 0) load()

    component SectionTitle: Text {
        color: Theme.muted
        font.pixelSize: 12; font.bold: true; font.letterSpacing: 1.2
        font.capitalization: Font.AllUppercase
    }

    Flickable {
        id: page
        anchors.fill: parent
        contentHeight: col.implicitHeight + 32
        interactive: contentHeight > height
        clip: true
        flickDeceleration: 2200
        ScrollBar.vertical: ScrollBar {}

        ColumnLayout {
            id: col
            x: 16; y: 14; width: Math.min(page.width - 32, 1280)
            spacing: 14

            ColumnLayout {
                id: titleBlock
                spacing: 0
                Text { text: "Spares Request"; color: Theme.text; font.pixelSize: 22; font.bold: true }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: "Search the master list, add the parts needed for the service ticket, then submit the request to Dhaksha inventory."
                    color: Theme.muted; font.pixelSize: 13
                }
            }

            // ------------------------------------------------ ticket details
            Card {
                id: ticketCard
                Layout.fillWidth: true
                implicitHeight: ticketCol.implicitHeight + 28
                ColumnLayout {
                    id: ticketCol
                    x: 14; y: 14; width: parent.width - 28
                    spacing: 10
                    SectionTitle { text: "Ticket details" }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: Math.max(1, Math.min(4, Math.floor(width / 215)))
                        columnSpacing: 10; rowSpacing: 10
                        TextField { id: ticket; Layout.fillWidth: true; Layout.preferredWidth: 10; placeholderText: "Ticket number *"; maximumLength: 60; onTextEdited: view.problem = "" }
                        TextField {
                            id: engineerField
                            Layout.fillWidth: true; Layout.preferredWidth: 10
                            visible: view.meta.serviceEngineers.length === 0
                            placeholderText: "Engineer name *"; maximumLength: 80
                            text: Backend.recall("engineer") || Backend.user.fullName || ""
                            onTextEdited: { Backend.remember("engineer", text); view.problem = "" }
                        }
                        ComboBox {
                            id: engineerBox
                            Layout.fillWidth: true; Layout.preferredWidth: 10
                            visible: view.meta.serviceEngineers.length > 0
                            model: view.meta.serviceEngineers
                            displayText: "Engineer: " + currentText
                        }
                        TextField { id: serial; Layout.fillWidth: true; Layout.preferredWidth: 10; placeholderText: "Drone serial no. *"; maximumLength: 60; onTextEdited: view.problem = "" }
                        TextField { id: location; Layout.fillWidth: true; Layout.preferredWidth: 10; placeholderText: "Location *"; maximumLength: 300; onTextEdited: view.problem = "" }
                        DateField { id: dateField; Layout.fillWidth: true; Layout.preferredWidth: 10; label: "Date"; value: Backend.today() }
                        ComboBox { id: customerType; Layout.fillWidth: true; Layout.preferredWidth: 10; model: view.meta.customerTypes; displayText: currentIndex < 0 ? "Customer type" : currentText }
                        RowLayout {
                            Layout.fillWidth: true; Layout.preferredWidth: 10
                            spacing: 8
                            Text { text: "Urgency"; color: Theme.muted; font.pixelSize: 13 }
                            Repeater {
                                model: view.meta.urgencies
                                Chip {
                                    required property string modelData
                                    text: modelData
                                    tint: modelData === "Urgent" ? Theme.bad : Theme.primary
                                    selected: view.urgency === modelData
                                    onClicked: view.urgency = modelData
                                }
                            }
                        }
                    }
                    // where the parts have to be sent
                    GridLayout {
                        Layout.fillWidth: true
                        columns: view.wide ? 2 : 1
                        columnSpacing: 10; rowSpacing: 10
                        TextArea {
                            id: address
                            Layout.fillWidth: true
                            implicitHeight: 84
                            wrapMode: TextEdit.Wrap
                            placeholderText: "Delivery address *  (name, door no., street, area, city, state, PIN code)"
                            text: Backend.recall("address")
                            onTextChanged: { if (length > 600) remove(600, length); view.problem = "" }
                        }
                        TextField {
                            id: phone
                            Layout.fillWidth: !view.wide
                            Layout.preferredWidth: 240
                            Layout.alignment: Qt.AlignTop
                            placeholderText: "Contact phone at delivery"
                            maximumLength: 30
                            inputMethodHints: Qt.ImhDialableCharactersOnly
                            text: Backend.user.phone || ""
                        }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: view.wide ? 2 : 1
                columnSpacing: 14; rowSpacing: 14

                // -------------------------------------------- find spares
                Card {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 100
                    Layout.preferredHeight: view.panelHeight
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 14
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            SectionTitle { text: "Find spares"; Layout.fillWidth: true }
                            Chip { text: "List"; selected: !view.tiles; onClicked: view.tiles = false; implicitHeight: 30 }
                            Chip { text: "Pictures"; selected: view.tiles; onClicked: view.tiles = true; implicitHeight: 30 }
                        }
                        TextField {
                            id: search
                            Layout.fillWidth: true
                            placeholderText: "Part code or description…"
                            onTextChanged: filterTimer.restart()
                            Timer { id: filterTimer; interval: 160; onTriggered: view.applyFilter() }
                        }
                        ListView {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            orientation: ListView.Horizontal
                            spacing: 6; clip: true
                            model: [""].concat(view.categories)
                            delegate: Chip {
                                required property string modelData
                                implicitHeight: 32
                                text: modelData === "" ? "All" : modelData
                                selected: view.category === modelData
                                onClicked: { view.category = modelData; view.applyFilter() }
                            }
                        }
                        Text { text: partsModel.count + " of " + view.allParts.length + " parts"; color: Theme.muted; font.pixelSize: 12 }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 8; color: "transparent"; border.color: Theme.line
                            clip: true

                            // ---- list view (code, description, Add) with a small picture
                            ListView {
                                id: list
                                anchors.fill: parent; anchors.margins: 1
                                visible: !view.tiles
                                clip: true
                                model: partsModel
                                cacheBuffer: 600
                                flickDeceleration: 2200
                                maximumFlickVelocity: 9000
                                ScrollBar.vertical: ScrollBar {}
                                SmoothWheel { flick: list }
                                add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 } }
                                delegate: Rectangle {
                                    id: row
                                    required property var model
                                    required property int index
                                    readonly property bool added: view.cartQty(model.partId) > 0
                                    width: list.width; height: 58
                                    color: rowHover.hovered ? "#F7F5EF" : "transparent"
                                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
                                    HoverHandler { id: rowHover }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                        spacing: 10
                                        PartImage { Layout.preferredWidth: 58; Layout.preferredHeight: 44; radius: 6; partId: row.model.partId; version: row.model.version }
                                        Text { text: row.model.partNo; color: Theme.text; font.pixelSize: 13; font.bold: true; Layout.preferredWidth: 66 }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 0
                                            Text { Layout.fillWidth: true; text: row.model.name; color: Theme.text; font.pixelSize: 14; elide: Text.ElideRight }
                                            Text {
                                                Layout.fillWidth: true; elide: Text.ElideRight
                                                color: Theme.muted; font.pixelSize: 11
                                                text: row.model.category
                                                      + (row.model.mrp >= 0 ? "  ·  MRP " + Theme.money(row.model.mrp) : "")
                                                      + (view.meta.trackStock ? "  ·  stock " + row.model.stockQty : "")
                                            }
                                        }
                                        Button {
                                            text: row.added ? "Added" : "Add"
                                            enabled: !row.added
                                            flat: true
                                            Material.foreground: Theme.primary
                                            implicitHeight: 40
                                            onClicked: view.setQty(row.model, 1)
                                        }
                                    }
                                }
                            }

                            // ---- picture tiles
                            GridView {
                                id: grid
                                anchors.fill: parent; anchors.margins: 6
                                visible: view.tiles
                                clip: true
                                readonly property int columns: Math.max(2, Math.floor(width / 190))
                                cellWidth: Math.floor(width / columns)
                                cellHeight: 232
                                model: view.tiles ? partsModel : null
                                cacheBuffer: 700
                                flickDeceleration: 2200
                                maximumFlickVelocity: 9000
                                ScrollBar.vertical: ScrollBar {}
                                SmoothWheel { flick: grid }
                                populate: Transition {
                                    id: popTrans
                                    SequentialAnimation {
                                        PropertyAction { property: "opacity"; value: 0 }
                                        PauseAnimation { duration: Math.min(popTrans.ViewTransition.index, 12) * 26 }
                                        ParallelAnimation {
                                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 280 }
                                            NumberAnimation { property: "y"; from: popTrans.ViewTransition.destination.y + 30; duration: 380; easing.type: Easing.OutCubic }
                                        }
                                    }
                                }
                                add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 240 } }
                                delegate: Item {
                                    id: cell
                                    required property var model
                                    readonly property int inCart: view.cartQty(model.partId)
                                    width: grid.cellWidth; height: grid.cellHeight
                                    Card {
                                        anchors.fill: parent; anchors.margins: 5
                                        border.color: cell.inCart > 0 ? Theme.primary : (tileHover.hovered ? "#B9CCC0" : Theme.line)
                                        border.width: cell.inCart > 0 ? 2 : 1
                                        scale: tileHover.hovered ? 1.02 : 1
                                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                        HoverHandler { id: tileHover }
                                        PartImage { x: 7; y: 7; width: parent.width - 14; height: 104; partId: cell.model.partId; version: cell.model.version }
                                        Column {
                                            x: 12; y: 118; width: parent.width - 24; spacing: 1
                                            Text { text: cell.model.partNo; color: Theme.muted; font.pixelSize: 11; font.bold: true }
                                            Text { width: parent.width; height: 34; text: cell.model.name; color: Theme.text; font.pixelSize: 13; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                                        }
                                        Item {
                                            x: 10; width: parent.width - 20; height: 34
                                            anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                                            Button {
                                                anchors.fill: parent
                                                visible: cell.inCart === 0
                                                text: "+  Add"; flat: true
                                                topInset: 0; bottomInset: 0
                                                Material.foreground: Theme.primary
                                                background: Rectangle { radius: 17; color: parent.down ? "#D3E5DB" : "#E7F0EB" }
                                                onClicked: view.setQty(cell.model, 1)
                                            }
                                            QtyStepper { anchors.fill: parent; visible: cell.inCart > 0; value: cell.inCart; onChanged: (v) => view.setQty(cell.model, v) }
                                        }
                                    }
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: partsModel.count === 0
                                horizontalAlignment: Text.AlignHCenter
                                text: view.allParts.length === 0 ? "The parts list is empty.\nAsk Dhaksha inventory to load the price list." : "No match."
                                color: Theme.muted; font.pixelSize: 14
                            }
                        }
                    }
                }

                // -------------------------------------------- selected spares
                Card {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 80
                    Layout.preferredHeight: view.panelHeight
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 14
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            SectionTitle { text: "Selected spares" + (cartModel.count ? "  (" + cartModel.count + ")" : ""); Layout.fillWidth: true }
                            Text { visible: cartModel.count > 0; text: "total qty " + view.cartQtyTotal; color: Theme.muted; font.pixelSize: 12 }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 8; color: "transparent"; border.color: Theme.line
                            clip: true
                            ListView {
                                id: cartList
                                anchors.fill: parent; anchors.margins: 1
                                clip: true
                                model: cartModel
                                flickDeceleration: 2200
                                ScrollBar.vertical: ScrollBar {}
                                SmoothWheel { flick: cartList }
                                add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 } NumberAnimation { property: "x"; from: 36; to: 0; duration: 240; easing.type: Easing.OutCubic } }
                                remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 160 } NumberAnimation { property: "x"; to: 50; duration: 160 } }
                                displaced: Transition { NumberAnimation { properties: "y"; duration: 220; easing.type: Easing.OutCubic } }
                                delegate: Item {
                                    id: line
                                    required property var model
                                    width: cartList.width; height: 58
                                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 4
                                        spacing: 8
                                        PartImage { Layout.preferredWidth: 46; Layout.preferredHeight: 36; radius: 6; partId: line.model.partId; version: line.model.version }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 0
                                            Text { text: line.model.partNo; color: Theme.text; font.pixelSize: 12; font.bold: true }
                                            Text { Layout.fillWidth: true; text: line.model.name; color: Theme.text; font.pixelSize: 13; elide: Text.ElideRight }
                                        }
                                        QtyStepper { value: line.model.qty; onChanged: (v) => view.setQty(line.model, Math.max(1, v)) }
                                        ToolButton { text: "×"; font.pixelSize: 20; Material.foreground: Theme.bad; onClicked: view.setQty(line.model, 0) }
                                    }
                                }
                            }
                            Text { anchors.centerIn: parent; visible: cartModel.count === 0; text: "Nothing selected yet."; color: Theme.muted; font.pixelSize: 14 }
                        }
                        TextArea { id: remarks; Layout.fillWidth: true; implicitHeight: 66; placeholderText: "Remarks"; wrapMode: TextEdit.Wrap }
                        Text { Layout.fillWidth: true; visible: text !== ""; text: view.problem; color: Theme.bad; font.pixelSize: 13; wrapMode: Text.Wrap }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Button {
                                Layout.fillWidth: true
                                highlighted: true
                                enabled: !view.submitting
                                text: view.submitting ? "Submitting…" : "Submit request"
                                onClicked: {
                                    view.problem = view.validate()
                                    if (view.problem === "") confirmDialog.open()
                                }
                            }
                            Button { text: "Clear"; flat: true; onClicked: view.clearAll() }
                        }
                    }
                }
            }
        }
    }

    Dialog {
        id: confirmDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 440)
        modal: true
        title: "Submit this request?"
        standardButtons: Dialog.Cancel | Dialog.Ok
        contentItem: Text {
            wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 14; lineHeight: 1.25
            text: "Ticket " + ticket.text.trim() + " · " + cartModel.count + " spare(s), total quantity " + view.cartQtyTotal + ".\n\n"
                  + "The request will be digitally signed with your private key and sent to Dhaksha inventory. "
                  + "It cannot be changed after it is submitted."
        }
        onAccepted: view.doSubmit()
    }
    Dialog {
        id: doneDialog
        property string requestNo
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 400)
        modal: true
        standardButtons: Dialog.Ok
        contentItem: Column {
            spacing: 10
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64; height: 64; radius: 32; color: "#E3F5EC"
                Text { anchors.centerIn: parent; text: "✓"; color: Theme.good; font.pixelSize: 32; font.bold: true }
                NumberAnimation on scale { running: doneDialog.visible; from: 0.3; to: 1; duration: 450; easing.type: Easing.OutBack }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Request submitted"; color: Theme.text; font.pixelSize: 20; font.bold: true }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: doneDialog.requestNo; color: Theme.primary; font.pixelSize: 16; font.bold: true }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Theme.muted; font.pixelSize: 13
                text: "Follow its status under “My requests”." }
        }
    }
}
