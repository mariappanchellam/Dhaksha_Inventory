import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Customer: browse the illustrated parts catalogue, fill the request form, submit.
Item {
    id: view
    signal submitted(var request)

    property var allParts: []
    property var categories: []
    property string category: ""
    property var meta: ({ customerTypes: [], serviceEngineers: [], priorities: ["Normal", "High", "Urgent"] })
    property int cartRevision: 0
    property string pendingUuid: Backend.newUuid()
    property bool submitting: false
    readonly property bool wide: width >= 1040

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
            categories = cats
            applyFilter()
        })
        Backend.call("GET", "/api/meta", null, function (ok, data) { if (ok) meta = data })
    }
    function applyFilter() {
        var q = search.text.trim().toLowerCase()
        partsModel.clear()
        for (var i = 0; i < allParts.length; i++) {
            var p = allParts[i]
            if (category !== "" && p.category !== category) continue
            if (q !== "" && (p.name + " " + p.partNo + " " + p.category + " " + p.description).toLowerCase().indexOf(q) < 0) continue
            partsModel.append({ partId: p.id, partNo: p.partNo, name: p.name, category: p.category,
                                description: p.description, unit: p.unit, stockQty: p.stockQty, version: p.updatedAt })
        }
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
    }
    function validate() {
        if (cartModel.count === 0) return "Select at least one part from the catalogue."
        if (engineerValue() === "") return "Enter the service engineer."
        if (customerType.currentIndex < 0) return "Choose the customer type."
        if (crm.text.trim() === "") return "Enter the CRM ticket number."
        return ""
    }
    function engineerValue() { return meta.serviceEngineers.length ? engineerBox.currentText : engineerField.text.trim() }
    function doSubmit() {
        var items = []
        for (var i = 0; i < cartModel.count; i++) items.push({ partId: cartModel.get(i).partId, qty: cartModel.get(i).qty })
        var request = {
            clientUuid: pendingUuid, requestDate: dateField.value, serviceEngineer: engineerValue(),
            customerType: customerType.currentText, crmTicket: crm.text.trim(), priority: view.priority,
            deliveryLocation: location.text.trim(), remarks: remarks.text.trim(), items: items
        }
        submitting = true
        Backend.submitRequest(request, function (ok, data, error) {
            submitting = false
            if (!ok) { Theme.error(error); return }
            cartModel.clear(); cartRevision++
            crm.text = ""; remarks.text = ""; view.priority = "Normal"
            pendingUuid = Backend.newUuid()
            cartDrawer.close()
            doneDialog.requestNo = data.request.requestNo
            doneDialog.open()
            view.submitted(data.request)
        })
    }
    property string priority: "Normal"

    Component.onCompleted: load()

    // ---------------------------------------------------------------- catalogue
    ColumnLayout {
        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
        anchors.right: view.wide ? sidePane.left : parent.right
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            ColumnLayout {
                spacing: 0
                Text { text: "Parts catalogue"; color: Theme.text; font.pixelSize: 22; font.bold: true }
                Text { text: partsModel.count + " of " + view.allParts.length + " parts"; color: Theme.muted; font.pixelSize: 13 }
            }
            Item { Layout.fillWidth: true }
            TextField {
                id: search
                Layout.preferredWidth: Math.min(340, view.width * 0.42)
                placeholderText: "Search part name or number"
                onTextChanged: filterTimer.restart()
                Timer { id: filterTimer; interval: 180; onTriggered: view.applyFilter() }
            }
        }
        ListView {
            Layout.fillWidth: true
            implicitHeight: 40
            orientation: ListView.Horizontal
            spacing: 8
            clip: true
            model: [""].concat(view.categories)
            delegate: Chip {
                required property string modelData
                text: modelData === "" ? "All parts" : modelData
                selected: view.category === modelData
                onClicked: { view.category = modelData; view.applyFilter() }
            }
        }

        GridView {
            id: grid
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            readonly property int columns: Math.max(2, Math.floor(width / 215))
            cellWidth: Math.floor(width / columns)
            cellHeight: 286
            model: partsModel
            cacheBuffer: 900
            // fluid, weighty flick
            flickDeceleration: 2200
            maximumFlickVelocity: 9000
            boundsBehavior: Flickable.DragAndOvershootBounds
            ScrollBar.vertical: ScrollBar {}
            SmoothWheel { flick: grid }

            populate: Transition {
                id: popTrans
                SequentialAnimation {
                    PropertyAction { property: "opacity"; value: 0 }
                    PauseAnimation { duration: Math.min(popTrans.ViewTransition.index, 14) * 28 }
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 320 }
                        NumberAnimation { property: "y"; from: popTrans.ViewTransition.destination.y + 36; duration: 420; easing.type: Easing.OutCubic }
                    }
                }
            }
            add: Transition {
                id: addTrans
                SequentialAnimation {
                    PropertyAction { property: "opacity"; value: 0 }
                    PauseAnimation { duration: Math.min(addTrans.ViewTransition.index, 14) * 24 }
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 280 }
                        NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: 360; easing.type: Easing.OutBack }
                    }
                }
            }
            displaced: Transition { NumberAnimation { properties: "x,y"; duration: 320; easing.type: Easing.OutCubic } }

            delegate: Item {
                id: cell
                required property var model
                readonly property int inCart: view.cartQty(model.partId)
                width: grid.cellWidth
                height: grid.cellHeight

                Card {
                    id: card
                    anchors.fill: parent
                    anchors.margins: 7
                    border.color: cell.inCart > 0 ? Theme.primary : (cardHover.hovered ? "#B9CBE4" : Theme.line)
                    border.width: cell.inCart > 0 ? 2 : 1
                    scale: cardHover.hovered ? 1.025 : 1
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: 180 } }
                    HoverHandler { id: cardHover }

                    PartImage {
                        id: photo
                        x: 8; y: 8; width: parent.width - 16; height: 132
                        partId: cell.model.partId
                        version: cell.model.version
                    }
                    Rectangle {
                        x: 16; y: 16; height: 22; radius: 11; width: catText.implicitWidth + 16; color: "#CC0D2440"
                        Text { id: catText; anchors.centerIn: parent; text: cell.model.category; color: "white"; font.pixelSize: 10; font.bold: true }
                    }
                    Column {
                        x: 14; y: 150; width: parent.width - 28
                        spacing: 2
                        Text { width: parent.width; text: cell.model.name; color: Theme.text; font.pixelSize: 14; font.bold: true; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap; height: 36 }
                        Text { width: parent.width; text: cell.model.partNo; color: Theme.muted; font.pixelSize: 11; elide: Text.ElideRight }
                        Text {
                            text: cell.model.stockQty > 0 ? "In stock: " + cell.model.stockQty + " " + cell.model.unit : "Out of stock - can still be requested"
                            color: cell.model.stockQty > 0 ? Theme.good : Theme.accent; font.pixelSize: 11
                            width: parent.width; elide: Text.ElideRight
                        }
                    }
                    Item {
                        x: 12; width: parent.width - 24; height: 38
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                        Button {
                            anchors.fill: parent
                            visible: cell.inCart === 0
                            text: "+  Add"
                            flat: true
                            topInset: 0; bottomInset: 0
                            Material.foreground: Theme.primary
                            background: Rectangle { radius: 19; color: parent.down ? "#D6E4F7" : "#EAF1FB" }
                            onClicked: view.setQty(cell.model, 1)
                        }
                        QtyStepper {
                            anchors.fill: parent
                            visible: cell.inCart > 0
                            value: cell.inCart
                            onChanged: (v) => view.setQty(cell.model, v)
                        }
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                visible: partsModel.count === 0
                spacing: 6
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "No parts match your search"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Try a different word or category."; color: Theme.muted; font.pixelSize: 13 }
            }
        }
    }

    // ---------------------------------------------------------------- cart / form
    Rectangle {
        id: sidePane
        visible: view.wide
        width: 400
        anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
        color: Theme.card
        Rectangle { width: 1; height: parent.height; color: Theme.line }
    }
    Drawer {
        id: cartDrawer
        edge: Qt.RightEdge
        width: Math.min(view.width, 420)
        height: view.Window.height
        Item { id: drawerSlot; anchors.fill: parent }
    }
    // floating cart button for narrow screens
    Rectangle {
        visible: !view.wide
        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20
        width: fabRow.implicitWidth + 36; height: 56; radius: 28
        color: Theme.accent
        scale: fabTap.pressed ? 0.94 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        Row {
            id: fabRow
            anchors.centerIn: parent; spacing: 8
            Text { text: "Request"; color: "white"; font.pixelSize: 15; font.bold: true }
            Rectangle {
                width: 26; height: 26; radius: 13; color: "white"
                Text { anchors.centerIn: parent; text: view.cartQtyTotal; color: Theme.accent; font.pixelSize: 12; font.bold: true }
            }
        }
        TapHandler { id: fabTap; onTapped: cartDrawer.open() }
    }

    Item {
        id: cartPanel
        parent: view.wide ? sidePane : drawerSlot
        anchors.fill: parent

        Flickable {
            id: formFlick
            anchors.fill: parent
            anchors.bottomMargin: footer.height
            contentHeight: formCol.implicitHeight + 32
            clip: true
            flickDeceleration: 2200
            ScrollBar.vertical: ScrollBar {}
            SmoothWheel { flick: formFlick }

            ColumnLayout {
                id: formCol
                x: 20; y: 16; width: parent.width - 40
                spacing: 12

                Text { text: "Request details"; color: Theme.text; font.pixelSize: 20; font.bold: true }
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    DateField { id: dateField; Layout.preferredWidth: 150; label: "Date"; value: Backend.today() }
                    TextField { id: crm; Layout.fillWidth: true; placeholderText: "CRM ticket number"; maximumLength: 60 }
                }
                Labeled { label: "Service engineer"; Layout.fillWidth: true; visible: view.meta.serviceEngineers.length > 0
                    ComboBox { id: engineerBox; model: view.meta.serviceEngineers } }
                TextField { id: engineerField; Layout.fillWidth: true; visible: view.meta.serviceEngineers.length === 0
                    placeholderText: "Service engineer"; maximumLength: 80 }
                Labeled { label: "Customer type"; Layout.fillWidth: true
                    ComboBox { id: customerType; model: view.meta.customerTypes } }
                Labeled { label: "Priority"; Layout.fillWidth: true
                    Row {
                        spacing: 8
                        Repeater {
                            model: view.meta.priorities
                            Chip {
                                required property string modelData
                                text: modelData
                                tint: Theme.priorityColor(modelData)
                                selected: view.priority === modelData
                                onClicked: view.priority = modelData
                            }
                        }
                    }
                }
                TextField { id: location; Layout.fillWidth: true; placeholderText: "Delivery location (city / site address)"; maximumLength: 300 }
                TextArea { id: remarks; Layout.fillWidth: true; placeholderText: "Remarks for the inventory team"; wrapMode: TextEdit.Wrap; implicitHeight: 84 }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    Text { text: "Selected parts"; color: Theme.text; font.pixelSize: 16; font.bold: true; Layout.fillWidth: true }
                    Text { text: cartModel.count + " parts · " + view.cartQtyTotal + " qty"; color: Theme.muted; font.pixelSize: 12 }
                }
                Rectangle {
                    visible: cartModel.count === 0
                    Layout.fillWidth: true; implicitHeight: 84; radius: 12; color: "#F4F7FB"; border.color: Theme.line
                    Text { anchors.centerIn: parent; width: parent.width - 32; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                        text: "Nothing selected yet.\nTap “Add” on a part in the catalogue."; color: Theme.muted; font.pixelSize: 13 }
                }
                ListView {
                    id: cartList
                    Layout.fillWidth: true
                    implicitHeight: contentHeight
                    interactive: false
                    spacing: 8
                    model: cartModel
                    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 220 } NumberAnimation { property: "x"; from: 40; to: 0; duration: 260; easing.type: Easing.OutCubic } }
                    remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 180 } NumberAnimation { property: "x"; to: 60; duration: 180 } }
                    displaced: Transition { NumberAnimation { properties: "y"; duration: 240; easing.type: Easing.OutCubic } }
                    delegate: Rectangle {
                        id: line
                        required property var model
                        width: cartList.width; height: 64; radius: 12
                        color: "#F6F8FC"
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 8; spacing: 10
                            PartImage { Layout.preferredWidth: 48; Layout.preferredHeight: 48; partId: line.model.partId; version: line.model.version }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 0
                                Text { Layout.fillWidth: true; text: line.model.name; color: Theme.text; font.pixelSize: 13; font.bold: true; elide: Text.ElideRight }
                                Text { Layout.fillWidth: true; text: line.model.partNo + " · " + line.model.unit; color: Theme.muted; font.pixelSize: 11; elide: Text.ElideRight }
                            }
                            QtyStepper { value: line.model.qty; onChanged: (v) => view.setQty(line.model, v) }
                        }
                    }
                }
            }
        }
        Rectangle {
            id: footer
            anchors.bottom: parent.bottom
            width: parent.width; height: 92
            color: Theme.card
            Rectangle { width: parent.width; height: 1; color: Theme.line }
            Button {
                anchors.fill: parent; anchors.margins: 16
                highlighted: true
                Material.accent: Theme.accent
                font.pixelSize: 15
                enabled: !view.submitting
                text: view.submitting ? "Submitting…" : (view.cartQtyTotal > 0 ? "Submit request  (" + view.cartQtyTotal + " items)" : "Submit request")
                onClicked: {
                    var problem = view.validate()
                    if (problem !== "") { Theme.error(problem); return }
                    confirmDialog.open()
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
            text: "You are requesting " + view.cartQtyTotal + " item(s) across " + cartModel.count + " part(s).\n\n"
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
