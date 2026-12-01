# media_kit_libs_ios_video（Tsumugi 替代包）

`media_kit_libs_ios_video` 1.1.4（MIT，见 `LICENSE`）的替代包，由根目录 `pubspec.yaml` 的 `dependency_overrides` 使用
（docs/architecture.md §6.4.6 第 2 项）。

- `ios/Classes/`：与原包相同的空插件类。
- `ios/media_kit_libs_ios_video.podspec`：`pod install` 时运行 `ios/fetch_libmpv.sh`，按 `ios/libmpv.lock`（应用的 `ios/` 目录下）
  从 Shiroha23/Tsumugi-libmpv 的不可变 Release 下载 zip、校验 sha256，取出 `Mpv.xcframework`。原包下载 media-kit 2023 年构建
  （mpv 0.36 + FFmpeg 6.0）的 Makefile 不再使用。
- `ios/Frameworks/.symlinks/mpv/{ios,ios-simulator}`：media_kit_video 的 podspec 按这两个路径查找 `Mpv.framework`，
  与原包的布局相同。
