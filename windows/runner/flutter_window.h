#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"
#include "desktop_mini_window.h"
#include "quick_record_window.h"
#include "plan_notice.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  bool EnsureBackgroundTray();
  void RemoveBackgroundTray();
  void RestoreFromBackground(bool activate = true);
  void TrayContextMenu();

#ifdef FOCUSFLOW_R2_WINDOWS
  bool close_to_tray_ = false;
  bool tray_visible_ = false;
  HWND tray_owner_ = nullptr;
  bool explicitly_exiting_ = false;
  UINT taskbar_created_ = 0;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      lifecycle_channel_;
#endif

  // The project to run.
  flutter::DartProject project_;
  std::unique_ptr<DesktopMiniWindow> mini_window_;
  std::unique_ptr<QuickRecordWindow> quick_record_;
  std::unique_ptr<PlanNotice> plan_notice_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
