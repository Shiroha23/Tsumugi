#include "window_chrome.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <windowsx.h>
#include <shellapi.h>
#include "utils.h"
#include <flutter/standard_method_codec.h>

#include <cmath>
#include <utility>

namespace {
using flutter::EncodableList;
using flutter::EncodableMap;
using Value = flutter::EncodableValue;

// SDKs predating Windows 11 lack these enum entries.
constexpr DWORD kBackdrop = 38;  // DWMWA_SYSTEMBACKDROP_TYPE
constexpr DWORD kDarkMode = 20;  // DWMWA_USE_IMMERSIVE_DARK_MODE
constexpr int kMain = 2;        // DWMSBT_MAINWINDOW

constexpr double kButtonWidth = 46;  // Effective pixels, as in lib/app.

bool IsButton(WPARAM hit) {
  return hit == HTMINBUTTON || hit == HTMAXBUTTON || hit == HTCLOSE;
}

bool ForceLegacy() {
#ifdef TSUMUGI_BACKDROP_OVERRIDE
  wchar_t value[7] = {};
  const DWORD length = GetEnvironmentVariableW(L"TSUMUGI_BACKDROP", value, 7);
  return length && length < 7 && _wcsicmp(value, L"legacy") == 0;
#else
  return false;
#endif
}

bool SupportsMica() {
  OSVERSIONINFOEXW version{};
  version.dwOSVersionInfoSize = sizeof(version);
  version.dwBuildNumber = 22621;
  return VerifyVersionInfoW(&version, VER_BUILDNUMBER,
                          VerSetConditionMask(0, VER_BUILDNUMBER,
                                              VER_GREATER_EQUAL)) != FALSE;
}

int ResizeHeight(HWND window) {
  const UINT dpi = GetDpiForWindow(window);
  return GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

POINT ScreenPoint(LPARAM lp) {
  return {GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
}
}  // namespace

WindowChrome::WindowChrome(HWND window, HWND child,
                           flutter::BinaryMessenger* messenger)
    : window_(window),
      child_(child),
      channel_(messenger, "tsumugi/window",
               &flutter::StandardMethodCodec::GetInstance()),
      pip_(window) {
  legacy_ = ForceLegacy() || !SupportsMica();
  SetWindowSubclass(child_, ChildProc, 1, reinterpret_cast<DWORD_PTR>(this));
  DragAcceptFiles(child_, TRUE);
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "backdrop") {
      result->Success(Value(legacy_ ? "legacy" : "mica"));
      return;
    }
    if (method == "accentPalette") {
      // The shades Windows derives from the accent color, as RGBA quads.
      std::vector<uint8_t> palette(32);
      DWORD size = static_cast<DWORD>(palette.size());
      if (RegGetValueW(
              HKEY_CURRENT_USER,
              L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Accent",
              L"AccentPalette", RRF_RT_REG_BINARY, nullptr, palette.data(),
              &size) != ERROR_SUCCESS ||
          size != palette.size()) {
        return result->Success();
      }
      return result->Success(Value(std::move(palette)));
    }
    if (method == "enterPip" || method == "setPipAspect") {
      const auto* aspect = std::get_if<double>(call.arguments());
      if (!aspect || !std::isfinite(*aspect) || *aspect <= 0) {
        return result->Error("arguments", "Expected aspect ratio");
      }
      if (method == "enterPip") {
        pip_.Enter(*aspect);
      } else {
        pip_.SetAspect(*aspect);
      }
      return result->Success(Value(true));
    }
    if (method == "exitPip") {
      pip_.Exit();
    } else if (method == "dragPip") {
      pip_.PostDrag();
    } else if (method == "setDark") {
      const auto* dark = std::get_if<bool>(call.arguments());
      if (!dark) return result->Error("arguments", "Expected bool");
      dark_ = *dark;
      ApplyDarkMode();
    } else if (method == "pressButton") {
      const auto* button = std::get_if<int32_t>(call.arguments());
      if (!button || !IsButton(*button)) {
        return result->Error("arguments", "Expected window button");
      }
      PressButton(*button);
    } else if (method == "setCaption") {
      const auto* args = std::get_if<EncodableMap>(call.arguments());
      if (!args || !args->count(Value("height")) ||
          !args->count(Value("interactiveRects"))) {
        return result->Error("arguments", "Expected caption geometry");
      }
      const auto* height = std::get_if<double>(&args->at(Value("height")));
      const auto* list = std::get_if<EncodableList>(
          &args->at(Value("interactiveRects")));
      if (!height || !std::isfinite(*height) || *height < 0 || !list) {
        return result->Error("arguments", "Invalid caption geometry");
      }
      std::vector<std::array<double, 4>> rects;
      for (const auto& item : *list) {
        const auto* edges = std::get_if<EncodableList>(&item);
        if (!edges || edges->size() != 4) {
          return result->Error("arguments", "Expected LTRB rectangle");
        }
        std::array<double, 4> rect{};
        for (size_t i = 0; i < rect.size(); ++i) {
          const auto* edge = std::get_if<double>(&(*edges)[i]);
          if (!edge || !std::isfinite(*edge)) {
            return result->Error("arguments", "Invalid rectangle edge");
          }
          rect[i] = *edge;
        }
        rects.push_back(rect);
      }
      SetCaption(*height, std::move(rects));
    } else {
      return result->NotImplemented();
    }
    result->Success();
  });
}

