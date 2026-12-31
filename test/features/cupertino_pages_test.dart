import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoAlertDialog, CupertinoDialogAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/text/app_text.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/sources/sources_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_large_title.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/empty_state.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/repository/providers.dart';
import 'package:tsumugi/sources/source.dart';

import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';
import 'app_harness.dart';

const _phone = Size(390, 844);
const _url = 'https://repo.example.com/index.json';

RepositoryEntry _entry(
  String id,
  String name, {
  MediaType type = MediaType.comic,
  bool nsfw = false,
  int apiVersion = 1,
}) => RepositoryEntry(
  id: 'com.example.$id',
  name: name,
  type: type,
  version: '1.0.0',
  apiVersion: apiVersion,
  url: Uri.parse('https://repo.example.com/$id.json'),
  sha256: '0' * 64,
  lang: 'zh',
  nsfw: nsfw,
);

final _repository = SubscribedRepository(
  url: _url,
  name: '示例仓库',
  addedAt: DateTime(2026),
  lastError: RepositoryErrorKind.network,
  lastErrorMessage: const AppText.raw('无法连接'),
  index: RepositoryIndex(
    url: Uri.parse(_url),
    repoVersion: 1,
    name: '示例仓库',
    rawJson: '',
    sha256: '0' * 64,
    entries: [
      _entry('a', '漫画甲'),
      _entry('b', '漫画乙', nsfw: true),
      _entry('c', '小说丙', type: MediaType.novel),
      _entry('d', '新版丁', apiVersion: 99),
    ],
  ),
);

class _FakeDownloads extends Fake implements DownloadManager {
  final deleted = <String>[];

  @override
  final DownloadRepository repository = _FakeDownloadRepository();

  @override
  Future<void> deleteSource(String sourceId) async => deleted.add(sourceId);
}

class _FakeDownloadRepository extends Fake implements DownloadRepository {
  @override
  Future<bool> hasSource(String sourceId) async => true;
}

