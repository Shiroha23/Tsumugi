import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/appearance/appearance_preferences.dart';
import '../shared/download/providers.dart';
import '../shared/sync/providers.dart';
import '../shared/webview/providers.dart';
import '../sources/repository/providers.dart';
import 'app_scroll_behavior.dart';
import 'app_shortcuts.dart';
import 'back_navigation.dart';
import 'router.dart';
import 'theme.dart';
import 'windows_chrome.dart';
import 'windows_window.dart';

class TsumugiApp extends ConsumerWidget {
  const TsumugiApp({super.key, this.window});

  final WindowsWindow? window;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 规则仓库：启动时与每 24 h 检查更新（architecture §4.4）。
    ref.watch(repositoryUpdateSchedulerProvider);
    // 启动下载队列：继续上次未完成的下载（architecture §4.5）。
    ref.watch(downloadManagerProvider);
    // 后台下载：Android 前台服务 / iOS 后台宽限时间（architecture §4.5.1，#74）。
    ref.watch(backgroundDownloadsProvider);
    // WebDAV 自动同步（启动、回到前台、本地改动后），architecture §4.6。
    ref.watch(syncSchedulerProvider);
    final appearance = ref.watch(appearanceSettingsProvider);
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Tsumugi',
      localizationsDelegates: const [_MaterialLabels.delegate],
      theme: buildTheme(Brightness.light, accent: appearance.accent),
      darkTheme: buildTheme(Brightness.dark, accent: appearance.accent),
      highContrastTheme: buildTheme(
        Brightness.light,
        accent: appearance.accent,
        highContrast: true,
      ),
      highContrastDarkTheme: buildTheme(
        Brightness.dark,
        accent: appearance.accent,
        highContrast: true,
      ),
      themeMode: appearance.themeMode,
      themeAnimationDuration:
          MediaQuery.maybeDisableAnimationsOf(context) ?? false
          ? Duration.zero
          : kThemeAnimationDuration,
      scrollBehavior: const AppScrollBehavior(),
      routerConfig: router,
      builder: (context, child) {
        Widget body = BackNavigation(router: router, child: child!);
        if (Theme.of(context).platform == TargetPlatform.windows &&
            window != null) {
          body = WindowsChrome(window: window!, child: body);
        }
        return AppShortcuts(router: router, child: body);
      },
      scaffoldMessengerKey: ref.watch(rootMessengerKeyProvider),
      debugShowCheckedModeBanner: false,
    );
  }
}

class _MaterialLabels extends DefaultMaterialLocalizations {
  const _MaterialLabels();

  static const delegate = _MaterialLabelsDelegate();

  @override
  String get backButtonTooltip => '返回';

  @override
  String get closeButtonTooltip => '关闭';

  @override
  String get modalBarrierDismissLabel => '关闭弹层';

  @override
  String get popupMenuLabel => '操作菜单';
}

class _MaterialLabelsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _MaterialLabelsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(const _MaterialLabels());

  @override
  bool shouldReload(_MaterialLabelsDelegate old) => false;
}
