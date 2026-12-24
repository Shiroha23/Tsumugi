import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/downloads/download_routes.dart';
import 'package:tsumugi/features/downloads/downloads_page.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

void main() {
  testWidgets('Fluent 下载列表使用历史行尺寸并限制进度条宽度', (tester) async {
    const source = 'com.example.download';
    final now = DateTime(2026, 12, 17);
    final items = [
      for (final title in ['下载中作品', '已下载作品'])
        DownloadItem(
          item: LibraryItem(
            sourceId: source,
            itemId: title,
            title: title,
            mediaType: MediaType.comic,
          ),
          detail: null,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    final units = [
      for (final (index, item) in items.indexed)
        DownloadUnit(
          sourceId: source,
          itemId: item.itemId,
          unitId: 'c1',
          title: '第一话',
          groupName: '',
          index: 0,
          status: index == 0 ? DownloadStatus.running : DownloadStatus.done,
          completedFiles: index + 1,
          totalFiles: 2,
          bytes: 1024,
          errorCode: null,
          queueOrder: index,
          updatedAt: now,
        ),
    ];
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.fluent,
      overrides: [
        downloadItemsProvider.overrideWith((ref) => Stream.value(items)),
        allDownloadUnitsProvider.overrideWith((ref) => Stream.value(units)),
        downloadTotalBytesProvider.overrideWith((ref) async => 1024),
        downloadFreeBytesProvider.overrideWith((ref) async => 3072),
      ],
    );
    await app.pump(tester, size: const Size(1600, 800));
    app.router.go(MeRoutes.downloads);
    await tester.pumpAndSettle();

    for (final item in items) {
      final row = find.widgetWithText(FluentCardRow, item.item.title);
      final cover = find.descendant(of: row, matching: find.byType(CoverImage));
      expect(tester.widget<FluentCardRow>(row).listRow, isTrue);
      expect(tester.getSize(row).height, 68);
      expect(tester.getSize(cover), const Size(36, 48));
      expect(
        tester.getRect(find.text(item.item.title)).left -
            tester.getRect(cover).right,
        16,
      );
    }
    final bar = find.descendant(
      of: find.widgetWithText(FluentCardRow, '下载中作品'),
      matching: find.byType(FluentProgressBar),
    );
    expect(tester.getSize(bar).width, 360);
    for (final title in ['正在下载', '已下载']) {
      expect(find.widgetWithText(FluentGroupHeading, title), findsOneWidget);
    }
    tester.view.physicalSize = const Size(500, 800);
    await tester.pumpAndSettle();
    expect(tester.getSize(bar).width, lessThan(360));
    expect(tester.getSize(bar).width, greaterThan(0));
    final storage = find.byKey(const ValueKey('download-storage-overview'));
    expect(
      find.descendant(of: storage, matching: find.text('已占用 1.0 KB · 共 2 部')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: storage, matching: find.text('磁盘剩余 3.0 KB')),
      findsOneWidget,
    );
    final storageBar = find.descendant(
      of: storage,
      matching: find.byType(FluentProgressBar),
    );
    expect(tester.widget<FluentProgressBar>(storageBar).value, .25);
    await app.dispose(tester);
  });

  testWidgets('Fluent 下载章节保留窗格并通过面包屑和标题栏返回', (tester) async {
    const channel = MethodChannel('tsumugi/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'backdrop' ? 'mica' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final app = _itemApp(AppPlatformStyle.fluent);
    await app.pump(
      tester,
      size: const Size(1600, 800),
      app: f.FluentApp.router(
        routerConfig: app.router,
        builder: (_, child) => ScaffoldMessenger(
          child: WindowFrame(router: app.router, child: child!),
        ),
      ),
    );
    app.router.go(MeRoutes.downloads);
    await tester.pumpAndSettle();

    final work = find.widgetWithText(FluentCardRow, _workTitle);
    await tester.tap(work);
    await tester.pumpAndSettle();

    const downloadsKey = ValueKey('sidebar-downloads');
    expect(find.byKey(downloadsKey), findsOneWidget);
    final pane = tester.widget<f.NavigationView>(find.byType(f.NavigationView));
    expect(pane.pane!.selectedItem.key, downloadsKey);
    final breadcrumb = find.byKey(const ValueKey('settings-breadcrumb'));
    final parent = find.descendant(of: breadcrumb, matching: find.text('下载'));
    expect(parent, findsOneWidget);
    expect(
      find.descendant(of: breadcrumb, matching: find.text(_workTitle)),
      findsOneWidget,
    );
    expect(find.widgetWithText(AppButton, '全部暂停'), findsOneWidget);
    expect(find.widgetWithText(AppButton, '删除全部'), findsOneWidget);

    final doneRow = find.widgetWithText(FluentCardRow, '第一话');
    expect(tester.widget<FluentCardRow>(doneRow).listRow, isTrue);
    expect(tester.widget<FluentCardRow>(doneRow).onPressed, isNotNull);
    expect(tester.getSize(doneRow).height, 68);
    expect(tester.getSize(doneRow).width, lessThanOrEqualTo(900));
    expect(tester.getTopLeft(doneRow).dx, tester.getTopLeft(breadcrumb).dx);
    expect(
      find.descendant(of: doneRow, matching: find.text('已下载 · 1.0 KB')),
      findsOneWidget,
    );
    final delete = find.descendant(
      of: doneRow,
      matching: find.widgetWithIcon(f.IconButton, f.WindowsIcons.cancel),
    );
    expect(tester.getSize(delete), const Size(32, 32));

    final runningRow = find.widgetWithText(FluentCardRow, '第二话');
    expect(tester.widget<FluentCardRow>(runningRow).onPressed, isNull);
    final pause = find.descendant(
      of: runningRow,
      matching: find.widgetWithText(AppButton, '暂停'),
    );
    expect(tester.widget<AppButton>(pause).variant, AppButtonVariant.secondary);
    final progress = find.descendant(
      of: runningRow,
      matching: find.byType(FluentProgressBar),
    );
    expect(tester.getSize(progress).width, 360);

    await tester.tap(parent);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.downloads);
    expect(find.byType(DownloadsPage), findsOneWidget);
    expect(breadcrumb, findsNothing);

    // 旧地址也进入外壳，直接打开后仍可用标题栏返回下载列表。
    app.router.go(DownloadRoutes.item(_source, _itemId));
    await tester.pumpAndSettle();
    expect(doneRow, findsOneWidget);
    expect(app.router.canPop(), isTrue);
    await tester.tap(find.widgetWithIcon(f.IconButton, f.WindowsIcons.back));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.downloads);
    expect(breadcrumb, findsNothing);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Fluent 下载章节很多时只构建可见的行', (tester) async {
    final app = _itemApp(AppPlatformStyle.fluent, chapters: 500);
    await app.pump(tester, size: const Size(1280, 800));
    app.router.go(DownloadRoutes.item(_source, _itemId, inShell: true));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FluentCardRow, '第一话'), findsOneWidget);
    // 视口高 800、行高 68：只应构建可见行与少量缓存行，而不是全部 500 行。
    expect(find.byType(FluentCardRow).evaluate().length, lessThan(40));
    expect(find.widgetWithText(FluentCardRow, '第 400 话'), findsNothing);
    final list = tester.element(
      find
          .ancestor(
            of: find.widgetWithText(FluentCardRow, '第一话'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // 每行 68 加行距 4：跳到第 400 行附近，它才被构建出来。
    ((list as StatefulElement).state as ScrollableState).position.jumpTo(
      399 * 72.0,
    );
    await tester.pump();
    expect(find.widgetWithText(FluentCardRow, '第 400 话'), findsOneWidget);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Android 下载列表：存储卡、分组、暂停按钮与空状态', (tester) async {
    const source = 'com.example.download';
    final now = DateTime(2026, 12, 17);
    DownloadItem item(String title) => DownloadItem(
      item: LibraryItem(
        sourceId: source,
        itemId: title,
        title: title,
        mediaType: MediaType.comic,
      ),
      detail: null,
      createdAt: now,
      updatedAt: now,
    );
    DownloadUnit unit(String title, int i, DownloadStatus status) =>
        DownloadUnit(
          sourceId: source,
          itemId: title,
          unitId: 'c$i',
          title: '第 $i 话',
          groupName: '',
          index: i,
          status: status,
          completedFiles: 1,
          totalFiles: 2,
          bytes: 1024,
          errorCode: null,
          queueOrder: i,
          updatedAt: now,
        );
    const names = ['下载中作品', '已下载作品', '已暂停作品'];
    var empty = false;
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.material,
      overrides: [
        downloadItemsProvider.overrideWith(
          (ref) => Stream.value([if (!empty) ...names.map(item)]),
        ),
        allDownloadUnitsProvider.overrideWith(
          (ref) => Stream.value([
            if (!empty) ...[
              unit(names[0], 1, DownloadStatus.done),
              unit(names[0], 2, DownloadStatus.running),
              unit(names[1], 1, DownloadStatus.done),
              unit(names[2], 1, DownloadStatus.paused),
            ],
          ]),
        ),
        downloadTotalBytesProvider.overrideWith((ref) async => 1024),
        downloadFreeBytesProvider.overrideWith((ref) async => 3072),
      ],
    );
    app.router.go(MeRoutes.downloads);
    await app.pump(tester, size: const Size(390, 900));
    await tester.pumpAndSettle();
    // 源还没安装：保留下来的下载标出「源已删除」。
    expect(find.text('源已删除 · 1 话 · 1.0 KB'), findsOneWidget);
    await app.install(tester, [fakeManifestJson(source)]);
    await tester.pumpAndSettle();
    expect(find.textContaining('源已删除'), findsNothing);

    final storage = find.byKey(const ValueKey('download-storage-overview'));
    Finder inStorage(Finder f) => find.descendant(of: storage, matching: f);
    expect(inStorage(find.text('已占用 1.0 KB · 共 3 部')), findsOneWidget);
    expect(inStorage(find.text('剩余 3.0 KB')), findsOneWidget);
    expect(
      tester
          .widget<AppProgressBar>(inStorage(find.byType(AppProgressBar)))
          .value,
      .25,
    );
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('正在下载'), lessThan(y(names[0])));
    expect(y(names[0]), lessThan(y('已下载')));
    expect(y('已下载'), lessThan(y(names[1])));
    expect(y(names[1]), lessThan(y('未完成')));
    expect(y('未完成'), lessThan(y(names[2])));

    Finder row(String name) => find.widgetWithText(AppListTile, name);
    final active = find.descendant(
      of: row(names[0]),
      matching: find.byType(AppProgressBar),
    );
    // 已完成 1 话，另一话完成一半：(1 + 0.5) / 2。
    expect(tester.widget<AppProgressBar>(active).value, .75);
    expect(find.text('下载中 · 已完成 1/2 话'), findsOneWidget);
    expect(
      find.descendant(of: row(names[0]), matching: findTooltip('暂停')),
      findsOneWidget,
    );
    expect(find.text('1 话 · 1.0 KB'), findsOneWidget);
    expect(findTooltip('全部暂停'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('Android「我的」读取下载时不误报「还没有下载」', (tester) async {
    final items = StreamController<List<DownloadItem>>();
    addTearDown(items.close);
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.material,
      overrides: [downloadItemsProvider.overrideWith((ref) => items.stream)],
    );
    await app.pump(tester, size: const Size(390, 800));
    app.router.go(MeRoutes.root);
    await tester.pumpAndSettle();
    expect(find.text('正在统计…'), findsOneWidget);
    expect(find.text('还没有下载'), findsNothing);
    items.add(const []);
    await tester.pumpAndSettle();
    expect(find.text('还没有下载'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('Android 停留在「我的」时，下载完成后重新统计占用', (tester) async {
    final now = DateTime(2026, 12, 17);
    DownloadUnit unit(DownloadStatus status) => DownloadUnit(
      sourceId: 'com.example.download',
      itemId: 'item',
      unitId: 'c1',
      title: '第 1 话',
      groupName: '',
      index: 1,
      status: status,
      completedFiles: 1,
      totalFiles: 2,
      bytes: 1024,
      errorCode: null,
      queueOrder: 1,
      updatedAt: now,
    );
    final units = StreamController<List<DownloadUnit>>();
    addTearDown(units.close);
    var total = 1024;
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.material,
      overrides: [
        downloadItemsProvider.overrideWith(
          (ref) => Stream.value([
            DownloadItem(
              item: const LibraryItem(
                sourceId: 'com.example.download',
                itemId: 'item',
                title: '虚构作品',
                mediaType: MediaType.comic,
              ),
              detail: null,
              createdAt: now,
              updatedAt: now,
            ),
          ]),
        ),
        allDownloadUnitsProvider.overrideWith((ref) => units.stream),
        downloadTotalBytesProvider.overrideWith((ref) async => total),
      ],
    );
    units.add([unit(DownloadStatus.running)]);
    app.router.go(MeRoutes.root);
    await app.pump(tester);
    await tester.pumpAndSettle();
    expect(find.text('已下载 1 部 · 占用 1.0 KB'), findsOneWidget);

    total = 2048;
    units.add([unit(DownloadStatus.done)]);
    await tester.pumpAndSettle();
    expect(find.text('已下载 1 部 · 占用 2.0 KB'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('Android 没有下载时说明怎样开始下载', (tester) async {
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.material,
      overrides: [
        downloadItemsProvider.overrideWith((ref) => Stream.value([])),
        allDownloadUnitsProvider.overrideWith((ref) => Stream.value([])),
        downloadTotalBytesProvider.overrideWith((ref) async => 0),
      ],
    );
    app.router.go(MeRoutes.downloads);
    await app.pump(tester);
    await tester.pumpAndSettle();
    expect(find.text('还没有下载'), findsOneWidget);
    expect(findTooltip('全部暂停'), findsNothing);
    expect(findTooltip('更多'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('Android 下载章节继续使用 AppListTile', (tester) async {
    final app = _itemApp(AppPlatformStyle.material);
    await app.pump(tester, size: const Size(400, 800));
    app.router.go(DownloadRoutes.item(_source, _itemId, inShell: true));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppListTile, '第一话'), findsOneWidget);
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

const _source = 'com.example.download';
const _itemId = 'https://example.com/comics/1';
const _workTitle = '测试作品';

AppHarness _itemApp(AppPlatformStyle style, {int chapters = 2}) {
  final now = DateTime(2026, 12, 17);
  final item = DownloadItem(
    item: const LibraryItem(
      sourceId: _source,
      itemId: _itemId,
      title: _workTitle,
      mediaType: MediaType.comic,
    ),
    detail: null,
    createdAt: now,
    updatedAt: now,
  );
  final units = [
    for (final (index, title) in [
      '第一话',
      '第二话',
      for (var i = 3; i <= chapters; i++) '第 $i 话',
    ].indexed)
      DownloadUnit(
        sourceId: _source,
        itemId: _itemId,
        unitId: 'c$index',
        title: title,
        groupName: '',
        index: index,
        status: index == 0 ? DownloadStatus.done : DownloadStatus.running,
        completedFiles: 2 - index,
        totalFiles: 2,
        bytes: 1024,
        errorCode: null,
        queueOrder: index,
        updatedAt: now,
      ),
  ];
  return AppHarness(
    FakeFactory(),
    style: style,
    overrides: [
      downloadItemsProvider.overrideWith((ref) => Stream.value([item])),
      downloadItemProvider(
        _source,
        _itemId,
      ).overrideWith((ref) => Stream.value(item)),
      downloadUnitsProvider(
        _source,
        _itemId,
      ).overrideWith((ref) => Stream.value(units)),
      allDownloadUnitsProvider.overrideWith((ref) => Stream.value(units)),
      downloadTotalBytesProvider.overrideWith((ref) async => 1024),
      downloadFreeBytesProvider.overrideWith((ref) async => null),
    ],
  );
}
