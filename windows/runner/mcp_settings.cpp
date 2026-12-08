#include "mcp_settings.h"

#ifdef FOCUSFLOW_R2_WINDOWS
#include <windows.h>
#include <aclapi.h>
#include <bcrypt.h>
#include <sddl.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <memory>
#include <string>
#include <variant>
#include <vector>

namespace {

bool IsOrdinaryDirectory(const std::wstring& path) {
  const DWORD flags = GetFileAttributesW(path.c_str());
  return flags != INVALID_FILE_ATTRIBUTES &&
         (flags & FILE_ATTRIBUTE_DIRECTORY) != 0 &&
         (flags & FILE_ATTRIBUTE_REPARSE_POINT) == 0;
}

struct ScopedHandle {
  HANDLE value = INVALID_HANDLE_VALUE;
  ~ScopedHandle() { Reset(); }
  void Reset() {
    if (value != INVALID_HANDLE_VALUE) CloseHandle(value);
    value = INVALID_HANDLE_VALUE;
  }
};

std::vector<BYTE> CurrentTokenUser() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return {};
  DWORD length = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &length);
  std::vector<BYTE> user(length);
  const bool valid = length != 0 &&
                     GetTokenInformation(token, TokenUser, user.data(), length,
                                         &length);
  CloseHandle(token);
  if (!valid) return {};
  // TOKEN_USER contains a SID pointer into its own backing byte buffer. Move
  // (or elide) this vector on return; copying it would leave a dangling SID.
  return user;
}

bool PrivateToCurrentUser(HANDLE handle) {
  auto user = CurrentTokenUser();
  if (user.empty()) return false;
  const auto allowed_user = reinterpret_cast<const TOKEN_USER*>(user.data())->User.Sid;
  BYTE system_sid[SECURITY_MAX_SID_SIZE]{};
  BYTE admins_sid[SECURITY_MAX_SID_SIZE]{};
  DWORD system_size = sizeof(system_sid), admins_size = sizeof(admins_sid);
  if (!CreateWellKnownSid(WinLocalSystemSid, nullptr, system_sid, &system_size) ||
      !CreateWellKnownSid(WinBuiltinAdministratorsSid, nullptr, admins_sid,
                         &admins_size)) return false;

  PSID owner = nullptr;
  PACL dacl = nullptr;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  const auto status = GetSecurityInfo(
      handle, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION,
      &owner, nullptr, &dacl, nullptr, &descriptor);
  bool valid = status == ERROR_SUCCESS && owner && dacl &&
               EqualSid(owner, allowed_user);
  bool own_access = false;
  if (valid) {
    for (DWORD index = 0; index < dacl->AceCount && valid; ++index) {
      void* ace = nullptr;
      if (!GetAce(dacl, index, &ace) || !ace) { valid = false; break; }
      const auto* header = static_cast<const ACE_HEADER*>(ace);
      if (header->AceType == ACCESS_DENIED_ACE_TYPE) continue;
      if (header->AceType != ACCESS_ALLOWED_ACE_TYPE ||
          header->AceSize < sizeof(ACCESS_ALLOWED_ACE)) { valid = false; break; }
      const auto grant = static_cast<ACCESS_ALLOWED_ACE*>(ace);
      PSID sid = &grant->SidStart;
      if (!IsValidSid(sid) ||
          (!EqualSid(sid, allowed_user) && !EqualSid(sid, system_sid) &&
           !EqualSid(sid, admins_sid))) { valid = false; break; }
      own_access = own_access || EqualSid(sid, allowed_user);
    }
  }
  if (descriptor) LocalFree(descriptor);
  return valid && own_access;
}

class PrivateSecurity {
 public:
  bool Set(bool directory) {
    auto user = CurrentTokenUser();
    if (user.empty()) return false;
    LPWSTR sid_string = nullptr;
    const auto sid = reinterpret_cast<const TOKEN_USER*>(user.data())->User.Sid;
    if (!ConvertSidToStringSidW(sid, &sid_string)) return false;
    const std::wstring owner(sid_string);
    LocalFree(sid_string);
    const std::wstring template_ace = directory ? L"(A;OICI;FA;;;" : L"(A;;FA;;;";
    const std::wstring sddl =
        L"O:" + owner + L"D:P" + template_ace + owner + L")" +
        template_ace + L"SY)" + template_ace + L"BA)";
    if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
            sddl.c_str(), SDDL_REVISION_1, &descriptor_, nullptr)) return false;
    attributes_.nLength = sizeof(SECURITY_ATTRIBUTES);
    attributes_.lpSecurityDescriptor = descriptor_;
    return true;
  }
  ~PrivateSecurity() { if (descriptor_) LocalFree(descriptor_); }
  SECURITY_ATTRIBUTES* attributes() { return &attributes_; }

 private:
  PSECURITY_DESCRIPTOR descriptor_ = nullptr;
  SECURITY_ATTRIBUTES attributes_{};
};

