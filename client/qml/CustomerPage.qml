import QtQuick
import QtQuick.Layouts

// Home screen of the customer login.
Item {
    id: page
    property int tab: 0
    property int openCount: 0

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        TopBar {
            Layout.fillWidth: true
            tabs: ["Spares request", "My requests"]
            badges: ({ 1: page.openCount })
            currentIndex: page.tab
            onSelected: (i) => page.tab = i
        }
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: page.tab
            CatalogView { onSubmitted: { page.tab = 1 } }
            RequestsBrowser {
                officer: false
                onCountsUpdated: (c) => page.openCount = (c.PENDING || 0) + (c.PROCESSING || 0) + (c.DISPATCHED || 0)
            }
        }
    }
}