WindowChrome::~WindowChrome() {
  channel_.SetMethodCallHandler(nullptr);
  DragAcceptFiles(child_, FALSE);
  RemoveWindowSubclass(child_, ChildProc, 1);
}

void WindowChrome::ApplyDarkMode() const {
  DwmSetWindowAttribute(window_, kDarkMode, &dark_, sizeof(dark_));
}

void WindowChrome::SetCaption(double height,
                              std::vector<std::array<double, 4>> rects) {
  if (legacy_) return;
  const bool was_active = height_ > 0;
  height_ = height;
  rects_ = std::move(rects);
  if (was_active == (height_ > 0)) return;
  if (height_ > 0) {
    DwmSetWindowAttribute(window_, kBackdrop, &kMain, sizeof(kMain));
  }
  // DWM draws its buttons at a fixed height. Without a system menu it draws none;
  // WM_STYLECHANGING keeps the style off while the custom title bar is in use.
  // The system menu must exist before that, or Windows never creates it.
  GetSystemMenu(window_, FALSE);
  const LONG_PTR style = GetWindowLongPtr(window_, GWL_STYLE);
  SetWindowLongPtr(window_, GWL_STYLE,
                   height_ > 0 ? style & ~WS_SYSMENU : style | WS_SYSMENU);
  const MARGINS margins = height_ > 0 ? MARGINS{-1, -1, -1, -1} : MARGINS{};
  if (FAILED(DwmExtendFrameIntoClientArea(window_, &margins))) {
    legacy_ = true;
    height_ = 0;
    SetWindowLongPtr(window_, GWL_STYLE,
                     GetWindowLongPtr(window_, GWL_STYLE) | WS_SYSMENU);
  }
  ApplyDarkMode();
  SetWindowPos(window_, nullptr, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOSIZE | SWP_NOMOVE | SWP_NOZORDER |
                   SWP_NOACTIVATE);
  hover_ = pressed_ = 0;
  SendButtons();
}

int WindowChrome::ButtonAt(POINT screen) const {
  if (pip_.active() || !PassToFrame(screen)) return 0;
  RECT client{};
  GetClientRect(window_, &client);
  ScreenToClient(window_, &screen);
  const double from_right =
      (client.right - screen.x) / (GetDpiForWindow(window_) / 96.0);
  if (from_right <= 0) return 0;
  if (from_right <= kButtonWidth) return HTCLOSE;
  if (from_right <= 2 * kButtonWidth) return HTMAXBUTTON;
  if (from_right <= 3 * kButtonWidth) return HTMINBUTTON;
  return 0;
}

void WindowChrome::SetButtons(int hover, int pressed) {
  if (hover_ == hover && pressed_ == pressed) return;
  hover_ = hover;
  pressed_ = pressed;
  SendButtons();
}

void WindowChrome::SendButtons() {
  channel_.InvokeMethod(
      "windowButtons",
      std::make_unique<Value>(EncodableMap{
          {Value("hover"), Value(hover_)},
          {Value("pressed"), Value(pressed_)},
          {Value("maximized"), Value(IsZoomed(window_) != FALSE)}}));
}

void WindowChrome::PressButton(int button) {
  if (button == HTCLOSE) {
    PostMessage(window_, WM_CLOSE, 0, 0);
  } else if (button == HTMINBUTTON) {
    PostMessage(window_, WM_SYSCOMMAND, SC_MINIMIZE, 0);
  } else {
    PostMessage(window_, WM_SYSCOMMAND,
                IsZoomed(window_) ? SC_RESTORE : SC_MAXIMIZE, 0);
  }
}

void WindowChrome::ShowSystemMenu(POINT screen) {
  const HMENU menu = GetSystemMenu(window_, FALSE);
  if (!menu) return;
  const bool zoomed = IsZoomed(window_) != FALSE;
  const auto enable = [menu](UINT command, bool enabled) {
    EnableMenuItem(menu, command,
                   MF_BYCOMMAND | (enabled ? MF_ENABLED : MF_GRAYED));
  };
  enable(SC_RESTORE, zoomed);
  enable(SC_MOVE, !zoomed);
  enable(SC_SIZE, !zoomed);
  enable(SC_MINIMIZE, true);
  enable(SC_MAXIMIZE, !zoomed);
  enable(SC_CLOSE, true);
  SetMenuDefaultItem(menu, SC_CLOSE, FALSE);
  const int command =
      TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, screen.x, screen.y,
                     0, window_, nullptr);
  if (command == SC_CLOSE) {
    PressButton(HTCLOSE);
  } else if (command) {
    PostMessage(window_, WM_SYSCOMMAND, command, 0);
  }
}

