#ifndef NOMINMAX
#define NOMINMAX
#endif
#include "desktop_mini_window.h"

#include <windowsx.h>
#include <flutter/standard_method_codec.h>
#include <algorithm>
#include <cstdlib>
#include <cmath>
#include <string>

namespace {
constexpr wchar_t kClass[] = L"FocusFlowDesktopMini";
constexpr int kToggle = 401;
constexpr int kClose = 402;
constexpr int kWidth = 324;
constexpr int kHeight = 78;
constexpr int kDockWidth = 16;
constexpr int kDockHeight = 112;
constexpr UINT_PTR kDockWatch = 70;
int Dp(HWND hwnd, int size) {
  return MulDiv(size, static_cast<int>(GetDpiForWindow(hwnd)), 96);
}
std::wstring Text(const flutter::EncodableValue* args, const char* key) {
  const auto* map = args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
  if (!map) return {};
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return {};
  const auto* utf8 = std::get_if<std::string>(&it->second);
  if (!utf8 || utf8->empty()) return {};
  const int count = static_cast<int>(utf8->size());
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                      utf8->data(), count, nullptr, 0);
  if (!size) return {};
  std::wstring wide(size, L' ');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8->data(), count,
                      wide.data(), size);
  return wide;
}
}  // namespace

DesktopMiniWindow::DesktopMiniWindow(HWND main,
                                     flutter::BinaryMessenger* messenger)
    : main_(main),
      channel_(messenger, "focus_flow/desktop_mini",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "show") {
      if (!Open()) {
        result->Error("mini_window_unavailable");
        return;
      }
      Update(call.arguments());
    } else if (call.method_name() == "hide") {
      if (hwnd_) DestroyWindow(hwnd_);
    } else if (call.method_name() == "update") {
      if (hwnd_) Update(call.arguments());
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
}

DesktopMiniWindow::~DesktopMiniWindow() {
  shutting_down_ = true;
  channel_.SetMethodCallHandler(nullptr);
  if (hwnd_) DestroyWindow(hwnd_);
}

bool DesktopMiniWindow::Open() {
  if (hwnd_) {
    if (collapsed_) SetCollapsed(false);
    ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
    return true;
  }
  const HINSTANCE module = GetModuleHandle(nullptr);
  WNDCLASSW window{};
  window.lpfnWndProc = Handle;
  window.hInstance = module;
  window.hCursor = LoadCursor(nullptr, IDC_ARROW);
  window.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
  window.lpszClassName = kClass;
  if (!RegisterClassW(&window) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    return false;
  }
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  const HMONITOR chosen = has_last_
      ? MonitorFromRect(&last_, MONITOR_DEFAULTTONEAREST)
      : MonitorFromWindow(main_, MONITOR_DEFAULTTONEAREST);
  if (!GetMonitorInfo(chosen, &monitor)) return false;
  const RECT work = monitor.rcWork;
  const int width = Dp(main_, kWidth);
  const int height = Dp(main_, kHeight);
  const int x = has_last_
      ? std::clamp(static_cast<int>(last_.left), static_cast<int>(work.left),
                   std::max(static_cast<int>(work.left), static_cast<int>(work.right) - width))
      : work.right - width - Dp(main_, 12);
  const int y = has_last_
      ? std::clamp(static_cast<int>(last_.top), static_cast<int>(work.top),
                   std::max(static_cast<int>(work.top), static_cast<int>(work.bottom) - height))
      : work.top + Dp(main_, 12);
  const HWND created = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW, kClass, L"FocusFlow Mini",
      WS_POPUP | WS_CLIPCHILDREN, x, y, width, height, nullptr,
      nullptr, module, this);
  if (!created) return false;
  // The saved location can be on a different DPI from the main window.
  // Once this HWND exists, its DPI is authoritative, not the main HWND's.
  const int actual_width = Dp(created, kWidth);
  const int actual_height = Dp(created, kHeight);
  const int actual_x = has_last_
      ? std::clamp(static_cast<int>(last_.left), static_cast<int>(work.left),
                   std::max(static_cast<int>(work.left), static_cast<int>(work.right) - actual_width))
      : work.right - actual_width - Dp(created, 12);
  const int actual_y = has_last_
      ? std::clamp(static_cast<int>(last_.top), static_cast<int>(work.top),
                   std::max(static_cast<int>(work.top), static_cast<int>(work.bottom) - actual_height))
      : work.top + Dp(created, 12);
  ResizeForMonitor(actual_x, actual_y, actual_width, actual_height);
  SetWindowPos(created, HWND_TOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW | SWP_NOACTIVATE);
  return true;
}

