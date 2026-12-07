#include "quick_record_window.h"

#include <commctrl.h>
#include <imm.h>
#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <algorithm>
#include <cstdint>
#include <variant>

#include "utils.h"

namespace {
using flutter::EncodableMap;
using flutter::EncodableValue;
constexpr wchar_t kClass[] = L"FocusFlowR2QuickRecord";
constexpr WPARAM kHotKeyId = 0x5A12;
constexpr int kSubmitId = 5101;
constexpr int kCancelId = 5102;
constexpr int kHandoffId = 5103;
constexpr UINT_PTR kPreviewTimer = 0x5A13;
constexpr UINT kPreviewDelayMs = 170;
constexpr int kMaxDraft = 16000;
constexpr int kDefaultQuadrant = 1;
// Stable method-channel values, not enum positions inferred from Dart.
constexpr const char* kQuadrantKeys[] = {
  "urgentImportant", "importantNotUrgent", "urgentNotImportant",
  "notUrgentNotImportant", "unclassified"
};
constexpr const wchar_t* kQuadrantLabels[] = {
  L"象限 · 重要且紧急", L"象限 · 重要但不紧急",
  L"象限 · 紧急但不重要", L"象限 · 不重要且不紧急",
  L"象限 · 未分类"
};

int Dp(HWND hwnd, int value) {
  return MulDiv(value, static_cast<int>(GetDpiForWindow(hwnd)), 96);
}
std::wstring Wide(const std::string& value) {
  if (value.empty()) return {};
  const int length = static_cast<int>(value.size());
  const int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                       value.data(), length, nullptr, 0);
  if (count <= 0) return {};
  std::wstring reply(count, L' ');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), length,
                      reply.data(), count);
  return reply;
}
const EncodableValue* Field(const EncodableMap* map, const char* name) {
  if (!map) return nullptr;
  auto entry = map->find(EncodableValue(name));
  return entry == map->end() ? nullptr : &entry->second;
}
}  // namespace

QuickRecordWindow::QuickRecordWindow(HWND host, flutter::BinaryMessenger* messenger)
    : host_(host),
      channel_(messenger, "focus_flow/quick_record",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "configure") {
      result->NotImplemented();
      return;
    }
    const auto* args = call.arguments();
    const auto* old_form = args ? std::get_if<bool>(args) : nullptr;
    if (old_form) {
      result->Success(EncodableValue(Configure(*old_form)));
      return;
    }
    const auto* map = args ? std::get_if<EncodableMap>(args) : nullptr;
    const auto* desired_v = Field(map, "enabled");
    const auto* modifiers_v = Field(map, "modifiers");
    const auto* key_v = Field(map, "key");
    const auto* desired = desired_v ? std::get_if<bool>(desired_v) : nullptr;
    const auto* modifiers = modifiers_v ? std::get_if<int32_t>(modifiers_v) : nullptr;
    const auto* key = key_v ? std::get_if<int32_t>(key_v) : nullptr;
    if (!desired || !modifiers || !key) {
      result->Error("invalid_argument");
      return;
    }
    result->Success(EncodableValue(Configure(
        *desired, static_cast<UINT>(*modifiers), static_cast<UINT>(*key))));
  });
}

QuickRecordWindow::~QuickRecordWindow() {
  life_.reset();
  Configure(false);
  channel_.SetMethodCallHandler(nullptr);
  if (window_) DestroyWindow(window_);
}

