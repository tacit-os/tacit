cmake_minimum_required(VERSION 3.21)
project(GrammaEditorEngine LANGUAGES CXX)

find_package(Qt6 6.8 REQUIRED COMPONENTS Quick Qml)
qt_policy(SET QTP0001 NEW)
set(CMAKE_AUTOMOC ON)
set(GRAMMA_QML_IMPORT_DIR "${CMAKE_BINARY_DIR}/qml" CACHE PATH "gràmma QML module output")

qt_add_qml_module(GrammaEditorEngine
    URI Gramma.Editor
    OUTPUT_DIRECTORY "${GRAMMA_QML_IMPORT_DIR}/Gramma/Editor"
    SOURCES richtextbridge.h
)
set_target_properties(GrammaEditorEngine PROPERTIES AUTOMOC ON)
target_compile_features(GrammaEditorEngine PRIVATE cxx_std_17)
target_link_libraries(GrammaEditorEngine PRIVATE Qt6::Quick Qt6::Qml)
