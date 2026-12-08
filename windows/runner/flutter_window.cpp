#include "flutter_window.h"
#include "desktop_caption.h"
#include "windows_credentials.h"
#include "backup_destination.h"
#include "mcp_settings.h"
#ifdef FOCUSFLOW_R2_WINDOWS
#include "preview_login_startup.h"
#endif

#include <optional>
#include <shellapi.h>
#include <variant>

#include "resource.h"

namespace {
#ifdef FOCUSFLOW_R2_WINDOWS
constexpr UINT kBackgroundTrayId = 0x171;
constexpr UINT kBackgroundTrayMessage = WM_APP + 0x61;
constexpr UINT kTrayOpen = 1;
constexpr UINT kTrayExit = 2;
#endif
}  // namespace
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  RegisterFocusFlowMcpSettings(flutter_controller_->engine()->messenger());
  wchar_t test_mode[4] = {};
  if (!(GetEnvironmentVariableW(L"FOCUSFLOW_TEST_MODE", test_mode, 4) == 1 &&
        test_mode[0] == L'1')) {
    RegisterFocusFlowCredentials(flutter_controller_->engine()->messenger());
  }
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  focusflow::RegisterDesktopCaption(flutter_controller_->engine()->messenger(),
                                    GetHandle());

  mini_window_ = std::make_unique<DesktopMiniWindow>(
      GetHandle(), flutter_controller_->engine()->messenger());

  quick_record_ = std::make_unique<QuickRecordWindow>(
      GetHandle(), flutter_controller_->engine()->messenger());

  plan_notice_ = std::make_unique<PlanNotice>(
      GetHandle(), flutter_controller_->engine()->messenger());

#ifdef FOCUSFLOW_R2_WINDOWS
  RegisterBackupDestination(flutter_controller_->engine()->messenger(), GetHandle());
  taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");
  lifecycle_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "focus_flow/windows_lifecycle",
          &flutter::StandardMethodCodec::GetInstance());
  lifecycle_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "previewLoginStartupStatus" ||
        call.method_name() == "configurePreviewLoginStartup") {
      const auto* requested = call.arguments()
          ? std::get_if<bool>(call.arguments()) : nullptr;
      if (call.method_name() == "configurePreviewLoginStartup" && !requested) {
        result->Error("invalid_argument");
        return;
      }
      const auto status = preview_login_startup::Apply(
          call.method_name() == "configurePreviewLoginStartup"
              ? requested : nullptr);
      result->Success(flutter::EncodableValue(
          std::string(preview_login_startup::Encode(status))));
      return;
    }
    if (call.method_name() != "configureCloseToTray") {
      result->NotImplemented();
      return;
    }
    const auto* value = call.arguments()
        ? std::get_if<bool>(call.arguments()) : nullptr;
    if (!value) {
      result->Error("invalid_argument");
      return;
    }
    close_to_tray_ = *value;
    if (!close_to_tray_ && tray_visible_) RestoreFromBackground();
    result->Success(flutter::EncodableValue(true));
  });
#endif

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
#ifdef FOCUSFLOW_R2_WINDOWS
  RemoveBackgroundTray();
  if (lifecycle_channel_) lifecycle_channel_->SetMethodCallHandler(nullptr);
  lifecycle_channel_.reset();
#endif
  plan_notice_.reset();
  quick_record_.reset();
  mini_window_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

bool FlutterWindow::EnsureBackgroundTray() {
#ifdef FOCUSFLOW_R2_WINDOWS
  if (tray_visible_) return true;
  NOTIFYICONDATAW status{};
  status.cbSize = sizeof(status);
  status.hWnd = GetHandle();
  status.uID = kBackgroundTrayId;
  status.uCallbackMessage = kBackgroundTrayMessage;
  status.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  status.hIcon = reinterpret_cast<HICON>(
      SendMessageW(status.hWnd, WM_GETICON, ICON_SMALL, 0));
  if (!status.hIcon) {
    status.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  }
  if (!status.hIcon) status.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  wcsncpy_s(status.szTip, L"FocusFlow · 后台运行中", _TRUNCATE);
  tray_visible_ = Shell_NotifyIconW(NIM_ADD, &status) != FALSE;
  if (tray_visible_) tray_owner_ = status.hWnd;
  return tray_visible_;
#else
  return false;
#endif
}