bool QuickRecordWindow::Configure(bool enabled, UINT modifiers, UINT key) {
  const int id = static_cast<int>(kHotKeyId);
  if (!enabled) {
    if (!registered_) return true;
    if (!UnregisterHotKey(host_, id)) return false;
    registered_ = false;
    return true;
  }
  constexpr UINT allowed = MOD_CONTROL | MOD_ALT | MOD_SHIFT;
  const bool valid_key = (key >= 'A' && key <= 'Z') ||
      (key >= '0' && key <= '9') || (key >= VK_F1 && key <= VK_F12);
  if ((modifiers & ~allowed) || !(modifiers & (MOD_CONTROL | MOD_ALT)) ||
      !valid_key) return false;
  if (registered_ && shortcut_modifiers_ == modifiers && shortcut_key_ == key)
    return true;

  const bool previous_registered = registered_;
  if (previous_registered && !UnregisterHotKey(host_, id)) return false;
  registered_ = false;
  if (!RegisterHotKey(host_, id, modifiers | MOD_NOREPEAT, key)) {
    if (previous_registered) {
      registered_ = RegisterHotKey(
          host_, id, shortcut_modifiers_ | MOD_NOREPEAT, shortcut_key_) != 0;
    }
    return false;
  }
  shortcut_modifiers_ = modifiers;
  shortcut_key_ = key;
  registered_ = true;
  return true;
}

bool QuickRecordWindow::HandleHotKey(WPARAM id) {
  if (id != kHotKeyId || !registered_) return false;
  Show();
  return true;
}

bool QuickRecordWindow::Show() {
  if (window_ && IsWindowVisible(window_)) {
    SetForegroundWindow(window_);
    SetFocus(edit_);
    return true;
  }
  previous_ = GetForegroundWindow();
  previous_process_ = 0;
  previous_thread_ = previous_
      ? GetWindowThreadProcessId(previous_, &previous_process_) : 0;
  if (!window_) {
    HINSTANCE module = GetModuleHandleW(nullptr);
    WNDCLASSW wc{};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = module;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
    wc.lpszClassName = kClass;
    if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
      return false;
    window_ = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_TOPMOST, kClass,
        L"FocusFlow 快捷记录", WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_CLIPCHILDREN,
        0, 0, 520, 320, nullptr, nullptr, module, this);
    if (!window_) return false;
  }
  RefreshPreference();
  PlaceOnActiveScreen();
  ShowWindow(window_, SW_SHOWNORMAL);
  RefreshDraft();
  SetForegroundWindow(window_);
  SetFocus(edit_);
  return true;
}

