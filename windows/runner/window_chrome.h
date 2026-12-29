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

  HWND window_;
  HWND child_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  double height_ = 0;
  std::vector<std::array<double, 4>> rects_;
  bool legacy_ = false;
  BOOL dark_ = FALSE;
  WindowPip pip_;
};

#endif  // RUNNER_WINDOW_CHROME_H_
