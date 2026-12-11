import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'app/app.dart';
import 'app/native_windows_window.dart';
import 'app/windows_window.dart';
import 'features/settings/about/native_licenses.dart';
import 'shared/appearance/appearance_preferences.dart';
import 'shared/webview/providers.dart';
import 'sources/registry/providers.dart';
import 'sources/runtime/no_retry.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 视频播放（libmpv，architecture §6.4）。
  MediaKit.ensureInitialized();
  // 原生组件（libmpv / FFmpeg 等）的许可证，「关于 → 第三方许可证」中显示（architecture §6.4.1）。
  registerNativeLicenses();
  // 外观设置在首帧前读取，避免先按默认主题绘制再切换（architecture §4.8）。
  final appearance = await FileAppearancePreferencesStore().load();
  final window = await NativeWindowsWindow.initialize();
  runApp(
    ProviderScope(
      retry: noRetry,
      overrides: [
        initialAppearanceProvider.overrideWithValue(appearance),
        windowsWindowProvider.overrideWithValue(window),
        // 脚本宿主 API `tsumugi.ui` 接入 WebView 验证页与 SnackBar（architecture §5.3）。
        scriptUiProvider.overrideWith(
          (ref) => ref.watch(webViewScriptUiProvider),
        ),
      ],
      child: const TsumugiApp(),
    ),
  );
}
