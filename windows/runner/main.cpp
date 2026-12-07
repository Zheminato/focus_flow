#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

#ifdef FOCUSFLOW_R2_WINDOWS
#include <aclapi.h>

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

// An opt-in file is accepted only when both the private subdirectory and
// the file are owned by this Windows account. Keep open handles to its
// exact objects for the process lifetime to protect the checked token.
struct McpHandles {
  HANDLE directory = INVALID_HANDLE_VALUE;
  HANDLE token = INVALID_HANDLE_VALUE;
  ~McpHandles() {
    if (token != INVALID_HANDLE_VALUE) ::CloseHandle(token);
    if (directory != INVALID_HANDLE_VALUE) ::CloseHandle(directory);
  }
};

bool PrivateToCurrentUser(HANDLE handle) {
  HANDLE process_token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &process_token))
    return false;
  DWORD size = 0;
  GetTokenInformation(process_token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> token_user(size);
  const bool have_user = size != 0 &&
      GetTokenInformation(process_token, TokenUser, token_user.data(), size,
                          &size);
  ::CloseHandle(process_token);
  if (!have_user) return false;
  auto user = reinterpret_cast<const TOKEN_USER*>(token_user.data())->User.Sid;

  BYTE system_sid[SECURITY_MAX_SID_SIZE]{};
  BYTE administrators_sid[SECURITY_MAX_SID_SIZE]{};
  DWORD system_size = sizeof(system_sid);
  DWORD administrators_size = sizeof(administrators_sid);
  if (!CreateWellKnownSid(WinLocalSystemSid, nullptr, system_sid, &system_size) ||
      !CreateWellKnownSid(WinBuiltinAdministratorsSid, nullptr,
                         administrators_sid, &administrators_size)) {
    return false;
  }

  PSID owner = nullptr;
  PACL dacl = nullptr;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  const DWORD result = GetSecurityInfo(
      handle, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION |
                                  DACL_SECURITY_INFORMATION,
      &owner, nullptr, &dacl, nullptr, &descriptor);
  bool permitted = result == ERROR_SUCCESS && owner != nullptr &&
                   EqualSid(owner, user) && dacl != nullptr;
  bool user_allowed = false;
  if (permitted) {
    for (DWORD i = 0; i < dacl->AceCount && permitted; ++i) {
      void* raw = nullptr;
      if (!GetAce(dacl, i, &raw) || raw == nullptr) {
        permitted = false;
        continue;
      }
      const auto* ace = static_cast<const ACE_HEADER*>(raw);
      if (ace->AceType == ACCESS_DENIED_ACE_TYPE) continue;
      if (ace->AceType != ACCESS_ALLOWED_ACE_TYPE ||
          ace->AceSize < sizeof(ACCESS_ALLOWED_ACE)) {
        permitted = false;
        continue;
      }
      auto* allowed = static_cast<ACCESS_ALLOWED_ACE*>(raw);
      PSID sid = &allowed->SidStart;
      if (!IsValidSid(sid) ||
          (!EqualSid(sid, user) && !EqualSid(sid, system_sid) &&
           !EqualSid(sid, administrators_sid))) {
        permitted = false;
        continue;
      }
      user_allowed = user_allowed || EqualSid(sid, user);
    }
  }
  if (descriptor != nullptr) LocalFree(descriptor);
  return permitted && user_allowed;
}

bool EnableLocalMcp(const std::wstring& profile, McpHandles* handles) {
  const auto directory = profile + L"\\mcp";
  if (!SafeDirectory(directory)) return false;
  handles->directory = CreateFileW(
      directory.c_str(), READ_CONTROL, FILE_SHARE_READ | FILE_SHARE_WRITE,
      nullptr, OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handles->directory == INVALID_HANDLE_VALUE ||
      !PrivateToCurrentUser(handles->directory)) {
    return false;
  }
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(handles->directory, &info) ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) return false;

  const auto token = directory + L"\\token";
  handles->token = CreateFileW(token.c_str(), GENERIC_READ, FILE_SHARE_READ,
                               nullptr, OPEN_EXISTING,
                               FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handles->token == INVALID_HANDLE_VALUE ||
      !GetFileInformationByHandle(handles->token, &info) ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY |
                                FILE_ATTRIBUTE_REPARSE_POINT)) != 0 ||
      info.nNumberOfLinks != 1 || info.nFileSizeHigh != 0 ||
      info.nFileSizeLow != 64 || !PrivateToCurrentUser(handles->token)) {
    return false;
  }
  char bytes[64]{};
  DWORD count = 0;
  const bool valid = ReadFile(handles->token, bytes, static_cast<DWORD>(sizeof(bytes)), &count,
                              nullptr) && count == sizeof(bytes) &&
      std::all_of(bytes, bytes + sizeof(bytes), [](char value) {
        return (value >= '0' && value <= '9') ||
               (value >= 'a' && value <= 'f');
      });
  SecureZeroMemory(bytes, sizeof(bytes));
  return valid &&
         SetEnvironmentVariableW(L"FOCUSFLOW_MCP_TOKEN_FILE", token.c_str());
}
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
      !ClearEnvironmentVariable(L"FOCUSFLOW_MCP_TOKEN_FILE")) return false;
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
  McpHandles mcp_handles;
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
    if (!EnableLocalMcp(profile, &mcp_handles)) {
      MessageBoxW(nullptr,
                  L"MCP \u672a\u542f\u7528\uff1a\u6b64\u526f\u672c\u7684\u9694\u79bb\u6570\u636e\u76ee\u5f55\u7f3a\u5c11\u6709\u6548\u7684\u79c1\u4eba\u6388\u6743\u6587\u4ef6\uff0c"
                  L"\u6216\u8be5\u6587\u4ef6\u7684 Windows \u8bbf\u95ee\u6743\u9650\u4e0d\u7b26\u5408\u8981\u6c42\u3002",
                  L"FocusFlow", MB_OK | MB_ICONERROR);
      ::CoUninitialize();
      return EXIT_FAILURE;
    }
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
