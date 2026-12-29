#ifndef RUNNER_WINDOW_PIP_H_
#define RUNNER_WINDOW_PIP_H_

#include <windows.h>

#include <optional>

// Turns the application window into an always-on-top picture-in-picture window
// and back (docs/design/windows.md §5.9). Sizes refer to the client area, which
// holds the picture; the invisible resize borders are added around it.
class WindowPip {
 public:
  explicit WindowPip(HWND window) : window_(window) {}

  bool active() const { return active_; }
  void Enter(double aspect);
  void Exit();
  // Keeps the area and the corner nearest to the edge of the display.
  void SetAspect(double aspect);
  // Starts moving the window with the mouse button that is currently down. The
  // move loop is modal, so it runs from the message queue, not from the caller.
  void PostDrag() const;
  // Whether a point is in the top resize strip, which lies inside the client
  // area because the window has no visible caption.
  bool InTopStrip(POINT screen) const;
  // HTTOP or a top corner in that strip, HTCLIENT elsewhere.
  LRESULT HitTestTop(POINT screen) const;
  std::optional<LRESULT> Handle(UINT message, WPARAM wp, LPARAM lp,
                                HWND child);

 private:
  RECT Insets(UINT dpi) const;
  SIZE FitClient(double width, const MONITORINFO& monitor, UINT dpi) const;
  void Resize(WPARAM edge, RECT* rect) const;

  HWND window_;
  bool active_ = false;
  // Set while the window jumps between its two sizes, whose rectangles already
  // are in the pixels of the target display.
  bool switching_ = false;
  double aspect_ = 16.0 / 9.0;
  LONG_PTR style_ = 0;
  WINDOWPLACEMENT placement_{};
  RECT rect_{};
  HMONITOR monitor_ = nullptr;
};

#endif  // RUNNER_WINDOW_PIP_H_
