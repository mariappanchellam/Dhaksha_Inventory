find_package(Qt6 REQUIRED COMPONENTS Gui Network Sql HttpServer)

qt_add_executable(dhaksha_server
    main.cpp
    ApiServer.cpp ApiServer.h
    Database.cpp Database.h
    PartArt.cpp PartArt.h)
target_link_libraries(dhaksha_server PRIVATE dhaksha_crypto Qt6::Gui Qt6::Network Qt6::Sql Qt6::HttpServer)
