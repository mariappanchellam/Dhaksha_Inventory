find_package(Qt6 REQUIRED COMPONENTS Gui Widgets Network Qml Quick QuickControls2 Svg)

qt_add_executable(dhaksha_inventory main.cpp)

set_source_files_properties(qml/Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
set(_qml_files
    Main.qml Theme.qml Card.qml Chip.qml StatusBadge.qml SmoothWheel.qml PartImage.qml DateField.qml
    StatCard.qml HBarList.qml Labeled.qml QtyStepper.qml TopBar.qml LoginPage.qml
    CustomerPage.qml CatalogView.qml RequestsBrowser.qml RequestDetail.qml
    OfficerPage.qml DashboardView.qml SentItemsView.qml PartsAdminView.qml UsersView.qml SettingsView.qml)
foreach(_f ${_qml_files})
    set_source_files_properties(qml/${_f} PROPERTIES QT_RESOURCE_ALIAS ${_f})
    list(APPEND _qml_paths qml/${_f})
endforeach()

qt_add_qml_module(dhaksha_inventory
    URI DhakshaInventory
    VERSION 1.0
    SOURCES Backend.cpp Backend.h
    QML_FILES ${_qml_paths})

target_link_libraries(dhaksha_inventory PRIVATE
    dhaksha_crypto Qt6::Gui Qt6::Widgets Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::Svg)

# SVG part illustrations need the SVG image plugin (matters for the static WebAssembly build).
qt_import_plugins(dhaksha_inventory INCLUDE Qt6::QSvgPlugin)

if(EMSCRIPTEN)
    # Argon2 key derivation needs 32 MiB of working memory on top of the UI.
    target_link_options(dhaksha_inventory PRIVATE -sALLOW_MEMORY_GROWTH=1 -sINITIAL_MEMORY=128MB)
endif()

if(ANDROID)
    # HTTPS on Android needs the OpenSSL libraries packaged inside the APK.
    include(FetchContent)
    FetchContent_Declare(android_openssl
        URL https://github.com/KDAB/android_openssl/archive/refs/heads/master.zip
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
    FetchContent_MakeAvailable(android_openssl)
    include(${android_openssl_SOURCE_DIR}/android_openssl.cmake)
    add_android_openssl_libraries(dhaksha_inventory)
    set_target_properties(dhaksha_inventory PROPERTIES
        QT_ANDROID_PACKAGE_NAME "in.dhaksha.inventory"
        QT_ANDROID_APP_NAME "Dhaksha Inventory"
        QT_ANDROID_VERSION_NAME "1.0"
        QT_ANDROID_VERSION_CODE 1)
endif()
