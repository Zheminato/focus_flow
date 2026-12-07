#ifndef RUNNER_DESKTOP_CAPTION_H_
#define RUNNER_DESKTOP_CAPTION_H_

#include <windows.h>
#include <dwmapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>


#include <cstdint>
#include <string>

#include "resource.h"

namespace focusflow {

inline constexpr wchar_t kAppCaptionAppearance[] =
    L"FocusFlow.AppCaptionAppearance";

inline const flutter::EncodableValue* FindCaptionArgument(
    const flutter::EncodableMap& arguments, const char* key) {
  const auto it = arguments.find(flutter::EncodableValue(key));
  return it == arguments.end() ? nullptr : &it->second;
}

inline COLORREF CaptionColor(std::int32_t rgb) {
  return RGB((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff);
}

inline constexpr wchar_t kOwnedSmallIcon[] = L"FocusFlow.BrandIcon.Small";
inline constexpr wchar_t kOwnedLargeIcon[] = L"FocusFlow.BrandIcon.Large";

inline void SetDesktopBrandIcon(HWND window, HINSTANCE module, LPCWSTR brand,
                                UINT dpi, bool small_icon) {
  const auto slot = small_icon ? kOwnedSmallIcon : kOwnedLargeIcon;
  const int width = GetSystemMetricsForDpi(small_icon ? SM_CXSMICON : SM_CXICON, dpi);
  const int height = GetSystemMetricsForDpi(small_icon ? SM_CYSMICON : SM_CYICON, dpi);
  const auto icon = static_cast<HICON>(LoadImageW(
      module, brand, IMAGE_ICON, width, height, LR_DEFAULTCOLOR));
  if (!icon) return;
  const auto previous = static_cast<HICON>(GetPropW(window, slot));
  if (!SetPropW(window, slot, icon)) {
    DestroyIcon(icon);
    return;
  }
  SendMessageW(window, WM_SETICON, small_icon ? ICON_SMALL : ICON_BIG,
               reinterpret_cast<LPARAM>(icon));
  if (previous) DestroyIcon(previous);
}

inline void ReleaseDesktopBrandIcons(HWND window) {
  const auto small_icon = static_cast<HICON>(RemovePropW(window, kOwnedSmallIcon));
  const auto large = static_cast<HICON>(RemovePropW(window, kOwnedLargeIcon));
  if (small_icon) DestroyIcon(small_icon);
  if (large) DestroyIcon(large);
}

inline bool SetDesktopCaption(HWND window, const std::string& title, bool dark,
                              bool playful,
                              COLORREF background, COLORREF foreground) {
  if (!IsWindow(window) || title.empty() || title.size() > 512) return false;
  const auto length = static_cast<int>(title.size());
  const int count = MultiByteToWideChar(
      CP_UTF8, MB_ERR_INVALID_CHARS, title.data(), length, nullptr, 0);
  if (count <= 0) return false;
  std::wstring wide(static_cast<size_t>(count), L'\0');
  if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, title.data(), length,
                          wide.data(), count) != count) {
    return false;
  }
  if (!SetWindowTextW(window, wide.c_str())) return false;
  // Only the preview process changes. Explorer's static icon stays default.
  const auto module = GetModuleHandleW(nullptr);
  const auto brand = MAKEINTRESOURCEW(playful ? IDI_APP_ICON_LAZY : IDI_APP_ICON);
  const UINT dpi = GetDpiForWindow(window);
  SetDesktopBrandIcon(window, module, brand, dpi, true);
  SetDesktopBrandIcon(window, module, brand, dpi, false);

  constexpr DWORD immersive_dark_mode = 20;
  constexpr DWORD caption_color = 35;
  constexpr DWORD text_color = 36;
  constexpr COLORREF platform_default = 0xffffffffu;

  HIGHCONTRASTW contrast{};
  contrast.cbSize = sizeof(contrast);
  const bool high_contrast =
      SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0) &&
      (contrast.dwFlags & HCF_HIGHCONTRASTON) != 0;
  if (high_contrast) {
    RemovePropW(window, kAppCaptionAppearance);
    background = platform_default;
    foreground = platform_default;
  } else {
    SetPropW(window, kAppCaptionAppearance,
             reinterpret_cast<HANDLE>(static_cast<INT_PTR>(1)));
    const BOOL dark_frame = dark ? TRUE : FALSE;
    DwmSetWindowAttribute(window, immersive_dark_mode, &dark_frame,
                          sizeof(dark_frame));
  }

  // Windows 11 supports caption/text colors. On older supported Windows
  // versions these optional attributes fail harmlessly; keep the stock frame.
  DwmSetWindowAttribute(window, caption_color, &background, sizeof(background));
  DwmSetWindowAttribute(window, text_color, &foreground, sizeof(foreground));
  return true;
}

inline void RegisterDesktopCaption(flutter::BinaryMessenger* messenger,
                                   HWND window) {
  flutter::MethodChannel<flutter::EncodableValue> channel(
      messenger, "focus_flow/desktop_caption",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([window](const auto& call, auto result) {
    if (call.method_name() != "setAppearance") {
      result->NotImplemented();
      return;
    }
    const auto* map = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!map) {
      result->Error("argument", "Caption appearance values are required.");
      return;
    }
    const auto* title =
        std::get_if<std::string>(FindCaptionArgument(*map, "title"));
    const auto* dark = std::get_if<bool>(FindCaptionArgument(*map, "dark"));
    const auto* playful =
        std::get_if<bool>(FindCaptionArgument(*map, "playful"));
    const auto* background =
        std::get_if<std::int32_t>(FindCaptionArgument(*map, "background"));
    const auto* foreground =
        std::get_if<std::int32_t>(FindCaptionArgument(*map, "foreground"));
    if (!title || !dark || !playful || !background || !foreground || *background < 0 ||
        *background > 0xffffff || *foreground < 0 || *foreground > 0xffffff) {
      result->Error("argument", "Invalid caption appearance values.");
      return;
    }
    if (!SetDesktopCaption(window, *title, *dark, *playful, CaptionColor(*background),
                           CaptionColor(*foreground))) {
      result->Error("window", "Could not update the native caption.");
      return;
    }
    result->Success();
  });
}

}  // namespace focusflow

#endif  // RUNNER_DESKTOP_CAPTION_H_