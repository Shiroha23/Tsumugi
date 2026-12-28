import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../l10n/l10n.dart';

/// 随安装包分发、但 Flutter 不会自动收集许可证的组件：不在 Dart 包里的原生组件
/// （architecture §6.4.1），以及 Dart 包附带的 `NOTICE`（Flutter 只收集 `LICENSE`）。
///
/// Dart 包与 Flutter 引擎的许可证由 Flutter 自动收集进 [LicenseRegistry]；这里补上
/// libmpv / FFmpeg 及其依赖、ANGLE、WebView2 SDK、QuickJS-ng 等原生库。许可证全文在
/// `assets/licenses/`。版本与来源的核对依据见仓库根目录的 `THIRD_PARTY_NOTICES.md`，
/// 更换自建 libmpv（各平台的 `libmpv.lock`）或升级 `media_kit_libs_*_video` 时须同步更新本文件、
/// 该文档与 `tool/release/native_sources.tsv`。
@immutable
class NativeComponent {
  const NativeComponent({
    required this.name,
    required this.license,
    required this.versions,
    required this.source,
    required this.licenseFiles,
    this.bundledSources = const {},
    this.versionText,
    this.note,
  });

  /// 在许可证页中显示的名称（也是 [LicenseEntry.packages]）。
  final String name;

  /// SPDX 许可证表达式。
  final String license;

  /// 各平台随包的版本；没有出现的平台不分发该组件。
  final Map<TargetPlatform, String> versions;

  /// 版本在界面上的写法；缺省原样显示。
  final String Function(AppLocalizations l10n, String version)? versionText;

  /// 上游源码地址。
  final String source;

  /// 确切版本的源码已收进 Release 源码包（`tool/release/native_sources.tsv`）的平台。
  /// 其他平台只给上游地址。
  final Set<TargetPlatform> bundledSources;

  /// `assets/licenses/` 下的文件名，按顺序拼接为许可证正文。
  final List<String> licenseFiles;

  /// 附加说明（如许可证的选择、署名要求）。
  final String Function(AppLocalizations l10n)? note;

  bool shippedOn(TargetPlatform platform) => versions.containsKey(platform);
}

const _w = TargetPlatform.windows;
const _a = TargetPlatform.android;
const _i = TargetPlatform.iOS;

const _all = {_w: '', _a: '', _i: ''};
const _wai = {_w, _a, _i};

/// 「名称 (说明)」按当前语言写括号。
String _versionWithNote(AppLocalizations l10n, String version) {
  final open = version.indexOf(' (');
  return l10n.textWithNote(
    version.substring(0, open),
    version.substring(open + 2, version.length - 1),
  );
}

