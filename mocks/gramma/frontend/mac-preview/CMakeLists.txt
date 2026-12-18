cmake_minimum_required(VERSION 3.21)
project(GrammaMacPreview LANGUAGES CXX OBJCXX)

# The macOS preview uses Qt Quick's Metal backend.
set(CMAKE_DISABLE_FIND_PACKAGE_WrapVulkanHeaders TRUE)
find_package(Qt6 6.8 REQUIRED COMPONENTS Quick QuickControls2 Widgets Concurrent)
find_package(Python3 REQUIRED COMPONENTS Interpreter)

qt_standard_project_setup()
qt_add_executable(GrammaMacPreview MACOSX_BUNDLE main.cpp MacWindowMaterial.mm)
target_compile_features(GrammaMacPreview PRIVATE cxx_std_17)
target_link_libraries(GrammaMacPreview PRIVATE Qt6::Quick Qt6::QuickControls2 Qt6::Widgets)
add_subdirectory(../html-engine html-engine)
add_subdirectory(../editor-engine editor-engine)
add_subdirectory(../mailbox-engine mailbox-engine)
target_link_libraries(GrammaMacPreview PRIVATE GrammaMailboxEngine GrammaHtmlEngine)
add_dependencies(GrammaMacPreview GrammaMailboxEngineplugin)
add_dependencies(GrammaMacPreview GrammaHtmlEngineplugin GrammaEditorEngineplugin)
find_library(APPKIT_FRAMEWORK AppKit REQUIRED)
find_library(QUARTZCORE_FRAMEWORK QuartzCore REQUIRED)
target_link_libraries(GrammaMacPreview PRIVATE "${APPKIT_FRAMEWORK}" "${QUARTZCORE_FRAMEWORK}")
target_compile_definitions(GrammaMacPreview PRIVATE
    PREVIEW_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}"
    PREVIEW_IMPORT_DIR="${CMAKE_CURRENT_BINARY_DIR}/qml"
)
set_target_properties(GrammaMacPreview PROPERTIES
    MACOSX_BUNDLE_GUI_IDENTIFIER co.tacitos.gramma.local-preview
    MACOSX_BUNDLE_BUNDLE_NAME "gràmma Preview"
)

add_custom_target(stagePreview
    COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/prepare.py"
        "${CMAKE_CURRENT_BINARY_DIR}/qml"
    VERBATIM
)
add_dependencies(GrammaMacPreview stagePreview)


find_package(Qt6 6.8 QUIET COMPONENTS QuickTest)
if(TARGET Qt6::QuickTest)
    qt_add_executable(GrammaIntegrationTest ../../tests/grammad_frontend_main.cpp)
    target_link_libraries(GrammaIntegrationTest PRIVATE Qt6::QuickTest GrammaMailboxEngine GrammaHtmlEngine)
    target_include_directories(GrammaIntegrationTest PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    add_dependencies(GrammaIntegrationTest GrammaMacPreview)
endif()
