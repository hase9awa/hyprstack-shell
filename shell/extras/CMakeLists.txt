# Version
add_executable(version version.cpp)
target_compile_definitions(version PRIVATE
    PROJECT_NAME="${PROJECT_NAME}"
    VERSION="${VERSION}"
    GIT_REVISION="${GIT_REVISION}"
    DISTRIBUTOR="${DISTRIBUTOR}"
)
install(TARGETS version DESTINATION "${INSTALL_LIBDIR}")

# Submit PPPoE credentials on a private stdin pipe, never in the process list.
find_package(PkgConfig REQUIRED)
pkg_check_modules(LibNM REQUIRED IMPORTED_TARGET libnm>=1.10)
add_executable(hyprstack-pppoe pppoe.cpp)
target_link_libraries(hyprstack-pppoe PRIVATE Qt6::Core PkgConfig::LibNM)
install(TARGETS hyprstack-pppoe DESTINATION "${INSTALL_LIBDIR}")