final nativeComponents = <NativeComponent>[
  // ---- 本项目 ----
  NativeComponent(
    name: 'Tsumugi',
    license: 'GPL-3.0-or-later',
    versions: _all,
    source: 'https://github.com/Shiroha23/Tsumugi',
    licenseFiles: ['gpl-3.0.txt'],
  ),
  // ---- mpv / FFmpeg ----
  NativeComponent(
    name: 'mpv (libmpv)',
    license: 'LGPL-2.1-or-later',
    versions: {_w: '0.42.0', _a: '0.42.0', _i: '0.42.0'},
    source: 'https://github.com/mpv-player/mpv',
    licenseFiles: ['mpv.txt', 'lgpl-2.1.txt'],
    bundledSources: _wai,
    note: (l10n) => l10n.licenseNoteMpv,
  ),
  NativeComponent(
    name: 'FFmpeg',
    license: 'LGPL-3.0-or-later',
    versions: {_w: '8.1.3', _a: '8.1.3', _i: '8.1.3'},
    source: 'https://ffmpeg.org/',
    licenseFiles: ['ffmpeg.txt', 'lgpl-3.0.txt'],
    bundledSources: _wai,
    note: (l10n) => l10n.licenseNoteFfmpeg,
  ),
  // ---- libmpv 的依赖（三平台） ----
  NativeComponent(
    name: 'libass',
    license: 'ISC',
    versions: {_w: '0.17.5', _a: '0.17.5', _i: '0.17.5'},
    source: 'https://github.com/libass/libass',
    licenseFiles: ['libass.txt'],
    bundledSources: _wai,
  ),
  NativeComponent(
    name: 'FreeType',
    license: 'FTL OR GPL-2.0-or-later',
    versions: {_w: '2.15.0', _a: '2.15.0', _i: '2.15.0'},
    source: 'https://freetype.org/',
    licenseFiles: ['freetype.txt'],
    bundledSources: _wai,
    note: (l10n) => l10n.licenseNoteFreetype,
  ),
  NativeComponent(
    name: 'HarfBuzz',
    license: 'MIT',
    versions: {_w: '15.2.0', _a: '15.2.0', _i: '15.2.0'},
    source: 'https://github.com/harfbuzz/harfbuzz',
    licenseFiles: ['harfbuzz.txt'],
    bundledSources: _wai,
  ),
  NativeComponent(
    name: 'GNU FriBidi',
    license: 'LGPL-2.1-or-later',
    versions: {_w: '1.0.18', _a: '1.0.18', _i: '1.0.18'},
    source: 'https://github.com/fribidi/fribidi',
    licenseFiles: ['lgpl-2.1.txt'],
    bundledSources: _wai,
  ),
  NativeComponent(
    name: 'dav1d',
    license: 'BSD-2-Clause',
    versions: {_w: '1.5.5', _a: '1.5.5', _i: '1.5.5'},
    source: 'https://code.videolan.org/videolan/dav1d',
    licenseFiles: ['dav1d.txt'],
    bundledSources: _wai,
  ),
  NativeComponent(
    name: 'media-kit-android-helper',
    license: 'MIT',
    versions: {_a: 'git 42054e5d479f'},
    source: 'https://github.com/media-kit/media-kit-android-helper',
    licenseFiles: ['media-kit-android-helper.txt'],
    bundledSources: {_a},
  ),
  // ---- 静态链接进自建 libmpv 的其他依赖（Tsumugi-libmpv 的 windows/、android/、ios/sources.tsv） ----
  NativeComponent(
    name: 'libplacebo',
    license: 'LGPL-2.1-or-later',
    versions: {_w: '7.387.0', _a: '7.387.0', _i: '7.387.0'},
    source: 'https://code.videolan.org/videolan/libplacebo',
    licenseFiles: ['lgpl-2.1.txt'],
    bundledSources: _wai,
  ),
  NativeComponent(
    name: 'glad (OpenGL loader in libplacebo)',
    license: '(WTFPL OR CC0-1.0) AND Apache-2.0',
    versions: {
      _w: 'git 73db193f853e',
      _a: 'git 73db193f853e',
      _i: 'git 73db193f853e',
    },
    source: 'https://github.com/Dav1dde/glad',
    licenseFiles: ['glad.txt', 'apache-2.0.txt'],
    bundledSources: _wai,
    note: (l10n) => l10n.licenseNoteGlad,
  ),
  NativeComponent(
    name: 'fast_float',
    license: 'MIT OR Apache-2.0 OR BSL-1.0',
    versions: {
      _w: 'git 97b54ca9e75f',
      _a: 'git 97b54ca9e75f',
      _i: 'git 97b54ca9e75f',
    },
    source: 'https://github.com/fastfloat/fast_float',
    licenseFiles: ['fast_float.txt'],
    bundledSources: _wai,
    note: (l10n) => l10n.licenseNoteMit,
  ),
  NativeComponent(
    name: 'zlib (libmpv-2.dll)',
    license: 'Zlib',
    versions: {_w: '1.4'},
    source: 'https://zlib.net/',
    licenseFiles: ['zlib.txt'],
    bundledSources: {_w},
  ),
  NativeComponent(
    name: 'mingw-w64 runtime',
    license: 'ZPL-2.1 AND MIT AND BSD-3-Clause',
    versions: {_w: 'llvm-mingw 20261104'},
    source: 'https://www.mingw-w64.org/',
    licenseFiles: ['mingw-w64.txt', 'winpthreads.txt'],
    note: (l10n) => l10n.licenseNoteMingw,
  ),
  NativeComponent(
    name: 'LLVM runtime (libc++ / libunwind / compiler-rt)',
    license: 'Apache-2.0 WITH LLVM-exception',
    versions: {
      _w: 'LLVM 23.1.5 (llvm-mingw 20261104)',
      _a: 'Android NDK r28c (28.2.13676358)',
      _i: 'Xcode 26.6 (compiler-rt)',
    },
    source: 'https://github.com/llvm/llvm-project',
    licenseFiles: ['llvm-runtime.txt'],
    versionText: _versionWithNote,
    note: (l10n) => l10n.licenseNoteLlvm,
  ),
  // ---- Windows：ANGLE 包（libEGL / libGLESv2 / vk_swiftshader / vulkan-1 / zlib） ----
  NativeComponent(
    name: 'ANGLE',
    license: 'BSD-3-Clause',
    versions: {_w: '2.1.18844 (2693b03eba82)'},
    source: 'https://chromium.googlesource.com/angle/angle',
    licenseFiles: ['angle.txt'],
  ),
  NativeComponent(
    name: 'SwiftShader',
    license: 'Apache-2.0',
    versions: {_w: '5.0.0'},
    source: 'https://swiftshader.googlesource.com/SwiftShader',
    licenseFiles: ['swiftshader.txt'],
  ),
  NativeComponent(
    name: 'Vulkan Loader',
    license: 'Apache-2.0',
    versions: {_w: 'ANGLE 2693b03eba82'},
    source: 'https://github.com/KhronosGroup/Vulkan-Loader',
    licenseFiles: ['vulkan-loader.txt'],
    versionText: (l10n, version) => l10n.licenseDependencyOf(version),
  ),
  NativeComponent(
    name: 'zlib (ANGLE zlib.dll)',
    license: 'Zlib',
    versions: {_w: '1.2.12'},
    source: 'https://zlib.net/',
    licenseFiles: ['zlib.txt'],
  ),
  // ---- Windows：flutter_inappwebview_windows 的原生依赖 ----
  NativeComponent(
    name: 'Microsoft Edge WebView2 SDK (WebView2Loader.dll)',
    license: 'LicenseRef-WebView2-SDK',
    versions: {_w: '1.0.3650.58'},
    source: 'https://www.nuget.org/packages/Microsoft.Web.WebView2',
    licenseFiles: ['webview2.txt'],
    note: (l10n) => l10n.licenseNoteWebview2,
  ),
  NativeComponent(
    name: 'Windows Implementation Libraries (WIL)',
    license: 'MIT',
    versions: {_w: ''},
    source: 'https://github.com/microsoft/wil',
    licenseFiles: ['wil.txt'],
  ),
  NativeComponent(
    name: 'C++/WinRT',
    license: 'MIT',
    versions: {_w: ''},
    source: 'https://github.com/microsoft/cppwinrt',
    licenseFiles: ['cppwinrt.txt'],
  ),
  NativeComponent(
    name: 'nlohmann/json',
    license: 'MIT',
    versions: {_w: ''},
    source: 'https://github.com/nlohmann/json',
    licenseFiles: ['nlohmann-json.txt'],
  ),
  // ---- iOS：cupertino_native_better 经 Swift Package Manager 引入 ----
  NativeComponent(
    name: 'SVGKit',
    license: 'MIT',
    versions: {_i: '3.0.2'},
    source: 'https://github.com/SVGKit/SVGKit',
    licenseFiles: ['svgkit.txt'],
  ),
  NativeComponent(
    name: 'CocoaLumberjack',
    license: 'BSD-3-Clause',
    versions: {_i: '3.9.1'},
    source: 'https://github.com/CocoaLumberjack/CocoaLumberjack',
    licenseFiles: ['cocoalumberjack.txt'],
  ),
  // ---- 本项目直接使用的原生库 ----
  NativeComponent(
    name: 'QuickJS-ng',
    license: 'MIT',
    versions: {_w: '0.17.0', _a: '0.17.0', _i: '0.17.0'},
    source: 'https://github.com/quickjs-ng/quickjs',
    licenseFiles: ['quickjs-ng.txt'],
    note: (l10n) => l10n.licenseNoteQuickjs,
  ),
  NativeComponent(
    name: 'SQLite',
    license: 'blessing',
    versions: _all,
    source: 'https://sqlite.org/',
    licenseFiles: [],
    note: (l10n) => l10n.licenseNoteSqlite,
  ),
  // ---- 附带 NOTICE 的 Dart 包 ----
  NativeComponent(
    name: 'material_3_expressive',
    license: 'MIT AND BSD-3-Clause AND Apache-2.0',
    versions: {_w: '1.2.5', _a: '1.2.5', _i: '1.2.5'},
    source: 'https://pub.dev/packages/material_3_expressive',
    licenseFiles: ['material_3_expressive.txt'],
    note: (l10n) => l10n.licenseNoteMaterialExpressive,
  ),
];

