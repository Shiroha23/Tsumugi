import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/library/history_page.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/features/library/open_item.dart';
import 'package:tsumugi/shared/download/download_repository.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../core/storage/test_database.dart';
import '../../tooltip_finder.dart';
import '../../support/l10n.dart';

LibraryItem item(String id, {MediaType type = MediaType.comic}) => LibraryItem(
  sourceId: 'com.example.comic',
  itemId: id,
  title: '作品 $id',
  mediaType: type,
);

void main() {
  late AppDatabase db;
  late LibraryRepository library;
  late HistoryRepository history;

  setUp(() {
    db = openTestDatabase();
    library = LibraryRepository(db);
    history = HistoryRepository(db);
  });
  tearDown(() => db.close());

  Future<void> pumpPage(
    WidgetTester tester, {
    OpenLibraryItem? open,
    Widget page = const LibraryPage(),
    Brightness? fluentBrightness,
    Size size = const Size(800, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          openItemProvider.overrideWithValue(open),
        ],
        child: fluentBrightness == null
            ? MaterialApp(home: page)
            : AppPlatformStyleScope(
                style: AppPlatformStyle.fluent,
                child: f.FluentApp(
                  theme: f.FluentThemeData(brightness: fluentBrightness),
                  home: page,
                ),
              ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 卸载页面，让 drift 的 stream 在测试结束前关闭。
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('收藏与继续卡片在原位替换骨架', (tester) async {
    final shelf = Completer<List<LibraryEntry>>();
    final recent = Completer<List<ItemProgress>>();
    final date = DateTime(2026);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          libraryEntriesProvider().overrideWith(
            (ref) => Stream.fromFuture(shelf.future),
          ),
          recentHistoryProvider(limit: 10)
              .overrideWith((ref) => Stream.fromFuture(recent.future)),
        ],
        child: const MaterialApp(home: LibraryPage()),
      ),
    );

    final placeholder = find.byType(SkeletonCover).first;
    final position = tester.getTopLeft(placeholder);
    final size = tester.getSize(placeholder);
    final card = find
        .byWidgetPredicate((widget) => widget is SkeletonBox && widget.card)
        .first;
    final cardPosition = tester.getTopLeft(card);
    final cardSize = tester.getSize(card);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    shelf.complete([
      LibraryEntry(item: item('a'), addedAt: date, updatedAt: date),
    ]);
    recent.complete([
      ItemProgress(
        item: item('b'),
        unitId: 'u1',
        unitTitle: '第 1 话',
        updatedAt: date,
      ),
    ]);
    await tester.pumpAndSettle();

    expect(find.byType(SkeletonBox), findsNothing);
    expect(find.text('作品 a'), findsOneWidget);
    expect(find.text('作品 b'), findsOneWidget);
    final recentCard = find.byKey(
      const ValueKey('continue-com.example.comic-b'),
    );
    expect(tester.getTopLeft(recentCard), cardPosition);
    expect(tester.getSize(recentCard), cardSize);
    final cover = find.descendant(
      of: find.byKey(const ValueKey('shelf-com.example.comic-a')),
      matching: find.byType(CoverImage),
    );
    expect(tester.getTopLeft(cover), position);
    expect(tester.getSize(cover), size);
    await unmount(tester);
  });

  testWidgets('Fluent 空收藏图标距内容区顶部 236', (tester) async {
    await pumpPage(tester, fluentBrightness: Brightness.light);
    final position = find.byType(FluentEmptyPosition);
    final icon = find.descendant(of: position, matching: find.byType(AppIcon));
    expect(tester.getSize(icon), const Size.square(48));
    expect(tester.getTopLeft(icon).dy - tester.getTopLeft(position).dy, 236);
    await unmount(tester);
  });

  testWidgets('Fluent 筛选后的空收藏也能在 Sliver 中定位', (tester) async {
    await tester.runAsync(() => library.add(item('a')));
    await pumpPage(tester, fluentBrightness: Brightness.light);
    await tester.tap(find.text('已下载'));
    await tester.pumpAndSettle();
    expect(find.text('收藏里还没有已下载的条目'), findsOneWidget);
    expect(find.byType(FluentEmptyPosition), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('Fluent 收藏切换类型时只滑动网格', (tester) async {
    await tester.runAsync(() async {
      await library.add(item('a'));
      await library.add(item('b', type: MediaType.novel));
      await history.recordProgress(item('c'), unitId: 'u1', unitTitle: '第 1 话');
    });
    await pumpPage(tester, fluentBrightness: Brightness.light);
    final selector = find.text('小说');
    final header = find.text('继续');
    final title = find.text('收藏');
    final stationary = [
      title,
      header,
      selector,
    ].map(tester.getTopLeft).toList();
    await tester.tap(selector);
    await tester.pump();
    final novel = find.text('作品 b');
    expect(novel.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 150));
    final entering = tester.getTopLeft(novel);
    await tester.pump(const Duration(milliseconds: 300));
    expect(entering - tester.getTopLeft(novel), const Offset(200, 0));
    expect([title, header, selector].map(tester.getTopLeft), stationary);
    expect(find.text('作品 a'), findsNothing);
    await unmount(tester);
  });

  testWidgets('Fluent 继续卡片保留封面占位，收藏选择栏不加粗', (tester) async {
    await tester.runAsync(() async {
      await library.add(item('a'));
      await history.recordProgress(item('b'), unitId: 'u1', unitTitle: '第 1 话');
    });
    for (final brightness in Brightness.values) {
      await pumpPage(tester, fluentBrightness: brightness);
      final content = find.byType(FluentContentCard);
      final card = tester.widget<f.Card>(
        find.descendant(of: content, matching: find.byType(f.Card)),
      );
      final colors = f.FluentTheme.of(tester.element(content)).resources;
      expect(card.backgroundColor, colors.cardBackgroundFillColorDefault);
      expect(card.borderColor, colors.cardStrokeColorDefault);
      expect(card.borderRadius, BorderRadius.circular(8));
      final cover = find.descendant(
        of: content,
        matching: find.byType(CoverImage),
      );
      expect(tester.getSize(cover), const Size.square(56));
      final fill = find.descendant(
        of: cover,
        matching: find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == colors.subtleFillColorSecondary,
        ),
      );
      expect(tester.getSize(fill), const Size.square(56));
      final icon = find.descendant(of: fill, matching: find.byType(Icon));
      expect(tester.getCenter(icon), tester.getCenter(fill));
      expect(
        DefaultTextStyle.of(tester.element(find.text('全部'))).style.fontWeight,
        FontWeight.w400,
      );
      expect(
        find.descendant(of: content, matching: find.byType(CustomPaint)),
        findsNothing,
      );
      await unmount(tester);
    }
  });

  testWidgets('没有收藏也没有历史：不显示「继续」，手机显示搜索入口', (tester) async {
    await pumpPage(tester, size: const Size(390, 844));
    expect(find.text('还没有收藏'), findsOneWidget);
    expect(find.text('继续'), findsNothing);
    expect(find.byKey(const ValueKey('search-entry')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('网格展示条目并按类型筛选', (tester) async {
    await tester.runAsync(() async {
      await library.add(item('a'));
      await library.add(item('b', type: MediaType.novel));
    });
    await pumpPage(tester);
    expect(find.text('作品 a'), findsOneWidget);
    expect(find.text('作品 b'), findsOneWidget);

    await tester.tap(find.widgetWithText(AppChoiceChip, '小说'));
    await tester.pumpAndSettle();
    expect(find.text('作品 a'), findsNothing);
    expect(find.text('作品 b'), findsOneWidget);

    // 只列书架中出现的类型，末尾是「已下载」。
    expect(
      tester
          .widgetList<AppChoiceChip>(find.byType(AppChoiceChip))
          .map((chip) => (chip.label as Text).data),
      ['全部', '漫画', '小说', '已下载'],
    );
    await unmount(tester);
  });

  testWidgets('「已下载」只列有已下载完成章节的条目', (tester) async {
    Future<void> unit(String itemId, String unitId, DownloadStatus status) => db
        .into(db.downloadUnits)
        .insert(
          DownloadUnitsCompanion.insert(
            sourceId: 'com.example.comic',
            itemId: itemId,
            unitId: unitId,
            title: unitId,
            groupName: '',
            unitIndex: 0,
            status: status.name,
            queueOrder: 0,
            updatedAt: DateTime(2026),
          ),
        );
    await tester.runAsync(() async {
      await library.add(item('a'));
      await library.add(item('b'));
      await library.add(item('c'));
      await unit('a', 'u1', DownloadStatus.done);
      await unit('b', 'u1', DownloadStatus.queued);
    });
    await pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('shelf-filter-downloaded')));
    await tester.pumpAndSettle();
    expect(find.text('作品 a'), findsOneWidget);
    expect(find.text('作品 b'), findsNothing, reason: '只排队、未完成');
    expect(find.text('作品 c'), findsNothing);

    await tester.tap(find.widgetWithText(AppChoiceChip, '全部'));
    await tester.pumpAndSettle();
    expect(find.text('作品 c'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('窄屏 + 放大字号时两行标题不溢出', (tester) async {
    await tester.runAsync(() async {
      for (final id in ['a', 'b', 'c']) {
        await library.add(
          LibraryItem(
            sourceId: 'com.example.comic',
            itemId: id,
            title: '一个很长很长很长很长很长很长很长的标题 $id',
            mediaType: MediaType.comic,
          ),
        );
      }
    });
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 740),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(home: LibraryPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('很长的标题'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('长按和右键都可取消收藏，直接移出并可撤销', (tester) async {
    await tester.runAsync(() => library.add(item('a')));
    await pumpPage(tester);

    await tester.longPress(find.text('作品 a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏'), findsOneWidget);
    expect(find.text('已取消收藏「作品 a」'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('作品 a'), findsOneWidget);
    expect(
      await tester.runAsync(() => library.contains('com.example.comic', 'a')),
      isTrue,
    );

    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.down(tester.getCenter(find.text('作品 a')));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsOneWidget);
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏'), findsOneWidget);
    expect(find.text('已取消收藏「作品 a」'), findsOneWidget);
    expect(
      await tester.runAsync(() => library.contains('com.example.comic', 'a')),
      isFalse,
    );
    await unmount(tester);
  });

  testWidgets('点击条目调用 openItemProvider；未接入时提示', (tester) async {
    await tester.runAsync(() => library.add(item('a')));
    final opened = <(LibraryItem, ItemProgress?)>[];
    await pumpPage(
      tester,
      open: (context, item, {progress}) => opened.add((item, progress)),
    );
    await tester.tap(find.text('作品 a'));
    await tester.pumpAndSettle();
    expect(opened.single.$1, item('a'));
    expect(opened.single.$2, isNull);
    await unmount(tester);

    await pumpPage(tester);
    await tester.tap(find.text('作品 a'));
    await tester.pumpAndSettle();
    expect(find.text('详情页暂不可用'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('「继续」列出最近历史：点击从进度继续，长按进入详情', (tester) async {
    await tester.runAsync(() async {
      await library.add(item('a'));
      await history.recordProgress(
        item('a'),
        unitId: 'c3',
        unitTitle: '第 3 话',
        page: 11,
        pageCount: 20,
      );
      await history.recordProgress(item('b'), unitId: 'c1', unitTitle: '第 1 话');
    });
    final opened = <(LibraryItem, ItemProgress?)>[];
    await pumpPage(
      tester,
      open: (context, item, {progress}) => opened.add((item, progress)),
    );
    expect(find.text('继续'), findsOneWidget);
    expect(find.text('全部历史'), findsOneWidget);
    final card = find.byKey(const ValueKey('continue-com.example.comic-a'));
    expect(
      find.descendant(of: card, matching: find.text('第 3 话 · 60%')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<AppProgressBar>(
            find.descendant(of: card, matching: find.byType(AppProgressBar)),
          )
          .value,
      closeTo(0.6, 1e-9),
    );
    // 「b」只在历史中、不在书架上，也出现在「继续」里。
    expect(
      find.byKey(const ValueKey('continue-com.example.comic-b')),
      findsOneWidget,
    );

    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(opened.last.$1, item('a'));
    expect(opened.last.$2?.unitId, 'c3');

    await tester.longPress(card);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看详情'));
    await tester.pumpAndSettle();
    expect(opened.last.$1, item('a'));
    expect(opened.last.$2, isNull);
    await unmount(tester);
  });

  testWidgets('历史页：空状态不显示清空按钮', (tester) async {
    await pumpPage(tester, page: const HistoryPage());
    expect(find.text('还没有阅读记录'), findsOneWidget);
    expect(findTooltip('清空历史'), findsNothing);
    await unmount(tester);
  });

  testWidgets('删除唯一一条历史后仍给出「撤销」', (tester) async {
    await tester.runAsync(
      () => history.recordProgress(
        item('a'),
        unitId: 'c3',
        unitTitle: '第 3 话',
        page: 11,
        pageCount: 20,
      ),
    );
    await pumpPage(tester, page: const HistoryPage());
    await tester.longPress(find.text('作品 a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除记录'));
    await tester.pumpAndSettle();
    expect(find.text('还没有阅读记录'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 3 话 · 第 12/20 页'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('历史页列出最近阅读与进度，可删除与清空', (tester) async {
    await tester.runAsync(() async {
      await history.recordProgress(
        item('a'),
        unitId: 'c3',
        unitTitle: '第 3 话',
        page: 11,
        pageCount: 20,
      );
      await history.recordProgress(item('b'), unitId: 'c1', unitTitle: '第 1 话');
    });
    final opened = <(LibraryItem, ItemProgress?)>[];
    await pumpPage(
      tester,
      open: (context, item, {progress}) => opened.add((item, progress)),
      page: const HistoryPage(),
    );

    expect(find.text('作品 a'), findsOneWidget);
    expect(find.textContaining('第 3 话 · 第 12/20 页'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);

    await tester.tap(find.text('作品 a'));
    await tester.pumpAndSettle();
    expect(opened.single.$2?.unitId, 'c3');

    Future<void> removeB() async {
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, '作品 b'),
          matching: findTooltip('更多'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除记录'));
      await tester.pumpAndSettle();
    }

    await removeB();
    expect(find.text('作品 b'), findsNothing);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('作品 b'), findsOneWidget);

    await tester.tap(findTooltip('清除全部历史'));
    await tester.pumpAndSettle();
    expect(find.text('清除全部历史？'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '清除'));
    await tester.pumpAndSettle();
    expect(find.text('还没有阅读记录'), findsOneWidget);
    await unmount(tester);
  });

  test('relativeTime', () {
    final now = DateTime(2026, 11, 12, 12);
    expect(relativeTime(now, now, zh), '刚刚');
    expect(
      relativeTime(now.subtract(const Duration(minutes: 5)), now, zh),
      '5 分钟前',
    );
    expect(
      relativeTime(now.subtract(const Duration(hours: 3)), now, zh),
      '3 小时前',
    );
    expect(
      relativeTime(now.subtract(const Duration(days: 2)), now, zh),
      '2 天前',
    );
    expect(relativeTime(DateTime(2026, 1, 2), now, zh), '2026-01-02');
  });
}
