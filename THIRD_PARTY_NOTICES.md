# 第三方组件声明（Third-Party Notices）

Tsumugi 按 [GPL-3.0-or-later](LICENSE) 发布。本文件列出随安装包分发的**原生组件**（不在 Dart 包中）的版本、许可证与源码地址。

- **Dart 包与 Flutter 引擎**的许可证由 Flutter 自动收集，与下列原生组件一起在应用的「设置 → 关于 → 第三方许可证」中显示。
- Flutter 只收集 Dart 包的 `LICENSE`，不收集 `NOTICE`。带 `NOTICE` 的 Dart 包见文末「附带 NOTICE 的 Dart 包」，全文同样随应用显示。
- 原生组件的许可证全文在 [`assets/licenses/`](assets/licenses/)，注册代码在
  [`lib/features/settings/about/native_licenses.dart`](lib/features/settings/about/native_licenses.dart)。
- **对应源码**（GPL-3.0 §6）：本项目源码即本仓库；原生组件的源码与构建脚本按
  [`tool/release/native_sources.tsv`](tool/release/native_sources.tsv) 下载、校验 sha256 后，以
  `tsumugi-<版本>-native-sources.tar` 随每个 [Release](https://github.com/Shiroha23/Tsumugi/releases) 上传。
- 核对方法与结论见 [`docs/architecture.md`](docs/architecture.md) §6.4.1（M4-B，2026-11）与 §6.4.6 第 2 项（三平台自建 libmpv，2026-11 / 12）。
  “二进制”指从插件固定的预编译库中读出的版本串 / 配置串。

升级 `media_kit_libs_*_video` 等带原生库的依赖、或更换自建 libmpv（`windows/`、`android/`、`ios/libmpv.lock`）时，须同步更新本文件、`assets/licenses/`、
`native_licenses.dart` 与 `native_sources.tsv`。

## libmpv 的来源

| 平台 | 插件 | 预编译库 | 构建脚本（确切提交） |
|---|---|---|---|
| Windows | `media_kit_libs_windows_video` 1.0.11（只用其插件代码与 ANGLE 包；`libmpv-2.dll` 由 `windows/CMakeLists.txt` 替换） | **本项目自建** `libmpv-win-0.42.0-ff8.1.3-r1.zip`（[Shiroha23/Tsumugi-libmpv](https://github.com/Shiroha23/Tsumugi-libmpv) 的不可变 Release，地址与 sha256 固定在 [`windows/libmpv.lock`](windows/libmpv.lock)） | Tsumugi-libmpv 的 `windows/build.sh` + `windows/sources.tsv`，由其 GitHub Actions 构建并附来源证明 |
| Android | `media_kit_libs_android_video` 1.3.8（只用其 Java 代码；插件工程由 `android/settings.gradle.kts` 改用 `android/media_kit_libs_android_video/build.gradle.kts`，原包下载旧原生库的 build.gradle 不再执行） | **本项目自建** `libmpv-android-0.42.0-ff8.1.3-r1.zip`（`lib/<ABI>/libmpv.so` 与 `libmediakitandroidhelper.so`；Tsumugi-libmpv 的不可变 Release，地址与 sha256 固定在 [`android/libmpv.lock`](android/libmpv.lock)） | Tsumugi-libmpv 的 `android/build.sh` + `android/sources.tsv`，由其 GitHub Actions 构建并附来源证明 |
| iOS | `media_kit_libs_ios_video` 1.1.4 的插件代码（本仓库的替代包 `ios/media_kit_libs_ios_video/`，由 `pubspec.yaml` 以 path 依赖使用；其 podspec 不再运行原包下载旧原生库的 Makefile） | **本项目自建** `libmpv-ios-0.42.0-ff8.1.3-r1.zip`（`Mpv.xcframework`：设备 arm64、模拟器 arm64 / x86_64；Tsumugi-libmpv 的不可变 Release，地址与 sha256 固定在 [`ios/libmpv.lock`](ios/libmpv.lock)） | Tsumugi-libmpv 的 `ios/build.sh` + `ios/sources.tsv`，由其 GitHub Actions 构建并附来源证明 |

三个平台都用 LGPL 构建：mpv `-Dgpl=false`，FFmpeg 带 `--enable-version3`、不带 `--enable-gpl` / `--enable-nonfree`（二进制中 `libavcodec license: LGPL version 3 or later`；
自建构建的脚本对此有门禁检查）。libplacebo 为 mpv 0.37 起必需的依赖。

## mpv / FFmpeg 与共同依赖

| 组件 | 许可证 | Windows | Android | iOS | 源码 |
|---|---|---|---|---|---|
| mpv (libmpv) | LGPL-2.1-or-later | 0.42.0 | 0.42.0 | 0.42.0 | https://github.com/mpv-player/mpv |
| FFmpeg | LGPL-3.0-or-later | 8.1.3 | 8.1.3 | 8.1.3 | https://ffmpeg.org/ |
| libass | ISC | 0.17.5 | 0.17.5 | 0.17.5 | https://github.com/libass/libass |
| FreeType | FTL OR GPL-2.0-or-later（按 FTL） | 2.15.0 | 2.15.0 | 2.15.0 | https://freetype.org/ |
| HarfBuzz | MIT | 15.2.0 | 15.2.0 | 15.2.0 | https://github.com/harfbuzz/harfbuzz |
| GNU FriBidi | LGPL-2.1-or-later | 1.0.18 | 1.0.18 | 1.0.18 | https://github.com/fribidi/fribidi |
| dav1d | BSD-2-Clause | 1.5.5 | 1.5.5 | 1.5.5 | https://code.videolan.org/videolan/dav1d |
| media-kit-android-helper | MIT | — | `42054e5d479f` | — | https://github.com/media-kit/media-kit-android-helper |

版本取自 Tsumugi-libmpv 的 `windows/sources.tsv` / `android/sources.tsv` / `ios/sources.tsv`（发布包 + sha256）。

## 静态链接进自建 libmpv 的其他依赖

全部依赖与上表的组件一样，按 Tsumugi-libmpv 的 `windows/sources.tsv` / `android/sources.tsv` / `ios/sources.tsv` 中的发布包（sha256 固定）构建，
静态链接进 `libmpv-2.dll` / `libmpv.so` / `Mpv.framework`：`libmpv-2.dll` 只依赖 Windows 系统 DLL，`libmpv.so` 与 `libmediakitandroidhelper.so` 只依赖 Android 系统库，
`Mpv.framework` 只依赖 iOS 系统库与系统框架（Android / iOS 的 zlib 与 iOS 的 libc++ 用系统库）。**对应源码**是同一 Release 中的
`libmpv-win-<版本>-sources.tar` / `libmpv-android-<版本>-sources.tar` / `libmpv-ios-<版本>-sources.tar`
（全部源码发布包 + 构建脚本 + `BUILD_INFO.txt`），也收进每次发版的 `tsumugi-<版本>-native-sources.tar`。

（2026-11 之前的 Windows 版本用 media-kit 2023-09 的预编译库，多数依赖的确切源码提交没有记录，见 `docs/architecture.md` §6.4.1；
2026-12 之前的 Android 版本用 media-kit 的 `libmpv-android-video-build` v1.1.7，mpv git `78d43740f52d` + FFmpeg 6.0；
iOS 用 media-kit 的 `libmpv-darwin-build` v0.6.0，mpv 0.36.0 + FFmpeg 6.0，另带 Mbed TLS、libxml2、uchardet、libpng。）

| 组件 | 许可证 | Windows | Android | iOS | 源码 |
|---|---|---|---|---|---|
| libplacebo | LGPL-2.1-or-later | 7.387.0 | 7.387.0 | 7.387.0 | https://code.videolan.org/videolan/libplacebo |
| glad (OpenGL loader in libplacebo) | (WTFPL OR CC0-1.0) AND Apache-2.0（生成的代码；生成器为 MIT，不随包） | git `73db193f853e` | git `73db193f853e` | git `73db193f853e` | https://github.com/Dav1dde/glad |
| fast_float | MIT OR Apache-2.0 OR BSL-1.0（按 MIT） | git `97b54ca9e75f` | git `97b54ca9e75f` | git `97b54ca9e75f` | https://github.com/fastfloat/fast_float |
| zlib (libmpv-2.dll) | Zlib | 1.4 | —（系统库） | —（系统库） | https://zlib.net/ |
| mingw-w64 runtime（含 winpthreads，UCRT） | ZPL-2.1 AND MIT AND BSD-3-Clause | llvm-mingw 20261104 | — | — | https://www.mingw-w64.org/ |
| LLVM runtime (libc++ / libunwind / compiler-rt) | Apache-2.0 WITH LLVM-exception | LLVM 23.1.5（llvm-mingw 20261104） | Android NDK r28c（28.2.13676358） | Xcode 26.6（只有 compiler-rt 内建函数；libc++ 为系统库） | https://github.com/llvm/llvm-project |

最后两项是交叉编译工具链（llvm-mingw / Android NDK，版本与 sha256 见 Tsumugi-libmpv 的 `windows/toolchain.tsv` / `android/toolchain.tsv`；
iOS 为 GitHub Actions macOS runner 上固定版本的 Xcode，版本见 `BUILD_INFO.txt`）自带的运行库。
libplacebo 构建时用到的 Jinja / MarkupSafe（BSD-3-Clause，构建时运行的代码生成器）与 Vulkan-Headers（Apache-2.0 OR MIT，
只用于编译不启用的 Vulkan 桩代码）不随包分发，源码同样在源码包中。本项目的补丁见源码包 `build-scripts/patches/`：FFmpeg 的 http 协议不读取环境变量
`http_proxy`（三个平台）；Windows 的 mpv 构建修正；Android 的 mpv 导出 `mpv_lavc_set_java_vm`（media_kit 需要）；
iOS 的 FFmpeg 让 VideoToolbox 硬解高于 8 位的视频时输出 BGRA（OpenGL ES 互操作没有 16 位纹理）。

## Windows：ANGLE 包与其他原生库

| 文件 | 组件 | 许可证 | 版本 | 源码 |
|---|---|---|---|---|
| `libEGL.dll`、`libGLESv2.dll` | ANGLE | BSD-3-Clause | 2.1.18844，`2693b03eba82a424a19febaacaab4115a45b7682`（版本资源） | https://chromium.googlesource.com/angle/angle |
| `vk_swiftshader.dll` | SwiftShader | Apache-2.0 | 5.0.0（ANGLE 上述提交的依赖） | https://swiftshader.googlesource.com/SwiftShader |
| `vulkan-1.dll` | Vulkan Loader | Apache-2.0 | ANGLE 上述提交的依赖 | https://github.com/KhronosGroup/Vulkan-Loader |
| `zlib.dll` | zlib (ANGLE zlib.dll) | Zlib | 1.2.12（二进制） | https://zlib.net/ |
| `WebView2Loader.dll` | Microsoft Edge WebView2 SDK (WebView2Loader.dll) | 微软 BSD-3 风格条款（`assets/licenses/webview2.txt`） | 1.0.3650.58 | **微软闭源组件**，按 SDK 条款以动态库随包再分发，无源码；https://www.nuget.org/packages/Microsoft.Web.WebView2 |
| `flutter_inappwebview_windows_plugin.dll`（头文件库） | Windows Implementation Libraries (WIL)、C++/WinRT、nlohmann/json | MIT | 随插件构建 | https://github.com/microsoft/wil 、https://github.com/microsoft/cppwinrt 、https://github.com/nlohmann/json |

ANGLE 包来自 [alexmercerind/flutter-windows-ANGLE-OpenGL-ES](https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES) `v1.0.1`（作者自行编译）。
该包中的 **`d3dcompiler_47.dll`（微软可再分发组件）不随本项目分发**（`windows/CMakeLists.txt` 排除），ANGLE 使用 Windows 自带的同名 DLL。

## iOS：原生控件包的依赖

`cupertino_native_better` 2.26.1（MIT，许可证由 Flutter 自动收集；本仓库使用 `third_party/cupertino_native_better` 中的修改版，改动见 [TSUMUGI_PATCHES.md](third_party/cupertino_native_better/TSUMUGI_PATCHES.md)）经 Swift Package Manager 引入下面两个库。
版本取自 2026-12-25 CI 构建解析出的 `Package.resolved`；仓库没有锁定，升级该包或版本变化时同步更新。
同时解析到的 swift-log 与 swift-collections 只供 CocoaLumberjack 的可选模块使用，应用没有引用那个模块。

| 组件 | 许可证 | 版本 | 源码 |
|---|---|---|---|
| SVGKit | MIT | 3.0.2 | https://github.com/SVGKit/SVGKit |
| CocoaLumberjack | BSD-3-Clause | 3.9.1 | https://github.com/CocoaLumberjack/CocoaLumberjack |

## 三平台：本项目直接使用的原生库

| 组件 | 许可证 | 版本 | 源码 |
|---|---|---|---|
| QuickJS-ng | MIT | 0.17.0（`qjs` 0.2.3 内置源码） | https://github.com/quickjs-ng/quickjs |
| SQLite | 公有领域（blessing） | 随 `sqlite3` 包（Windows 为 3.54.1） | https://sqlite.org/ |

## 附带 NOTICE 的 Dart 包

| 组件 | 许可证 | 版本 | 源码 |
|---|---|---|---|
| material_3_expressive | MIT AND BSD-3-Clause AND Apache-2.0（移植自 Android Open Source Project 与 Flutter 的部分） | 1.2.5 | https://pub.dev/packages/material_3_expressive |

其 `NOTICE` 全文（含 Apache-2.0 正文）在 [`assets/licenses/material_3_expressive.txt`](assets/licenses/material_3_expressive.txt)，升级该包时同步更新。
