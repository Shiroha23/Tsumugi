import 'package:fluent_ui/fluent_ui.dart' as f;

// Windows 逐页验收（省略 SHOT_STYLES 可跑全部，多个风格用逗号分隔）：
// flutter test integration_test/screenshots_test.dart -d windows --dart-define=SHOT_DIR=C:/Temp/tsumugi --dart-define=SHOT_STYLES=fluent
// Android（PowerShell，先设置电脑上的输出目录）：
// $env:SHOT_DIR='C:/Temp/tsumugi'
// flutter drive --driver=test_driver/screenshots_driver.dart --target=integration_test/screenshots_test.dart -d <设备>
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/text/app_text.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/sources/sources_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/features/video/player/fluent_video_controls.dart';
import 'package:tsumugi/features/video/player/video_menu.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_player_layout.dart';
import 'package:tsumugi/features/video/player/video_playlist.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/history/history_repository.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/library/library_repository.dart';
import 'package:tsumugi/shared/ui/app_page.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/shared/sync/providers.dart';
import 'package:tsumugi/shared/video/video_settings.dart';
import 'package:tsumugi/sources/model/app_structure.dart' show BannerItem;
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/repository/providers.dart';
import 'package:tsumugi/sources/source.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

import '../test/features/app_harness.dart';
import '../test/fixtures/sources/screenshot_source.dart';
import '../test/sources/runtime/runtime_support.dart';
import '../test/tooltip_finder.dart';

const _out = String.fromEnvironment('SHOT_DIR');

LibraryItem _item(String src, String id, String title, MediaType type) =>
    LibraryItem(sourceId: src, itemId: id, title: title, mediaType: type);

const _repositoryUrl = 'https://repo.example.com/index.json';

/// 两个仓库：一个正常，一个检查失败。
List<SubscribedRepository> _repositories() {
  final now = DateTime.now();
  RepositoryEntry entry(
    String id,
    String name,
    MediaType type,
    String version, {
    int apiVersion = 1,
    bool nsfw = false,
  }) => RepositoryEntry(
    id: 'com.example.$id',
    name: name,
    type: type,
    version: version,
    apiVersion: apiVersion,
    url: Uri.parse('https://repo.example.com/$id.json'),
    sha256: '0' * 64,
    lang: 'zh',
    nsfw: nsfw,
  );
  return [
    SubscribedRepository(
      url: _repositoryUrl,
      name: '示例仓库',
      addedAt: now,
      lastCheckedAt: DateTime(now.year, now.month, now.day, 0, 1),
      index: RepositoryIndex(
        url: Uri.parse(_repositoryUrl),
        repoVersion: 1,
        name: '示例仓库',
        rawJson: '{}',
        sha256: '0' * 64,
        entries: [
          entry('comic', '漫画样例', MediaType.comic, '1.0.0'),
          entry('novel', '小说样例', MediaType.novel, '9.1.0'),
          entry('video', '影视样例', MediaType.video, '1.0.0'),
          entry('new', '新的样例', MediaType.comic, '0.9.0'),
          entry('adult', '限制级样例', MediaType.comic, '1.2.0', nsfw: true),
          entry('next', '新版样例', MediaType.novel, '2.0.0', apiVersion: 99),
        ],
      ),
    ),
    SubscribedRepository(
      url: 'https://mirror.example.com/index.json',
      name: '备用仓库',
      addedAt: now,
      lastError: RepositoryErrorKind.network,
      lastErrorMessage: const AppText.raw('无法连接到服务器'),
    ),
  ];
}

