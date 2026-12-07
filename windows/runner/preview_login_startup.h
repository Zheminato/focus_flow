#ifndef RUNNER_PREVIEW_LOGIN_STARTUP_H_
#define RUNNER_PREVIEW_LOGIN_STARTUP_H_

#include <windows.h>

#include <cstdint>
#include <string>

namespace preview_login_startup {

constexpr wchar_t kRunKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";

enum class State { kDisabled, kEnabled, kConflict, kUnavailable };

inline const char* Encode(State state) {
  switch (state) {
    case State::kDisabled: return "disabled";
    case State::kEnabled: return "enabled";
    case State::kConflict: return "conflict";
    default: return "unavailable";
  }
}

// Deliberately scope the setting to an exact portable executable, not to the
// app name, profile version, or whichever preview executable moved last.
inline std::wstring EntryName(const std::wstring& module) {
  std::uint64_t hash = 14695981039346656037ULL;
  for (wchar_t c : module) {
    hash ^= static_cast<std::uint64_t>(c);
    hash *= 1099511628211ULL;
  }
#ifdef FOCUSFLOW_WINDOWS_RELEASE
  return L"FocusFlow.Desktop." + std::to_wstring(hash);
#else
  return L"FocusFlow.R2.Preview." + std::to_wstring(hash);
#endif
}

inline State Inspect(HKEY key, const std::wstring& name,
                     const std::wstring& command) {
  const DWORD expected_size = static_cast<DWORD>(
      (command.size() + 1) * sizeof(wchar_t));
  std::wstring value(command.size() + 1, L'\0');
  DWORD type = 0;
  DWORD size = expected_size;
  const LSTATUS read = RegQueryValueExW(
      key, name.c_str(), nullptr, &type,
      reinterpret_cast<BYTE*>(value.data()), &size);
  if (read == ERROR_FILE_NOT_FOUND) return State::kDisabled;
  if (read == ERROR_MORE_DATA) return State::kConflict;
  if (read != ERROR_SUCCESS) return State::kUnavailable;
  if (type != REG_SZ || size != expected_size || value.back() != L'\0' ||
      value.compare(0, command.size(), command) != 0) {
    return State::kConflict;
  }
  return State::kEnabled;
}

// A missing optional argument only queries; app initialization never writes.
// A name collision or externally edited value is not ours to alter.
inline State Apply(const bool* desired = nullptr) {
  std::wstring module(32768, L'\0');
  const DWORD count = GetModuleFileNameW(
      nullptr, module.data(), static_cast<DWORD>(module.size()));
  if (!count || count >= module.size()) return State::kUnavailable;
  module.resize(count);
  if (module.size() < 4 || module[1] != L':' || module[2] != L'\\' ||
      module.find(L'"') != std::wstring::npos ||
      GetDriveTypeW(module.substr(0, 3).c_str()) != DRIVE_FIXED) {
    return State::kUnavailable;
  }

  const std::wstring command = L"\"" + module + L"\"";
  // Windows Run supports at most MAX_PATH characters; leave room for NUL.
  if (command.size() >= MAX_PATH) return State::kUnavailable;
  const std::wstring name = EntryName(module);
  HKEY key = nullptr;
  const REGSAM access = KEY_QUERY_VALUE | (desired ? KEY_SET_VALUE : 0);
  LSTATUS rc = RegOpenKeyExW(HKEY_CURRENT_USER, kRunKey, 0, access, &key);
  if (rc == ERROR_FILE_NOT_FOUND && desired && *desired) {
    rc = RegCreateKeyExW(HKEY_CURRENT_USER, kRunKey, 0, nullptr,
                         REG_OPTION_NON_VOLATILE, access, nullptr, &key, nullptr);
  }
  if (rc == ERROR_FILE_NOT_FOUND) return State::kDisabled;
  if (rc != ERROR_SUCCESS) return State::kUnavailable;
  const State before = Inspect(key, name, command);
  State after = before;
  if (desired && *desired && before == State::kDisabled) {
    rc = RegSetValueExW(
        key, name.c_str(), 0, REG_SZ,
        reinterpret_cast<const BYTE*>(command.c_str()),
        static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
    after = rc == ERROR_SUCCESS ? Inspect(key, name, command) : State::kUnavailable;
  } else if (desired && !*desired && before == State::kEnabled) {
    rc = RegDeleteValueW(key, name.c_str());
    after = rc == ERROR_SUCCESS || rc == ERROR_FILE_NOT_FOUND
        ? Inspect(key, name, command)
        : State::kUnavailable;
  }
  RegCloseKey(key);
  return after;
}

}  // namespace preview_login_startup
#endif  // RUNNER_PREVIEW_LOGIN_STARTUP_H_