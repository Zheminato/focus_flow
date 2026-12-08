cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "windows_credentials.cpp"
  "mcp_settings.cpp"
  "backup_destination.cpp"
  "desktop_mini_window.cpp"
  "quick_record_window.cpp"
  "plan_notice.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})
# Match the UTF-8 source files even on Windows hosts with a legacy ANSI code page.
# Native prompts and tray captions contain localized wide literals.
if(MSVC)
  target_compile_options(${BINARY_NAME} PRIVATE /utf-8)
endif()

if(FOCUSFLOW_R2_NATIVE_PREVIEW OR FOCUSFLOW_WINDOWS_RELEASE)
  target_compile_definitions(${BINARY_NAME} PRIVATE "FOCUSFLOW_R2_WINDOWS=1")
  target_link_libraries(${BINARY_NAME} PRIVATE bcrypt)
endif()
if(FOCUSFLOW_WINDOWS_RELEASE)
  target_compile_definitions(${BINARY_NAME} PRIVATE "FOCUSFLOW_WINDOWS_RELEASE=1")
elseif(FOCUSFLOW_R2_NATIVE_PREVIEW)
  target_compile_definitions(${BINARY_NAME} PRIVATE "FOCUSFLOW_R2_NATIVE_PREVIEW=1")
endif()

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)

target_link_libraries(${BINARY_NAME} PRIVATE advapi32 comctl32 imm32 shell32 ole32 uuid)
