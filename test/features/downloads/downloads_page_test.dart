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
