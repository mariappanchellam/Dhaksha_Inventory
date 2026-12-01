cmake_minimum_required(VERSION 3.21)
project(DhakshaInventory VERSION 1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

# The server is a normal desktop/Linux/Windows program. The client is built
# either as a desktop app or - with the Qt for WebAssembly kit - as the web site.
if(EMSCRIPTEN OR ANDROID OR IOS)
    set(_default_server OFF)
else()
    set(_default_server ON)
endif()
option(DHAKSHA_BUILD_SERVER "Build the inventory server" ${_default_server})
option(DHAKSHA_BUILD_CLIENT "Build the QML client" ON)

# --- shared crypto (Monocypher + thin Qt wrapper) -----------------------------
find_package(Qt6 6.5 REQUIRED COMPONENTS Core)
qt_standard_project_setup(REQUIRES 6.5)

add_library(dhaksha_crypto STATIC
    third_party/monocypher/monocypher.c
    shared/crypto.cpp shared/crypto.h)
target_include_directories(dhaksha_crypto PUBLIC shared third_party/monocypher)
target_link_libraries(dhaksha_crypto PUBLIC Qt6::Core)
set_source_files_properties(third_party/monocypher/monocypher.c PROPERTIES SKIP_AUTOMOC ON)

if(DHAKSHA_BUILD_SERVER)
    add_subdirectory(server)
endif()
if(DHAKSHA_BUILD_CLIENT)
    add_subdirectory(client)
endif()