void DesktopMiniWindow::Update(const flutter::EncodableValue* args) {
  if (!hwnd_) return;
  const auto* map = args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
  bool dark = false;
  if (map) {
    const auto i = map->find(flutter::EncodableValue("dark"));
    if (i != map->end()) {
      if (const auto* value = std::get_if<bool>(&i->second)) dark = *value;
    }
    const auto fraction = map->find(flutter::EncodableValue("progress"));
    if (fraction != map->end()) {
      if (const auto* value = std::get_if<double>(&fraction->second)) {
        progress_ = std::isfinite(*value) ? std::clamp(*value, -1.0, 1.0) : -1.0;
      }
    }
    const auto active = map->find(flutter::EncodableValue("running"));
    if (active != map->end()) {
      if (const auto* value = std::get_if<bool>(&active->second)) running_ = *value;
    }
  }
  if (!surface_ || dark != dark_) {
    dark_ = dark;
    if (surface_) DeleteObject(surface_);
    surface_ = CreateSolidBrush(dark_ ? RGB(32, 36, 44) : RGB(250, 251, 253));
    InvalidateRect(hwnd_, nullptr, TRUE);
  }
  SetWindowTextW(clock_, Text(args, "clock").c_str());
  SetWindowTextW(details_, Text(args, "details").c_str());
  SetWindowTextW(toggle_, Text(args, "toggle").c_str());
  InvalidateRect(hwnd_, nullptr, FALSE);
}