bool WindowChrome::PassToFrame(POINT screen) const {
  if (pip_.active()) return pip_.InTopStrip(screen);
  if (!height_) return false;
  ScreenToClient(window_, &screen);
  const double scale = GetDpiForWindow(window_) / 96.0;
  const double x = screen.x / scale;
  const double y = screen.y / scale;
  if (y < 0 || y >= height_) return false;
  for (const auto& r : rects_) {
    if (x >= r[0] && y >= r[1] && x < r[2] && y < r[3]) return false;
  }
  return true;
}

LRESULT CALLBACK WindowChrome::ChildProc(HWND child, UINT message, WPARAM wp,
                                         LPARAM lp, UINT_PTR id, DWORD_PTR data) {
  auto* self = reinterpret_cast<WindowChrome*>(data);
  if (message == WM_DROPFILES) {
    const auto drop = reinterpret_cast<HDROP>(wp);
    const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    EncodableList paths;
    for (UINT i = 0; i < count; ++i) {
      const UINT size = DragQueryFileW(drop, i, nullptr, 0) + 1;
      std::vector<wchar_t> buffer(size);
      if (DragQueryFileW(drop, i, buffer.data(), size)) {
        paths.emplace_back(Utf8FromUtf16(buffer.data()));
      }
    }
    DragFinish(drop);
    self->channel_.InvokeMethod("dropFiles", std::make_unique<Value>(paths));
    return 0;
  }
  if (message == WM_NCHITTEST && self->PassToFrame(ScreenPoint(lp))) {
    return HTTRANSPARENT;
  }
  if (message == WM_NCDESTROY) RemoveWindowSubclass(child, ChildProc, id);
  return DefSubclassProc(child, message, wp, lp);
}

std::optional<LRESULT> WindowChrome::Handle(UINT message, WPARAM wp, LPARAM lp) {
  if (auto result = pip_.Handle(message, wp, lp, child_)) return result;
  if (!height_ && !pip_.active()) return std::nullopt;
  if (message == WM_NCCALCSIZE && wp) {
    auto& client = reinterpret_cast<NCCALCSIZE_PARAMS*>(lp)->rgrc[0];
    const LONG top = client.top;
    DefWindowProc(window_, message, wp, lp);
    client.top = top + (IsZoomed(window_) ? ResizeHeight(window_) : 0);
    return 0;
  }
  if (message == WM_DWMCOLORIZATIONCOLORCHANGED) {
    ApplyDarkMode();
    return 0;
  }
  if (message == WM_STYLECHANGING && wp == static_cast<WPARAM>(GWL_STYLE)) {
    // Leaving full screen restores all styles of an ordinary window.
    reinterpret_cast<STYLESTRUCT*>(lp)->styleNew &= ~WS_SYSMENU;
    return 0;
  }
  if (message == WM_SIZE) {
    hover_ = pressed_ = 0;
    SendButtons();
    return std::nullopt;
  }
  if (message == WM_NCMOUSEMOVE) {
    const int button = IsButton(wp) ? static_cast<int>(wp) : 0;
    SetButtons(button, pressed_ == button ? pressed_ : 0);
    if (!button) return std::nullopt;
    TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE | TME_NONCLIENT, window_, 0};
    TrackMouseEvent(&track);
    return 0;
  }
  if (message == WM_NCMOUSELEAVE) {
    SetButtons(0, 0);
    return std::nullopt;
  }
  if (IsButton(wp)) {
    // The default handling would draw the classic buttons.
    if (message == WM_NCLBUTTONDOWN || message == WM_NCLBUTTONDBLCLK) {
      SetButtons(static_cast<int>(wp), static_cast<int>(wp));
      return 0;
    }
    if (message == WM_NCLBUTTONUP) {
      const bool click = pressed_ == static_cast<int>(wp);
      SetButtons(static_cast<int>(wp), 0);
      if (click) PressButton(static_cast<int>(wp));
      return 0;
    }
  }
  if (!pip_.active()) {
    if (wp == HTCAPTION && message == WM_NCRBUTTONDOWN) return 0;
    if (wp == HTCAPTION && message == WM_NCRBUTTONUP) {
      ShowSystemMenu(ScreenPoint(lp));
      return 0;
    }
    if (message == WM_SYSCOMMAND && (wp & 0xFFF0) == SC_KEYMENU &&
        lp == VK_SPACE) {
      POINT point{0, std::lround(height_ * GetDpiForWindow(window_) / 96.0)};
      ClientToScreen(window_, &point);
      ShowSystemMenu(point);
      return 0;
    }
  }
  if (message == WM_NCHITTEST) {
    POINT point = ScreenPoint(lp);
    if (const int button = ButtonAt(point)) return button;
    const LRESULT edge = DefWindowProc(window_, message, wp, lp);
    if (edge >= HTLEFT && edge <= HTBOTTOMRIGHT) return edge;
    if (pip_.active()) return pip_.HitTestTop(point);
    if (!PassToFrame(point)) return HTCLIENT;
    ScreenToClient(window_, &point);
    if (!IsZoomed(window_) && point.y < ResizeHeight(window_)) return HTTOP;
    return HTCAPTION;
  }
  return std::nullopt;
}