bool QuickRecordWindow::BuildControls() {
  const HINSTANCE module = GetModuleHandleW(nullptr);
  mode_ = CreateWindowExW(0, L"COMBOBOX", nullptr,
      WS_CHILD | WS_VISIBLE | WS_TABSTOP | CBS_DROPDOWNLIST | WS_VSCROLL,
      0, 0, 0, 0, window_, nullptr, module, nullptr);
  edit_ = CreateWindowExW(WS_EX_CLIENTEDGE, L"EDIT", L"",
      WS_CHILD | WS_VISIBLE | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE |
        ES_AUTOVSCROLL | ES_WANTRETURN,
      0, 0, 0, 0, window_, nullptr, module, nullptr);
  schedule_ = CreateWindowExW(WS_EX_CLIENTEDGE, L"EDIT", L"",
      WS_CHILD | WS_TABSTOP | ES_AUTOHSCROLL, 0, 0, 0, 0,
      window_, nullptr, module, nullptr);
  quadrant_ = CreateWindowExW(0, L"COMBOBOX", nullptr,
      WS_CHILD | WS_TABSTOP | CBS_DROPDOWNLIST | WS_VSCROLL,
      0, 0, 0, 0, window_, nullptr, module, nullptr);
  status_ = CreateWindowExW(0, L"EDIT", L"Enter 保存单行 · Ctrl+Enter 保存多行 · Esc 保留草稿",
      WS_CHILD | WS_VISIBLE | WS_VSCROLL | ES_MULTILINE | ES_READONLY,
      0, 0, 0, 0, window_, nullptr, module, nullptr);
  default_reminder_ = CreateWindowExW(0, L"BUTTON", L"使用默认提醒（如已设置）",
      WS_CHILD | WS_TABSTOP | BS_AUTOCHECKBOX,
      0, 0, 0, 0, window_, nullptr, module, nullptr);
  submit_ = CreateWindowExW(0, L"BUTTON", L"保存",
      WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_DEFPUSHBUTTON, 0, 0, 0, 0,
      window_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kSubmitId)), module, nullptr);
  cancel_ = CreateWindowExW(0, L"BUTTON", L"收起",
      WS_CHILD | WS_VISIBLE | WS_TABSTOP, 0, 0, 0, 0,
      window_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kCancelId)), module, nullptr);
  handoff_ = CreateWindowExW(0, L"BUTTON", L"在主窗口完善",
      WS_CHILD | WS_TABSTOP, 0, 0, 0, 0,
      window_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kHandoffId)), module, nullptr);
  if (!mode_ || !edit_ || !schedule_ || !quadrant_ || !default_reminder_ || !status_ || !submit_ || !cancel_ || !handoff_) return false;
  const auto font = GetStockObject(DEFAULT_GUI_FONT);
  for (HWND child : {mode_, edit_, schedule_, quadrant_, status_, default_reminder_, submit_, cancel_, handoff_})
    SendMessageW(child, WM_SETFONT, reinterpret_cast<WPARAM>(font), TRUE);
  SendMessageW(mode_, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"随记 · 保存原文"));
  SendMessageW(mode_, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"计划 · 使用设置的默认录入"));
  SendMessageW(mode_, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"计划 · 切换到另一录入方式"));
  SendMessageW(mode_, CB_SETCURSEL, 0, 0);
  for (const auto* label : kQuadrantLabels) {
    SendMessageW(quadrant_, CB_ADDSTRING, 0,
                 reinterpret_cast<LPARAM>(label));
  }
  SendMessageW(quadrant_, CB_SETCURSEL, kDefaultQuadrant, 0);
  SendMessageW(schedule_, EM_SETLIMITTEXT, 32, 0);
  SendMessageW(schedule_, EM_SETCUEBANNER, TRUE, reinterpret_cast<LPARAM>(L"YYYY-MM-DD HH:mm"));
  SendMessageW(default_reminder_, BM_SETCHECK, BST_CHECKED, 0);
  SendMessageW(edit_, EM_SETLIMITTEXT, kMaxDraft, 0);
  for (HWND child : {mode_, edit_, schedule_, quadrant_, status_, default_reminder_, submit_, cancel_, handoff_})
    SetWindowSubclass(child, EditProc, 1, reinterpret_cast<DWORD_PTR>(this));
  Layout();
  return true;
}

void QuickRecordWindow::Layout() {
  if (!window_ || !edit_) return;
  RECT client{};
  GetClientRect(window_, &client);
  const int margin = Dp(window_, 14);
  const int width = static_cast<int>(client.right);
  const int height = static_cast<int>(client.bottom);
  const bool plan = SendMessageW(mode_, CB_GETCURSEL, 0, 0) > 0;
  MoveWindow(mode_, margin, margin, width - margin * 2, Dp(window_, 100), TRUE);
  MoveWindow(edit_, margin, Dp(window_, 48), width - margin * 2,
             std::max(20, height - Dp(window_, plan ? 224 : 153)), TRUE);
  const int row_gap = Dp(window_, 8);
  const int date_width = (width - margin * 2 - row_gap) / 2;
  MoveWindow(schedule_, margin, height - Dp(window_, 171), date_width,
             Dp(window_, 28), TRUE);
  MoveWindow(quadrant_, margin + date_width + row_gap,
             height - Dp(window_, 171),
             width - margin * 2 - date_width - row_gap, Dp(window_, 148), TRUE);
  ShowWindow(schedule_, plan ? SW_SHOWNA : SW_HIDE);
  ShowWindow(quadrant_, plan ? SW_SHOWNA : SW_HIDE);
  MoveWindow(default_reminder_, margin, height - Dp(window_, 73), Dp(window_, 225), Dp(window_, 28), TRUE);
  ShowWindow(default_reminder_, plan ? SW_SHOWNA : SW_HIDE);
  MoveWindow(handoff_, margin, height - Dp(window_, 42), Dp(window_, 138), Dp(window_, 30), TRUE);
  ShowWindow(handoff_, plan ? SW_SHOWNA : SW_HIDE);
  MoveWindow(status_, margin, height - Dp(window_, plan ? 133 : 99), width - margin * 2,
             Dp(window_, 56), TRUE);
  MoveWindow(cancel_, width - Dp(window_, 196), height - Dp(window_, 42),
             Dp(window_, 82), Dp(window_, 30), TRUE);
  MoveWindow(submit_, width - Dp(window_, 104), height - Dp(window_, 42),
             Dp(window_, 90), Dp(window_, 30), TRUE);
}

