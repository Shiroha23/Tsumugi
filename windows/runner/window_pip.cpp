#include "window_pip.h"

#include <dwmapi.h>

#include <algorithm>
#include <cmath>

namespace {
constexpr UINT kDragMessage = WM_APP + 0x50;

// CompactOverlaySize.Small and .Large: share of the display's work area.
constexpr double kInitialArea = 0.05;
constexpr double kMaxArea = 0.25;
// Effective pixels.
constexpr double kMinSide = 150;
constexpr double kMargin = 16;
constexpr double kMinAspect = 9.0 / 16.0;
constexpr double kMaxAspect = 21.0 / 9.0;

MONITORINFO MonitorOf(HMONITOR monitor) {
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  GetMonitorInfo(monitor, &info);
  return info;
}

double Width(const RECT& r) { return r.right - r.left; }
double Height(const RECT& r) { return r.bottom - r.top; }

double WidthForArea(const RECT& work, double share, double aspect) {
  return std::sqrt(Width(work) * Height(work) * share * aspect);
}
}  // namespace

RECT WindowPip::Insets(UINT dpi) const {
  RECT r{};
  AdjustWindowRectExForDpi(
      &r, static_cast<DWORD>(GetWindowLongPtr(window_, GWL_STYLE)), FALSE,
      static_cast<DWORD>(GetWindowLongPtr(window_, GWL_EXSTYLE)), dpi);
  return {-r.left, 0, r.right, r.bottom};
}

SIZE WindowPip::FitClient(double width, const MONITORINFO& monitor,
                          UINT dpi) const {
  const double scale = dpi / 96.0;
  const double margin = 2 * kMargin * scale;
  const RECT& work = monitor.rcWork;
  const double low = kMinSide * scale * std::max(1.0, aspect_);
  const double high = std::min({WidthForArea(work, kMaxArea, aspect_),
                                Width(work) - margin,
                                (Height(work) - margin) * aspect_});
  width = std::max(low, std::min(width, high));
  return {std::lround(width), std::lround(width / aspect_)};
}

void WindowPip::Enter(double aspect) {
  if (active_) return SetAspect(aspect);
  aspect_ = std::clamp(aspect, kMinAspect, kMaxAspect);
  style_ = GetWindowLongPtr(window_, GWL_STYLE);
  placement_.length = sizeof(placement_);
  GetWindowPlacement(window_, &placement_);
  GetWindowRect(window_, &rect_);
  monitor_ = MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST);

  const MONITORINFO monitor = MonitorOf(monitor_);
  const UINT dpi = GetDpiForWindow(window_);
  const RECT& work = monitor.rcWork;
  const RECT insets = Insets(dpi);
  const LONG margin = std::lround(kMargin * dpi / 96.0);
  const SIZE client =
      FitClient(WidthForArea(work, kInitialArea, aspect_), monitor, dpi);
  const RECT rect = {work.right - margin - client.cx - insets.left,
                     work.bottom - margin - client.cy,
                     work.right - margin + insets.right,
                     work.bottom - margin + insets.bottom};

  active_ = true;
  switching_ = true;
  // The size changes at once: no restore animation for a maximized window.
  BOOL disabled = TRUE;
  DwmSetWindowAttribute(window_, DWMWA_TRANSITIONS_FORCEDISABLED, &disabled,
                        sizeof(disabled));
  if (IsZoomed(window_)) {
    WINDOWPLACEMENT normal = placement_;
    normal.showCmd = SW_SHOWNORMAL;
    normal.flags = 0;
    // Workspace coordinates start at the work area of the display.
    normal.rcNormalPosition = rect;
    OffsetRect(&normal.rcNormalPosition,
               monitor.rcMonitor.left - monitor.rcWork.left,
               monitor.rcMonitor.top - monitor.rcWork.top);
    SetWindowPlacement(window_, &normal);
  }
  // Without a maximize box, dragging to an edge neither snaps nor maximizes.
  SetWindowLongPtr(window_, GWL_STYLE,
                   GetWindowLongPtr(window_, GWL_STYLE) & ~WS_MAXIMIZEBOX);
  SetWindowPos(window_, HWND_TOPMOST, rect.left, rect.top,
               rect.right - rect.left, rect.bottom - rect.top,
               SWP_FRAMECHANGED | SWP_NOOWNERZORDER);
  switching_ = false;
}

