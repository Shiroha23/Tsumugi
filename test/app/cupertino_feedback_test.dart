// iOS 没有提示条：成功由界面自己表示，失败写在相关内容旁（docs/design/ios.md §4.6）。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cupertino_reader.dart';
import 'package:tsumugi/features/downloads/download_dialog.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/features/sources/repository/repositories_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/features/video/player/material_video_controls.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/video/video_settings.dart';
import 'package:tsumugi/shared/webview/providers.dart';
import 'package:tsumugi/shared/widgets/source_error_view.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/repository/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';
import 'package:tsumugi/sources/source.dart';

import '../features/app_harness.dart';
import '../shared/webview/webview_fakes.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';
import '../support/l10n.dart';

/// 非空时把各状态写成 PNG，供人工核对；`SHOT_FONT`、`SHOT_ICONS` 是截图用的中文与图标字体文件。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

const _id = 'com.example.comic';
const _phone = Size(390, 844);
const _shotKey = ValueKey('shot');
const _failure = SourceException(SourceErrorCode.unsupported, '组件不可用');

class _FailingVideoSettings implements VideoSettingsStore {
  @override
  Future<VideoSettings> load() async => const VideoSettings();

  @override
  Future<void> save(VideoSettings settings) async =>
      throw const FileSystemException('denied');
}

class _NothingNewManager implements DownloadManager {
  @override
  Future<int> enqueue(
    LibraryItem item,
    Detail detail,
    List<DownloadRequestUnit> units,
  ) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingRepositories implements RepositoryService {
  @override
  Future<void> refreshAll() async => throw StateError('磁盘已满');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ThemeData get _theme => buildTheme(
  Brightness.light,
  style: AppPlatformStyle.cupertino,
).copyWith(platform: TargetPlatform.iOS);

Widget _router() => RepaintBoundary(
  key: _shotKey,
  child: Consumer(
    builder: (context, ref, _) => MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: _theme,
      routerConfig: ref.watch(routerProvider),
    ),
  ),
);

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shotDir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shotKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_shotDir/$name.png');
    await file.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
  });
}