void QuickRecordWindow::PlaceOnActiveScreen() {
  POINT cursor{};
  GetCursorPos(&cursor);
  HMONITOR monitor = previous_ ? MonitorFromWindow(previous_, MONITOR_DEFAULTTONEAREST)
                               : MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) return;
  const RECT work = info.rcWork;
  SetWindowPos(window_, nullptr, work.left + 20, work.top + 20, 0, 0,
               SWP_NOZORDER | SWP_NOSIZE | SWP_NOACTIVATE);
  const int width = std::min(Dp(window_, 520), static_cast<int>(work.right - work.left));
  const int height = std::min(Dp(window_, 380), static_cast<int>(work.bottom - work.top));
  SetWindowPos(window_, HWND_TOPMOST, work.left + (work.right - work.left - width) / 2,
               work.top + (work.bottom - work.top - height) / 5, width, height,
               SWP_NOACTIVATE);
  Layout();
}

void QuickRecordWindow::Hide() {
  if (busy_ || !window_) return;
  KillTimer(window_, kPreviewTimer);
  ++source_version_;
  reviewed_ = false;
  // A plan commit can finish after the user has already switched apps.
  // Inspect ownership before hiding, since SW_HIDE may change foreground.
  const HWND foreground = GetForegroundWindow();
  const bool owned_focus = foreground &&
      (foreground == window_ || GetAncestor(foreground, GA_ROOTOWNER) == window_);
  const HWND previous = previous_;
  const DWORD previous_thread = previous_thread_;
  const DWORD previous_process = previous_process_;
  previous_ = nullptr;
  previous_thread_ = 0;
  previous_process_ = 0;
  ShowWindow(window_, SW_HIDE);
  DWORD observed_process = 0;
  if (owned_focus && previous && previous != window_ && previous_thread &&
      previous_process && IsWindowVisible(previous) && !IsIconic(previous) &&
      GetWindowThreadProcessId(previous, &observed_process) == previous_thread &&
      observed_process == previous_process) {
    SetForegroundWindow(previous);
  }
}

bool QuickRecordWindow::ManualPlan() const {
  if (!mode_) return false;
  const auto choice = SendMessageW(mode_, CB_GETCURSEL, 0, 0);
  return choice == 1 ? !smart_default_ : choice == 2 && smart_default_;
}

void QuickRecordWindow::RefreshDraft() {
  if (!edit_ || !status_ || busy_) return;
  KillTimer(window_, kPreviewTimer);
  ++source_version_;
  reviewed_ = false;
  const bool plan = SendMessageW(mode_, CB_GETCURSEL, 0, 0) > 0;
  EnableWindow(submit_, !plan);
  SetWindowTextW(submit_, plan ? L"创建计划" : L"保存");
  if (!plan) {
    SetWindowTextW(status_, L"Enter 保存单行 · Ctrl+Enter 保存多行 · Esc 保留草稿");
  } else if (GetWindowTextLengthW(edit_) <= 0) {
    SetWindowTextW(status_, ManualPlan() ?
        L"上方填写任务名称，下方填写安排日期和时刻。" :
        L"用一句话填写计划；可在下方补充或覆盖安排时刻。");
  } else if (preference_ready_ && IsWindowVisible(window_)) {
    SetWindowTextW(status_, L"正在核对计划内容…");
    SetTimer(window_, kPreviewTimer, kPreviewDelayMs, nullptr);
  }
  Layout();
}

