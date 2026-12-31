import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/comic/reader/comic_reader_page.dart';
import 'package:tsumugi/features/comic/reader/reader_preferences.dart';
import 'package:tsumugi/features/comic/reader/reader_providers.dart';
import 'package:tsumugi/features/comic/reader/reader_route.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/image/source_image_loader.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source.dart';

import '../../../core/storage/test_database.dart';
import '../../../shared/image/image_fakes.dart';
import '../../../tooltip_finder.dart';
import '../../../support/l10n.dart';

const _sourceId = 'com.example.comic';
const _itemId = '/comic/book/1';

/// 虚构漫画：3 章，每章若干页（图片地址都在 img.example.com）。
class FakeComicSource implements Source {
  FakeComicSource({this.failFirstContent = false});

  bool failFirstContent;
  bool failFirstDetail = false;
  final contentCalls = <String>[];
  int detailCalls = 0;

  static const chapters = {
    'c1': ('第1话', 3),
    'c2': ('第2话', 2),
    'c3': ('第3话', 4),
  };

  @override
  SourceManifest get manifest => throw UnimplementedError();

  @override
  Future<Detail> detail(String id) async {
    detailCalls++;
    if (failFirstDetail) {
      failFirstDetail = false;
      throw const SourceException(SourceErrorCode.network, '超时');
    }
    return Detail(
      id: id,
      title: '虚构漫画',
      units: [
        for (final MapEntry(:key, :value) in chapters.entries)
          Unit(id: key, title: value.$1),
      ],
    );
  }

  @override
  Future<MediaContent> content(String unitId) async {
    contentCalls.add(unitId);
    if (failFirstContent) {
      failFirstContent = false;
      throw const SourceException(SourceErrorCode.network, '连接失败');
    }
    final count = chapters[unitId]!.$2;
    return ComicContent(
      images: [
        for (var i = 1; i <= count; i++)
          ImageRef(url: 'http://img.example.com/pages/$unitId-$i.png'),
      ],
    );
  }

  @override
  Future<AppDataResult> appData(AppDataRequest request) async =>
      throw const SourceException(SourceErrorCode.unsupported);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeComicSource source;
  late MemoryReaderPreferencesStore prefs;
  late FakeImageClient images;
  late List<ComicReadingProgress> progress;
  late AppDatabase db;

  setUp(() {
    db = openTestDatabase();
    source = FakeComicSource();
    prefs = MemoryReaderPreferencesStore();
    images = FakeImageClient((_) => png1x1);
    progress = [];
  });
  tearDown(() => db.close());

  Future<void> open(
    WidgetTester tester, {
    ReaderMode mode = ReaderMode.leftToRight,
    bool autoNext = false,
    String unitId = 'c1',
    int initialPage = 0,
    bool fluent = false,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    prefs.value = ReaderPreferences(mode: mode, autoNextChapter: autoNext);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 阅读器先查下载记录（未下载时从源读取）。
          appDatabaseProvider.overrideWithValue(db),
          comicReaderSourceProvider(_sourceId).overrideWith((ref) => source),
          readerPreferencesStoreProvider.overrideWithValue(prefs),
          sourceImageLoaderProvider.overrideWithValue(
            SourceImageLoader(httpClientFor: (_) => images),
          ),
          comicReaderProgressSinkProvider.overrideWithValue(progress.add),
        ],
        child: MaterialApp(
          localizationsDelegates: const [f.FluentLocalizations.delegate],
          theme: ThemeData(platform: platform),
          builder: (_, child) => fluent
              ? AppPlatformStyleScope(
                  style: AppPlatformStyle.fluent,
                  child: f.FluentTheme(
                    data: f.FluentThemeData(),
                    child: child!,
                  ),
                )
              : child!,
          home: ComicReaderPage(
            sourceId: _sourceId,
            itemId: _itemId,
            unitId: unitId,
            initialPage: initialPage,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await settle(tester);
  }

  /// 图片在 FakeAsync 中不会完成解码，页面一直有进度动画，所以不用 pumpAndSettle。
  Future<void> tapAt(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
    await settle(tester);
  }

  Size screen(WidgetTester tester) =>
      tester.view.physicalSize / tester.view.devicePixelRatio;

  ComicReadingProgress last() => progress.last;

  Future<void> wheel(WidgetTester tester, Offset at, double dy) async {
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: at,
        scrollDelta: Offset(0, dy),
      ),
    );
    await settle(tester);
  }

