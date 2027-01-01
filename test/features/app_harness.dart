import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/comic/reader/reader_preferences.dart';
import 'package:tsumugi/features/common/cover_shape_records.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_preferences.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/image/image_cache.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/webview/providers.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';

import '../core/storage/test_database.dart';
import '../shared/webview/webview_fakes.dart';
import '../sources/runtime/runtime_support.dart';

/// 用真实路由（[routerProvider]）、内存数据库与 [FakeFactory] 启动整个应用。
class AppHarness {
  AppHarness(
    this.factory, {
    MemoryReaderPreferencesStore? readerPreferences,
    MemoryNovelReaderPreferencesStore? novelPreferences,
    MemoryExplorePreferencesStore? explorePreferences,
    this.style,
    this.nativeControls = false,
    this.overrides = const [],
  }) : readerPreferences = readerPreferences ?? MemoryReaderPreferencesStore(),
       novelPreferences =
           novelPreferences ?? MemoryNovelReaderPreferencesStore(),
       explorePreferences =
           explorePreferences ?? MemoryExplorePreferencesStore();

  final FakeFactory factory;
  final AppPlatformStyle? style;

  /// iOS 26 的系统控件；测试里由控件包的 Flutter 回退代替显示。
  final bool nativeControls;

  /// 额外的 provider 覆盖（追加在默认覆盖之后）。
  final List<Override> overrides;

  /// 「打开验证页」不启动真实 WebView。
  final verification = FakeSourceVerification();

  final MemoryReaderPreferencesStore readerPreferences;

  /// 小说阅读器偏好（内存）。
  final MemoryNovelReaderPreferencesStore novelPreferences;

  /// 发现页筛选、打开记录与源主页分类（内存）。
  final MemoryExplorePreferencesStore explorePreferences;

  /// 各列表的封面格子（内存）。
  final coverShapes = MemoryCoverShapeStore();

  /// 外观设置（内存）。
  final appearancePreferences = MemoryAppearancePreferencesStore();
  final AppDatabase db = openTestDatabase();
  late final SourceRegistry registry = SourceRegistry(db);
  late final ProviderContainer container = ProviderContainer(
    overrides: [
      if (style case final style?)
        routerPlatformStyleProvider.overrideWithValue(style),
      appDatabaseProvider.overrideWithValue(db),
      sessionPersistenceProvider.overrideWithValue(null),
      sourceFactoriesProvider.overrideWithValue(SourceFactories([factory])),
      // 图片不走网络与磁盘：封面 / 漫画页显示失败占位即可。
      diskImageCacheProvider.overrideWithValue(const NoDiskImageCache()),
      imageHttpClientsProvider.overrideWithValue(const _NoImageClients()),
      // 阅读器偏好默认存文件（path_provider），测试中用内存。
      readerPreferencesStoreProvider.overrideWithValue(readerPreferences),
      sourceVerificationProvider.overrideWithValue(verification),
      novelReaderPreferencesStoreProvider.overrideWithValue(novelPreferences),
      explorePreferencesStoreProvider.overrideWithValue(explorePreferences),
      coverShapeStoreProvider.overrideWithValue(coverShapes),
      // 外观设置默认存文件（path_provider），测试中用内存。
      appearancePreferencesStoreProvider.overrideWithValue(
        appearancePreferences,
      ),
      ...overrides,
    ],
  );

  GoRouter get router => container.read(routerProvider);

  /// 在真实异步中安装源（drift 在 fake async 外更可靠）。
  Future<void> install(WidgetTester tester, List<String> manifests) =>
      tester.runAsync(() async {
        for (final m in manifests) {
          await registry.importText(m);
        }
      });

  Future<void> pump(
    WidgetTester tester, {
    Size? size = const Size(900, 1400),
    Widget? app,
  }) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    final root =
        app ??
        Consumer(
          builder: (context, ref, _) => style == AppPlatformStyle.fluent
              ? f.FluentApp.router(
                  routerConfig: ref.watch(routerProvider),
                  builder: (_, child) => ScaffoldMessenger(child: child!),
                )
              : MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: style == null
            ? root
            : AppPlatformStyleScope(
                style: style!,
                child: AppNativeControlsScope(
                  enabled: nativeControls,
                  child: root,
                ),
              ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 卸载并释放，让 drift 的 stream 在测试结束前关闭。
  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pumpAndSettle();
    await tester.runAsync(db.close);
  }
}

class _NoImageClients implements ImageHttpClients {
  const _NoImageClients();

  @override
  Future<SourceHttpClient> clientFor(String sourceId) =>
      Future.error(StateError('测试中不加载图片'));
}