void DesktopMiniWindow::Layout() {
  RECT client{};
  GetClientRect(hwnd_, &client);
  const int width = client.right;
  const int x = Dp(hwnd_, 14);
  const int controls = Dp(hwnd_, 103);
  const int text_width = std::max(1, width - controls - x);
  MoveWindow(clock_, x, Dp(hwnd_, 5), text_width, Dp(hwnd_, 34), TRUE);
  MoveWindow(details_, x, Dp(hwnd_, 42), text_width, Dp(hwnd_, 18), TRUE);
  MoveWindow(toggle_, width - Dp(hwnd_, 92), Dp(hwnd_, 18), Dp(hwnd_, 50),
             Dp(hwnd_, 30), TRUE);
  MoveWindow(close_, width - Dp(hwnd_, 36), Dp(hwnd_, 18), Dp(hwnd_, 26),
             Dp(hwnd_, 30), TRUE);
  const HFONT bold = CreateFontW(-Dp(hwnd_, 27), 0, 0, 0, FW_SEMIBOLD, FALSE,
      FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Segoe UI");
  const HFONT standard = CreateFontW(-Dp(hwnd_, 13), 0, 0, 0, FW_NORMAL, FALSE,
      FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Microsoft YaHei UI");
  if (bold) {
    SendMessage(clock_, WM_SETFONT, reinterpret_cast<WPARAM>(bold), TRUE);
    if (bold_) DeleteObject(bold_);
    bold_ = bold;
  }
  if (standard) {
    for (HWND child : {details_, toggle_, close_}) {
      SendMessage(child, WM_SETFONT, reinterpret_cast<WPARAM>(standard), TRUE);
    }
    if (standard_) DeleteObject(standard_);
    standard_ = standard;
  }
}

void DesktopMiniWindow::Snap() {
  if (collapsed_) return;
  RECT rect{};
  if (!GetWindowRect(hwnd_, &rect)) return;
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfo(MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST), &monitor)) return;
  const RECT w = monitor.rcWork;
  const int width = rect.right - rect.left;
  const int height = rect.bottom - rect.top;
  const int threshold = Dp(hwnd_, 24);
  // An edge is also reached when the expanded card extends beyond it.
  const bool left = rect.left <= w.left + threshold;
  const bool right = rect.right >= w.right - threshold;
  if (left || right) {
    dock_side_ = left ? -1 : 1;
    SetCollapsed(true);
    return;
  }
  dock_side_ = 0;
  KillTimer(hwnd_, kDockWatch);
  const int x = std::clamp(static_cast<int>(rect.left), static_cast<int>(w.left),
                 std::max(static_cast<int>(w.left), static_cast<int>(w.right) - width));
  int y = rect.top;
  if (std::abs(rect.top - w.top) <= threshold) y = w.top;
  else if (std::abs(w.bottom - rect.bottom) <= threshold) y = w.bottom - height;
  y = std::clamp(y, static_cast<int>(w.top),
                 std::max(static_cast<int>(w.top), static_cast<int>(w.bottom) - height));
  if (x != rect.left || y != rect.top) {
    SetWindowPos(hwnd_, nullptr, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  }
}

void DesktopMiniWindow::SetCollapsed(bool collapsed) {
  if (!hwnd_ || !dock_side_ || collapsed_ == collapsed) return;
  RECT current{};
  GetWindowRect(hwnd_, &current);
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfo(MonitorFromWindow(hwnd_, MONITOR_DEFAULTTONEAREST), &monitor)) return;
  const RECT work = monitor.rcWork;
  const int width = Dp(hwnd_, collapsed ? kDockWidth : kWidth);
  const int height = Dp(hwnd_, collapsed ? kDockHeight : kHeight);
  const int anchor = current.top + (current.bottom - current.top) / 2;
  const int y = std::clamp(anchor - height / 2, static_cast<int>(work.top),
      std::max(static_cast<int>(work.top), static_cast<int>(work.bottom) - height));
  const int x = dock_side_ < 0 ? work.left : work.right - width;
  collapsed_ = collapsed;
  dock_press_ = false;
  if (collapsed) {
    for (HWND child : {clock_, details_, toggle_, close_}) ShowWindow(child, SW_HIDE);
  }
  ResizeForMonitor(x, y, width, height);
  if (!collapsed) {
    for (HWND child : {clock_, details_, toggle_, close_}) {
      ShowWindow(child, SW_SHOWNOACTIVATE);
    }
  }
  if (collapsed) {
    KillTimer(hwnd_, kDockWatch);
  } else {
    dock_hide_after_ = GetTickCount64() + 1800;
    SetTimer(hwnd_, kDockWatch, 160, nullptr);
  }
}

void DesktopMiniWindow::ResizeForMonitor(int x, int y, int width, int height) {
  // Discard old-DPI pixels rather than copying the previous client image.
  // WM_SIZE is sent synchronously by SetWindowPos; refresh once, afterwards.
  const bool nested_resize = resizing_for_monitor_;
  resizing_for_monitor_ = true;
  SetWindowPos(hwnd_, nullptr, x, y, width, height,
               SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOCOPYBITS);
  resizing_for_monitor_ = nested_resize;
  if (!resizing_for_monitor_) RefreshGeometry();
}

void DesktopMiniWindow::RefreshGeometry() {
  // Child controls, caption hit area and parent track all share this client
  // geometry. Invalidate them together after the font/layout/region update.
  if (!collapsed_) Layout();
  ApplyShape();
  RedrawWindow(hwnd_, nullptr, nullptr, RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN);
}

