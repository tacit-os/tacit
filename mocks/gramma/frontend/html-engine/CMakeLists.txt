cmake_minimum_required(VERSION 3.21)
project(GrammaHtmlEngine LANGUAGES CXX)

find_package(Qt6 6.8 REQUIRED COMPONENTS Gui Qml Quick Network)
qt_policy(SET QTP0001 NEW)
set(CMAKE_AUTOMOC ON)

include(FetchContent)
# litehtml from upstream, newer than its v0.10 release: box shadows, opacity, clipping, tables. The QPainter
# container that draws it (container_qpainter.*) comes from qlitehtml and is kept here.
FetchContent_Declare(litehtml
    GIT_REPOSITORY https://github.com/litehtml/litehtml.git
    GIT_TAG a4df1a0e3eb269f56682644517c0048ca3ffc56f
    PATCH_COMMAND "${CMAKE_COMMAND}" -DSOURCE_DIR=<SOURCE_DIR> -DPATCH=${CMAKE_CURRENT_SOURCE_DIR}/litehtml.patch
        -P "${CMAKE_CURRENT_SOURCE_DIR}/apply-patch.cmake"
)
function(load_litehtml)
    set(CMAKE_POLICY_DEFAULT_CMP0077 NEW)
    set(LITEHTML_BUILD_TESTING OFF)
    set(LITEHTML_ENABLE_LINT OFF)
    set(BUILD_SHARED_LIBS OFF)
    set(CMAKE_POSITION_INDEPENDENT_CODE ON)
    FetchContent_MakeAvailable(litehtml)
    set_target_properties(litehtml gumbo PROPERTIES QT_COMPILE_OPTIONS_DISABLE_WARNINGS ON)
endfunction()
load_litehtml()
FetchContent_GetProperties(litehtml)

set(GRAMMA_QML_IMPORT_DIR "${CMAKE_BINARY_DIR}/qml" CACHE PATH "gràmma QML module output")
qt_add_qml_module(GrammaHtmlEngine
    URI Gramma.Html
    OUTPUT_DIRECTORY "${GRAMMA_QML_IMPORT_DIR}/Gramma/Html"
    SOURCES litehtmlitem.h litehtmlitem.cpp
        container_qpainter.h container_qpainter_p.h container_qpainter.cpp
)
target_compile_features(GrammaHtmlEngine PRIVATE cxx_std_17)
target_link_libraries(GrammaHtmlEngine PRIVATE Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Network litehtml)
# The pinned and patched litehtml comes before any litehtml installed on the system (Homebrew ships one).
target_include_directories(GrammaHtmlEngine BEFORE PRIVATE "${litehtml_SOURCE_DIR}/include")