void QuickRecordWindow::RefreshPreference() {
  preference_ready_ = false;
  const std::weak_ptr<int> alive(life_);
  auto apply = [this, alive](const EncodableValue* reply) {
    if (alive.expired()) return;
    const auto* enabled = reply ? std::get_if<bool>(reply) : nullptr;
    if (enabled) smart_default_ = *enabled;
    preference_ready_ = true;
    RefreshDraft();
  };
  channel_.InvokeMethod("smartDefault", std::make_unique<EncodableValue>(),
      std::make_unique<flutter::MethodResultFunctions<EncodableValue>>(
        apply,
        [apply](const auto&, const auto&, const auto*) { apply(nullptr); },
        [apply]() { apply(nullptr); }));
}

bool QuickRecordWindow::Composing() const {
  const HWND target = GetFocus() == schedule_ ? schedule_ : edit_;
  const HIMC context = ImmGetContext(target);
  if (!context) return false;
  const LONG chars = ImmGetCompositionStringW(context, GCS_COMPSTR, nullptr, 0);
  ImmReleaseContext(target, context);
  return chars > 0;
}

void QuickRecordWindow::Submit(bool handoff, bool preview) {
  if (busy_ || !edit_ || Composing()) return;
  const int length = GetWindowTextLengthW(edit_);
  if ((!handoff && length <= 0) || length > kMaxDraft) return;
  std::wstring raw(static_cast<size_t>(length) + 1, L'\0');
  GetWindowTextW(edit_, raw.data(), length + 1);
  const bool plan_mode = SendMessageW(mode_, CB_GETCURSEL, 0, 0) > 0;
  if ((handoff || preview) && !plan_mode) return;
  if (plan_mode && !preference_ready_) return;
  if (plan_mode && !handoff && !preview && !reviewed_) return;
  const bool manual = ManualPlan();
  wchar_t schedule[33]{};
  if (plan_mode) GetWindowTextW(schedule_, schedule, 33);
  const bool use_default = SendMessageW(default_reminder_, BM_GETCHECK, 0, 0) == BST_CHECKED;
  const auto selection = SendMessageW(quadrant_, CB_GETCURSEL, 0, 0);
  const char* quadrant = selection >= 0 && selection < 5
      ? kQuadrantKeys[selection] : kQuadrantKeys[kDefaultQuadrant];
  const uint64_t version = source_version_;
  const std::weak_ptr<int> alive(life_);
  auto result = std::make_unique<flutter::MethodResultFunctions<EncodableValue>>(
    [this, alive, preview, version](const EncodableValue* reply) {
      if (alive.expired()) return;
      const auto* map = reply ? std::get_if<EncodableMap>(reply) : nullptr;
      const auto* field = Field(map, "message");
      const auto* message = field ? std::get_if<std::string>(field) : nullptr;
      if (preview) {
        if (busy_ || version != source_version_ || !IsWindowVisible(window_)) return;
        const auto* preview_value = Field(map, "preview");
        const auto* valid = preview_value ? std::get_if<bool>(preview_value) : nullptr;
        SetWindowTextW(status_, message ? Wide(*message).c_str() : L"请核对后重试。");
        UpdateWindow(status_);
        reviewed_ = valid && *valid && !Composing();
        EnableWindow(submit_, reviewed_);
        return;
      }
      const auto* ok = Field(map, "ok");
      const auto* success = ok ? std::get_if<bool>(ok) : nullptr;
      Complete(success && *success, message ? Wide(*message) : L"未保存，草稿仍在。");
    },
    [this, alive, preview, version](const auto&, const auto&, const auto*) {
      if (alive.expired()) return;
      if (!preview) Complete(false, L"保存失败，草稿仍在。");
      else if (!busy_ && version == source_version_)
        SetWindowTextW(status_, L"暂时无法预览，修改草稿可重试。");
    },
    [this, alive, preview, version]() {
      if (alive.expired()) return;
      if (!preview) Complete(false, L"应用未就绪，草稿仍在。");
      else if (!busy_ && version == source_version_)
        SetWindowTextW(status_, L"应用未就绪，草稿仍在。");
    });
  if (!preview) {
    KillTimer(window_, kPreviewTimer);
    reviewed_ = false;
    busy_ = true;
    EnableWindow(submit_, FALSE);
    EnableWindow(edit_, FALSE);
    EnableWindow(schedule_, FALSE);
    EnableWindow(quadrant_, FALSE);
    EnableWindow(default_reminder_, FALSE);
    EnableWindow(handoff_, FALSE);
    EnableWindow(mode_, FALSE);
    SetWindowTextW(status_, handoff ? L"正在打开完整编辑器…" : L"正在保存…");
  }
  if (handoff) {
    // Only the explicit continuation action may activate the main window.
    ShowWindow(host_, IsIconic(host_) ? SW_RESTORE : SW_SHOW);
    SetForegroundWindow(host_);
    ShowWindow(window_, SW_HIDE);
  }
  channel_.InvokeMethod(handoff ? "handoff" : (preview ? "preview" : "submit"),
    std::make_unique<EncodableValue>(EncodableMap{
      {EncodableValue("mode"), EncodableValue(manual ? "plan-manual" : (plan_mode ? "plan" : "note"))},
      {EncodableValue("revision"), EncodableValue(static_cast<int64_t>(version))},
      {EncodableValue("useDefaultReminder"), EncodableValue(use_default)},
      {EncodableValue("quadrant"), plan_mode ? EncodableValue(quadrant) : EncodableValue()},
      {EncodableValue("schedule"), EncodableValue(Utf8FromUtf16(schedule))},
      {EncodableValue("text"), EncodableValue(Utf8FromUtf16(raw.c_str()))}}),
    std::move(result));
}

