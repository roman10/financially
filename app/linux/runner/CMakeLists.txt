cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "kept_window.cc"
  "window_channel.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")
target_compile_definitions(${BINARY_NAME} PRIVATE APP_NAME="${APP_NAME}")

# Flutter's library brings an unwinder for C++ exceptions of its own, which would
# take the place of the system's. The two don't fit together, so every exception
# would end the app. `flutter_secure_storage` throws one if the keyring is locked
# or missing. The first library in the program wins, so this has to stay before
# all others: `readelf -d` on the program shows libgcc_s first.
target_link_options(${BINARY_NAME} PRIVATE
  "-Wl,--push-state,--no-as-needed,-lgcc_s,--pop-state")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# The program that AI apps start to use the ledger that is open: see `packages/agents`. The app tells
# people where it is, so it has to stay beside the app under this name.
include("${FLUTTER_MANAGED_DIR}/ephemeral/generated_config.cmake")
set(MCP_PROGRAM "${CMAKE_BINARY_DIR}/pursefolk-mcp")
set(MCP_DIR "${CMAKE_SOURCE_DIR}/../../packages/agents")
string(REPLACE "linux-" "" MCP_ARCH "${FLUTTER_TARGET_PLATFORM}")
file(GLOB_RECURSE MCP_SOURCES CONFIGURE_DEPENDS
  "${MCP_DIR}/bin/*.dart" "${MCP_DIR}/lib/*.dart")
add_custom_command(
  OUTPUT "${MCP_PROGRAM}"
  COMMAND "${FLUTTER_ROOT}/bin/cache/dart-sdk/bin/dart" compile exe
    --target-os linux --target-arch "${MCP_ARCH}" --verbosity warning
    -o "${MCP_PROGRAM}" bin/pursefolk_mcp.dart
  WORKING_DIRECTORY "${MCP_DIR}"
  DEPENDS ${MCP_SOURCES} "${MCP_DIR}/../../pubspec.lock"
    "${FLUTTER_ROOT}/bin/cache/dart-sdk/version"
  VERBATIM
)
add_custom_target(mcp_program ALL DEPENDS "${MCP_PROGRAM}")
