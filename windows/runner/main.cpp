#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

#ifdef FOCUSFLOW_R2_WINDOWS
#include <algorithm>
#include <string>
#include <vector>

namespace {
bool SafeDirectory(const std::wstring& path) {
  const DWORD attrs = GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0 &&
         (attrs & FILE_ATTRIBUTE_REPARSE_POINT) == 0;
}

bool SafeDataFile(const std::wstring& path) {
  const DWORD attrs = GetFileAttributesW(path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES) {
    return GetLastError() == ERROR_FILE_NOT_FOUND;
  }
  return (attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) == 0;
}

struct ProfileLock {
  HANDLE handle = INVALID_HANDLE_VALUE;
  ~ProfileLock() {
    if (handle != INVALID_HANDLE_VALUE) ::CloseHandle(handle);
  }
};

bool ClearEnvironmentVariable(const wchar_t* name) {
  return SetEnvironmentVariableW(name, nullptr) ||
         GetLastError() == ERROR_ENVVAR_NOT_FOUND;
}

bool PrepareProfile(std::wstring* assets, ProfileLock* profile_lock,
                    std::wstring* profile_path) {
  std::wstring module(32768, L'\0');
  const DWORD count = GetModuleFileNameW(nullptr, module.data(),
                                         static_cast<DWORD>(module.size()));
  if (count == 0 || count >= module.size()) return false;
  module.resize(count);
  const auto sep = module.find_last_of(L'\\');
  if (sep == std::wstring::npos || sep < 3 || module[1] != L':') return false;
  const std::wstring dir = module.substr(0, sep);
  // A copied preview must always use its own sibling profile, including
  // when started by Explorer with a different working directory.
  for (auto end = dir.size(); end > 2;) {
    if (!SafeDirectory(dir.substr(0, end))) return false;
    end = dir.rfind(L'\\', end - 1);
    if (end == std::wstring::npos) return false;
  }
#ifdef FOCUSFLOW_WINDOWS_RELEASE
  const auto portable = dir + L"\\portable.flag";
  const DWORD marker = GetFileAttributesW(portable.c_str());
  std::wstring profile;
  if (marker != INVALID_FILE_ATTRIBUTES) {
    if (!SafeDataFile(portable)) return false;
    profile = dir + L"\\FocusFlow-Data";
  } else {
    if (GetLastError() != ERROR_FILE_NOT_FOUND) return false;
    std::wstring local(32768, L'\0');
    const DWORD length = GetEnvironmentVariableW(
        L"LOCALAPPDATA", local.data(), static_cast<DWORD>(local.size()));
    if (length == 0 || length >= local.size()) return false;
    local.resize(length);
    if (local.size() < 3 || local[1] != L':' || local[2] != L'\\' ||
        !SafeDirectory(local)) return false;
    profile = local + L"\\FocusFlow-Desktop";
  }
#else
  const auto profile = dir + L"\\FocusFlow-R2-PreviewData";
#endif
  *profile_path = profile;
  if (!::CreateDirectoryW(profile.c_str(), nullptr) &&
      ::GetLastError() != ERROR_ALREADY_EXISTS) return false;
  if (!SafeDirectory(profile)) return false;
  for (const auto suffix : {L"", L"-journal", L"-wal", L"-shm"}) {
    if (!SafeDataFile(profile + L"\\focus_flow.db" + suffix)) return false;
  }
  if (!SafeDataFile(profile + L"\\session.lock")) return false;
  // Keep an exclusive handle for the process lifetime; a second instance
  // may not open the same preview SQLite database.
  const auto lock = CreateFileW((profile + L"\\session.lock").c_str(),
                               GENERIC_WRITE, 0, nullptr, OPEN_ALWAYS,
                               FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (lock == INVALID_HANDLE_VALUE) return false;
  profile_lock->handle = lock;
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(lock, &info) ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) return false;
  *assets = dir + L"\\data";
  if (!SafeDirectory(*assets)) return false;
  if (!SetCurrentDirectoryW(dir.c_str()) ||
      !SetEnvironmentVariableW(L"FOCUSFLOW_DATA_DIR", profile.c_str()) ||
      !ClearEnvironmentVariable(L"FOCUSFLOW_TEST_MCP_PORT") ||
      !ClearEnvironmentVariable(L"FOCUSFLOW_MCP_TOKEN_FILE") ||
      !ClearEnvironmentVariable(L"FOCUSFLOW_MCP_CLI_OVERRIDE")) return false;
#ifdef FOCUSFLOW_WINDOWS_RELEASE
  return ClearEnvironmentVariable(L"FOCUSFLOW_TEST_MODE") &&
         ClearEnvironmentVariable(L"FOCUSFLOW_TEST_OPEN_MINI") &&
         ClearEnvironmentVariable(L"FOCUSFLOW_R2_PREVIEW");
#else
  return
         SetEnvironmentVariableW(L"FOCUSFLOW_TEST_MODE", L"1") &&
         SetEnvironmentVariableW(L"FOCUSFLOW_R2_PREVIEW", L"1");
#endif
}
}  // namespace
#endif

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

#ifdef FOCUSFLOW_R2_WINDOWS
  std::wstring assets;
  std::wstring profile;
  ProfileLock profile_lock;
  if (!PrepareProfile(&assets, &profile_lock, &profile)) {
#ifdef FOCUSFLOW_WINDOWS_RELEASE
    MessageBoxW(nullptr,
                L"Cannot open the FocusFlow data folder. Check folder permissions "
                L"or close another FocusFlow using the same data folder.",
                L"FocusFlow", MB_OK | MB_ICONERROR);
#else
    MessageBoxW(nullptr,
                L"Cannot open the isolated preview folder. Close other preview "
                L"windows and use an ordinary writable folder.",
                L"FocusFlow R2 Preview", MB_OK | MB_ICONERROR);
#endif
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  const auto mcp_option =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--enable-r2-mcp");
  if (mcp_option != command_line_arguments.end()) {
    command_line_arguments.erase(mcp_option);
    // Only a profile without an explicit preference honors the old flag.
    SetEnvironmentVariableW(L"FOCUSFLOW_MCP_CLI_OVERRIDE", L"1");
  }
  flutter::DartProject project(assets);
#else
  flutter::DartProject project(L"data");
#endif

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
#ifdef FOCUSFLOW_R2_NATIVE_PREVIEW
  const wchar_t* title = L"FocusFlow R2 Preview";
#else
  const wchar_t* title = L"FocusFlow";
#endif
  if (!window.Create(title, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