void FlutterWindow::RemoveBackgroundTray() {
#ifdef FOCUSFLOW_R2_WINDOWS
  if (!tray_visible_) return;
  NOTIFYICONDATAW status{};
  status.cbSize = sizeof(status);
  status.hWnd = tray_owner_;
  status.uID = kBackgroundTrayId;
  Shell_NotifyIconW(NIM_DELETE, &status);
  tray_visible_ = false;
  tray_owner_ = nullptr;
#endif
}

void FlutterWindow::RestoreFromBackground(bool activate) {
#ifdef FOCUSFLOW_R2_WINDOWS
  RemoveBackgroundTray();
  const auto window = GetHandle();
  if (!activate) {
    // Shell recovery is not a user request to activate the app.
    ShowWindow(window, SW_SHOWNOACTIVATE);
    return;
  }
  if (IsIconic(window)) ShowWindow(window, SW_RESTORE);
  else ShowWindow(window, SW_SHOW);
  if (!SetForegroundWindow(window)) {
    FLASHWINFO attention{sizeof(FLASHWINFO), window, FLASHW_TRAY, 2, 0};
    FlashWindowEx(&attention);
  }
#else
  (void)activate;
#endif
}

void FlutterWindow::TrayContextMenu() {
#ifdef FOCUSFLOW_R2_WINDOWS
  const auto window = GetHandle();
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kTrayOpen, L"打开 FocusFlow");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kTrayExit, L"退出程序");
  SetMenuDefaultItem(menu, kTrayOpen, FALSE);
  POINT cursor{};
  GetCursorPos(&cursor);
  SetForegroundWindow(window);
  const auto command = TrackPopupMenu(
      menu, TPM_RIGHTBUTTON | TPM_NONOTIFY | TPM_RETURNCMD, cursor.x, cursor.y,
      0, window, nullptr);
  DestroyMenu(menu);
  PostMessageW(window, WM_NULL, 0, 0);
  if (command == kTrayOpen) RestoreFromBackground();
  if (command == kTrayExit) {
    explicitly_exiting_ = true;
    RemoveBackgroundTray();
    PostMessageW(window, WM_CLOSE, 0, 0);
  }
#endif
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
#ifdef FOCUSFLOW_R2_WINDOWS
  if (message == WM_CLOSE && close_to_tray_ && !explicitly_exiting_) {
    // Never hide the only usable window if the shell or tray is unavailable.
    if (EnsureBackgroundTray()) {
      ShowWindow(hwnd, SW_HIDE);
      return 0;
    }
  }
  if (message == WM_SHOWWINDOW && wparam && tray_visible_) {
    RemoveBackgroundTray();  // e.g. opening a notification restores the main window.
  }
  if (taskbar_created_ != 0 && message == taskbar_created_ && tray_visible_) {
    tray_visible_ = false;
    if (!EnsureBackgroundTray()) RestoreFromBackground(false);
    return 0;
  }
  if (message == kBackgroundTrayMessage && wparam == kBackgroundTrayId) {
    // The first left release removes the icon as it restores the existing
    // window. Ignore queued double-click/second-release callbacks thereafter.
    if (tray_visible_ && lparam == WM_LBUTTONUP) RestoreFromBackground();
    if (tray_visible_ && lparam == WM_RBUTTONUP) TrayContextMenu();
    return 0;
  }
#endif
  if (message == WM_HOTKEY && quick_record_ && quick_record_->HandleHotKey(wparam)) return 0;
  if (plan_notice_ && plan_notice_->HostMessage(message, wparam, lparam)) return 0;
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
