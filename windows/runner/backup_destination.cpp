#include "backup_destination.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <string>
#include <variant>

#include "utils.h"

namespace {
std::wstring ToWide(const std::string& value) {
  if (value.empty() || value.size() > 131068 ||
      value.find('\0') != std::string::npos) return {};
  const auto size = static_cast<int>(value.size());
  const auto length =
      MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), size,
                          nullptr, 0);
  if (length <= 0) return {};
  std::wstring wide(length, L'\0');
  if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                          size, wide.data(), length) != length) return {};
  return wide;
}

std::wstring WideName(const std::string& value) {
  if (value.empty() || value.size() > 180 ||
      value.find_first_of("/\\\\:") != std::string::npos) return {};
  const auto size = static_cast<int>(value.size());
  const auto length =
      MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), size,
                          nullptr, 0);
  if (length <= 0) return {};
  std::wstring wide(length, L'\0');
  if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                          size, wide.data(), length) != length) return {};
  return wide;
}
}  // namespace

void RegisterBackupDestination(flutter::BinaryMessenger* messenger, HWND owner) {
  flutter::MethodChannel<flutter::EncodableValue> channel(
      messenger, "focus_flow/backup_destination",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([owner](const auto& call, auto result) {
    if (call.method_name() == "publishNewBackup") {
      const auto* args = call.arguments()
          ? std::get_if<flutter::EncodableList>(call.arguments()) : nullptr;
      if (!args || args->size() != 2) {
        result->Error("invalid_backup_paths");
        return;
      }
      const auto* source = std::get_if<std::string>(&(*args)[0]);
      const auto* target = std::get_if<std::string>(&(*args)[1]);
      const auto from = source ? ToWide(*source) : std::wstring{};
      const auto to = target ? ToWide(*target) : std::wstring{};
      if (from.empty() || to.empty()) {
        result->Error("invalid_backup_paths");
        return;
      }
      // Unique staged file on the same volume. Do not request replacement.
      // The no-overwrite guarantee applies even if a name races into use.
      result->Success(flutter::EncodableValue(
          MoveFileExW(from.c_str(), to.c_str(), MOVEFILE_WRITE_THROUGH) != FALSE));
      return;
    }
    if (call.method_name() != "chooseJsonDestination") {
      result->NotImplemented();
      return;
    }
    const auto* input = call.arguments()
        ? std::get_if<std::string>(call.arguments()) : nullptr;
    const auto filename = input ? WideName(*input) : std::wstring{};
    if (filename.empty()) {
      result->Error("invalid_backup_name");
      return;
    }
    Microsoft::WRL::ComPtr<IFileSaveDialog> dialog;
    HRESULT hr = CoCreateInstance(CLSID_FileSaveDialog, nullptr,
                                  CLSCTX_INPROC_SERVER,
                                  IID_PPV_ARGS(dialog.GetAddressOf()));
    FILEOPENDIALOGOPTIONS options = 0;
    const COMDLG_FILTERSPEC json = {L"FocusFlow 备份 (*.json)", L"*.json"};
    if (FAILED(hr) || FAILED(dialog->GetOptions(&options)) ||
        FAILED(dialog->SetOptions(options | FOS_OVERWRITEPROMPT |
                                  FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST)) ||
        FAILED(dialog->SetTitle(L"导出 FocusFlow 本地备份")) ||
        FAILED(dialog->SetFileTypes(1, &json)) ||
        FAILED(dialog->SetDefaultExtension(L"json")) ||
        FAILED(dialog->SetFileName(filename.c_str()))) {
      result->Error("backup_picker_unavailable");
      return;
    }
    hr = dialog->Show(owner);
    if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
      result->Success();
      return;
    }
    Microsoft::WRL::ComPtr<IShellItem> item;
    PWSTR path = nullptr;
    if (FAILED(hr) || FAILED(dialog->GetResult(item.GetAddressOf())) ||
        FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)) || !path) {
      if (path) CoTaskMemFree(path);
      result->Error("backup_picker_failed");
      return;
    }
    std::string selected = Utf8FromUtf16(path);
    CoTaskMemFree(path);
    if (selected.empty()) result->Error("backup_picker_failed");
    else result->Success(flutter::EncodableValue(std::move(selected)));
  });
}
