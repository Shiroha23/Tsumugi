import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'app/app.dart';
import 'app/binding.dart';
import 'features/settings/about/native_licenses.dart';
import 'shared/appearance/appearance_preferences.dart';
import 'shared/ui/system_symbols.dart';
import 'shared/webview/providers.dart';
import 'sources/registry/providers.dart';
import 'sources/runtime/no_retry.dart';
import 'shared/appearance/app_locale.dart';

Future<void> main() async {
  AppBinding.ensureInitialized();
  // 首帧前取齐，图标不会中途换样子；最多等半秒，之后到了再换上。
  await SystemSymbols.load().timeout(
    const Duration(milliseconds: 500),
    onTimeout: () {},
  );
  // 视频播放（libmpv，architecture §6.4）。
  MediaKit.ensureInitialized();
  // 外观设置在首帧前读取，避免先按默认主题绘制再切换（architecture §4.8）。
  final appearance = await FileAppearancePreferencesStore().load();
  final container = ProviderContainer(
    retry: noRetry,
    overrides: [
      initialAppearanceProvider.overrideWithValue(appearance),
      // 脚本宿主 API `tsumugi.ui` 接入 WebView 验证页与 SnackBar（architecture §5.3）。
      scriptUiProvider.overrideWith(
        (ref) => ref.watch(webViewScriptUiProvider),
      ),
    ],
  );
  // 原生组件（libmpv / FFmpeg 等）的许可证，「关于 → 第三方许可证」中显示（architecture §6.4.1）。
  registerNativeLicenses(() => container.read(l10nProvider));
  runApp(
    UncontrolledProviderScope(container: container, child: const TsumugiApp()),
  );
}
