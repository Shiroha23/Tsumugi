import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/appearance/appearance_preferences.dart';
import '../shared/download/providers.dart';
import '../shared/sync/providers.dart';
import '../shared/webview/providers.dart';
import '../sources/repository/providers.dart';
import 'app_shortcuts.dart';
import 'router.dart';
import 'theme.dart';
import 'windows_chrome.dart';
import 'windows_window.dart';

class TsumugiApp extends ConsumerWidget {
  const TsumugiApp({super.key});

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
    final window = ref.watch(windowsWindowProvider);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    ThemeData theme(Brightness brightness, {bool highContrast = false}) =>
        buildTheme(
          brightness,
          accent: appearance.accent,
          highContrast: highContrast,
          disableAnimations: disableAnimations,
        );
    return MaterialApp.router(
      title: 'Tsumugi',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      highContrastTheme: theme(Brightness.light, highContrast: true),
      highContrastDarkTheme: theme(Brightness.dark, highContrast: true),
      themeMode: appearance.themeMode,
      themeAnimationDuration: disableAnimations
          ? Duration.zero
          : kThemeAnimationDuration,
      routerConfig: router,
      scrollBehavior: const AppScrollBehavior(),
      builder: (context, child) => AppShortcuts(
        router: router,
        child: window == null
            ? child!
            : WindowsChrome(window: window, child: child!),
      ),
      scaffoldMessengerKey: ref.watch(rootMessengerKeyProvider),
      debugShowCheckedModeBanner: false,
    );
  }
}