/// iOS 各页的内容区（docs/design/ios.md §5）。
void main() {
  AppHarness harness([FakeSource Function(SourceManifest)? build]) =>
      AppHarness(
        FakeFactory(build ?? FakeSource.new),
        style: AppPlatformStyle.cupertino,
      );

  testWidgets('历史：左滑删除单条，删完为空状态', (tester) async {
    final app = harness();
    await tester.runAsync(
      () => app.container
          .read(historyRepositoryProvider)
          .recordProgress(
            const LibraryItem(
              sourceId: 'com.example.a',
              itemId: '1',
              title: '星之栖处',
              mediaType: MediaType.comic,
            ),
            unitId: 'c1',
            unitTitle: '第 1 话',
          ),
    );
    app.router.go(MeRoutes.history);
    await app.pump(tester, size: _phone);
    expect(find.text('今天'), findsOneWidget);
    // 带返回按钮的页，标题在导航栏中间（ios.md §3.2）。
    expect(tester.getCenter(find.text('历史')).dx, 195);
    expect(find.byType(CupertinoLargeTitlePage), findsNothing);
    expect(find.text('清除'), findsOneWidget);
    expect(tester.getSize(find.byType(CupertinoGroupRow)).height, 72);
    await tester.drag(find.text('星之栖处'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('星之栖处'), findsNothing);
    expect(find.byType(CupertinoStatusView), findsOneWidget);
    expect(find.text('还没有阅读记录'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('键盘弹出时，同步页最下面的输入框仍在键盘上方', (tester) async {
    final app = harness();
    app.router.go(MeRoutes.sync);
    await app.pump(tester, size: const Size(390, 700));
    addTearDown(tester.view.resetViewInsets);
    final field = find.byType(EditableText).last;
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pump();
    tester.view.viewInsets = FakeViewPadding(
      bottom: 336 * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(field).bottom, lessThanOrEqualTo(700 - 336));
    await app.dispose(tester);
  });

  testWidgets('标签栏保留时，长列表能完整滚到它上方', (tester) async {
    final app = harness();
    await tester.runAsync(() async {
      for (var i = 0; i < 20; i++) {
        await app.container
            .read(historyRepositoryProvider)
            .recordProgress(
              LibraryItem(
                sourceId: 'com.example.a',
                itemId: '$i',
                title: '作品$i',
                mediaType: MediaType.comic,
              ),
              unitId: 'c1',
              unitTitle: '第 1 话',
            );
      }
    });
    app.router.go(MeRoutes.history);
    await app.pump(tester, size: _phone);
    await tester.fling(
      find.byType(CustomScrollView).hitTestable(),
      const Offset(0, -3000),
      8000,
    );
    await tester.pumpAndSettle();
    final last = tester.getRect(find.byType(CupertinoGroupRow).last);
    final bar = tester.getRect(find.byType(AppNavigationBar));
    expect(last.bottom, lessThanOrEqualTo(bar.top));
    expect(last.bottom, greaterThan(bar.top - 120));
    await app.dispose(tester);
  });

  testWidgets('源管理：开关、长按拖动排序、左滑删除要确认', (tester) async {
    final app = harness();
    await app.install(tester, [
      fakeManifestJson('com.example.a', name: '源甲'),
      fakeManifestJson('com.example.b', name: '源乙'),
      fakeManifestJson('com.example.c', name: '源丙'),
    ]);
    app.router.go(SourcesRoutes.manage);
    await app.pump(tester, size: _phone);
    Future<List<String>> ids() async => [
      for (final s in await app.registry.getAll()) s.name,
    ];
    await tester.tap(find.byType(AppSwitch).first);
    await tester.pumpAndSettle();
    expect((await app.registry.getAll()).first.enabled, isFalse);
    expect(find.textContaining('已停用'), findsOneWidget);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('源甲')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 14));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(await ids(), ['源乙', '源丙', '源甲']);

    await tester.drag(find.text('源乙'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('确定删除「源乙」吗？此操作不可撤销。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await ids(), hasLength(3));
    await tester.drag(find.text('源乙'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '删除'));
    await tester.pumpAndSettle();
    expect(await ids(), ['源丙', '源甲']);
    expect(find.text('源乙'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('源管理：确认框打开时列表重建，仍按所选删除下载', (tester) async {
    final manager = _FakeDownloads();
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.cupertino,
      overrides: [downloadManagerProvider.overrideWithValue(manager)],
    );
    await app.install(tester, [
      fakeManifestJson('com.example.a', name: '源甲'),
      fakeManifestJson('com.example.b', name: '源乙'),
    ]);
    app.router.go(SourcesRoutes.manage);
    await app.pump(tester, size: _phone);
    await tester.drag(find.text('源甲'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    // 警告框只有文字和按钮，两种删法各一个按钮（ios.md §4.7）。
    expect(find.byType(CupertinoDialogAction), findsNWidgets(3));
    expect(
      find.descendant(
        of: find.byType(CupertinoAlertDialog),
        matching: find.byType(AppSwitch),
      ),
      findsNothing,
    );
    await tester.runAsync(
      () => app.registry.setEnabled('com.example.b', false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除源和下载'));
    await tester.pumpAndSettle();
    expect(manager.deleted, ['com.example.a']);
    expect(find.text('源甲'), findsNothing);

    await tester.drag(find.text('源乙'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('源乙'), findsOneWidget);
    await tester.drag(find.text('源乙'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除源，保留下载'));
    await tester.pumpAndSettle();
    expect(manager.deleted, ['com.example.a']);
    expect(find.text('源乙'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('源启动台：分段筛选，仅支持搜索的源单独一页', (tester) async {
    final app = harness();
    await app.install(tester, [
      fakeManifestJson('com.example.a', name: '漫画源', explore: true),
      fakeManifestJson(
        'com.example.b',
        name: '小说源',
        type: MediaType.novel,
        explore: true,
      ),
      fakeManifestJson('com.example.c', name: '搜索源'),
    ]);
    app.router.go(SourcesRoutes.launcher);
    await app.pump(tester, size: _phone);
    await tester.tap(find.text('小说'));
    await tester.pumpAndSettle();
    expect(find.text('漫画源'), findsNothing);
    expect(find.text('小说源'), findsOneWidget);
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅支持搜索'));
    await tester.pumpAndSettle();
    expect(find.text('搜索源'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('没有源时的空状态', (tester) async {
    final app = harness();
    app.router.go(SourcesRoutes.launcher);
    await app.pump(tester, size: _phone);
    expect(find.text('还没有启用的源'), findsOneWidget);
    await tester.tap(find.text('浏览规则仓库'));
    await tester.pumpAndSettle();
    expect(find.text('还没有订阅任何仓库'), findsOneWidget);
    expect(find.text('添加仓库'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('规则仓库：失败原因、左滑退订要确认，仓库内按菜单与名称筛选', (tester) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.cupertino,
      overrides: [
        subscribedRepositoriesProvider.overrideWith(
          (_) => Stream.value([_repository]),
        ),
      ],
    );
    app.router.go(SourcesRoutes.manage);
    await app.pump(tester, size: _phone);
    await tester.tap(findTooltip('规则仓库'));
    await tester.pumpAndSettle();
    expect(find.text('检查失败：无法连接'), findsOneWidget);
    await tester.drag(find.text('示例仓库'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('确定退订「示例仓库」'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('示例仓库'));
    await tester.pumpAndSettle();
    expect(find.text('4 个源'), findsOneWidget);
    expect(find.text('安装'), findsNWidgets(3));
    expect(find.text('不可用'), findsOneWidget);
    expect(find.text('需要更新的客户端'), findsOneWidget);
    await tester.tap(findTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐藏 NSFW'));
    await tester.pumpAndSettle();
    expect(find.text('3 个源 · 隐藏 NSFW'), findsOneWidget);
    await tester.tap(findTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('漫画').last);
    await tester.pumpAndSettle();
    expect(find.text('2 个源 · 漫画 · 隐藏 NSFW'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('repository-filter')),
      '甲',
    );
    await tester.pumpAndSettle();
    expect(find.text('漫画甲'), findsOneWidget);
    expect(find.text('新版丁'), findsNothing);
    // 窗口变宽后，搜索框换到导航栏右侧，文字还在。
    tester.view.physicalSize = const Size(1180, 820);
    await tester.pumpAndSettle();
    final field = tester.getRect(
      find.byKey(const ValueKey('repository-filter')),
    );
    expect(field.top, lessThan(60));
    expect(field.right, greaterThan(1000));
    expect(find.text('甲'), findsOneWidget);
    expect(find.text('新版丁'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('搜索：默认全部类型，各源独立显示状态，没有结果的源折叠', (tester) async {
    final app = harness(
      (m) => FakeSource(
        m,
        onSearch: (_, _) async => switch (m.id) {
          'com.example.a' => const PageResult(
            items: [SearchItem(id: '1', title: '星之栖处')],
            hasMore: false,
          ),
          'com.example.b' => throw const SourceException(
            SourceErrorCode.challenge,
          ),
          'com.example.c' => throw const SourceException(
            SourceErrorCode.http,
            null,
            502,
          ),
          _ => const PageResult(items: [], hasMore: false),
        },
      ),
    );
    await app.install(tester, [
      fakeManifestJson('com.example.a', name: '源甲'),
      fakeManifestJson('com.example.b', name: '源乙'),
      fakeManifestJson('com.example.c', name: '源丙'),
      fakeManifestJson('com.example.d', name: '源丁', type: MediaType.novel),
    ]);
    app.router.go('/search');
    await app.pump(tester, size: _phone);
    expect(find.text('输入关键词后，各个源的结果会分别列出。'), findsOneWidget);
    // 高 44 的胶囊，没有描边；空状态的图标与它隔开 96。
    final field = find.byKey(const ValueKey('search-field'));
    expect(tester.getSize(field).height, 44);
    expect(
      tester.getTopLeft(find.byIcon(Icons.search_rounded).last).dy -
          tester.getBottomLeft(field).dy,
      greaterThanOrEqualTo(96),
    );
    await tester.enterText(find.byKey(const ValueKey('search-field')), '星');
    await tester.pump();
    final clear = find.bySemanticsLabel('清除文本');
    expect(clear, findsOneWidget);
    await tester.tap(clear);
    await tester.pump();
    expect(clear, findsNothing);
    await tester.enterText(field, '星');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('星之栖处'), findsOneWidget);
    expect(find.text('需要在网页中完成验证'), findsOneWidget);
    expect(find.textContaining('加载失败：'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.text('去验证'));
    await tester.pumpAndSettle();
    expect(app.verification.calls, ['com.example.b']);
    expect(find.text('源丁'), findsNothing);
    await tester.tap(find.text('1 个源没有结果'));
    await tester.pumpAndSettle();
    expect(find.text('源丁'), findsOneWidget);
    await tester.tap(find.text('漫画'));
    await tester.pumpAndSettle();
    expect(find.text('1 个源没有结果'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('滚动内容里的空状态也空出上方的距离', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: ListView(
          children: const [
            CupertinoStatusView(icon: Icons.search, title: '空', top: 64),
          ],
        ),
      ),
    );
    expect(tester.getTopLeft(find.byIcon(Icons.search)).dy, 64);
  });

  testWidgets('空状态在屏幕顶到底部按钮之间居中，太高时从区域顶部开始', (tester) async {
    Future<void> pump(Size size, String description) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: Padding(
            padding: const EdgeInsets.only(top: 100),
            child: CupertinoStatusView(
              icon: Icons.search,
              title: '空',
              description: description,
              areaTop: 100,
              primary: CupertinoActionButton(
                label: '导入',
                style: CupertinoActionStyle.prominent,
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
    }

    await pump(_phone, '说明');
    final top = tester.getTopLeft(find.byIcon(Icons.search)).dy;
    final bottom = tester.getBottomLeft(find.text('说明')).dy;
    final button = find.ancestor(
      of: find.text('导入'),
      matching: find.byType(CupertinoActionButton),
    );
    expect((top + bottom) / 2, tester.getTopLeft(button).dy / 2);

    await pump(const Size(390, 500), '说明' * 60);
    expect(tester.getTopLeft(find.byIcon(Icons.search)).dy, 100);
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索：没有已启用的源时，按钮直接打开源管理', (tester) async {
    final app = harness();
    app.router.go('/search?q=x');
    await app.pump(tester, size: _phone);
    expect(find.text('没有已启用的源'), findsOneWidget);
    await tester.tap(find.text('管理源'));
    await tester.pumpAndSettle();
    expect(find.byType(SourcesPage), findsOneWidget);
    // 在搜索里推入，返回仍是搜索。
    expect(app.router.state.uri.path, '/search');
    await app.dispose(tester);
  });

  testWidgets('WebDAV：填了地址才能测试，修改后才出现「保存」', (tester) async {
    final app = harness();
    app.router.go(MeRoutes.sync);
    await app.pump(tester, size: _phone);
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('立即同步'), findsNothing);
    expect(find.text('保存'), findsNothing);
    CupertinoGroupRow testRow() =>
        tester.widget(find.widgetWithText(CupertinoGroupRow, '测试连接'));
    expect(testRow().enabled, isFalse);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('sync-url')),
        matching: find.byType(EditableText),
      ),
      'https://dav.example.com/',
    );
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsOneWidget);
    expect(testRow().enabled, isTrue);
    // 只有正在输入的那一行末尾有清除按钮。
    final url = find.byKey(const ValueKey('sync-url'));
    expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
    expect(tester.getSize(url).height, 52);
    // 点在图标上方的空白也算点它。
    final box = tester.getRect(find.byIcon(Icons.cancel_rounded));
    await tester.tapAt(Offset(box.center.dx, tester.getRect(url).top + 4));
    await tester.pumpAndSettle();
    expect(find.text('https://dav.example.com/'), findsOneWidget);
    expect(testRow().enabled, isFalse);
    await app.dispose(tester);
  });
}