std::wstring ProfileDirectory() {
  std::wstring value(32768, L'\0');
  const DWORD count = GetEnvironmentVariableW(
      L"FOCUSFLOW_DATA_DIR", value.data(), static_cast<DWORD>(value.size()));
  if (count == 0 || count >= value.size()) return {};
  value.resize(count);
  return IsOrdinaryDirectory(value) ? value : std::wstring{};
}

enum class OpenStatus { kReady, kAbsent, kInvalid };

bool IsCheckedFile(HANDLE handle, DWORD size) {
  BY_HANDLE_FILE_INFORMATION info{};
  return GetFileInformationByHandle(handle, &info) &&
         (info.dwFileAttributes &
          (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) == 0 &&
         info.nNumberOfLinks == 1 && info.nFileSizeHigh == 0 &&
         info.nFileSizeLow == size && PrivateToCurrentUser(handle);
}

OpenStatus OpenPrivateFile(const std::wstring& path, DWORD size,
                           ScopedHandle* handle) {
  handle->Reset();
  handle->value = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                              nullptr, OPEN_EXISTING,
                              FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handle->value == INVALID_HANDLE_VALUE) {
    return GetLastError() == ERROR_FILE_NOT_FOUND ? OpenStatus::kAbsent
                                                 : OpenStatus::kInvalid;
  }
  if (!IsCheckedFile(handle->value, size)) {
    handle->Reset();
    return OpenStatus::kInvalid;
  }
  return OpenStatus::kReady;
}

