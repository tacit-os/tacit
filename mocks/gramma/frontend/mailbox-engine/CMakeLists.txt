cmake_minimum_required(VERSION 3.21)
project(GrammaMailboxEngine LANGUAGES CXX)

find_package(Qt6 6.8 REQUIRED COMPONENTS Qml Gui Network Concurrent LinguistTools)
qt_policy(SET QTP0001 NEW)
set(CMAKE_AUTOMOC ON)
set(GRAMMA_QML_IMPORT_DIR "${CMAKE_BINARY_DIR}/qml" CACHE PATH "gràmma QML module output")

qt_add_qml_module(GrammaMailboxEngine
    URI Gramma.Mailbox
    OUTPUT_DIRECTORY "${GRAMMA_QML_IMPORT_DIR}/Gramma/Mailbox"
    SOURCES PreviewMailbox.h MailLanguage.h
)
qt_add_lrelease(TS_FILES ../i18n/gramma_de.ts ../i18n/gramma_id.ts ../i18n/gramma_hi.ts QM_FILES_OUTPUT_VARIABLE mail_catalogues)
qt_add_resources(GrammaMailboxEngine "mail_translations"
    PREFIX "/gramma/i18n" BASE "${CMAKE_CURRENT_BINARY_DIR}" FILES ${mail_catalogues})
set_target_properties(GrammaMailboxEngine PROPERTIES AUTOMOC ON)
target_compile_features(GrammaMailboxEngine PUBLIC cxx_std_17)
target_include_directories(GrammaMailboxEngine PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(GrammaMailboxEngine PUBLIC Qt6::Qml Qt6::Gui Qt6::Network Qt6::Concurrent)