  testWidgets('Fluent 漫画阅读器底色与控制条顺序', (tester) async {
    await open(tester, unitId: 'c2', fluent: true);
    await tapAt(tester, screen(tester).center(Offset.zero));
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      const Color(0xFF1C1C1C),
    );
    final controls = [
      find.widgetWithText(AppButton, '上一章'),
      find.text('1 / 2'),
      find.byType(AppSlider),
      find.widgetWithText(AppButton, '下一章'),
      find.byType(VerticalDivider),
      find.text(ReaderMode.leftToRight.label(zh)),
    ];
    final positions = [
      for (final control in controls) tester.getRect(control).left,
    ];
    expect(positions, orderedEquals([...positions]..sort()));
    for (final label in ['上一章', '下一章']) {
      final button = tester.widget<f.HyperlinkButton>(
        find.widgetWithText(f.HyperlinkButton, label),
      );
      expect(button.style?.foregroundColor?.resolve({}), Colors.white);
    }
    await tester.pumpWidget(const SizedBox());
  });

  group('Fluent 翻页菜单', () {
    final menu = find.byType(AppMenuButton<Object>);
    const readingArea = Offset(400, 250);

    Future<void> click(
      WidgetTester tester,
      TestGesture mouse,
      Offset position,
    ) async {
      await mouse.moveTo(position);
      await tester.pump();
      await mouse.down(position);
      await mouse.up();
      await settle(tester);
    }

    Future<TestGesture> openWithMouse(WidgetTester tester) async {
      await open(tester, fluent: true);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: readingArea);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(readingArea + const Offset(1, 0));
      await tester.pump();
      return mouse;
    }

    Future<void> select(
      WidgetTester tester,
      TestGesture mouse,
      String label, {
      bool wait = false,
    }) async {
      await click(tester, mouse, tester.getCenter(menu));
      final item = find.text(label);
      expect(item, findsOneWidget);
      await mouse.moveTo(tester.getCenter(item));
      if (wait) {
        await tester.pump(const Duration(seconds: 4));
        expect(menu, findsOneWidget);
      }
      await click(tester, mouse, tester.getCenter(item));
    }

    testWidgets('鼠标选择翻页方式、保留中间页并恢复键盘翻页', (tester) async {
      final mouse = await openWithMouse(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().pageIndex, 1);

      Future<void> switchMode(ReaderMode mode, {bool wait = false}) async {
        final before = last().pageIndex;
        await select(tester, mouse, mode.label(zh), wait: wait);
        expect(prefs.value.mode, mode);
        expect(last().pageIndex, before);
        if (mode.isPaged) {
          final pages = tester.widget<PageView>(find.byType(PageView));
          expect(pages.reverse, mode == ReaderMode.rightToLeft);
          expect(pages.controller!.page, before);
        } else {
          final list = tester.widget<ListView>(find.bySubtype<ListView>());
          expect(list.controller!.offset, greaterThan(0));
        }
      }

      await switchMode(ReaderMode.rightToLeft);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(last().pageIndex, 2);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().pageIndex, 1);
      await switchMode(ReaderMode.vertical, wait: true);
      await wheel(tester, readingArea, -10000);
      expect(last().pageIndex, 0);
      await wheel(tester, readingArea, 650);
      expect(last().pageIndex, 1);
      await switchMode(ReaderMode.leftToRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().pageIndex, 2);
      await switchMode(ReaderMode.vertical);
      await switchMode(ReaderMode.rightToLeft);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().pageIndex, 1);
      await switchMode(ReaderMode.leftToRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().pageIndex, 2);

      await select(tester, mouse, '自动进入下一章');
      expect(prefs.value.autoNextChapter, isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().unitId, 'c2');
    });

    testWidgets('Esc 和点击外部关闭菜单后恢复焦点和隐藏规则', (tester) async {
      final mouse = await openWithMouse(tester);
      await click(tester, mouse, tester.getCenter(menu));
      await tester.pump(const Duration(seconds: 4));
      expect(menu, findsOneWidget);
      await key(tester, LogicalKeyboardKey.escape);
      expect(find.text('自动进入下一章'), findsNothing);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().pageIndex, 1);
      await tester.pump(const Duration(seconds: 4));
      expect(menu, findsOneWidget);

      await click(tester, mouse, tester.getCenter(menu));
      await click(tester, mouse, readingArea);
      expect(find.text('自动进入下一章'), findsNothing);
      expect(menu, findsOneWidget);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().pageIndex, 2);
      await tester.pump(const Duration(seconds: 3));
      expect(menu, findsNothing);

      await mouse.moveTo(readingArea + const Offset(1, 0));
      await tester.pump();
      await click(tester, mouse, tester.getCenter(menu));
      await mouse.moveTo(const Offset(-1, 250));
      await tester.pump();
      expect(menu, findsOneWidget);
      await key(tester, LogicalKeyboardKey.escape);
      expect(menu, findsNothing);
    });
  });

  group('paged (left to right)', () {
    testWidgets('loads the chapter and reports progress with title', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(source.contentCalls, ['c1']);
      expect(
        last(),
        const ComicReadingProgress(
          sourceId: _sourceId,
          itemId: _itemId,
          unitId: 'c1',
          unitTitle: '第1话',
          pageIndex: 0,
          pageCount: 3,
        ),
      );
    });

    testWidgets('keyboard and tap zones turn pages', (tester) async {
      await open(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(last().pageIndex, 1);

      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(find.text('1 / 3'), findsOneWidget);

      await key(tester, LogicalKeyboardKey.space);
      await key(tester, LogicalKeyboardKey.pageDown);
      expect(find.text('3 / 3'), findsOneWidget);

      final size = screen(tester);
      await tapAt(tester, Offset(size.width * 0.1, size.height / 2));
      expect(find.text('2 / 3'), findsOneWidget);
      await tapAt(tester, Offset(size.width * 0.9, size.height / 2));
      expect(find.text('3 / 3'), findsOneWidget);
      expect(progress.map((p) => p.pageIndex), [0, 1, 0, 1, 2, 1, 2]);
    });

    testWidgets('mouse wheel turns pages and Ctrl+wheel zooms', (tester) async {
      await open(tester);
      final center = tester.getCenter(find.byType(ComicReaderPage));
      final pageView = find.byType(PageView);
      final viewer = find.byType(InteractiveViewer).hitTestable();
      await wheel(tester, center, 120);
      expect(find.text('2 / 3'), findsOneWidget);
      final zoom = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      expect(zoom.value.isIdentity(), isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        await wheel(tester, center, -120);
        expect(zoom.value.getMaxScaleOnAxis(), closeTo(math.exp(0.6), 1e-6));
        final pages = tester.widget<PageView>(pageView);
        expect(pages.controller!.page, 1);
        expect(pages.physics, isA<NeverScrollableScrollPhysics>());
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }

      await wheel(tester, center, -120);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(
        tester.widget<PageView>(pageView).physics,
        isA<PageScrollPhysics>(),
      );
    });

    testWidgets('manual next chapter at the end', (tester) async {
      await open(tester);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(find.text('本章完'), findsWidgets);
      expect(find.text('下一章：第2话'), findsOneWidget);
      expect(source.contentCalls, ['c1']);

      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(source.contentCalls, ['c1', 'c2']);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(last().unitId, 'c2');
      expect(last().unitTitle, '第2话');
      expect(last().pageIndex, 0);
      // 章节列表只取一次。
      expect(source.detailCalls, 1);
    });

    testWidgets('next chapter button on the end page', (tester) async {
      await open(tester);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      await tester.tap(find.text('下一章：第2话'));
      await settle(tester);
      expect(last().unitId, 'c2');
    });

    testWidgets('automatic next chapter', (tester) async {
      await open(tester, autoNext: true);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(source.contentCalls, ['c1', 'c2']);
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('previous chapter opens at its last page', (tester) async {
      await open(tester, unitId: 'c2');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(source.contentCalls, ['c2', 'c1']);
      expect(find.text('3 / 3'), findsOneWidget);
      expect(last().unitId, 'c1');
      expect(last().pageIndex, 2);
    });

    testWidgets('chapter list failure can be retried from the end page', (
      tester,
    ) async {
      source.failFirstDetail = true;
      await open(tester);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(find.text('章节列表加载失败'), findsOneWidget);
      expect(find.text('已经是最后一章'), findsNothing);
      await tester.tap(find.text('重试获取章节'));
      await settle(tester);
      expect(source.detailCalls, 2);
      expect(find.text('下一章：第2话'), findsOneWidget);
    });

    testWidgets('next key retries a failed chapter list', (tester) async {
      source.failFirstDetail = true;
      await open(tester);
      for (var i = 0; i < 4; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(find.text('章节列表加载失败，正在重试'), findsOneWidget);
      expect(source.detailCalls, 2);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(last().unitId, 'c2');
    });

    testWidgets('mouse wheel works on the end page', (tester) async {
      await open(tester);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(find.text('下一章：第2话'), findsOneWidget);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(100, 100)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await settle(tester);
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await settle(tester);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await settle(tester);
      expect(last().unitId, 'c2');
    });

    testWidgets('first chapter has no previous chapter', (tester) async {
      await open(tester);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(find.text('已经是第一章'), findsOneWidget);
      expect(source.contentCalls, ['c1']);
    });

    testWidgets('opens at the initial page', (tester) async {
      await open(tester, unitId: 'c3', initialPage: 2);
      expect(find.text('3 / 4'), findsOneWidget);
      expect(last().pageIndex, 2);
      expect(progress, hasLength(1));
    });

    testWidgets('preloads following pages', (tester) async {
      await open(tester, unitId: 'c3');
      // 当前页 + 之后 3 页（默认 preloadPages = 3）。
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      final urls = images.requests.map((r) => r.url).toSet();
      expect(urls, {
        for (var i = 1; i <= 4; i++) 'http://img.example.com/pages/c3-$i.png',
      });
    });
  });

  testWidgets('double tap zooms and locks page swiping', (tester) async {
    await open(tester);
    final center = tester.getCenter(find.byType(ComicReaderPage));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(center);
    await settle(tester);
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer).first,
    );
    expect(
      viewer.transformationController!.value.getMaxScaleOnAxis(),
      greaterThan(1),
    );
    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.physics, isA<NeverScrollableScrollPhysics>());
    // 双击不会切换工具栏。
    expect(findTooltip('阅读设置'), findsNothing);

    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(center);
    await settle(tester);
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 1);
  });

  testWidgets('right to left: left arrow goes forward', (tester) async {
    await open(tester, mode: ReaderMode.rightToLeft);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('2 / 3'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('1 / 3'), findsOneWidget);
    final size = screen(tester);
    await tapAt(tester, Offset(size.width * 0.1, size.height / 2));
    expect(find.text('2 / 3'), findsOneWidget);
  });

  group('vertical', () {
    final listView = find.bySubtype<ListView>();
    final viewer = find.byType(InteractiveViewer);
    const windows = TargetPlatformVariant({TargetPlatform.windows});

    Future<void> openWideFluent(WidgetTester tester, {bool autoNext = false}) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      return open(
        tester,
        mode: ReaderMode.vertical,
        fluent: true,
        autoNext: autoNext,
      );
    }

    testWidgets('mouse wheel at the top leaves the view unchanged', (
      tester,
    ) async {
      await open(tester, mode: ReaderMode.vertical);
      final list = tester.widget<ListView>(listView).controller!;
      final zoom = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;

      await wheel(tester, tester.getCenter(viewer), -120);
      expect(list.offset, 0);
      expect(zoom.value.isIdentity(), isTrue);
    });

    testWidgets('mouse wheel scrolls and Ctrl+wheel zooms around the cursor', (
      tester,
    ) async {
      await openWideFluent(tester);
      final list = tester.widget<ListView>(listView).controller!;
      final zoom = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      final page = find.byKey(const ValueKey('page-c1-0'));
      final columnRect = tester.getRect(page);
      final readingWidth = screen(tester).width;
      expect(columnRect.width, 520);
      expect(columnRect.center.dx, readingWidth / 2);
      final cursor = tester.getCenter(viewer) + const Offset(-90, -80);
      final focalPoint = cursor - tester.getTopLeft(viewer);

      await wheel(tester, cursor, 120);
      final offset = list.offset;
      expect(offset, greaterThan(0));
      expect(zoom.value.isIdentity(), isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        await wheel(tester, cursor, -120);
        expect(zoom.value.getMaxScaleOnAxis(), closeTo(math.exp(0.6), 1e-6));
        final viewerRect = tester.getRect(viewer);
        expect(viewerRect.width, readingWidth);
        // getRect ignores clipping. Measure the page within the viewer's clip.
        final visiblePage = tester.getRect(page).intersect(viewerRect);
        expect(visiblePage.left, lessThan(columnRect.left));
        expect(visiblePage.right, greaterThan(columnRect.right));
        expect(
          (zoom.toScene(focalPoint) - focalPoint).distance,
          lessThan(1e-6),
        );
        expect(list.offset, offset);

        await wheel(tester, cursor, -1000);
        expect(zoom.value.getMaxScaleOnAxis(), 4);
        await wheel(tester, cursor, 1000);
        expect(zoom.value.isIdentity(), isTrue);
        expect(list.offset, offset);
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
    }, variant: windows);

    testWidgets('Fluent vertical margins accept both wheel actions', (
      tester,
    ) async {
      await openWideFluent(tester, autoNext: true);
      final list = tester.widget<ListView>(listView).controller!;
      final zoom = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      final margin = Offset(100, tester.getCenter(viewer).dy);
      expect(margin.dx, lessThan(tester.getTopLeft(listView).dx));
      final focalPoint = margin - tester.getTopLeft(viewer);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        await wheel(tester, margin, -120);
        expect(zoom.value.getMaxScaleOnAxis(), closeTo(math.exp(0.6), 1e-6));
        expect(
          (zoom.toScene(focalPoint) - focalPoint).distance,
          lessThan(1e-6),
        );
        expect(list.offset, 0);
        await wheel(tester, margin, 1000);
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }

      await wheel(tester, margin, 120);
      expect(list.offset, closeTo(120, 1e-6));
      expect(zoom.value.isIdentity(), isTrue);

      list.jumpTo(list.position.maxScrollExtent);
      await settle(tester);
      await wheel(tester, margin, 120);
      expect(source.contentCalls, ['c1', 'c2']);
    }, variant: windows);

    testWidgets('Fluent vertical double tap zooms around the tapped point', (
      tester,
    ) async {
      await openWideFluent(tester);
      final at = tester.getCenter(viewer) + const Offset(140, -100);
      final focalPoint = at - tester.getTopLeft(viewer);
      final zoom = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;

      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await settle(tester);

      expect(zoom.value.getMaxScaleOnAxis(), 2.5);
      expect((zoom.toScene(focalPoint) - focalPoint).distance, lessThan(1e-6));
    }, variant: windows);

    testWidgets('mouse wheel at the bottom keeps the next chapter intent', (
      tester,
    ) async {
      await open(tester, mode: ReaderMode.vertical, autoNext: true);
      final list = tester.widget<ListView>(listView).controller!;
      list.jumpTo(list.position.maxScrollExtent);
      await settle(tester);
      final center = tester.getCenter(viewer);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        await wheel(tester, center, 120);
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
      expect(source.contentCalls, ['c1']);

      await wheel(tester, center, 120);
      expect(source.contentCalls, ['c1', 'c2']);
      expect(last().unitId, 'c2');
    });

    testWidgets('scrolls with keys and tracks the current page', (
      tester,
    ) async {
      await open(tester, mode: ReaderMode.vertical);
      expect(listView, findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      // 默认宽高比 0.7 → 每页高约 1143，视口 600；两次下翻进入第 2 页。
      await key(tester, LogicalKeyboardKey.pageDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(last().pageIndex, 1);
    });

    testWidgets('opens at the initial page', (tester) async {
      await open(tester, mode: ReaderMode.vertical, initialPage: 2);
      await settle(tester);
      expect(find.text('3 / 3'), findsOneWidget);
      final list = tester.widget<ListView>(listView);
      expect(list.controller!.offset, greaterThan(2000));
    });

    testWidgets('decoded images resize pages to their aspect ratio', (
      tester,
    ) async {
      await open(tester, mode: ReaderMode.vertical);
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      expect(find.byType(RawImage), findsWidgets);
      // 1×1 图片 → 页高 = 视口宽度。
      final first = tester.getSize(find.byType(RawImage).first);
      expect(first.height, closeTo(screen(tester).width, 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('iOS 滚到头回弹，拉过末尾进入下一章', (tester) async {
      await open(
        tester,
        mode: ReaderMode.vertical,
        autoNext: true,
        platform: TargetPlatform.iOS,
      );
      final list = tester.widget<ListView>(listView).controller!;
      final center = tester.getCenter(viewer);
      final gesture = await tester.startGesture(center);
      await gesture.moveBy(const Offset(0, 30));
      await gesture.moveBy(const Offset(0, 90));
      await tester.pump();
      expect(list.offset, lessThan(0));
      expect(source.contentCalls, ['c1']);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(list.offset, 0);

      list.jumpTo(list.position.maxScrollExtent);
      await tester.pump();
      expect(source.contentCalls, ['c1']);
      await tester.drag(viewer, const Offset(0, -120));
      await settle(tester);
      expect(source.contentCalls, ['c1', 'c2']);
    });

    testWidgets('next key at the bottom opens the next chapter', (
      tester,
    ) async {
      await open(tester, mode: ReaderMode.vertical);
      for (var i = 0; i < 20 && source.contentCalls.length < 2; i++) {
        await key(tester, LogicalKeyboardKey.pageDown);
      }
      expect(source.contentCalls, ['c1', 'c2']);
      expect(last().unitId, 'c2');
    });
  });

  testWidgets('iOS：阅读设置改翻页方式与自动下一章，并记住；从右往左时滑块起点在右', (tester) async {
    await open(tester, mode: ReaderMode.vertical, platform: TargetPlatform.iOS);
    final size = screen(tester);
    await tapAt(tester, Offset(size.width / 2, size.height / 2));
    expect(find.text('第1话'), findsOneWidget);
    expect(find.text('虚构漫画'), findsOneWidget);

    await tester.tap(findTooltip('阅读设置'));
    await settle(tester);
    // 从按钮弹出菜单，不是底部表单。
    expect(findTooltip('关闭'), findsNothing);
    await tester.tap(find.text('从右往左翻页'));
    await settle(tester);
    await tester.tap(findTooltip('阅读设置'));
    await settle(tester);
    await tester.tap(find.text('自动进入下一章'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('自动进入下一章'), findsNothing);

    expect(prefs.value.mode, ReaderMode.rightToLeft);
    expect(prefs.value.autoNextChapter, isTrue);
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(ListView), findsNothing);

    // 起点在右：页码 1 在滑块右侧。
    final slider = tester.getRect(find.byType(CupertinoTrackSlider));
    expect(tester.getCenter(find.text('1').last).dx, greaterThan(slider.right));
    await tester.drag(find.byType(Slider), const Offset(-2000, 0));
    await settle(tester);
    expect(last().pageIndex, 2);
  });

  testWidgets('安卓：阅读设置面板改翻页方式与自动下一章，并记住', (tester) async {
    await open(tester, mode: ReaderMode.vertical);
    final size = screen(tester);
    await tapAt(tester, Offset(size.width / 2, size.height / 2));
    // 作品名在上、章节名在下。
    expect(
      tester.getTopLeft(find.text('虚构漫画')).dy,
      lessThan(tester.getTopLeft(find.text('第1话')).dy),
    );

    await tester.tap(findTooltip('阅读设置'));
    await settle(tester);
    await tester.tap(find.text('右→左'));
    await settle(tester);
    await tester.tap(find.text('自动进入下一章'));
    await settle(tester);
    expect(prefs.value.mode, ReaderMode.rightToLeft);
    expect(prefs.value.autoNextChapter, isTrue);
    expect(find.byType(PageView), findsOneWidget);
  });

  testWidgets('iOS：隐藏控件时隐藏状态栏，离开后恢复；读屏可以叫出控件', (tester) async {
    final modes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          modes.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final semantics = tester.ensureSemantics();
    await open(tester, platform: TargetPlatform.iOS);
    expect(modes, ['SystemUiMode.immersiveSticky']);
    expect(findTooltip('返回'), findsNothing);

    final area = find.bySemanticsLabel(RegExp('漫画阅读区'));
    tester.semantics.customAction(
      find.semantics.byLabel(RegExp('漫画阅读区')),
      const CustomSemanticsAction(label: '显示控件'),
    );
    await settle(tester);
    expect(area, findsOneWidget);
    expect(findTooltip('返回'), findsOneWidget);
    expect(modes.last, 'SystemUiMode.edgeToEdge');

    final size = screen(tester);
    await tapAt(tester, Offset(size.width / 2, size.height / 2));
    expect(modes.last, 'SystemUiMode.immersiveSticky');
    await tester.pumpWidget(const SizedBox());
    expect(modes.last, 'SystemUiMode.edgeToEdge');
    semantics.dispose();
  });

  testWidgets('iOS：从目录换章，换章后收起控件', (tester) async {
    await open(tester, platform: TargetPlatform.iOS);
    final size = screen(tester);
    await tapAt(tester, Offset(size.width / 2, size.height / 2));
    await tester.tap(findTooltip('目录'));
    await settle(tester);
    expect(find.text('目录（3）'), findsOneWidget);
    await tester.tap(find.text('第3话'));
    await settle(tester);
    expect(source.contentCalls, ['c1', 'c3']);
    expect(findTooltip('阅读设置').hitTestable(), findsNothing);
  });

  testWidgets('iOS：加载失败时控件常驻，可以重试', (tester) async {
    source.failFirstContent = true;
    await open(tester, platform: TargetPlatform.iOS);
    expect(findTooltip('返回').hitTestable(), findsOneWidget);
    await tester.tap(find.text('重试'));
    await settle(tester);
    expect(source.contentCalls, ['c1', 'c1']);
  });

  testWidgets('安卓：从目录换章；章节列表失败时不打开面板', (tester) async {
    await open(tester);
    final size = screen(tester);
    await tapAt(tester, Offset(size.width / 2, size.height / 2));
    await tester.tap(findTooltip('目录'));
    await settle(tester);
    expect(find.text('目录（3）'), findsOneWidget);
    await tester.tap(find.text('第3话'));
    await settle(tester);
    expect(source.contentCalls, ['c1', 'c3']);
    expect(find.text('1 / 4'), findsOneWidget);
    expect(findTooltip('阅读设置'), findsNothing, reason: '换章后收起控件');
  });

  testWidgets('安卓：纵向滚动的页间距为 4，跳页按含间距的位置', (tester) async {
    await open(tester, mode: ReaderMode.vertical, initialPage: 1);
    final width = screen(tester).width;
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.pixels, closeTo(width / 0.7 + 4, 0.01));
  });

  testWidgets('iOS 不弹提示条：章节列表取不到时写在章节名的位置，末章不提示', (tester) async {
    const ios = TargetPlatform.iOS;
    source.failFirstDetail = true;
    await open(tester, platform: ios);
    // 控件默认隐藏；末页再翻要换章时才需要章节列表。
    for (var i = 0; i < 3; i++) {
      await key(tester, LogicalKeyboardKey.arrowRight);
    }
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.byType(SnackBar), findsNothing);
    expect(source.detailCalls, greaterThan(1), reason: '再翻即重试');
    expect(find.text('第1话'), findsWidgets, reason: '重试成功后显示章节名');

    await tester.pumpWidget(const SizedBox());
    await open(tester, unitId: 'c3', platform: ios);
    for (var i = 0; i < 6; i++) {
      await key(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('已经是最后一章'), findsOneWidget, reason: '末页');
  });

  testWidgets('toolbar slider jumps to a page', (tester) async {
    await open(tester, unitId: 'c3');
    final size = screen(tester);
    await tapAt(tester, Offset(size.width / 2, size.height / 2));
    final slider = find.byType(AppSlider);
    expect(slider, findsOneWidget);
    // 拖到最右端 → 最后一页。
    await tester.drag(slider, const Offset(2000, 0));
    await settle(tester);
    expect(last().pageIndex, 3);
    expect(find.text('4 / 4'), findsOneWidget);
  });

  testWidgets('chapter error shows retry', (tester) async {
    source.failFirstContent = true;
    await open(tester);
    expect(find.textContaining('章节加载失败'), findsOneWidget);
    expect(find.textContaining('连接失败'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await settle(tester);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(source.contentCalls, ['c1', 'c1']);
  });

  testWidgets('route location round-trips ids containing slashes', (
    tester,
  ) async {
    final location = comicReaderLocation(
      _sourceId,
      '/comic/book/1?x=1',
      '/comic/book/1/chapter/2',
      page: 5,
    );
    expect(location, startsWith('/comic/com.example.comic/%2Fcomic%2Fbook'));
    late GoRouterState captured;
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: comicReaderRoutePath,
          builder: (_, state) {
            captured = state;
            return const SizedBox();
          },
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final page = comicReaderPageFromState(captured);
    expect(page.sourceId, _sourceId);
    expect(page.itemId, '/comic/book/1?x=1');
    expect(page.unitId, '/comic/book/1/chapter/2');
    expect(page.initialPage, 5);
    router.dispose();
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
