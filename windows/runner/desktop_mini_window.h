#ifndef RUNNER_DESKTOP_MINI_WINDOW_H_
#define RUNNER_DESKTOP_MINI_WINDOW_H_

#include <windows.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <memory>

class DesktopMiniWindow {
 public:
  DesktopMiniWindow(HWND main, flutter::BinaryMessenger* messenger);
  ~DesktopMiniWindow();
 private:
  static LRESULT CALLBACK Handle(HWND hwnd, UINT message, WPARAM wp, LPARAM lp);
  LRESULT HandleMessage(HWND hwnd, UINT message, WPARAM wp, LPARAM lp);
  bool Open();
  void Layout();
  void ResizeForMonitor(int x, int y, int width, int height);
  void RefreshGeometry();
  void Snap();
  void SetCollapsed(bool collapsed);
  void ApplyShape();
  void PaintProgress(HWND hwnd);
  void Update(const flutter::EncodableValue* args);
  HWND main_;
  HWND hwnd_ = nullptr;
  HWND clock_ = nullptr;
  HWND details_ = nullptr;
  HWND toggle_ = nullptr;
  HWND close_ = nullptr;
  HBRUSH surface_ = nullptr;
  bool dark_ = false;
  bool collapsed_ = false;
  bool moving_ = false;
  bool resizing_for_monitor_ = false;
  bool dock_press_ = false;
  bool running_ = false;
  double progress_ = -1.0;
  int dock_side_ = 0;
  ULONGLONG dock_hide_after_ = 0;
  HFONT bold_ = nullptr;
  HFONT standard_ = nullptr;
  RECT last_{};
  bool has_last_ = false;
  bool shutting_down_ = false;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};

#endif