Future<void> _shot(
  WidgetTester tester,
  String name,
  Size size, {
  bool settle = true,
}) async {
  if (settle) await tester.pumpAndSettle();
  if (Platform.isAndroid) {
    await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(name);
    return;
  }
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & size);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void _assertFluentPage(WidgetTester tester, String page, Size size) {
  final (paneWidth, horizontalInset) = switch (size.width) {
    <= 640 => (0.0, 12.0),
    < 1008 => (48.0, 24.0),
    _ => (320.0, 24.0),
  };
  switch (page) {
    case 'library':
      final view = tester.widget<f.NavigationView>(
        find.byType(f.NavigationView),
      );
      expect(view.pane?.size?.openWidth, 320);
      expect(view.pane?.size?.compactWidth, 48);
      expect(view.pane?.displayMode, switch (size.width) {
        <= 640 => f.PaneDisplayMode.minimal,
        < 1008 => f.PaneDisplayMode.compact,
        _ => f.PaneDisplayMode.expanded,
      });
      final library = find.byType(AppPage);
      final heading = find.descendant(of: library, matching: find.text('收藏'));
      final selector = find.byType(FluentSelectorBar<Object>);
      final pageBounds = tester.getRect(library);
      expect(pageBounds.left, paneWidth);
      expect(tester.getTopLeft(heading).dx, paneWidth + horizontalInset);
      expect(tester.getCenter(heading).dy, pageBounds.top + 26);
      expect(tester.getTopLeft(selector).dx, paneWidth + horizontalInset);
      expect(
        tester.getTopRight(selector).dx,
        pageBounds.right - horizontalInset,
      );
      expect(find.byType(f.ToggleButton), findsNothing);
      if (size.width >= 1008) {
        final source = find.byKey(
          const ValueKey('sidebar-source-com.example.comic'),
        );
        final icon = find.descendant(
          of: source,
          matching: find.byType(FluentSourceIcon),
        );
        final block = find.descendant(
          of: icon,
          matching: find.byType(Container),
        );
        final brightness = f.FluentTheme.of(tester.element(icon)).brightness;
        expect(tester.getSize(icon), const Size.square(20));
        expect(
          (tester.widget<Container>(block).decoration as BoxDecoration).color,
          brightness == Brightness.light
              ? const Color(0x09000000)
              : const Color(0x0fffffff),
        );
      }
    case 'downloads':
      final bounds = tester.getRect(find.byType(AppPage));
      final expectedWidth = (bounds.width - horizontalInset * 2).clamp(0, 1000);
      final rows = find.byType(FluentCardRow);
      expect(rows, findsWidgets);
      for (var i = 0; i < rows.evaluate().length; i++) {
        expect(tester.getSize(rows.at(i)).width, expectedWidth);
      }
    case 'appearance':
      expect(find.byKey(const ValueKey('settings-breadcrumb')), findsOneWidget);
      expect(find.byType(f.ComboBox<ThemeMode>), findsOneWidget);
    case 'sources':
    case 'manage':
      expect(find.byType(SourcesPage), findsOneWidget);
      expect(find.byType(FluentSelectorBar<Object>), findsOneWidget);
      final view = tester.widget<f.NavigationView>(
        find.byType(f.NavigationView),
      );
      expect(view.pane!.selectedItem.key, const ValueKey('sidebar-sources'));
      final bounds = tester.getRect(find.byType(AppPage));
      final expectedWidth = (bounds.width - horizontalInset * 2).clamp(0, 1000);
      final row = find.byType(FluentCardRow).first;
      expect(tester.getSize(row).width, expectedWidth);
    case 'search':
      expect(find.byKey(const ValueKey('search-field')), findsNothing);
      expect(
        tester
            .widget<f.NavigationView>(find.byType(f.NavigationView))
            .pane
            ?.selected,
        isNull,
      );
      expect(find.text('“星”的搜索结果'), findsOneWidget);
    case 'detail':
      final actions = find.byKey(const ValueKey('detail-fluent-actions'));
      expect(actions, findsOneWidget);
      for (final label in ['继续阅读 · 第 12 话', '已收藏', '下载']) {
        expect(
          find.descendant(of: actions, matching: find.text(label)),
          findsOneWidget,
        );
      }
    case 'source-categories':
      expect(find.text('题材'), findsOneWidget);
    case 'source-challenge':
      expect(find.byType(FluentInfoBar), findsOneWidget);
      expect(find.text('打开验证页'), findsOneWidget);
    case 'novel-reader':
      expect(
        tester.getSize(find.byKey(const ValueKey('novel-reader-pane'))).width,
        320,
      );
      expect(find.text('字号'), findsOneWidget);
      expect(find.text('左右翻页'), findsOneWidget);
      expect(find.byType(f.NavigationView), findsNothing);
      expect(
        find.byKey(const ValueKey('novel-reader-pane-close')),
        findsOneWidget,
      );
  }
}

