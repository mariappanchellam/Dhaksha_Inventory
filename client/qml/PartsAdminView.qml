import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Officer: the spares master list (price list import, prices, HSN, photo, stock).
Item {
    id: view
    property var allParts: []
    property var categories: []
    property string category: ""
    property bool trackStock: false
    ListModel { id: partsModel }

    function load() {
        if (!Backend.loggedIn) return
        Backend.call("GET", "/api/meta", null, function (ok, data) { if (ok) trackStock = data.trackStock })
        Backend.call("GET", "/api/parts?all=1", null, function (ok, data, error) {
            if (!ok) return
            allParts = data.parts
            var seen = {}, cats = []
            for (var i = 0; i < allParts.length; i++)
                if (!seen[allParts[i].category]) { seen[allParts[i].category] = true; cats.push(allParts[i].category) }
            cats.sort()
            categories = cats
            applyFilter()
        })
    }
    function applyFilter() {
        var words = search.text.trim().toLowerCase().split(/\s+/).filter(function (w) { return w !== "" })
        var keepY = grid.contentY
        partsModel.clear()
        for (var i = 0; i < allParts.length; i++) {
            var p = allParts[i]
            if (category !== "" && p.category !== category) continue
            if (noPhoto.selected && p.hasImage) continue
            var hay = (p.partNo + " " + p.name + " " + p.hsn).toLowerCase(), hit = true
            for (var w = 0; hit && w < words.length; w++) hit = hay.indexOf(words[w]) >= 0
            if (!hit) continue
            partsModel.append({ partId: p.id, partNo: String(p.partNo), name: p.name, category: p.category, description: p.description,
                                unit: p.unit, stockQty: p.stockQty, reorderLevel: p.reorderLevel, active: p.active, hasImage: p.hasImage,
                                version: p.updatedAt, hsn: p.hsn, gstRate: p.gstRate, dealerPrice: p.dealerPrice,
                                customerPrice: p.customerPrice, mrp: p.mrp, activity: p.activity, hours: p.hours,
                                storeLocation: p.storeLocation })
        }
        grid.contentY = keepY
    }
    // Lets the officer choose the Excel price list (.xlsx) or a CSV export of it.
    function importPriceList(hideMissing) {
        Backend.pickFile("Price list (*.xlsx *.csv)", function (name, base64, text) {
            var isExcel = name.toLowerCase().endsWith(".xlsx")
            if (!isExcel && !name.toLowerCase().endsWith(".csv")) {
                Theme.error("Choose the Excel file (.xlsx) or a CSV file. Old .xls files: open in Excel and save as .xlsx.")
                return
            }
            importing = true
            Backend.call("POST", "/api/parts/import", isExcel ? { xlsx: base64, hideMissing: hideMissing } : { csv: text, hideMissing: hideMissing },
                         function (ok, data, error) {
                importing = false
                if (!ok) { Theme.error(error); return }
                Theme.notify("Price list imported" + (data.sheet ? " from sheet “" + data.sheet + "”" : "") + ": " + data.created + " new, "
                             + data.updated + " updated, " + data.skipped + " skipped" + (data.hidden ? ", " + data.hidden + " hidden" : ""))
                importDialog.close()
                view.load()
            })
        })
    }
    property bool importing: false
    function openImport() { importDialog.open() }
    Component.onCompleted: load()
    onVisibleChanged: if (visible) load()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            ColumnLayout {
                spacing: 0
                Text { text: "Spares master list"; color: Theme.text; font.pixelSize: 22; font.bold: true }
                Text { text: partsModel.count + " of " + view.allParts.length + " parts"; color: Theme.muted; font.pixelSize: 13 }
            }
            Item { Layout.fillWidth: true }
            Button { text: "Import price list (Excel)"; flat: true; onClicked: importDialog.open() }
            Button { text: "+  Add part"; highlighted: true; onClicked: editor.edit(null) }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            TextField { id: search; Layout.preferredWidth: 300; placeholderText: "Part code, description or HSN"; onTextChanged: view.applyFilter() }
            Chip { id: noPhoto; text: "Without photo"; tint: Theme.accent; onClicked: { selected = !selected; view.applyFilter() } }
            ListView {
                Layout.fillWidth: true
                implicitHeight: 36
                orientation: ListView.Horizontal
                spacing: 6; clip: true
                model: [""].concat(view.categories)
                delegate: Chip {
                    required property string modelData
                    text: modelData === "" ? "All" : modelData
                    selected: view.category === modelData
                    onClicked: { view.category = modelData; view.applyFilter() }
                }
            }
        }
        GridView {
            id: grid
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            readonly property int columns: Math.max(1, Math.floor(width / 340))
            cellWidth: Math.floor(width / columns)
            cellHeight: 124
            model: partsModel
            cacheBuffer: 800
            flickDeceleration: 2200
            maximumFlickVelocity: 9000
            ScrollBar.vertical: ScrollBar {}
            SmoothWheel { flick: grid }
            delegate: Item {
                id: cell
                required property var model
                width: grid.cellWidth; height: grid.cellHeight
                Card {
                    anchors.fill: parent; anchors.margins: 6
                    opacity: cell.model.active ? 1 : 0.55
                    border.color: hover.hovered ? "#B9CCC0" : Theme.line
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 10; spacing: 12
                        PartImage { Layout.preferredWidth: 118; Layout.fillHeight: true; partId: cell.model.partId; version: cell.model.version }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Text { Layout.fillWidth: true; text: cell.model.name; color: Theme.text; font.pixelSize: 14; font.bold: true; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap }
                            Text { Layout.fillWidth: true; text: cell.model.partNo + " · " + cell.model.category; color: Theme.muted; font.pixelSize: 11; elide: Text.ElideRight }
                            Item { Layout.fillHeight: true }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.muted; font.pixelSize: 11
                                text: "HSN " + (cell.model.hsn || "—") + " · GST " + cell.model.gstRate + "%"
                                      + (view.trackStock ? " · stock " + cell.model.stockQty : "") + (cell.model.active ? "" : " · hidden") }
                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: "MRP " + Theme.money(cell.model.mrp); color: Theme.primary; font.pixelSize: 15; font.bold: true }
                                Text { text: "Edit"; color: Theme.primary; font.pixelSize: 13; font.bold: true }
                            }
                        }
                    }
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: editor.edit(cell.model) }
                }
            }
            Column {
                anchors.centerIn: parent
                visible: view.allParts.length === 0
                spacing: 8
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "The master list is empty"; color: Theme.text; font.pixelSize: 18; font.bold: true }
                Text { anchors.horizontalCenter: parent.horizontalCenter; horizontalAlignment: Text.AlignHCenter; color: Theme.muted; font.pixelSize: 13
                    text: "Load your spares price list: choose the Excel file (.xlsx).\nPart codes, descriptions, HSN, GST and prices are read from it." }
                Button {
                    anchors.horizontalCenter: parent.horizontalCenter
                    highlighted: true
                    enabled: !view.importing
                    text: view.importing ? "Importing…" : "Choose the Excel price list…"
                    onClicked: view.importPriceList(false)
                }
            }
        }
    }

    // ---------------------------------------------------------------- import
    Dialog {
        id: importDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - 24, 520)
        modal: true
        title: "Import price list"
        contentItem: ColumnLayout {
            spacing: 10
            Text {
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 13; lineHeight: 1.25
                text: "Choose the Excel price list (.xlsx) exactly as it is - the sheet with the columns “Material” and "
                      + "“Material Description” is found automatically. A CSV export works too.\n\n"
                      + "Recognised columns: Material, Material Description, HSN, GST Rate, Dealer Price (DP), "
                      + "Customer Sale Price (Inc. GST), MRP, Activity Reference, hours, S/Location.\n\n"
                      + "Parts with the same code are updated (photos are kept); new codes are added."
            }
            CheckBox { id: hideMissing; text: "Hide parts that are not in this file from customers" }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                Button { text: "Cancel"; flat: true; onClicked: importDialog.close() }
                Button {
                    highlighted: true
                    enabled: !view.importing
                    text: view.importing ? "Importing…" : "Choose file…"
                    onClicked: view.importPriceList(hideMissing.checked)
                }
            }
        }
    }

    // ---------------------------------------------------------------- editor
    Dialog {
        id: editor
        property var partId: 0
        property string version: ""
        property bool hasImage: false
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - 24, 620)
        height: Math.min(parent.height - 24, implicitHeight)
        modal: true
        title: partId ? "Edit part" : "Add part"

        function edit(p) {
            partId = p ? p.partId : 0
            version = p ? p.version : ""
            hasImage = p ? p.hasImage : false
            partNo.text = p ? p.partNo : ""; name.text = p ? p.name : ""; categoryField.text = p ? p.category : ""
            unit.text = p ? p.unit : "Nos"; hsn.text = p ? p.hsn : ""; gst.text = p ? p.gstRate : "18"
            dealer.text = p ? p.dealerPrice.toFixed(2) : "0"; customer.text = p ? p.customerPrice.toFixed(2) : "0"; mrp.text = p ? p.mrp.toFixed(2) : "0"
            activity.text = p ? p.activity : ""; hours.text = p ? p.hours : "0"; store.text = p ? p.storeLocation : ""
            stock.text = p ? p.stockQty : "0"; reorder.text = p ? p.reorderLevel : "0"
            active.checked = p ? p.active : true
            open()
        }
        function save(thenClose) {
            var body = { partNo: partNo.text, name: name.text, category: categoryField.text, unit: unit.text, hsn: hsn.text,
                         gstRate: parseFloat(gst.text) || 0, dealerPrice: parseFloat(dealer.text) || 0,
                         customerPrice: parseFloat(customer.text) || 0, mrp: parseFloat(mrp.text) || 0,
                         activity: activity.text, hours: parseFloat(hours.text) || 0, storeLocation: store.text,
                         stockQty: parseInt(stock.text) || 0, reorderLevel: parseInt(reorder.text) || 0, active: active.checked }
            Backend.call(partId ? "PUT" : "POST", partId ? "/api/parts/" + partId : "/api/parts", body, function (ok, data, error) {
                if (!ok) { Theme.error(error); return }
                editor.partId = data.part.id; editor.version = data.part.updatedAt
                view.load()
                if (thenClose) { Theme.notify("Part saved"); editor.close() }
            })
        }
        function uploadImage() {
            Backend.pickFile("Images (*.png *.jpg *.jpeg *.webp)", function (fileName, base64) {
                Backend.call("POST", "/api/parts/" + editor.partId + "/image", { data: base64 }, function (ok, data, error) {
                    if (!ok) { Theme.error(error); return }
                    editor.version = data.part.updatedAt; editor.hasImage = true
                    Theme.notify("Photo updated")
                    view.load()
                })
            })
        }

        contentItem: Flickable {
            id: editFlick
            implicitHeight: form.implicitHeight
            contentHeight: form.implicitHeight
            clip: true
            ScrollBar.vertical: ScrollBar {}
            ColumnLayout {
                id: form
                width: editFlick.width
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 14
                    PartImage { Layout.preferredWidth: 176; Layout.preferredHeight: 132; partId: editor.partId; version: editor.version
                        Text { anchors.centerIn: parent; visible: !editor.partId; text: "Save first,\nthen add a photo"; horizontalAlignment: Text.AlignHCenter; color: Theme.muted; font.pixelSize: 12 } }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Button { text: editor.hasImage ? "Replace photo" : "Upload photo"; enabled: editor.partId; onClicked: editor.uploadImage() }
                        Button {
                            text: "Remove photo"; flat: true; visible: editor.hasImage
                            onClicked: Backend.call("DELETE", "/api/parts/" + editor.partId + "/image", null, function (ok, data, error) {
                                if (!ok) { Theme.error(error); return }
                                editor.version = data.part.updatedAt; editor.hasImage = false; view.load()
                            })
                        }
                        Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted; font.pixelSize: 11
                            text: "PNG or JPG up to about 5 MB. Without a photo an illustration is shown." }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    TextField { id: partNo; Layout.preferredWidth: 150; placeholderText: "Part code (Material)"; maximumLength: 60 }
                    TextField { id: name; Layout.fillWidth: true; placeholderText: "Material description"; maximumLength: 160 }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    TextField { id: categoryField; Layout.fillWidth: true; placeholderText: "Category (empty = automatic)"; maximumLength: 60 }
                    TextField { id: hsn; Layout.preferredWidth: 130; placeholderText: "HSN"; maximumLength: 20 }
                    TextField { id: gst; Layout.preferredWidth: 90; placeholderText: "GST %"; validator: DoubleValidator { bottom: 0; top: 100 } }
                    TextField { id: unit; Layout.preferredWidth: 80; placeholderText: "Unit"; maximumLength: 20 }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    TextField { id: dealer; Layout.fillWidth: true; placeholderText: "Dealer price (DP)"; validator: DoubleValidator { bottom: 0 } }
                    TextField { id: customer; Layout.fillWidth: true; placeholderText: "Customer price incl. GST"; validator: DoubleValidator { bottom: 0 } }
                    TextField { id: mrp; Layout.fillWidth: true; placeholderText: "MRP excl. GST"; validator: DoubleValidator { bottom: 0 } }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    TextField { id: activity; Layout.fillWidth: true; placeholderText: "Activity reference"; maximumLength: 120 }
                    TextField { id: hours; Layout.preferredWidth: 90; placeholderText: "Hours"; validator: DoubleValidator { bottom: 0; top: 999 } }
                    TextField { id: store; Layout.preferredWidth: 130; placeholderText: "S/Location"; maximumLength: 40 }
                }
                RowLayout {
                    visible: view.trackStock
                    Layout.fillWidth: true; spacing: 10
                    TextField { id: stock; Layout.fillWidth: true; placeholderText: "Stock quantity"; validator: IntValidator { bottom: 0; top: 999999 } }
                    TextField { id: reorder; Layout.fillWidth: true; placeholderText: "Re-order level"; validator: IntValidator { bottom: 0; top: 999999 } }
                }
                RowLayout {
                    Layout.fillWidth: true
                    CheckBox { id: active; text: "Visible to customers" }
                    Item { Layout.fillWidth: true }
                    Button { text: "Cancel"; flat: true; onClicked: editor.close() }
                    Button { text: editor.partId ? "Save" : "Save and add photo"; highlighted: true; onClicked: editor.save(editor.partId !== 0) }
                }
            }
        }
    }
}