void WindowPip::Exit() {
  if (!active_) return;
  active_ = false;
  switching_ = true;
  const bool maximized = placement_.showCmd == SW_SHOWMAXIMIZED;
  MONITORINFO original{};
  original.cbSize = sizeof(original);
  // False once the display has been unplugged.
  const bool connected = GetMonitorInfo(monitor_, &original) != FALSE;
  if (maximized && connected) {
    // A window maximizes on the display that holds its normal position.
    const HMONITOR holder = MonitorFromRect(&placement_.rcNormalPosition,
                                            MONITOR_DEFAULTTONEAREST);
    if (holder != monitor_) {
      const RECT from = MonitorOf(holder).rcMonitor;
      OffsetRect(&placement_.rcNormalPosition,
                 original.rcMonitor.left - from.left,
                 original.rcMonitor.top - from.top);
    }
  }
  SetWindowLongPtr(window_, GWL_STYLE,
                   GetWindowLongPtr(window_, GWL_STYLE) |
                       (style_ & WS_MAXIMIZEBOX));
  SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER);
  // Moves the window back into view when its display is gone.
  SetWindowPlacement(window_, &placement_);
  if (!maximized && connected &&
      MonitorFromRect(&rect_, MONITOR_DEFAULTTONULL) == monitor_) {
    // A snapped window is not at its normal position.
    SetWindowPos(window_, nullptr, rect_.left, rect_.top,
                 rect_.right - rect_.left, rect_.bottom - rect_.top,
                 SWP_NOZORDER | SWP_NOOWNERZORDER);
  }
  BOOL disabled = FALSE;
  DwmSetWindowAttribute(window_, DWMWA_TRANSITIONS_FORCEDISABLED, &disabled,
                        sizeof(disabled));
  switching_ = false;
}

void WindowPip::SetAspect(double aspect) {
  aspect = std::clamp(aspect, kMinAspect, kMaxAspect);
  if (!active_ || std::abs(aspect - aspect_) < 0.005) return;
  const UINT dpi = GetDpiForWindow(window_);
  const RECT insets = Insets(dpi);
  // A minimized window has no real position; change where it will come back.
  const bool minimized = IsIconic(window_) != FALSE;
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  GetWindowPlacement(window_, &placement);
  RECT rect = placement.rcNormalPosition;
  if (!minimized) GetWindowRect(window_, &rect);
  const double width = Width(rect) - insets.left - insets.right;
  const double height = Height(rect) - insets.bottom;
  aspect_ = aspect;
  const MONITORINFO monitor =
      MonitorOf(MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST));
  const SIZE client =
      FitClient(std::sqrt(width * height * aspect), monitor, dpi);
  const LONG w = client.cx + insets.left + insets.right;
  const LONG h = client.cy + insets.bottom;
  const RECT& work = monitor.rcWork;
  if (rect.left + rect.right > work.left + work.right) rect.left = rect.right - w;
  if (rect.top + rect.bottom > work.top + work.bottom) rect.top = rect.bottom - h;
  if (minimized) {
    placement.rcNormalPosition = {rect.left, rect.top, rect.left + w,
                                  rect.top + h};
    placement.showCmd = SW_SHOWMINNOACTIVE;
    SetWindowPlacement(window_, &placement);
    return;
  }
  SetWindowPos(window_, nullptr, rect.left, rect.top, w, h,
               SWP_NOZORDER | SWP_NOACTIVATE);
}