void DesktopMiniWindow::ApplyShape() {
  if (!hwnd_) return;
  RECT rect{};
  GetClientRect(hwnd_, &rect);
  const int diameter = Dp(hwnd_, collapsed_ ? kDockWidth : 24);
  HRGN rounded = CreateRoundRectRgn(0, 0, rect.right + 1, rect.bottom + 1,
                                    diameter, diameter);
  if (rounded && !SetWindowRgn(hwnd_, rounded, FALSE)) DeleteObject(rounded);
}

void DesktopMiniWindow::PaintProgress(HWND hwnd) {
  PAINTSTRUCT paint{};
  const HDC dc = BeginPaint(hwnd, &paint);
  // A paint must replace all dirty parent pixels, not only the new bar.
  // Otherwise the old bar remains under the timer after 100% -> 175%.
  FillRect(dc, &paint.rcPaint, surface_ ? surface_ : GetSysColorBrush(COLOR_WINDOW));
  RECT bounds{};
  GetClientRect(hwnd, &bounds);
  const int inset = Dp(hwnd, collapsed_ ? 4 : 14);
  RECT track = collapsed_
      ? RECT{inset, inset, bounds.right - inset, bounds.bottom - inset}
      : RECT{inset, bounds.bottom - Dp(hwnd, 9), bounds.right - inset,
             bounds.bottom - Dp(hwnd, 5)};
  if (track.right > track.left && track.bottom > track.top) {
    const COLORREF base = dark_ ? RGB(62, 70, 86) : RGB(222, 229, 244);
    const COLORREF accent = running_ ? (dark_ ? RGB(163, 183, 250) : RGB(83, 106, 190))
                                     : (dark_ ? RGB(154, 165, 193) : RGB(127, 144, 185));
    auto pill = [&](RECT box, COLORREF color) {
      if (box.right <= box.left || box.bottom <= box.top) return;
      const auto brush = CreateSolidBrush(color);
      const auto old_brush = SelectObject(dc, brush);
      const auto old_pen = SelectObject(dc, GetStockObject(NULL_PEN));
      const int radius = std::min(box.right - box.left, box.bottom - box.top);
      RoundRect(dc, box.left, box.top, box.right, box.bottom, radius, radius);
      SelectObject(dc, old_pen);
      SelectObject(dc, old_brush);
      DeleteObject(brush);
    };
    pill(track, base);
    RECT fill = track;
    if (collapsed_) {
      const int total = track.bottom - track.top;
      const int size = progress_ < 0.0
          ? std::min(total, Dp(hwnd, 7))
          : static_cast<int>(std::round(progress_ * total));
      fill.top = fill.bottom - size;
    } else {
      const int total = track.right - track.left;
      fill.right = fill.left + (progress_ < 0.0 ? Dp(hwnd, 7)
          : static_cast<int>(std::round(progress_ * total)));
    }
    pill(fill, accent);
  }
  EndPaint(hwnd, &paint);
}

