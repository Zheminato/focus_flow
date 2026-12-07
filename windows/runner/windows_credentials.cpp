#include "windows_credentials.h"

#include <windows.h>
#include <wincred.h>
#ifdef FOCUSFLOW_WINDOWS_RELEASE
#include <bcrypt.h>
#endif

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cwchar>
#include <memory>
#include <string>
#include <variant>

namespace {
std::wstring CredentialTarget() {
#ifdef FOCUSFLOW_WINDOWS_RELEASE
  std::wstring profile(32768, L'\0');
  const DWORD length = GetEnvironmentVariableW(
      L"FOCUSFLOW_DATA_DIR", profile.data(), static_cast<DWORD>(profile.size()));
  if (!length || length >= profile.size()) return {};
  profile.resize(length);
  BCRYPT_ALG_HANDLE algorithm = nullptr;
  if (BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM,
                                   nullptr, 0) < 0) return {};
  unsigned char digest[32]{};
  const NTSTATUS result = BCryptHash(algorithm, nullptr, 0,
      reinterpret_cast<PUCHAR>(profile.data()),
      static_cast<ULONG>(length * sizeof(wchar_t)), digest, sizeof(digest));
  BCryptCloseAlgorithmProvider(algorithm, 0);
  if (result < 0) return {};
  std::wstring target = L"FocusFlow.Desktop.WebDAV.";
  constexpr wchar_t hex[] = L"0123456789abcdef";
  for (unsigned char byte : digest) {
    target += hex[byte >> 4];
    target += hex[byte & 15];
  }
  return target;
#else
  return L"FocusFlow.WebDAV.Password";
#endif
}
constexpr char kKey[] = "focus_flow.webdav.password";

const std::string* GetString(const flutter::EncodableMap* map, const char* key) {
  if (!map) return nullptr;
  const auto entry = map->find(flutter::EncodableValue(key));
  return entry == map->end() ? nullptr
                             : std::get_if<std::string>(&entry->second);
}
}  // namespace

void RegisterFocusFlowCredentials(flutter::BinaryMessenger* messenger) {
  flutter::MethodChannel<flutter::EncodableValue> channel(
      messenger, "focus_flow/secure",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([](const auto& call, auto result) {
    const auto* args = call.arguments()
                           ? std::get_if<flutter::EncodableMap>(call.arguments())
                           : nullptr;
    const auto* key = GetString(args, "key");
    if (!key || *key != kKey) {
      result->Error("bad_argument", "Unsupported credential key");
      return;
    }
    auto target = CredentialTarget();
    if (target.empty()) {
      result->Error("credential_profile", "No isolated credential profile");
      return;
    }
    if (call.method_name() == "get") {
      PCREDENTIALW credential = nullptr;
      if (!CredReadW(target.c_str(), CRED_TYPE_GENERIC, 0, &credential)) {
        if (GetLastError() == ERROR_NOT_FOUND) result->Success();
        else result->Error("credential_read", "Credential Manager read failed");
        return;
      }
      if (credential->CredentialBlobSize == 0) {
        CredFree(credential);
        result->Success(flutter::EncodableValue(std::string()));
        return;
      }
      const std::string password(
          reinterpret_cast<const char*>(credential->CredentialBlob),
          credential->CredentialBlobSize);
      SecureZeroMemory(credential->CredentialBlob,
                       credential->CredentialBlobSize);
      CredFree(credential);
      result->Success(flutter::EncodableValue(password));
    } else if (call.method_name() == "put") {
      const auto* value = GetString(args, "value");
      if (!value || value->size() > CRED_MAX_CREDENTIAL_BLOB_SIZE) {
        result->Error("bad_argument", "Unsupported credential length");
        return;
      }
      CREDENTIALW credential = {};
      wchar_t username[] = L"FocusFlow";
      credential.Type = CRED_TYPE_GENERIC;
      credential.TargetName = target.data();
      credential.UserName = username;
      credential.Persist = CRED_PERSIST_LOCAL_MACHINE;
      credential.CredentialBlobSize = static_cast<DWORD>(value->size());
      credential.CredentialBlob =
          reinterpret_cast<LPBYTE>(const_cast<char*>(value->data()));
      result->Success(flutter::EncodableValue(
          CredWriteW(&credential, 0) != FALSE));
    } else if (call.method_name() == "remove") {
      if (!CredDeleteW(target.c_str(), CRED_TYPE_GENERIC, 0) &&
          GetLastError() != ERROR_NOT_FOUND) {
        result->Error("credential_remove", "Credential Manager delete failed");
        return;
      }
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}
