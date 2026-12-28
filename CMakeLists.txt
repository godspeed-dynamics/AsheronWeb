cmake_minimum_required(VERSION 3.25)
project(asheronweb VERSION 0.3.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 6.10 REQUIRED COMPONENTS DBus Gui Network Qml Quick QuickControls2 Sql Test WebChannelQuick WebEngineQuick)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SECRET REQUIRED IMPORTED_TARGET libsecret-1)
qt_standard_project_setup(REQUIRES 6.10)

# The filter engine is Rust; cargo itself knows whether anything changed.
set(SHIELD_LIB ${CMAKE_BINARY_DIR}/shield/release/libasheronweb_shield.a)
add_custom_target(shield_build
    COMMAND cargo build --release --locked --target-dir ${CMAKE_BINARY_DIR}/shield
    WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}/shield BYPRODUCTS ${SHIELD_LIB} USES_TERMINAL)

add_library(core STATIC
    src/apps.cpp src/portable.cpp src/apps.h src/backup.cpp src/backup.h src/claude.cpp src/claude.h
    src/core.cpp src/core.h src/finder.cpp src/finder.h src/nav.cpp src/nav.h src/pages.cpp src/pages.h
    src/shield.cpp src/shield.h src/store.cpp src/store.h src/theme.cpp src/theme.h
    src/translator.cpp src/translator.h src/vault.cpp src/vault.h)
target_compile_definitions(core PUBLIC ASHERONWEB_VERSION="${PROJECT_VERSION}")
target_compile_options(core PRIVATE -Wall -Wextra)
target_include_directories(core PUBLIC src)
add_dependencies(core shield_build)
target_link_libraries(core PUBLIC Qt6::DBus Qt6::Gui Qt6::Network Qt6::Qml Qt6::Sql Qt6::WebEngineQuick PkgConfig::SECRET ${SHIELD_LIB})

file(GLOB QML_FILES RELATIVE ${CMAKE_SOURCE_DIR} CONFIGURE_DEPENDS qml/*.qml)
foreach(file ${QML_FILES})
    get_filename_component(name ${file} NAME)
    set_source_files_properties(${file} PROPERTIES QT_RESOURCE_ALIAS ${name})
endforeach()
qt_add_executable(asheronweb src/main.cpp)
qt_add_qml_module(asheronweb URI AsheronWeb QML_FILES ${QML_FILES} NO_PLUGIN)
file(GLOB PAGE_FILES CONFIGURE_DEPENDS pages/*)
qt_add_resources(asheronweb pages PREFIX /pages BASE pages FILES ${PAGE_FILES})
qt_add_resources(asheronweb icon PREFIX / BASE packaging FILES packaging/dev.asheron.Web.svg packaging/dev.asheron.Web.desktop.in)
file(GLOB CLAUDE_FILES CONFIGURE_DEPENDS claude/*)
qt_add_resources(asheronweb claude PREFIX /claude BASE claude FILES ${CLAUDE_FILES})
file(GLOB SEARCH_FILES CONFIGURE_DEPENDS search/*)
qt_add_resources(asheronweb search PREFIX /search BASE search FILES ${SEARCH_FILES})
file(GLOB INJECT_FILES CONFIGURE_DEPENDS inject/*)
qt_add_resources(asheronweb inject PREFIX /inject BASE inject FILES ${INJECT_FILES})
target_link_libraries(asheronweb PRIVATE core Qt6::WebChannelQuick Qt6::Quick Qt6::QuickControls2)

include(GNUInstallDirs)
# The full path: the desktop session does not search ~/.local/bin, so a bare name would not start from the Start menu.
configure_file(packaging/dev.asheron.Web.desktop.in dev.asheron.Web.desktop @ONLY)
install(TARGETS asheronweb)
install(FILES ${CMAKE_BINARY_DIR}/dev.asheron.Web.desktop DESTINATION share/applications)
install(FILES packaging/dev.asheron.Web.svg DESTINATION share/icons/hicolor/scalable/apps)

enable_testing()
qt_add_executable(test_core tests/test_core.cpp)
qt_add_resources(test_core claude_test PREFIX /claude BASE claude FILES ${CLAUDE_FILES})
target_link_libraries(test_core PRIVATE core Qt6::Test)
add_test(NAME core COMMAND test_core)