void QuickRecordWindow::Complete(bool success, const std::wstring& message) {
  if (!window_) return;
  busy_ = false;
  EnableWindow(submit_, TRUE);
  EnableWindow(edit_, TRUE);
  EnableWindow(schedule_, TRUE);
  EnableWindow(quadrant_, TRUE);
  EnableWindow(default_reminder_, TRUE);
  EnableWindow(handoff_, TRUE);
  EnableWindow(mode_, TRUE);
  if (success) {
    SetWindowTextW(edit_, L"");
    SendMessageW(default_reminder_, BM_SETCHECK, BST_CHECKED, 0);
    SetWindowTextW(schedule_, L"");
    SendMessageW(quadrant_, CB_SETCURSEL, kDefaultQuadrant, 0);
    SendMessageW(mode_, CB_SETCURSEL, 0, 0);
    RefreshDraft();
    SetWindowTextW(status_, L"Enter 保存单行 · Ctrl+Enter 保存多行 · Esc 保留草稿");
    Hide();
  } else {
    SetWindowTextW(status_, message.c_str());
    const bool plan = SendMessageW(mode_, CB_GETCURSEL, 0, 0) > 0;
    SetWindowTextW(submit_, plan ? L"创建计划" : L"保存");
    EnableWindow(submit_, !plan);
    // A failed write consumed its preview. Re-validate, but never retry writing.
    if (plan && IsWindowVisible(window_)) {
      ++source_version_;
      SetTimer(window_, kPreviewTimer, kPreviewDelayMs, nullptr);
    }
    if (IsWindowVisible(window_) && GetForegroundWindow() == window_) SetFocus(edit_);
  }
}