class _ScreenshotPlayback extends ValueNotifier<VideoPlaybackState>
    implements VideoPlayback {
  _ScreenshotPlayback()
    : super(
        const VideoPlaybackState(
          position: Duration(minutes: 12, seconds: 4),
          duration: Duration(minutes: 24, seconds: 10),
        ),
      );

  @override
  Future<void> play() async => value = value.copyWith(playing: true);

  @override
  Future<void> pause() async => value = value.copyWith(playing: false);

  @override
  Future<void> seek(Duration position) async =>
      value = value.copyWith(position: position);

  @override
  Future<void> setRate(double rate) async => value = value.copyWith(rate: rate);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerScreenshots();
}

void registerScreenshots({bool layoutOnly = false}) {
  // flutter test 会显式关闭原生结果上报，flutter drive 保留默认值。
  const nativeReporting = bool.fromEnvironment(
    'INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE',
    defaultValue: true,
  );
  final device = Platform.isAndroid;
  const styles = String.fromEnvironment('SHOT_STYLES');
  for (final style in AppPlatformStyle.values) {
    if (layoutOnly) {
      if (style != AppPlatformStyle.fluent) continue;
    } else if (device) {
      if (style != AppPlatformStyle.material) continue;
    } else if (styles.isNotEmpty && !styles.split(',').contains(style.name)) {
      continue;
    }
    testWidgets('逐页${layoutOnly ? "布局" : "截图"} ${style.name}', (tester) async {
      if (device) {
        await IntegrationTestWidgetsFlutterBinding.instance
            .convertFlutterSurfaceToImage();
        await tester.pump();
      } else if (!layoutOnly) {
        await tester.runAsync(() => Directory(_out).create(recursive: true));
      }
      final fluent = style == AppPlatformStyle.fluent;
      final cupertino = style == AppPlatformStyle.cupertino;
      final pendingSource = Completer<void>();
      final platform = switch (style) {
        AppPlatformStyle.material => TargetPlatform.android,
        AppPlatformStyle.fluent => TargetPlatform.windows,
        AppPlatformStyle.cupertino => TargetPlatform.iOS,
      };
      const results = [
        SearchItem(id: 'a', title: '星之栖处'),
        SearchItem(id: 'g', title: '星空列车'),
        SearchItem(id: 'h', title: '星海拾光'),
      ];
      const moreResults = [
        ...results,
        SearchItem(id: 'i', title: '星河来信'),
        SearchItem(id: 'j', title: '星间灯塔'),
        SearchItem(id: 'k', title: '群星航线'),
        SearchItem(id: 'l', title: '星云之下'),
      ];
      final timestamp = DateTime(2026, 12, 15, 18, 24);
      final downloadItems = [
        for (final (id, title) in [('a', '星之栖处'), ('c', '青石巷的钟表匠')])
          DownloadItem(
            item: _item('com.example.comic', id, title, MediaType.comic),
            detail: null,
            createdAt: timestamp,
            updatedAt: timestamp,
          ),
      ];
      DownloadUnit unit(
        String itemId,
        int index,
        DownloadStatus status, {
        int files = 16,
        String? error,
      }) => DownloadUnit(
        sourceId: 'com.example.comic',
        itemId: itemId,
        unitId: 'c$index',
        title: '第 $index 话',
        groupName: '',
        index: index - 1,
        status: status,
        completedFiles: files,
        totalFiles: 16,
        // iOS 的存储条按比例着色，照画板取约 1.2 GB / 剩余 41 GB。
        bytes: (cupertino ? 400 : 8) * 1024 * 1024,
        errorCode: error,
        queueOrder: 0,
        updatedAt: timestamp,
      );
      final units = [
        unit('a', 1, DownloadStatus.running, files: 8),
        // iOS 的某部作品页各种状态都有一行。
        if (cupertino) ...[
          unit('a', 2, DownloadStatus.queued, files: 0),
          unit('a', 3, DownloadStatus.failed, files: 0, error: 'E_NETWORK'),
          unit('a', 4, DownloadStatus.done),
          unit('a', 5, DownloadStatus.done),
        ],
        unit('c', 1, DownloadStatus.done),
      ];
      final app = AppHarness(
        FakeFactory(
          (manifest) => FakeSource(
            manifest,
            onExplore: () async => const [],
            onSearch: (keyword, page) async {
              if (manifest.id == 'com.example.challenge') {
                throw const SourceException(SourceErrorCode.challenge);
              }
              if (manifest.id == 'com.example.plain') {
                return const PageResult(items: [], hasMore: false);
              }
              return PageResult(items: moreResults, hasMore: false);
            },
            onDetail: (id) async => Detail(
              id: id,
              title: results.first.title,
              author: "示例作者",
              units: [
                for (var i = 1; i <= 16; i++) Unit(id: "c$i", title: "第 $i 话"),
              ],
            ),
            onAppData: (request) async {
              if (manifest.id == 'com.example.challenge') {
                throw const SourceException(SourceErrorCode.challenge);
              }
              if (manifest.id == 'com.example.loading') {
                await pendingSource.future;
              }
              if (request.output == AppDataOutput.banners) {
                return AppBannersResult([
                  BannerItem(
                    image: 'https://example.com/banner.png',
                    title: '星之栖处 · 新章上线',
                  ),
                ]);
              }
              return AppSearchItemsResult(results, false);
            },
            onContent: (_) async => manifest.type == MediaType.novel
                ? const NovelContent(
                    text: '海风把灯塔的门吹得吱呀作响。她踩着旋转楼梯往上走。\n\n守夜人的日志摊在桌上。',
                  )
                : const ComicContent(
                    images: [ImageRef(url: 'https://example.com/page-1.png')],
                  ),
          ),
        ),
        style: style,
        overrides: [
          ...[
            downloadItemsProvider.overrideWith(
              (_) => Stream.value(downloadItems),
            ),
            allDownloadUnitsProvider.overrideWith((_) => Stream.value(units)),
            if (cupertino) ...[
              downloadItemProvider.overrideWith(
                (_, key) => Stream.value(
                  downloadItems
                      .where((d) => d.item.itemId == key.$2)
                      .firstOrNull,
                ),
              ),
              subscribedRepositoriesProvider.overrideWith(
                (_) => Stream.value(_repositories()),
              ),
              downloadUnitsProvider.overrideWith(
                (_, key) => Stream.value([
                  for (final u in units)
                    if (u.sourceId == key.$1 && u.itemId == key.$2) u,
                ]),
              ),
            ],
            downloadTotalBytesProvider.overrideWith(
              // iOS 的存储条按类型分段，总量要与各章相加一致。
              (_) async => (cupertino ? 1200 : 16) * 1024 * 1024,
            ),
            downloadFreeBytesProvider.overrideWith(
              (_) async => (cupertino ? 41 : 214) * 1024 * 1024 * 1024,
            ),
            syncStatusProvider.overrideWith(
              (_) => Stream.value(
                SyncStatus(
                  enabled: true,
                  serverUrl: 'https://dav.example.com/remote.php/dav/files/me/',
                  username: '示例用户',
                  remoteDir: 'Tsumugi',
                  lastSyncAt: timestamp.millisecondsSinceEpoch,
                ),
              ),
            ),
            credentialStoreProvider.overrideWithValue(MemoryCredentialStore()),
            videoSettingsStoreProvider.overrideWithValue(
              MemoryVideoSettingsStore(),
            ),
          ],
        ],
      );
      try {
        await app.install(tester, [
          screenshotSource('com.example.comic', fluent: true),
          ...[
            screenshotSource('com.example.challenge', fluent: true),
            screenshotSource('com.example.loading', fluent: true),
          ],
          fakeManifestJson(
            'com.example.novel',
            name: '小说样例',
            type: MediaType.novel,
            explore: true,
          ),
          fakeManifestJson(
            'com.example.video',
            name: '影视样例',
            type: MediaType.video,
            explore: true,
          ),
          fakeManifestJson('com.example.plain', name: '搜索样例'),
        ]);
        if (cupertino) {
          // 仓库详情里「已安装」「更新」两种状态需要来自该仓库的源。
          await tester.runAsync(
            () =>
                (app.db.update(app.db.installedSources)..where(
                      (t) =>
                          t.id.isIn(['com.example.comic', 'com.example.novel']),
                    ))
                    .write(
                      const InstalledSourcesCompanion(
                        originKind: Value(SourceOriginKind.repository),
                        repositoryUrl: Value(_repositoryUrl),
                      ),
                    ),
          );
        }
        final items = [
          _item('com.example.comic', 'a', '星之栖处', MediaType.comic),
          _item('com.example.novel', 'b', '雨夜纸鹤', MediaType.novel),
          _item('com.example.comic', 'c', '青石巷的钟表匠', MediaType.comic),
          _item('com.example.video', 'd', '北方的灯塔', MediaType.video),
          _item('com.example.novel', 'e', '白昼航线', MediaType.novel),
          _item('com.example.comic', 'f', '猫与图书馆', MediaType.comic),
        ];
        // 两条记录相隔一天，避免同一时刻写入时顺序不固定。
        Future<void> seedHistory() async {
          final now = DateTime.now();
          HistoryRepository history(Duration ago) =>
              HistoryRepository(app.db, clock: () => now.subtract(ago));
          await history(const Duration(hours: 26)).recordProgress(
            items[1],
            unitId: 'c3',
            unitTitle: '第 3 章',
            page: 7,
            pageCount: 10,
          );
          await history(const Duration(minutes: 90)).recordProgress(
            items[0],
            unitId: 'c12',
            unitTitle: '第 12 话',
            page: 8,
            pageCount: 20,
          );
        }

        // 阅读器页面会改写进度，先离开再恢复成固定的记录。
        Future<void> restoreHistory() async {
          app.router.go('/library');
          await tester.pumpAndSettle();
          // 不能用 runAsync：阅读器退出时的写入排在测试时钟里，会互相等待。
          var seeded = false;
          unawaited(seedHistory().whenComplete(() => seeded = true));
          while (!seeded) {
            await tester.pump(const Duration(milliseconds: 10));
          }
        }

        await tester.runAsync(() async {
          final library = LibraryRepository(app.db);
          for (final i in items) {
            await library.add(i);
          }
        });

        final pages = {
          'library': '/library',
          'history': '/me/history',
          'downloads': '/me/downloads',
          'sources': SourcesRoutes.launcher,
          'manage': SourcesRoutes.manage,
          'search': Uri(
            path: '/search',
            queryParameters: {'q': '星'},
          ).toString(),
          'detail': '/comic/com.example.comic/a',
          'source-app': '/source/com.example.comic',
          'me': '/me',
          'appearance': '/me/appearance',
          'about': '/me/about',
          if (cupertino) ...{
            'download-item': '/me/downloads/com.example.comic/a',
            'video': '/me/video',
            'licenses': '/me/about/licenses',
            // 手机上没有单独的路由，从源管理进入。
            'repositories': SourcesRoutes.manage,
          },
          ...{
            'webdav': '/me/sync',
            'source-categories': '/source/com.example.comic?tab=categories',
            'source-challenge': '/source/com.example.challenge',
            'comic-reader': '/comic/com.example.comic/a/read/c12',
            'novel-reader': '/novel/com.example.novel/b/read/c3',
          },
        };
        final sizes = device
            ? [tester.view.physicalSize / tester.view.devicePixelRatio]
            : fluent
            ? [
                const Size(600, 800),
                if (layoutOnly) ...[
                  const Size(640, 800),
                  const Size(641, 800),
                  const Size(1008, 800),
                ],
                const Size(900, 800),
                const Size(1280, 800),
              ]
            // 安卓画板的手机、收起导航轨与展开导航轨三种尺寸。
            : const [Size(390, 844), Size(720, 600), Size(1280, 800)];
        for (final size in sizes) {
          for (final brightness in Brightness.values) {
            await app.pump(
              tester,
              size: device ? null : size,
              app: style == AppPlatformStyle.fluent
                  ? f.FluentApp.router(
                      debugShowCheckedModeBanner: false,
                      routerConfig: app.router,
                      theme: buildFluentTheme(brightness, null, false),
                      builder: (context, child) => Theme(
                        data: fluentBridge(
                          f.FluentTheme.of(context),
                          false,
                        ).copyWith(platform: platform),
                        child: ScaffoldMessenger(child: child!),
                      ),
                    )
                  : MaterialApp.router(
                      debugShowCheckedModeBanner: false,
                      routerConfig: app.router,
                      theme: buildTheme(
                        brightness,
                        style: style,
                      ).copyWith(platform: platform),
                    ),
            );
            await restoreHistory();
            for (final page in pages.entries) {
              app.router.go(page.value);
              if (page.key == 'repositories') {
                await tester.pumpAndSettle();
                await tester.tap(find.byIcon(Icons.inventory_2_outlined));
              }
              if (fluent && page.key == 'novel-reader') {
                await tester.pumpAndSettle();
                await tester.tap(find.text('Aa 阅读设置'));
              }
              if (fluent && page.key == 'comic-reader' && !layoutOnly) {
                await tester.pumpAndSettle();
                final mouse = await tester.createGesture(
                  kind: ui.PointerDeviceKind.mouse,
                );
                await mouse.addPointer(location: const Offset(100, 200));
                await mouse.moveTo(const Offset(110, 210));
                await _shot(
                  tester,
                  'fluent-${brightness.name}-${size.width.toInt()}-comic-reader',
                  size,
                );
                await mouse.removePointer();
                continue;
              }
              if (layoutOnly) {
                await tester.pumpAndSettle();
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '${page.key} $size $brightness',
                );
                _assertFluentPage(tester, page.key, size);
                if (page.key == 'novel-reader') {
                  await tester.tap(
                    find.byKey(const ValueKey('novel-reader-pane-close')),
                  );
                  await tester.pumpAndSettle();
                  expect(
                    find.byKey(const ValueKey('novel-reader-pane')),
                    findsNothing,
                  );
                }
                continue;
              }
              // 设备上图片加载要一会儿，等骨架消失再截。
              if (device && page.key == 'source-app') {
                await tester.pumpAndSettle();
                for (
                  var i = 0;
                  i < 50 && find.byType(SkeletonBox).evaluate().isNotEmpty;
                  i++
                ) {
                  await tester.pump(const Duration(milliseconds: 100));
                }
              }
              await _shot(
                tester,
                '${style.name}-${brightness.name}-${size.width.toInt()}-${page.key}',
                size,
              );
              if (page.key == 'repositories') {
                await tester.tap(find.text('示例仓库'));
                await _shot(
                  tester,
                  '${style.name}-${brightness.name}-${size.width.toInt()}-repository',
                  size,
                );
                for (var i = 0; i < 2; i++) {
                  await tester.binding.handlePopRoute();
                  await tester.pumpAndSettle();
                }
              }
              if (style == AppPlatformStyle.material &&
                  page.key.endsWith('-reader')) {
                await _materialReaderShots(
                  tester,
                  '${style.name}-${brightness.name}-${size.width.toInt()}-${page.key}',
                  size,
                );
              }
              if (fluent && page.key == 'sources' && size.width < 1008) {
                final view = tester.state<f.NavigationViewState>(
                  find.byType(f.NavigationView),
                );
                view.togglePane();
                await _shot(
                  tester,
                  'fluent-${brightness.name}-${size.width.toInt()}-sources-pane-open',
                  size,
                );
                view.closePane();
                await tester.pumpAndSettle();
              }
            }
          }
        }
        if (style == AppPlatformStyle.material) {
          final playback = _ScreenshotPlayback();
          for (final size in sizes) {
            if (!device) tester.view.physicalSize = size;
            for (final brightness in Brightness.values) {
              await tester.pumpWidget(
                _materialPlayer(playback, brightness, platform),
              );
              await _shot(
                tester,
                '${style.name}-${brightness.name}-${size.width.toInt()}-video-player',
                size,
              );
            }
          }
          await tester.pumpWidget(const SizedBox());
          playback.dispose();
        }
        if (fluent && layoutOnly) {
          app.router.go('/library');
          await tester.pumpAndSettle();
          final libraryItem = find.byKey(
            const ValueKey('shelf-com.example.comic-a'),
          );
          await tester.ensureVisible(libraryItem);
          await tester.tap(libraryItem);
          await tester.pumpAndSettle();
          final navigation = tester.widget<f.NavigationView>(
            find.byType(f.NavigationView),
          );
          expect(navigation.pane?.selected, 0);
          expect(
            find.byKey(const ValueKey('detail-fluent-actions')),
            findsOneWidget,
          );

          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();
          final sidebarSearch = find.byKey(const ValueKey('sidebar-search'));
          expect(
            tester.widget<f.TextBox>(sidebarSearch).focusNode?.hasFocus,
            isTrue,
          );
          await tester.enterText(sidebarSearch, '星');
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('“星”的搜索结果'), findsOneWidget);
          expect(find.byKey(const ValueKey('search-field')), findsNothing);
        }
        if (fluent && !layoutOnly) {
          final contrastSize = sizes.last;
          app.router.go('/library');
          await app.pump(
            tester,
            size: device ? null : contrastSize,
            app: _fluentScreenshotApp(
              app,
              platform,
              Brightness.dark,
              highContrast: true,
            ),
          );
          await restoreHistory();
          await _shot(
            tester,
            'fluent-high-contrast-${contrastSize.width.toInt()}-library',
            contrastSize,
          );
          for (final size in sizes) {
            for (final brightness in Brightness.values) {
              app.router.go('/library');
              await app.pump(
                tester,
                size: device ? null : size,
                app: _fluentScreenshotApp(app, platform, brightness),
              );
              app.router.go('/source/com.example.loading');
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 350));
              await _shot(
                tester,
                'fluent-${brightness.name}-${size.width.toInt()}-source-loading',
                size,
                settle: false,
              );
            }
          }
          pendingSource.complete();
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final library = LibraryRepository(app.db);
            await HistoryRepository(app.db).clearHistory();
            for (final item in items) {
              await library.remove(item.sourceId, item.itemId);
            }
          });
          app.router.go('/library');
          for (final size in sizes) {
            for (final brightness in Brightness.values) {
              await app.pump(
                tester,
                size: device ? null : size,
                app: _fluentScreenshotApp(app, platform, brightness),
              );
              await _shot(
                tester,
                'fluent-${brightness.name}-${size.width.toInt()}-library-empty',
                size,
              );
            }
          }
          final playback = _ScreenshotPlayback();
          for (final size in sizes) {
            if (!device) tester.view.physicalSize = size;
            for (final brightness in Brightness.values) {
              await tester.pumpWidget(
                AppPlatformStyleScope(
                  style: AppPlatformStyle.fluent,
                  child: f.FluentApp(
                    debugShowCheckedModeBanner: false,
                    theme: buildFluentTheme(brightness, null, false),
                    builder: (context, child) => Theme(
                      data: fluentBridge(f.FluentTheme.of(context), false),
                      child: child!,
                    ),
                    home: VideoPlayerLayout(
                      fullscreen: false,
                      appBar: AppBar(title: const Text('第七个夏天 · 第 2 集')),
                      onExitFullscreen: () {},
                      player: ColoredBox(
                        color: const Color(0xff192235),
                        child: FluentVideoControls(
                          playback: playback,
                          onPlayPause: () {},
                          onFullscreen: () {},
                          onVolume: (_) {},
                          volume: 70,
                          volumeChanges: const Stream.empty(),
                          onPrevious: () {},
                          onNext: () {},
                          menus: [
                            for (final (label, text, icon) in [
                              ('字幕', '中文', Icons.subtitles),
                              ('清晰度', '1080P', null),
                              ('倍速', '1.0×', null),
                            ])
                              VideoMenu(
                                label: label,
                                text: text,
                                icon: icon,
                                items: [AppMenuItem(value: () {}, label: text)],
                              ),
                          ],
                        ),
                      ),
                      panel: VideoEpisodePanel(
                        playlist: VideoPlaylist(
                          Detail(
                            id: 'd',
                            title: '第七个夏天',
                            groups: [
                              UnitGroup(
                                name: '线路 1',
                                units: [
                                  for (var i = 1; i <= 12; i++)
                                    Unit(id: 'e$i', title: '第 $i 集'),
                                ],
                              ),
                            ],
                          ),
                        ),
                        current: (line: 0, index: 1),
                        readUnitIds: const {},
                        onOpen: (_) {},
                        onSwitchLine: (_) {},
                      ),
                    ),
                  ),
                ),
              );
              await _shot(
                tester,
                'fluent-${brightness.name}-${size.width.toInt()}-video-player',
                size,
              );
            }
          }
          await tester.pumpWidget(const SizedBox());
          playback.dispose();
        }
      } finally {
        if (!pendingSource.isCompleted) pendingSource.complete();
        await app.dispose(tester);
      }
    }, skip: !layoutOnly && (device ? !nativeReporting : _out.isEmpty));
  }
}