Future<void> _pumpWidget(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: AppPlatformStyleScope(
        style: AppPlatformStyle.cupertino,
        child: RepaintBoundary(
          key: _shotKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: _theme,
            home: Scaffold(body: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('Roboto', _shotFont),
      ('.AppleSystemUIFont', _shotFont),
      ('CupertinoSystemText', _shotFont),
      ('CupertinoSystemDisplay', _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });

  AppHarness harness({List<Override> overrides = const []}) => AppHarness(
    FakeFactory(),
    style: AppPlatformStyle.cupertino,
    overrides: overrides,
  );

  String fixture(String name) =>
      File('test/fixtures/sources/$name').readAsStringSync();

  Future<void> choose(WidgetTester tester, String item) async {
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  testWidgets('源管理：清除 Cookie 后状态写在这一行，重新登录后恢复', (tester) async {
    final app = harness();
    await app.install(tester, [fixture('declarative_comic.json')]);
    app.router.go(SourcesRoutes.manage);
    await app.pump(tester, size: _phone, app: _router());
    app.container.read(sourceSessionsProvider).of(_id).userAgent = 'UA';
    final normal = find.textContaining('v1.0.0');
    expect(normal, findsOneWidget);

    await choose(tester, '示例漫画');
    await choose(tester, '清除 Cookie 与登录状态');
    await choose(tester, '清除');
    expect(
      app.container.read(sourceSessionsProvider).of(_id).userAgent,
      isNull,
    );
    expect(find.text(zh.cookiesCleared), findsOneWidget);
    expect(normal, findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    await _shot(tester, 'cleared_row');

    // 没有完成登录时不变，完成后恢复。
    app.verification.result = false;
    await choose(tester, '示例漫画');
    await choose(tester, '登录 / 打开网页');
    expect(find.text(zh.cookiesCleared), findsOneWidget);
    app.verification.result = true;
    await choose(tester, '示例漫画');
    await choose(tester, '登录 / 打开网页');
    expect(app.verification.loginCalls, hasLength(2));
    expect(normal, findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('源管理：打不开登录页用警告框', (tester) async {
    final app = harness();
    app.verification.error = _failure;
    await app.install(tester, [fixture('declarative_comic.json')]);
    app.router.go(SourcesRoutes.manage);
    await app.pump(tester, size: _phone, app: _router());
    await choose(tester, '示例漫画');
    await choose(tester, '登录 / 打开网页');
    expect(find.text('无法打开登录页'), findsOneWidget);
    expect(find.text('组件不可用'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await _shot(tester, 'login_alert');
    await choose(tester, '好');
    expect(find.text('无法打开登录页'), findsNothing);
    await app.dispose(tester);
  });

  for (final (name, size) in [('phone', _phone), ('pad', Size(1024, 1366))]) {
    testWidgets('源主页（$name）：清除后写在源名旁', (tester) async {
      final app = harness();
      await app.install(tester, [fixture('declarative_comic.json')]);
      app.router.go(SourceHomeRoutes.path(_id));
      await app.pump(tester, size: size, app: _router());
      // iPhone 的源名在导航栏正中，旁边没有图标与类型（ios.md §5.25）。
      final title = find.text('示例漫画');
      if (size == _phone) expect(tester.getCenter(title).dx, size.width / 2);
      await tester.tap(findTooltip('源菜单'));
      await tester.pumpAndSettle();
      await choose(tester, '清除 Cookie 与登录状态');
      await choose(tester, '清除');
      expect(find.text(zh.cookiesCleared), findsOneWidget);
      if (size == _phone) {
        final cleared = tester.getCenter(find.text(zh.cookiesCleared));
        expect(cleared.dx, size.width / 2);
        expect(tester.getCenter(title).dx, size.width / 2);
      }
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
      await _shot(tester, 'cleared_title_$name');
      await app.dispose(tester);
    });
  }

  testWidgets('视频设置保存失败写在开关下面', (tester) async {
    final app = harness(
      overrides: [
        videoSettingsStoreProvider.overrideWithValue(_FailingVideoSettings()),
      ],
    );
    app.router.go(MeRoutes.video);
    await app.pump(tester, size: _phone, app: _router());
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();
    expect(find.text('无法保存，请再试一次'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await _shot(tester, 'video_settings');
    await app.dispose(tester);
  });

  testWidgets('检查更新整个失败时原因写在仓库列表顶部', (tester) async {
    final now = DateTime.utc(2026, 12, 25);
    await _pumpWidget(
      tester,
      const RepositoriesPage(),
      overrides: [
        repositoryServiceProvider.overrideWithValue(_FailingRepositories()),
        subscribedRepositoriesProvider.overrideWith(
          (_) => Stream.value([
            SubscribedRepository(
              url: 'https://example.com/index.json',
              name: '示例仓库',
              addedAt: now,
              lastCheckedAt: now,
            ),
          ]),
        ),
        installedSourcesProvider().overrideWith((_) => Stream.value([])),
      ],
    );
    await tester.tap(findTooltip('检查更新'));
    await tester.pumpAndSettle();
    expect(find.textContaining('检查更新失败：'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await _shot(tester, 'repositories');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('所选章节都已下载时对话框不关闭，在里面说明', (tester) async {
    await _pumpWidget(
      tester,
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showDownloadDialog(
              context,
              item: const LibraryItem(
                sourceId: _id,
                itemId: 'a',
                title: '虚构作品',
                mediaType: MediaType.comic,
              ),
              detail: const Detail(
                id: 'a',
                title: '虚构作品',
                units: [Unit(id: '1', title: '第 1 话')],
              ),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
      overrides: [
        downloadManagerProvider.overrideWithValue(_NothingNewManager()),
      ],
    );
    await choose(tester, '打开');
    await choose(tester, '开始下载');
    expect(find.text('所选章节都已下载或已在队列中。'), findsOneWidget);
    await _shot(tester, 'download_dialog');
    await tester.tap(find.bySemanticsLabel('取消'));
    await tester.pumpAndSettle();
    expect(find.text('开始下载'), findsNothing);
  });

  testWidgets('打不开验证页的原因写在出错说明下面', (tester) async {
    final verification = FakeSourceVerification()..error = _failure;
    await _pumpWidget(
      tester,
      const Column(
        children: [
          Expanded(
            child: SourceErrorView(
              error: SourceException(SourceErrorCode.challenge),
              sourceId: _id,
            ),
          ),
          SizedBox(
            height: 240,
            child: VideoPlayerError(
              error: SourceException(SourceErrorCode.challenge),
              sourceId: _id,
              onRetry: _noop,
            ),
          ),
        ],
      ),
      overrides: [sourceVerificationProvider.overrideWithValue(verification)],
    );
    final buttons = find.text('打开验证页');
    expect(buttons, findsNWidgets(2));
    await tester.tap(buttons.first);
    await tester.pumpAndSettle();
    await tester.tap(buttons.last);
    await tester.pumpAndSettle();
    expect(find.textContaining('无法打开验证页：组件不可用'), findsNWidgets(2));
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
    await _shot(tester, 'verify_failed');
  });

  testWidgets('需要验证：主按钮固定在底部；放在滚动内容里时跟在说明后面', (tester) async {
    SourceErrorView view({bool inline = false}) => SourceErrorView(
      error: const SourceException(SourceErrorCode.challenge),
      sourceId: _id,
      onRetry: _noop,
      inline: inline,
    );
    final button = find.ancestor(
      of: find.text('打开验证页'),
      matching: find.byType(CupertinoActionButton),
    );
    final overrides = [
      sourceVerificationProvider.overrideWithValue(FakeSourceVerification()),
    ];
    await _pumpWidget(tester, view(), overrides: overrides);
    var rect = tester.getRect(button);
    expect(rect.width, _phone.width - 2 * 36);
    expect(rect.height, 52);
    // 下面依次隔 8 的「重试」（高 44）与 36 的留白。
    expect(rect.bottom, _phone.height - 36 - 44 - 8);

    await _pumpWidget(
      tester,
      SingleChildScrollView(child: view(inline: true)),
      overrides: overrides,
    );
    expect(tester.takeException(), isNull);
    rect = tester.getRect(button);
    expect(rect.bottom, lessThan(_phone.height / 2));
  });

  test('阅读器章节列表的状态', () {
    expect(readerChapterStatus(const AsyncData(1), zh), '');
    expect(readerChapterStatus(const AsyncLoading<int>(), zh), '正在获取章节列表…');
    expect(
      readerChapterStatus(const AsyncError<int>('x', StackTrace.empty), zh),
      contains('加载失败'),
    );
  });
}

void _noop() {}