LRESULT CALLBACK DesktopMiniWindow::Handle(HWND hwnd, UINT message, WPARAM wp,
                                          LPARAM lp) {
  if (message == WM_NCCREATE) {
    auto* create = reinterpret_cast<CREATESTRUCTW*>(lp);
    auto* self = static_cast<DesktopMiniWindow*>(create->lpCreateParams);
    self->hwnd_ = hwnd;
    SetWindowLongPtr(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  }
  auto* self = reinterpret_cast<DesktopMiniWindow*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  return self ? self->HandleMessage(hwnd, message, wp, lp)
              : DefWindowProc(hwnd, message, wp, lp);
}

LRESULT DesktopMiniWindow::HandleMessage(HWND hwnd, UINT message, WPARAM wp,
                                         LPARAM lp) {
  switch (message) {
    case WM_PAINT:
      PaintProgress(hwnd);
      return 0;
    case WM_SIZE:
      if (wp != SIZE_MINIMIZED && clock_ && details_ && toggle_ && close_ &&
          !resizing_for_monitor_) {
        RefreshGeometry();
      }
      break;
    case WM_LBUTTONDOWN:
      if (collapsed_) {
        dock_press_ = true;
        SetCapture(hwnd);
        return 0;
      }
      break;
    case WM_LBUTTONUP:
      if (collapsed_) {
        RECT strip{};
        GetClientRect(hwnd, &strip);
        const POINT point{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
        const bool click = dock_press_ && PtInRect(&strip, point);
        dock_press_ = false;
        if (GetCapture() == hwnd) ReleaseCapture();
        if (click) SetCollapsed(false);
        return 0;
      }
      break;
    case WM_CAPTURECHANGED:
      dock_press_ = false;
      break;
    case WM_ENTERSIZEMOVE:
      moving_ = true;
      break;
    case WM_TIMER:
      if (wp == kDockWatch && !moving_ && !collapsed_ && dock_side_ &&
          GetTickCount64() >= dock_hide_after_) {
        POINT cursor{};
        RECT visible{};
        GetCursorPos(&cursor);
        GetWindowRect(hwnd, &visible);
        if (!PtInRect(&visible, cursor)) SetCollapsed(true);
      }
      return 0;
    case WM_ERASEBKGND:
      return 1;  // PaintProgress fills the invalid parent region itself.
    case WM_CTLCOLORSTATIC: {
      const auto dc = reinterpret_cast<HDC>(wp);
      SetBkMode(dc, TRANSPARENT);
      const bool number = reinterpret_cast<HWND>(lp) == clock_;
      SetTextColor(dc, number ? (dark_ ? RGB(199, 211, 252) : RGB(46, 63, 106))
                              : (dark_ ? RGB(207, 212, 222) : RGB(88, 97, 113)));
      return reinterpret_cast<LRESULT>(surface_ ? surface_ : GetSysColorBrush(COLOR_WINDOW));
    }
    case WM_DRAWITEM: {
      const auto* info = reinterpret_cast<const DRAWITEMSTRUCT*>(lp);
      if (!info || info->CtlType != ODT_BUTTON) break;
      const bool main_action = info->CtlID == kToggle;
      const bool pressed = (info->itemState & ODS_SELECTED) != 0;
      const COLORREF interior = main_action
          ? (dark_ ? (pressed ? RGB(73, 85, 129) : RGB(59, 70, 105))
                   : (pressed ? RGB(201, 212, 241) : RGB(226, 233, 250)))
          : (dark_ ? (pressed ? RGB(67, 72, 83) : RGB(43, 48, 58))
                   : (pressed ? RGB(215, 221, 229) : RGB(239, 242, 247)));
      const HDC dc = info->hDC;
      FillRect(dc, &info->rcItem, surface_ ? surface_ : GetSysColorBrush(COLOR_WINDOW));
      const HBRUSH brush = CreateSolidBrush(interior);
      const auto old_brush = SelectObject(dc, brush);
      const auto old_pen = SelectObject(dc, GetStockObject(NULL_PEN));
      const RECT box = info->rcItem;
      const int radius = Dp(hwnd, 13);
      RoundRect(dc, box.left, box.top, box.right, box.bottom, radius, radius);
      SelectObject(dc, old_pen);
      SelectObject(dc, old_brush);
      DeleteObject(brush);
      SetBkMode(dc, TRANSPARENT);
      SetTextColor(dc, dark_ ? RGB(230, 234, 244) : RGB(39, 54, 83));
      const auto old_font = standard_ ? SelectObject(dc, standard_) : nullptr;
      wchar_t label[16]{};
      GetWindowTextW(info->hwndItem, label, 16);
      RECT label_box = box;
      DrawTextW(dc, label, -1, &label_box, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
      if (old_font) SelectObject(dc, old_font);
      if (info->itemState & ODS_FOCUS) {
        RECT focus = box;
        InflateRect(&focus, -3, -3);
        DrawFocusRect(dc, &focus);
      }
      return TRUE;
    }
    case WM_CREATE: {
      const auto module = GetModuleHandle(nullptr);
      clock_ = CreateWindowW(L"STATIC", L"00:00", WS_VISIBLE | WS_CHILD,
          0, 0, 0, 0, hwnd, nullptr, module, nullptr);
      details_ = CreateWindowW(L"STATIC", L"", WS_VISIBLE | WS_CHILD | SS_ENDELLIPSIS,
          0, 0, 0, 0, hwnd, nullptr, module, nullptr);
      toggle_ = CreateWindowW(L"BUTTON", L"", WS_VISIBLE | WS_CHILD | WS_TABSTOP | BS_OWNERDRAW,
          0, 0, 0, 0, hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kToggle)), module, nullptr);
      close_ = CreateWindowW(L"BUTTON", L"\u00D7", WS_VISIBLE | WS_CHILD | WS_TABSTOP | BS_OWNERDRAW,
          0, 0, 0, 0, hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kClose)), module, nullptr);
      if (!clock_ || !details_ || !toggle_ || !close_) return -1;
      Layout();
      return 0;
    }
    case WM_NCHITTEST: {
      if (collapsed_) return HTCLIENT;
      POINT point{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
      RECT bounds{};
      ScreenToClient(hwnd, &point);
      GetClientRect(hwnd, &bounds);
      if (point.x >= 0 && point.y >= 0 && point.y < bounds.bottom &&
          point.x < bounds.right - Dp(hwnd, 100)) return HTCAPTION;
      break;
    }
    case WM_DPICHANGED: {
      const RECT* proposed = reinterpret_cast<const RECT*>(lp);
      if (!proposed) break;
      const int width = MulDiv(collapsed_ ? kDockWidth : kWidth, LOWORD(wp), 96);
      const int height = MulDiv(collapsed_ ? kDockHeight : kHeight, HIWORD(wp), 96);
      int x = proposed->left;
      int y = proposed->top;
      if (collapsed_ && dock_side_) {
        MONITORINFO monitor{};
        monitor.cbSize = sizeof(monitor);
        if (GetMonitorInfo(MonitorFromRect(proposed, MONITOR_DEFAULTTONEAREST), &monitor)) {
          const RECT& work = monitor.rcWork;
          x = dock_side_ < 0 ? work.left : work.right - width;
          y = std::clamp(y, static_cast<int>(work.top),
              std::max(static_cast<int>(work.top), static_cast<int>(work.bottom) - height));
        }
      }
      ResizeForMonitor(x, y, width, height);
      return 0;
    }
    case WM_EXITSIZEMOVE:
      moving_ = false;
      Snap();
      return 0;
    case WM_COMMAND:
      if (HIWORD(wp) != BN_CLICKED) break;
      if (LOWORD(wp) == kToggle) {
        channel_.InvokeMethod("toggle", nullptr);
        return 0;
      }
      if (LOWORD(wp) == kClose) {
        DestroyWindow(hwnd);
        return 0;
      }
      break;
    case WM_NCDESTROY:
      has_last_ = GetWindowRect(hwnd, &last_) != FALSE;
      KillTimer(hwnd, kDockWatch);
      collapsed_ = false;
      dock_side_ = 0;
      moving_ = false;
      SetWindowLongPtr(hwnd, GWLP_USERDATA, 0);
      hwnd_ = clock_ = details_ = toggle_ = close_ = nullptr;
      if (bold_) DeleteObject(bold_);
      if (standard_) DeleteObject(standard_);
      bold_ = standard_ = nullptr;
      if (surface_) DeleteObject(surface_);
      surface_ = nullptr;
      if (!shutting_down_) channel_.InvokeMethod("closed", nullptr);
      break;
  }
  return DefWindowProc(hwnd, message, wp, lp);
}
