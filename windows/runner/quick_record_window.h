#ifndef RUNNER_QUICK_RECORD_WINDOW_H_
#define RUNNER_QUICK_RECORD_WINDOW_H_

#include <windows.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <memory>
#include <cstdint>
#include <string>

class QuickRecordWindow {
 public:
  QuickRecordWindow(HWND host, flutter::BinaryMessenger* messenger);
  ~QuickRecordWindow();
  bool HandleHotKey(WPARAM id);

 private:
  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam);
  static LRESULT CALLBACK EditProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam,
                                   UINT_PTR id, DWORD_PTR data);
  bool Configure(bool enabled, UINT modifiers = MOD_CONTROL | MOD_ALT,
                 UINT key = 'N');
  bool Show();
  bool BuildControls();
  void Layout();
  void PlaceOnActiveScreen();
  void Hide();
  void Submit(bool handoff = false, bool preview = false);
  void Complete(bool success, const std::wstring& message);
  bool Composing() const;
  bool ManualPlan() const;
  void RefreshDraft();
  void RefreshPreference();

  HWND host_;
  HWND previous_ = nullptr;
  DWORD previous_thread_ = 0;
  DWORD previous_process_ = 0;
  HWND window_ = nullptr;
  HWND edit_ = nullptr;
  HWND mode_ = nullptr;
  HWND status_ = nullptr;
  HWND schedule_ = nullptr;
  HWND quadrant_ = nullptr;
  HWND default_reminder_ = nullptr;
  HWND submit_ = nullptr;
  HWND cancel_ = nullptr;
  HWND handoff_ = nullptr;
  bool registered_ = false;
  UINT shortcut_modifiers_ = MOD_CONTROL | MOD_ALT;
  UINT shortcut_key_ = 'N';
  bool busy_ = false;
  bool reviewed_ = false;
  bool preference_ready_ = true;
  uint64_t source_version_ = 0;
  bool smart_default_ = true;
  bool suppress_return_ = false;
  std::shared_ptr<int> life_ = std::make_shared<int>(0);
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};

#endif
