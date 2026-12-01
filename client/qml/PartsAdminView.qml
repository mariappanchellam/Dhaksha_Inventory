import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Officer: maintain the parts catalogue (details, stock, photo, CSV import).
Item {
    id: view
    property var allParts: []
    ListModel { id: partsModel }

    function load() {
        if (!Backend.loggedIn) return
        Backend.call("GET", "/api/parts?all=1", null, function (ok, data, error) {
            if (!ok) return
            allParts = data.parts
            applyFilter()
        })
    }
    function applyFilter() {
        var q = search.text.trim().toLowerCase()
        var keepY = grid.contentY
        partsModel.clear()
        for (var i = 0; i < allParts.length; i++) {
            var p = allParts[i]
            if (lowOnly.selected && p.stockQty > p.reorderLevel) continue
            if (q !== "" && (p.name + " " + p.partNo + " " + p.category).toLowerCase().indexOf(q) < 0) continue
            partsModel.append({ partId: p.id, partNo: p.partNo, name: p.name, category: p.category, description: p.description,
                                unit: p.unit, stockQty: p.stockQty, reorderLevel: p.reorderLevel, active: p.active, hasImage: p.hasImage,
                                version: p.updatedAt })
        }
        grid.contentY = keepY
    }
    function importCsv() {
        Backend.pickFile("CSV files (*.csv *.txt)", function (name, base64, text) {
            Backend.call("POST", "/api/parts/import", { csv: text }, function (ok, data, error) {
                if (!ok) { Theme.error(error); return }
                Theme.notify("Import finished: " + data.created + " new, " + data.updated + " updated, " + data.skipped + " skipped")
                view.load()
            })
        })
    }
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
                Text { text: "Parts catalogue"; color: Theme.text; font.pixelSize: 22; font.bold: true }
                Text { text: partsModel.count + " of " + view.allParts.length + " parts"; color: Theme.muted; font.pixelSize: 13 }
            }
            Item { Layout.fillWidth: true }
            Button { text: "Import CSV"; flat: true; onClicked: view.importCsv() }
            Button { text: "+  Add part"; highlighted: true; onClicked: editor.edit(null) }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            TextField { id: search; Layout.preferredWidth: 300; placeholderText: "Search part name or number"; onTextChanged: view.applyFilter() }
            Chip { id: lowOnly; text: "Low stock only"; tint: Theme.accent; onClicked: { selected = !selected; view.applyFilter() } }
            Item { Layout.fillWidth: true }
        }
        GridView {
            id: grid
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            readonly property int columns: Math.max(1, Math.floor(width / 330))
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
                    border.color: hover.hovered ? "#B9CBE4" : Theme.line
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 10; spacing: 12
                        PartImage { Layout.preferredWidth: 118; Layout.fillHeight: true; partId: cell.model.partId; version: cell.model.version }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Text { Layout.fillWidth: true; text: cell.model.name; color: Theme.text; font.pixelSize: 14; font.bold: true; elide: Text.ElideRight }
                            Text { Layout.fillWidth: true; text: cell.model.partNo + " · " + cell.model.category; color: Theme.muted; font.pixelSize: 11; elide: Text.ElideRight }
                            Item { Layout.fillHeight: true }
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: cell.model.stockQty + " " + cell.model.unit
                                    color: cell.model.stockQty <= cell.model.reorderLevel ? Theme.bad : Theme.good
                                    font.pixelSize: 17; font.bold: true
                                }
                                Text { Layout.fillWidth: true; text: !cell.model.active ? "hidden from customers" : cell.model.stockQty <= cell.model.reorderLevel ? "low stock" : "in stock"; color: Theme.muted; font.pixelSize: 11 }
                                Text { text: "Edit"; color: Theme.primary; font.pixelSize: 13; font.bold: true }
                            }
                        }
                    }
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: editor.edit(cell.model) }
                }
            }
        }
    }

    Dialog {
        id: editor
        property var partId: 0
        property string version: ""
        property bool hasImage: false
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - 24, 560)
        modal: true
        title: partId ? "Edit part" : "Add part"

        function edit(p) {
            partId = p ? p.partId : 0
            version = p ? p.version : ""
            hasImage = p ? p.hasImage : false
            partNo.text = p ? p.partNo : ""; name.text = p ? p.name : ""; category.text = p ? p.category : ""
            description.text = p ? p.description : ""; unit.text = p ? p.unit : "Nos"
            stock.text = p ? p.stockQty : "0"; reorder.text = p ? p.reorderLevel : "0"
            active.checked = p ? p.active : true
            open()
        }
        function save(thenClose) {
            var body = { partNo: partNo.text, name: name.text, category: category.text, description: description.text, unit: unit.text,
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

        contentItem: ColumnLayout {
            spacing: 12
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
                        text: "PNG or JPG up to about 5 MB. Without a photo an illustration is generated automatically." }
                }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 10
                TextField { id: partNo; Layout.preferredWidth: 190; placeholderText: "Part number"; maximumLength: 60 }
                TextField { id: name; Layout.fillWidth: true; placeholderText: "Part name"; maximumLength: 120 }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 10
                TextField { id: category; Layout.fillWidth: true; placeholderText: "Category"; maximumLength: 60 }
                TextField { id: unit; Layout.preferredWidth: 110; placeholderText: "Unit"; maximumLength: 20 }
            }
            TextField { id: description; Layout.fillWidth: true; placeholderText: "Description"; maximumLength: 500 }
            RowLayout {
                Layout.fillWidth: true; spacing: 10
                TextField { id: stock; Layout.fillWidth: true; placeholderText: "Stock quantity"; validator: IntValidator { bottom: 0; top: 999999 } }
                TextField { id: reorder; Layout.fillWidth: true; placeholderText: "Re-order level"; validator: IntValidator { bottom: 0; top: 999999 } }
            }
            CheckBox { id: active; text: "Visible to customers" }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                Button { text: "Cancel"; flat: true; onClicked: editor.close() }
                Button { text: editor.partId ? "Save" : "Save and add photo"; highlighted: true; onClicked: editor.save(editor.partId !== 0) }
            }
        }
    }
}