LRESULT CALLBACK QuickRecordWindow::WindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCCREATE) {
    const auto* create = reinterpret_cast<const CREATESTRUCTW*>(lparam);
    auto* self = static_cast<QuickRecordWindow*>(create->lpCreateParams);
    self->window_ = window;
    SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  }
  auto* self = reinterpret_cast<QuickRecordWindow*>(GetWindowLongPtrW(window, GWLP_USERDATA));
  if (!self) return DefWindowProcW(window, message, wparam, lparam);
  switch (message) {
    case WM_CREATE:
      return self->BuildControls() ? 0 : -1;
    case WM_SIZE:
      self->Layout();
      return 0;
    case WM_DPICHANGED: {
      auto* rect = reinterpret_cast<const RECT*>(lparam);
      SetWindowPos(window, nullptr, rect->left, rect->top, rect->right - rect->left,
                   rect->bottom - rect->top, SWP_NOZORDER | SWP_NOACTIVATE);
      self->Layout();
      return 0;
    }
    case WM_TIMER:
      if (wparam == kPreviewTimer) {
        KillTimer(window, kPreviewTimer);
        if (self->Composing()) {
          SetTimer(window, kPreviewTimer, kPreviewDelayMs, nullptr);
        } else {
          self->Submit(false, true);
        }
        return 0;
      }
      break;
    case WM_CLOSE:
      self->Hide();
      return 0;
    case WM_COMMAND:
      if ((HIWORD(wparam) == BN_CLICKED && reinterpret_cast<HWND>(lparam) == self->default_reminder_) ||
          (HIWORD(wparam) == CBN_SELCHANGE &&
           (reinterpret_cast<HWND>(lparam) == self->mode_ ||
            reinterpret_cast<HWND>(lparam) == self->quadrant_)) ||
          (HIWORD(wparam) == EN_CHANGE && (reinterpret_cast<HWND>(lparam) == self->edit_ ||
                                         reinterpret_cast<HWND>(lparam) == self->schedule_))) {
        self->RefreshDraft();
        return 0;
      }
      if (LOWORD(wparam) == kSubmitId) { self->Submit(); return 0; }
      if (LOWORD(wparam) == kHandoffId) { self->Submit(true); return 0; }
      if (LOWORD(wparam) == kCancelId) { self->Hide(); return 0; }
      break;
    case WM_NCDESTROY:
      self->window_ = nullptr;
      self->previous_ = nullptr;
      self->previous_thread_ = 0;
      self->previous_process_ = 0;
      SetWindowLongPtrW(window, GWLP_USERDATA, 0);
      break;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

LRESULT CALLBACK QuickRecordWindow::EditProc(HWND window, UINT message, WPARAM wparam,
                                            LPARAM lparam, UINT_PTR id, DWORD_PTR data) {
  auto* self = reinterpret_cast<QuickRecordWindow*>(data);
  if (message == WM_NCDESTROY) RemoveWindowSubclass(window, EditProc, id);
  if (message == WM_IME_STARTCOMPOSITION && self) self->RefreshDraft();
  if (message == WM_IME_ENDCOMPOSITION && self) {
    const auto result = DefSubclassProc(window, message, wparam, lparam);
    self->RefreshDraft();
    return result;
  }
  if (message == WM_CHAR && wparam == VK_RETURN && self && self->suppress_return_) {
    self->suppress_return_ = false;
    return 0;
  }
  if (message == WM_KEYDOWN && self && !self->Composing()) {
    self->suppress_return_ = false;
    if (wparam == VK_ESCAPE) {
      if (window == self->quadrant_ &&
          SendMessageW(window, CB_GETDROPPEDSTATE, 0, 0)) {
        return DefSubclassProc(window, message, wparam, lparam);
      }
      self->Hide();
      return 0;
    }
    if (wparam == VK_TAB) {
      const BOOL previous = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
      const HWND target = GetNextDlgTabItem(self->window_, window, previous);
      if (target) SetFocus(target);
      return 0;
    }
    if (wparam == VK_RETURN && window == self->submit_ && !(lparam & 0x40000000)) {
      self->suppress_return_ = true;
      self->Submit();
      return 0;
    }
    if (wparam == VK_RETURN && (window == self->edit_ || window == self->schedule_)) {
      if (lparam & 0x40000000) {
        self->suppress_return_ = true;
        return 0;
      }
      const bool control = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
      const bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
      const int lines = static_cast<int>(SendMessageW(window, EM_GETLINECOUNT, 0, 0));
      const bool plan = SendMessageW(self->mode_, CB_GETCURSEL, 0, 0) > 0;
      if (control || (!shift && (plan || lines == 1))) {
        self->suppress_return_ = true;
        self->Submit();
        return 0;
      }
    }
  }
  return DefSubclassProc(window, message, wparam, lparam);
}