/// 安卓阅读器：叫出控件，再打开阅读设置。
Future<void> _materialReaderShots(
  WidgetTester tester,
  String name,
  Size size,
) async {
  await tester.tapAt(tester.getCenter(find.byType(Scaffold).last));
  await tester.pump(kDoubleTapTimeout);
  await _shot(tester, '$name-controls', size);
  await tester.tap(findTooltip('阅读设置'));
  await _shot(tester, '$name-settings', size);
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Widget _materialPlayer(
  VideoPlayback playback,
  Brightness brightness,
  TargetPlatform platform,
) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: buildTheme(
    Brightness.light,
    style: AppPlatformStyle.material,
  ).copyWith(platform: platform),
  darkTheme: buildTheme(
    Brightness.dark,
    style: AppPlatformStyle.material,
  ).copyWith(platform: platform),
  themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
  home: VideoPlayerLayout(
    fullscreen: false,
    appBar: AppBar(
      leading: const BackButton(),
      titleSpacing: 0,
      title: const AppPageTitle('第七个夏天', '第 2 集'),
      actions: [
        AppMenuButton<int>(
          tooltip: '更多',
          onSelected: (_) {},
          items: const [AppMenuItem(value: 0, label: '倍速 · 1.0×')],
        ),
      ],
    ),
    onExitFullscreen: () {},
    player: ColoredBox(
      color: const Color(0xff192235),
      child: VideoTouchControls(
        playback: playback,
        loading: false,
        fullscreen: false,
        onPrevious: () {},
        onNext: () {},
        onToggleFullscreen: () {},
      ),
    ),
    panel: VideoEpisodePanel(
      playlist: VideoPlaylist(
        Detail(
          id: 'd',
          title: '第七个夏天',
          groups: [
            for (var line = 1; line <= 2; line++)
              UnitGroup(
                name: '线路 $line',
                units: [
                  for (var i = 1; i <= 12; i++)
                    Unit(id: '$line-e$i', title: '第 $i 集'),
                ],
              ),
          ],
        ),
      ),
      current: (line: 0, index: 1),
      readUnitIds: const {'1-e1'},
      onOpen: (_) {},
      onSwitchLine: (_) {},
    ),
  ),
);

Widget _fluentScreenshotApp(
  AppHarness app,
  TargetPlatform platform,
  Brightness brightness, {
  bool highContrast = false,
}) => f.FluentApp.router(
  debugShowCheckedModeBanner: false,
  routerConfig: app.router,
  theme: buildFluentTheme(brightness, null, highContrast),
  builder: (context, child) => Theme(
    data: fluentBridge(
      f.FluentTheme.of(context),
      highContrast,
    ).copyWith(platform: platform),
    child: ScaffoldMessenger(child: child!),
  ),
);