/// 当前平台随包的原生组件。
Iterable<NativeComponent> nativeComponentsFor(TargetPlatform platform) =>
    nativeComponents.where((c) => c.shippedOn(platform));

/// 把 [platform] 上随包的原生组件许可证转为 [LicenseEntry]。
Stream<LicenseEntry> nativeLicenseEntries(
  AssetBundle bundle,
  TargetPlatform platform,
  AppLocalizations l10n,
) async* {
  for (final c in nativeComponentsFor(platform)) {
    final version = c.versions[platform]!;
    final header = [
      if (version.isNotEmpty)
        l10n.licenseVersion(c.versionText?.call(l10n, version) ?? version),
      l10n.licenseName(c.license),
      c.bundledSources.contains(platform)
          ? l10n.licenseSourceBundled(c.source)
          : l10n.licenseSource(c.source),
      ?c.note?.call(l10n),
    ].join('\n');
    final texts = [
      header,
      for (final f in c.licenseFiles)
        await bundle.loadString('assets/licenses/$f', cache: false),
    ];
    yield LicenseEntryWithLineBreaks([c.name], texts.join('\n\n'));
  }
}

/// 在应用启动时调用一次，向 [LicenseRegistry] 注册原生组件的许可证。
///
/// 每次读取许可证时用 [l10n] 给出的当前语言写说明。
void registerNativeLicenses(AppLocalizations Function() l10n) {
  LicenseRegistry.addLicense(
    () => nativeLicenseEntries(rootBundle, defaultTargetPlatform, l10n()),
  );
}
