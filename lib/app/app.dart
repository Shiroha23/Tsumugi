import 'dart:io' show Platform;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../shared/appearance/app_locale.dart';
import '../shared/ui/bold_text.dart';
import '../shared/appearance/appearance_preferences.dart';
import '../shared/appearance/system_accent.dart';
import '../shared/download/providers.dart';
import '../shared/sync/providers.dart';
import '../shared/ui/platform_style.dart';
import '../shared/webview/providers.dart';
import '../sources/repository/providers.dart';
import 'access_keys.dart';
import 'app_scroll_behavior.dart';
import 'app_shortcuts.dart';
import 'back_navigation.dart';
import 'reduce_motion.dart';
import 'router.dart';
import 'system_appearance.dart';
import 'theme.dart';
import 'window_chrome.dart';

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
    final style = AppPlatformStyle.of(context);
    final appearance = ref.watch(appearanceSettingsProvider);
    final router = ref.watch(routerProvider);
    final locale = ref.watch(appLocaleProvider);
    Widget frame(BuildContext context, Widget? child) {
      final shortcuts = AppShortcuts(
        router: router,
        child: BackNavigation(router: router, child: child!),
      );
      return WindowChrome.supported && style == AppPlatformStyle.fluent
          ? WindowFrame(router: router, child: shortcuts)
          : shortcuts;
    }

    if (style == AppPlatformStyle.fluent) {
      final accent = ref.watch(systemAccentProvider).asData?.value;
      final contrast = MediaQuery.maybeHighContrastOf(context) ?? false;
      final mode = kReleaseMode || kIsWeb
          ? appearance.themeMode
          : switch (Platform.environment['TSUMUGI_THEME']) {
              'light' => ThemeMode.light,
              'dark' => ThemeMode.dark,
              _ => appearance.themeMode,
            };
      final messenger = ref.watch(rootMessengerKeyProvider);
      return f.FluentApp.router(
        title: 'Tsumugi',
        routerConfig: router,
        localizationsDelegates: appLocalizations,
        locale: locale,
        supportedLocales: appLocales,
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: buildFluentTheme(Brightness.light, accent, contrast, locale),
        darkTheme: buildFluentTheme(Brightness.dark, accent, contrast, locale),
        builder: (context, child) {
          final content = ScaffoldMessenger(
            key: messenger,
            child: AccessKeys(child: frame(context, child)),
          );
          return Theme(
            data: fluentBridge(f.FluentTheme.of(context), contrast),
            child: contrast ? f.DisableAcrylic(child: content) : content,
          );
        },
      );
    }
    final useWallpaper =
        style == AppPlatformStyle.material &&
        defaultTargetPlatform == TargetPlatform.android;
    final wallpaper = useWallpaper && appearance.followSystemAccent
        ? ref.watch(wallpaperSchemesProvider).asData?.value
        : null;
    final systemAccent =
        !useWallpaper &&
            appearance.followSystemAccent &&
            supportsSystemAccent(defaultTargetPlatform)
        ? ref.watch(systemAccentProvider).asData?.value
        : null;
    // 根部的 MediaQuery 还没有被 SystemBoldText 改过。
    final boldText =
        style == AppPlatformStyle.cupertino &&
        !systemBoldsFonts &&
        (MediaQuery.maybeBoldTextOf(context) ?? false);
    final app = MaterialApp.router(
      title: 'Tsumugi',
      localizationsDelegates: appLocalizations,
      locale: locale,
      supportedLocales: appLocales,
      theme: buildTheme(
        Brightness.light,
        style: style,
        boldText: boldText,
        accent: appearance.accent,
        customAccent: systemAccent,
        wallpaper: wallpaper,
      ),
      darkTheme: buildTheme(
        Brightness.dark,
        style: style,
        boldText: boldText,
        accent: appearance.accent,
        customAccent: systemAccent,
        wallpaper: wallpaper,
      ),
      highContrastTheme: buildTheme(
        Brightness.light,
        style: style,
        boldText: boldText,
        accent: appearance.accent,
        customAccent: systemAccent,
        wallpaper: wallpaper,
        highContrast: true,
      ),
      highContrastDarkTheme: buildTheme(
        Brightness.dark,
        style: style,
        boldText: boldText,
        accent: appearance.accent,
        customAccent: systemAccent,
        wallpaper: wallpaper,
        highContrast: true,
      ),
      themeMode: appearance.themeMode,
      themeAnimationDuration:
          MediaQuery.maybeDisableAnimationsOf(context) ?? false
          ? Duration.zero
          : kThemeAnimationDuration,
      scrollBehavior: const AppScrollBehavior(),
      routerConfig: router,
      builder: style == AppPlatformStyle.cupertino
          ? (context, child) => ReduceMotion(
              child: SystemBoldText(
                // 行高比字高出的部分上下平分，否则换一款中文字体文字就偏离正中。
                child: DefaultTextHeightBehavior(
                  textHeightBehavior: const TextHeightBehavior(
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                  child: Builder(builder: (context) => frame(context, child)),
                ),
              ),
            )
          : frame,
      scaffoldMessengerKey: ref.watch(rootMessengerKeyProvider),
      debugShowCheckedModeBanner: false,
    );
    return defaultTargetPlatform == TargetPlatform.iOS
        ? SystemAppearance(mode: appearance.themeMode, child: app)
        : app;
  }
}