void WindowPip::PostDrag() const {
  if (active_) PostMessage(window_, kDragMessage, 0, 0);
}

bool WindowPip::InTopStrip(POINT screen) const {
  if (!active_) return false;
  ScreenToClient(window_, &screen);
  return screen.y >= 0 && screen.y < Insets(GetDpiForWindow(window_)).bottom;
}

LRESULT WindowPip::HitTestTop(POINT screen) const {
  if (!InTopStrip(screen)) return HTCLIENT;
  RECT client{};
  GetClientRect(window_, &client);
  ScreenToClient(window_, &screen);
  const LONG corner = 2 * Insets(GetDpiForWindow(window_)).bottom;
  if (screen.x < corner) return HTTOPLEFT;
  if (screen.x >= client.right - corner) return HTTOPRIGHT;
  return HTTOP;
}

void WindowPip::Resize(WPARAM edge, RECT* rect) const {
  const UINT dpi = GetDpiForWindow(window_);
  const RECT insets = Insets(dpi);
  const bool vertical = edge == WMSZ_TOP || edge == WMSZ_BOTTOM;
  const double width =
      vertical ? (Height(*rect) - insets.bottom) * aspect_
               : Width(*rect) - insets.left - insets.right;
  const SIZE client = FitClient(
      width, MonitorOf(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST)),
      dpi);
  const LONG w = client.cx + insets.left + insets.right;
  const LONG h = client.cy + insets.bottom;
  if (edge == WMSZ_LEFT || edge == WMSZ_TOPLEFT || edge == WMSZ_BOTTOMLEFT) {
    rect->left = rect->right - w;
  } else {
    rect->right = rect->left + w;
  }
  if (edge == WMSZ_TOP || edge == WMSZ_TOPLEFT || edge == WMSZ_TOPRIGHT) {
    rect->top = rect->bottom - h;
  } else {
    rect->bottom = rect->top + h;
  }
}

std::optional<LRESULT> WindowPip::Handle(UINT message, WPARAM wp, LPARAM lp,
                                         HWND child) {
  if (message == WM_DPICHANGED && switching_) return 0;
  if (!active_) return std::nullopt;
  switch (message) {
    case kDragMessage: {
      // The button may have been released before the message arrived.
      const int button =
          GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
      if (GetAsyncKeyState(button) & 0x8000) {
        POINT point{};
        GetCursorPos(&point);
        ReleaseCapture();
        SendMessage(window_, WM_NCLBUTTONDOWN, HTCAPTION,
                    MAKELPARAM(point.x, point.y));
        // The move loop swallowed the release that Flutter is waiting for.
        GetCursorPos(&point);
        ScreenToClient(child, &point);
        PostMessage(child, WM_LBUTTONUP, 0, MAKELPARAM(point.x, point.y));
      }
      return 0;
    }
    case WM_SIZING:
      Resize(wp, reinterpret_cast<RECT*>(lp));
      return TRUE;
    case WM_DPICHANGED: {
      const UINT dpi = HIWORD(wp);
      const RECT& suggested = *reinterpret_cast<RECT*>(lp);
      const RECT insets = Insets(dpi);
      const SIZE client = FitClient(
          Width(suggested) - insets.left - insets.right,
          MonitorOf(MonitorFromRect(&suggested, MONITOR_DEFAULTTONEAREST)),
          dpi);
      SetWindowPos(window_, nullptr, suggested.left, suggested.top,
                   client.cx + insets.left + insets.right,
                   client.cy + insets.bottom, SWP_NOZORDER | SWP_NOACTIVATE);
      return 0;
    }
    case WM_NCLBUTTONDBLCLK:
      // Would maximize the window or stretch it to the full height.
      return 0;
    case WM_SYSCOMMAND:
      if ((wp & 0xFFF0) == SC_MAXIMIZE) return 0;
      break;
  }
  return std::nullopt;
}