// Write a new private file and flush it before making it the settings marker.
// The token uses CREATE_NEW, so an existing credential is never overwritten.
bool CreatePrivateFile(const std::wstring& path, const void* content,
                       DWORD length, const std::wstring* replace = nullptr) {
  PrivateSecurity permissions;
  if (!permissions.Set(false)) return false;
  ScopedHandle file;
  file.value = CreateFileW(path.c_str(), GENERIC_WRITE | DELETE, 0,
                           permissions.attributes(), CREATE_NEW,
                           FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (file.value == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  if (WriteFile(file.value, content, length, &written, nullptr) &&
      written == length && FlushFileBuffers(file.value)) {
    if (!replace) return true;
    // Publish while retaining the non-shared creation handle; scanners and
    // other processes cannot open or replace the staged file between steps.
    const auto name_size = replace->size() * sizeof(wchar_t);
    std::vector<BYTE> storage(sizeof(FILE_RENAME_INFO) + name_size);
    auto* rename = reinterpret_cast<FILE_RENAME_INFO*>(storage.data());
    rename->ReplaceIfExists = TRUE;
    rename->RootDirectory = nullptr;
    rename->FileNameLength = static_cast<DWORD>(name_size);
    std::copy(replace->begin(), replace->end(), rename->FileName);
    if (SetFileInformationByHandle(file.value, FileRenameInfo, rename,
                                    static_cast<DWORD>(storage.size()))) {
      return true;
    }
  }
  FILE_DISPOSITION_INFO disposition{};
  disposition.DeleteFile = TRUE;
  SetFileInformationByHandle(file.value, FileDispositionInfo, &disposition,
                             sizeof(disposition));
  return false;
}

class McpSettings {
 public:
  OpenStatus ReadPreference(bool* enabled) {
    ScopedHandle directory;
    const auto folder = OpenDirectory(false, &directory);
    if (folder != OpenStatus::kReady) return folder;
    ScopedHandle marker;
    const auto status = OpenPrivateFile(DirectoryPath() + L"\\setting", 1, &marker);
    if (status != OpenStatus::kReady) return status;
    char value = '\0';
    DWORD length = 0;
    if (!ReadFile(marker.value, &value, 1, &length, nullptr) ||
        length != 1 || (value != '0' && value != '1')) return OpenStatus::kInvalid;
    *enabled = value == '1';
    return OpenStatus::kReady;
  }

  bool SavePreference(bool value) {
    ScopedHandle directory;
    if (OpenDirectory(true, &directory) != OpenStatus::kReady) return false;
    const std::wstring marker = DirectoryPath() + L"\\setting";
    const std::wstring temp = marker + L"." + std::to_wstring(GetCurrentProcessId()) +
                              L"." + std::to_wstring(GetTickCount64()) + L".tmp";
    const char byte = value ? '1' : '0';
    return CreatePrivateFile(temp, &byte, sizeof(byte), &marker);
  }

  bool PrepareCredential(bool generate, std::string* token) {
    ReleaseCredential();
    if (OpenDirectory(generate, &credential_directory_) != OpenStatus::kReady) {
      ReleaseCredential();
      return false;
    }
    const std::wstring path = DirectoryPath() + L"\\token";
    auto status = OpenPrivateFile(path, 64, &credential_);
    if (status == OpenStatus::kAbsent && generate) {
      BYTE bytes[32]{};
      char encoded[64]{};
      constexpr char hex[] = "0123456789abcdef";
      if (BCryptGenRandom(nullptr, bytes, sizeof(bytes),
                          BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0) {
        for (size_t i = 0; i < sizeof(bytes); ++i) {
          encoded[2 * i] = hex[bytes[i] >> 4];
          encoded[2 * i + 1] = hex[bytes[i] & 15];
        }
        CreatePrivateFile(path, encoded, sizeof(encoded));
      }
      SecureZeroMemory(bytes, sizeof(bytes));
      SecureZeroMemory(encoded, sizeof(encoded));
      status = OpenPrivateFile(path, 64, &credential_);
    }
    char bytes[64]{};
    DWORD length = 0;
    const bool valid = status == OpenStatus::kReady &&
                       ReadFile(credential_.value, bytes, sizeof(bytes), &length,
                                nullptr) && length == sizeof(bytes) &&
                       std::all_of(bytes, bytes + sizeof(bytes), [](char c) {
                         return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
                       });
    if (valid) token->assign(bytes, sizeof(bytes));
    SecureZeroMemory(bytes, sizeof(bytes));
    if (!valid) ReleaseCredential();
    return valid;
  }

  void ReleaseCredential() {
    credential_.Reset();
    credential_directory_.Reset();
  }

 private:
  std::wstring DirectoryPath() const {
    return profile_ + L"\\mcp";
  }

  OpenStatus OpenDirectory(bool create, ScopedHandle* directory) {
    if (profile_.empty()) return OpenStatus::kInvalid;
    const std::wstring path = DirectoryPath();
    const DWORD flags = GetFileAttributesW(path.c_str());
    if (flags == INVALID_FILE_ATTRIBUTES) {
      if (GetLastError() != ERROR_FILE_NOT_FOUND) return OpenStatus::kInvalid;
      if (!create) return OpenStatus::kAbsent;
      PrivateSecurity permissions;
      if (!permissions.Set(true)) return OpenStatus::kInvalid;
      if (!CreateDirectoryW(path.c_str(), permissions.attributes()) &&
          GetLastError() != ERROR_ALREADY_EXISTS) return OpenStatus::kInvalid;
    }
    if (!IsOrdinaryDirectory(path)) return OpenStatus::kInvalid;
    directory->value = CreateFileW(
        path.c_str(), READ_CONTROL, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
        OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
        nullptr);
    BY_HANDLE_FILE_INFORMATION info{};
    if (directory->value == INVALID_HANDLE_VALUE ||
        !GetFileInformationByHandle(directory->value, &info) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        !PrivateToCurrentUser(directory->value)) {
      directory->Reset();
      return OpenStatus::kInvalid;
    }
    return OpenStatus::kReady;
  }

  const std::wstring profile_ = ProfileDirectory();
  ScopedHandle credential_directory_;
  ScopedHandle credential_;
};

}  // namespace
#endif

void RegisterFocusFlowMcpSettings(flutter::BinaryMessenger* messenger) {
#ifdef FOCUSFLOW_R2_WINDOWS
  const auto settings = std::make_shared<McpSettings>();
  flutter::MethodChannel<flutter::EncodableValue> channel(
      messenger, "focus_flow/mcp_settings",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([settings](const auto& call, auto result) {
    if (call.method_name() == "readPreference") {
      bool enabled = false;
      const auto status = settings->ReadPreference(&enabled);
      if (status == OpenStatus::kInvalid) {
        result->Error("preference_unavailable");
      } else if (status == OpenStatus::kAbsent) {
        result->Success();
      } else {
        result->Success(flutter::EncodableValue(enabled));
      }
      return;
    }
    if (call.method_name() == "releaseCredential") {
      settings->ReleaseCredential();
      result->Success();
      return;
    }
    const bool* requested = call.arguments()
                                ? std::get_if<bool>(call.arguments())
                                : nullptr;
    if (call.method_name() == "savePreference") {
      if (requested && settings->SavePreference(*requested)) {
        result->Success();
      } else {
        result->Error("preference_unavailable");
      }
      return;
    }
    if (call.method_name() == "prepareCredential") {
      std::string token;
      if (!requested || !settings->PrepareCredential(*requested, &token)) {
        result->Error("credential_unavailable");
      } else {
        result->Success(flutter::EncodableValue(token));
        SecureZeroMemory(token.data(), token.size());
      }
      return;
    }
    result->NotImplemented();
  });
#else
  (void)messenger;
#endif
}
