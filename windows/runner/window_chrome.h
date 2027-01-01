#ifndef RUNNER_WINDOW_CHROME_H_
#define RUNNER_WINDOW_CHROME_H_

#include <windows.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <array>
#include <optional>
#include <vector>

#include "window_pip.h"

class WindowChrome {
 public:
  WindowChrome(HWND window, HWND child, flutter::BinaryMessenger* messenger);
  ~WindowChrome();
  std::optional<LRESULT> Handle(UINT message, WPARAM wp, LPARAM lp);

 private:
  static LRESULT CALLBACK ChildProc(HWND child, UINT message, WPARAM wp,
                                    LPARAM lp, UINT_PTR id, DWORD_PTR data);
  bool PassToFrame(POINT screen) const;
  void ApplyDarkMode() const;
  void SetCaption(double height, std::vector<std::array<double, 4>> rects);
  // HTMINBUTTON, HTMAXBUTTON or HTCLOSE, or 0 outside the window buttons. The
  // Dart side draws them as tall as the title bar.
  int ButtonAt(POINT screen) const;
  void SetButtons(int hover, int pressed);
  void SendButtons();
  void PressButton(int button);
  void ShowSystemMenu(POINT screen);

  HWND window_;
  HWND child_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  double height_ = 0;
  int hover_ = 0;
  int pressed_ = 0;
  std::vector<std::array<double, 4>> rects_;
  bool legacy_ = false;
  BOOL dark_ = FALSE;
  WindowPip pip_;
};

#endif  // RUNNER_WINDOW_CHROME_H_
