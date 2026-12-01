import QtQuick
import QtQuick.Layouts

// Home screen of the inventory officer / inventory head login.
Item {
    id: page
    property int tab: 0
    property int pendingCount: 0

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        TopBar {
            Layout.fillWidth: true
            tabs: ["Dashboard", "Requests", "Sent items", "Parts", "Users", "Settings"]
            badges: ({ 1: page.pendingCount })
            currentIndex: page.tab
            onSelected: (i) => page.tab = i
        }
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: page.tab
            DashboardView {
                onPendingChanged: (n) => page.pendingCount = n
                onOpenRequests: (preset) => { page.tab = 1; browser.applyPreset(preset) }
                onOpenTab: (i) => page.tab = i
            }
            RequestsBrowser {
                id: browser
                officer: true
                onCountsUpdated: (c) => { if (c.PENDING !== undefined) page.pendingCount = c.PENDING }
            }
            SentItemsView {}
            PartsAdminView {}
            UsersView { onOpenRequests: (preset) => { page.tab = 1; browser.applyPreset(preset) } }
            SettingsView {}
        }
    }
}
