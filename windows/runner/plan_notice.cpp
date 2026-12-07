#include "plan_notice.h"
#include <flutter/standard_method_codec.h>
#include <string>
#include <variant>

namespace {
using flutter::EncodableMap;
using flutter::EncodableValue;
constexpr UINT kNoticeMessage = WM_APP + 0x59;
constexpr UINT kIconId = 0x162;
constexpr UINT_PTR kNoticeExpiry = 0x341;
std::string StringField(const EncodableMap& args, const char* key) {
  const auto found = args.find(EncodableValue(key));
  if (found == args.end()) return {};
  const auto* value = std::get_if<std::string>(&found->second);
  return value ? *value : std::string();
}
std::wstring Wide(const std::string& text) {
  const int length = static_cast<int>(text.size());
  if (length == 0) return {};
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                  text.data(), length, nullptr, 0);
  if (size < 1) return {};
  std::wstring result(size, L' ');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), length,
                      result.data(), size);
  return result;
}
}  // namespace

PlanNotice::PlanNotice(HWND host, flutter::BinaryMessenger* messenger)
    : host_(host),
      channel_(messenger, "focus_flow/plan_notice",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "openSystemSettings") {
      // Fixed OS destination; no URI, process arguments or file path is accepted
      // from Dart. The user controls settings after Windows opens the page.
      SHELLEXECUTEINFOW launch{};
      launch.cbSize = sizeof(launch);
      launch.fMask = SEE_MASK_FLAG_NO_UI;
      launch.hwnd = host_;
      launch.lpVerb = L"open";
      launch.lpFile = L"ms-settings:notifications";
      launch.nShow = SW_SHOWNORMAL;
      result->Success(EncodableValue(ShellExecuteExW(&launch) != FALSE));
      return;
    }
    if (call.method_name() != "show") {
      result->NotImplemented();
      return;
    }
    result->Success(EncodableValue(Show(call.arguments())));
  });
}

PlanNotice::~PlanNotice() {
  channel_.SetMethodCallHandler(nullptr);
  Clear();
}

bool PlanNotice::Show(const EncodableValue* request) {
  if (visible_ || !request) return false;
  const auto* args = std::get_if<EncodableMap>(request);
  if (!args) return false;
  const auto id = StringField(*args, "targetId");
  const auto kind = StringField(*args, "kind");
  const auto notice_key = StringField(*args, "noticeKey");
  const auto title = Wide(StringField(*args, "title"));
  if (id.empty() || title.empty() || (kind != "plan" && kind != "dateEvent")) return false;

  QUERY_USER_NOTIFICATION_STATE state{};
  if (SUCCEEDED(SHQueryUserNotificationState(&state)) &&
      state != QUNS_ACCEPTS_NOTIFICATIONS && state != QUNS_APP) return false;

  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = host_;
  icon.uID = kIconId;
  icon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_INFO;
  icon.uCallbackMessage = kNoticeMessage;
  icon.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  wcsncpy_s(icon.szTip, L"FocusFlow", _TRUNCATE);
  wcsncpy_s(icon.szInfoTitle, kind == "plan" ? L"FocusFlow 计划提醒" : L"FocusFlow 倒数日提醒", _TRUNCATE);
  wcsncpy_s(icon.szInfo, title.c_str(), _TRUNCATE);
  icon.dwInfoFlags = NIIF_INFO | NIIF_RESPECT_QUIET_TIME;
  icon.uTimeout = 10000;
  if (!Shell_NotifyIconW(NIM_ADD, &icon)) return false;
  visible_ = true;
  target_ = EncodableValue(EncodableMap{
    {EncodableValue("kind"), EncodableValue(kind)},
    {EncodableValue("targetId"), EncodableValue(id)},
    {EncodableValue("noticeKey"), EncodableValue(notice_key)},
  });
  SetTimer(host_, kNoticeExpiry, 21000, nullptr);
  return true;
}

void PlanNotice::Clear() {
  if (!visible_) return;
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = host_;
  icon.uID = kIconId;
  Shell_NotifyIconW(NIM_DELETE, &icon);
  KillTimer(host_, kNoticeExpiry);
  visible_ = false;
  target_ = EncodableValue();
}

bool PlanNotice::HostMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_TIMER && wparam == kNoticeExpiry) {
    Clear();
    return true;
  }
  if (message != kNoticeMessage || wparam != kIconId) return false;
  if (visible_ && lparam == WM_RBUTTONUP) {
    HMENU menu = CreatePopupMenu();
    if (!menu) return true;
    constexpr UINT kSnooze = 1;
    AppendMenuW(menu, MF_STRING, kSnooze, L"10 分钟后提醒");
    POINT position{};
    GetCursorPos(&position);
    SetForegroundWindow(host_);
    const auto command = TrackPopupMenu(
        menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON,
        position.x, position.y, 0, host_, nullptr);
    DestroyMenu(menu);
    PostMessageW(host_, WM_NULL, 0, 0);
    if (command == kSnooze && visible_) {
      auto destination = std::make_unique<EncodableValue>(target_);
      Clear();
      channel_.InvokeMethod("snooze", std::move(destination));
    }
  } else if (visible_ && (lparam == NIN_BALLOONUSERCLICK || lparam == WM_LBUTTONUP)) {
    auto destination = std::make_unique<EncodableValue>(target_);
    Clear();
    if (IsIconic(host_)) ShowWindow(host_, SW_RESTORE);
    else ShowWindow(host_, SW_SHOW);
    SetForegroundWindow(host_);
    channel_.InvokeMethod("activate", std::move(destination));
  } else if (lparam == NIN_BALLOONTIMEOUT || lparam == NIN_BALLOONHIDE) {
    Clear();
  }
  return true;
}
