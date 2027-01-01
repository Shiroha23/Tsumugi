import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/common/search_item_card.dart';
import 'package:tsumugi/features/common/search_item_tile.dart';
import 'package:tsumugi/features/common/search_item_grid.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/features/source_app/fluent_cover_row.dart';
import 'package:tsumugi/features/source_app/touch_cover_row.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/cover_shape.dart';
import 'package:tsumugi/sources/source.dart';

import '../../shared/image/cover_shape_support.dart';
import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _id = 'com.example.shape';

String _manifest({String id = _id, String? shape, Object? app}) {
  final json =
      jsonDecode(fakeManifestJson(id, name: '虚构源 $id')) as Map<String, dynamic>;
  return jsonEncode({...json, 'coverShape': ?shape, 'app': ?app});
}

Map<String, Object?> _section(String type, {String? shape}) => {
  'type': type,
  'title': type,
  'data': {
    'request': {'url': '/$type'},
    'list': 'css:li',
    'fields': type == 'banner'
        ? {'image': 'css:img@src'}
        : {'id': 'css:a@href', 'title': 'css:a@text'},
  },
  'coverShape': ?shape,
};

Map<String, Object?> _app(Map<String, Object?> home) => {
  'version': 1,
  'tabs': [
    {'page': 'home', 'title': '首页', 'icon': 'home'},
  ],
  'pages': {'home': home},
};

List<SearchItem> _items(int count) => [
  for (var i = 0; i < count; i++) SearchItem(id: '/$i', title: '虚构条目$i'),
];

double _ratio(Size size) => size.width / size.height;

void main() {
  group('网格列数', () {
    Future<SliverGridDelegateWithFixedCrossAxisCount> delegate(
      WidgetTester tester,
      AppPlatformStyle style,
      double window,
      SliverGridDelegateWithFixedCrossAxisCount Function(BuildContext) build, {
      double textScale = 1,
    }) async {
      tester.view.physicalSize = Size(window, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late SliverGridDelegateWithFixedCrossAxisCount result;
      final child = Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Builder(
            builder: (context) {
              result = build(context);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(
        AppPlatformStyleScope(
          style: style,
          child: style == AppPlatformStyle.fluent
              ? f.FluentApp(home: child)
              : MaterialApp(home: child),
        ),
      );
      return result;
    }

    for (final (width, shape, scale, columns) in [
      (835.0, CoverShape.portrait, 1.0, 6),
      (835.0, CoverShape.square, 1.0, 6),
      (835.0, CoverShape.landscape, 1.0, 4),
      (804.0, CoverShape.landscape, 1.0, 4),
      (552.0, CoverShape.landscape, 1.0, 2),
      (835.0, CoverShape.portrait, 2.0, 3),
      (835.0, CoverShape.landscape, 2.0, 2),
    ]) {
      testWidgets('Fluent 宽 $width ${shape.name} 文字 $scale 倍为 $columns 列', (
        tester,
      ) async {
        late double titleHeight;
        final grid = await delegate(tester, AppPlatformStyle.fluent, 1200, (
          context,
        ) {
          titleHeight = SearchItemCard.titleHeight(context);
          return fluentCoverGrid(context, width, shape: shape);
        }, textScale: scale);
        expect(grid.crossAxisCount, columns);
        expect(grid.crossAxisSpacing, 16);
        expect(
          grid.mainAxisExtent,
          closeTo(
            (width - (columns - 1) * 16) / columns / shape.aspectRatio +
                6 +
                titleHeight,
            1e-9,
          ),
        );
      });
    }

    for (final (window, shape, columns) in [
      (390.0, CoverShape.portrait, 3),
      (390.0, CoverShape.square, 3),
      (390.0, CoverShape.landscape, 2),
      (924.0, CoverShape.portrait, 6),
      (924.0, CoverShape.square, 6),
      (924.0, CoverShape.landscape, 3),
      // iPad 竖屏：没有侧边栏，每列 176（ios.md §2）。
      (834.0, CoverShape.portrait, 4),
      (834.0, CoverShape.landscape, 3),
    ]) {
      testWidgets('Android / iOS 宽 $window ${shape.name} 为 $columns 列', (
        tester,
      ) async {
        for (final style in [
          // 安卓更宽时按最小列宽 120 / 220 计算，见下一组。
          if (window < 600) AppPlatformStyle.material,
          AppPlatformStyle.cupertino,
        ]) {
          final grid = await delegate(
            tester,
            style,
            window,
            (context) => searchItemGridDelegate(context, window, shape: shape),
          );
          expect(grid.crossAxisCount, columns, reason: '$style');
        }
      });
    }

    testWidgets('安卓平板横竖屏的封面大小接近', (tester) async {
      final sizes = <double>[];
      // 1163×776 的平板：横屏减去展开的导航轨 280，左右边距各 24。
      for (final (window, width) in [(776.0, 728.0), (1163.0, 835.0)]) {
        final grid = await delegate(
          tester,
          AppPlatformStyle.material,
          window,
          (context) => materialCoverGrid(context, width),
        );
        sizes.add(gridColumnWidth(width, grid.crossAxisCount, 12));
      }
      expect(sizes[0], closeTo(136, .1));
      expect(sizes[1], closeTo(129.2, .1));
    });

    // 列距 10 / 12，最小列宽手机 104、平板 120，横版 160 / 220（android.md §2.3）。
    for (final (window, shape, columns, gap) in [
      (320.0, CoverShape.portrait, 2, 10.0),
      (360.0, CoverShape.portrait, 3, 10.0),
      (599.0, CoverShape.portrait, 5, 10.0),
      (720.0, CoverShape.portrait, 5, 12.0),
      (720.0, CoverShape.landscape, 3, 12.0),
      (1000.0, CoverShape.portrait, 7, 12.0),
      (1000.0, CoverShape.landscape, 4, 12.0),
    ]) {
      testWidgets('Android 宽 $window ${shape.name} 为 $columns 列', (
        tester,
      ) async {
        final grid = await delegate(
          tester,
          AppPlatformStyle.material,
          window,
          (context) => materialCoverGrid(context, window - 32, shape: shape),
        );
        expect(grid.crossAxisCount, columns);
        expect(grid.crossAxisSpacing, gap);
      });
    }
  });

  for (final style in AppPlatformStyle.values) {
    testWidgets('$style 源应用分区：清单声明横版，分区可覆盖，骨架与成品一致', (tester) async {
      final gate = Completer<void>();
      final app = AppHarness(
        FakeFactory(
          (m) => FakeSource(
            m,
            onAppData: (_) async {
              await gate.future;
              return AppSearchItemsResult(_items(8), false);
            },
          ),
        ),
        style: style,
      );
      await app.install(tester, [
        _manifest(
          shape: 'landscape',
          app: _app({
            'sections': [
              _section('row'),
              _section('grid', shape: 'square'),
              _section('ranking'),
              _section('list'),
            ],
          }),
        ),
      ]);
      await app.pump(tester, size: const Size(1200, 2400));
      app.router.go(SourceHomeRoutes.path(_id));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final fluent = style == AppPlatformStyle.fluent;
      final skeletons = find.descendant(
        of: find.byType(SearchItemCardSkeleton),
        matching: find.byType(SkeletonCover),
      );
      List<Rect> covers(Finder finder) => [
        for (var i = 0; i < finder.evaluate().length; i++)
          tester.getRect(finder.at(i)),
      ];
      final loading = covers(skeletons);
      expect(
        {for (final rect in loading) _ratio(rect.size).toStringAsFixed(2)},
        {'1.78', '1.00'},
      );

      gate.complete();
      await tester.pumpAndSettle();
      final cards = find.descendant(
        of: find.byType(SearchItemCard),
        matching: find.byType(CoverImage),
      );
      final loaded = covers(cards);
      expect(loaded.first, loading.first);
      // 源应用的封面空处不模糊。
      expect(
        tester.widgetList<CoverImage>(cards).any((w) => w.blurFill),
        isFalse,
      );
      expect(
        {for (final rect in loaded) _ratio(rect.size).toStringAsFixed(2)},
        {'1.78', '1.00'},
      );
      if (fluent) {
        // 横版 4 张、方形 6 张，且排行也按横版。
        final rows = find.byType(FluentCoverRow);
        expect(rows, findsNWidgets(3));
        for (final (row, columns, ratio) in [
          (0, 4, 16 / 9),
          (1, 6, 1.0),
          (2, 4, 16 / 9),
        ]) {
          final rect = tester.getRect(rows.at(row));
          final first = tester.getRect(
            find.descendant(of: rows.at(row), matching: cards).first,
          );
          final content = rect.width - 2 * (first.left - rect.left);
          expect(
            first.width,
            closeTo((content - (columns - 1) * 16) / columns, .01),
          );
          expect(_ratio(first.size), closeTo(ratio, .001));
        }
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(rows.at(0)));
        await tester.pump();
        final arrow = find.descendant(
          of: rows.at(0),
          matching: find.byWidgetPredicate(
            (w) => w is SizedBox && w.width == 16 && w.height == 38,
          ),
        );
        expect(
          tester.getCenter(arrow).dy,
          closeTo(loaded.first.center.dy, .01),
        );
        await mouse.removePointer();
      } else if (style == AppPlatformStyle.material) {
        // 宽屏同封面网格：1200 减导航轨 280 与两侧 24，横版 3 列、列距 12。
        expect(find.byType(TouchCoverRow), findsNWidgets(3));
        expect(loaded.first.width, closeTo((872 - 2 * 12) / 3, .01));
      } else {
        // 横版每列占 236（ios.md §2），两侧各 20。
        expect(find.byType(TouchCoverRow), findsNWidgets(3));
        final width = tester.getSize(find.byType(TouchCoverRow).first).width;
        final columns = ((width - 40 + 16) / 236).floor();
        expect(
          loaded.first.width,
          closeTo((width - 40 - (columns - 1) * 16) / columns, .01),
        );
      }
      // 列表行的小封面不受声明影响。
      final tiles = find.descendant(
        of: find.byType(SearchItemTile),
        matching: find.byType(CoverImage),
      );
      expect(tiles, findsWidgets);
      for (final tile in tester.widgetList<CoverImage>(tiles)) {
        expect(
          tile.aspectRatio,
          style == AppPlatformStyle.cupertino
              ? 1
              : SearchItemTile.coverAspectRatio,
        );
      }
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
    });
  }

  testWidgets('feed 网格页的声明覆盖清单，源内搜索只用清单的', (tester) async {
    final app = AppHarness(
      FakeFactory(
        (m) => FakeSource(
          m,
          onAppData: (_) async => AppSearchItemsResult(_items(8), false),
          onSearch: (_, _) async =>
              PageResult(items: _items(8), hasMore: false),
        ),
      ),
      style: AppPlatformStyle.fluent,
    );
    await app.install(tester, [
      _manifest(
        shape: 'landscape',
        app: _app({..._section('feed', shape: 'square')}..remove('title')),
      ),
    ]);
    await app.pump(tester, size: const Size(1200, 900));
    app.router.go(SourceHomeRoutes.path(_id));
    await tester.pumpAndSettle();
    final covers = find.descendant(
      of: find.byType(SearchItemCard),
      matching: find.byType(CoverImage),
    );
    expect(_ratio(tester.getSize(covers.first)), closeTo(1, .001));
    app.router.go(SourceHomeRoutes.path(_id, search: '虚构'));
    await tester.pumpAndSettle();
    expect(_ratio(tester.getSize(covers.first)), closeTo(16 / 9, .001));
    await app.dispose(tester);
  });

  for (final style in AppPlatformStyle.values) {
    testWidgets('$style 搜索页每个源的分组各用各的比例', (tester) async {
      final app = AppHarness(
        FakeFactory(
          (m) => FakeSource(
            m,
            onSearch: (_, _) async =>
                PageResult(items: _items(8), hasMore: false),
          ),
        ),
        style: style,
      );
      const shapes = {
        'com.example.p': null,
        'com.example.l': 'landscape',
        'com.example.s': 'square',
      };
      await app.install(tester, [
        for (final entry in shapes.entries)
          _manifest(id: entry.key, shape: entry.value),
      ]);
      await app.pump(tester, size: const Size(1200, 1100));
      app.router.go(SearchRoutes.location('虚构'));
      await tester.pumpAndSettle();
      for (final (id, ratio, iosColumns) in [
        ('com.example.p', 3 / 4, 6),
        ('com.example.l', 16 / 9, 3),
        ('com.example.s', 1.0, 6),
      ]) {
        final cover = tester.getSize(
          find
              .descendant(
                of: find.byKey(ValueKey('search-group-$id')),
                matching: find.byType(CoverImage),
              )
              .first,
        );
        expect(_ratio(cover), closeTo(ratio, .001), reason: id);
        expect(
          tester
              .widgetList<CoverImage>(find.byType(CoverImage))
              .every((w) => w.blurFill),
          isTrue,
        );
        switch (style) {
          case AppPlatformStyle.fluent:
            break;
          case AppPlatformStyle.cupertino:
            // 与封面网格同宽（ios.md §2）：侧边栏外 880，减去左右 20，列距 16。
            expect(
              cover.width,
              closeTo((880 - 40 - (iosColumns - 1) * 16) / iosColumns, .01),
            );
          case AppPlatformStyle.material:
            // 与封面网格同宽：920 减去左右 24，竖版 6 列、横版 3 列，间距 12。
            final columns = id == 'com.example.l' ? 3 : 6;
            expect(
              cover.width,
              closeTo((920 - 48 - (columns - 1) * 12) / columns, .01),
            );
        }
      }
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
    });
  }

  group('详情封面', () {
    tearDown(
      () => PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages(),
    );

    Future<(Size, Size)> open(
      WidgetTester tester,
      AppPlatformStyle style, {
      String? declared,
      String? image,
      bool fail = false,
      double window = 1280,
      bool cached = false,
    }) async {
      final loader = SizedImageLoader()..fail = fail;
      final gate = Completer<Detail>();
      final app = AppHarness(
        FakeFactory((m) => FakeSource(m, onDetail: (_) => gate.future)),
        style: style,
        overrides: [sourceImageLoaderProvider.overrideWithValue(loader)],
      );
      await app.install(tester, [_manifest(shape: declared)]);
      await app.pump(tester, size: Size(window, 1200));
      final url = image == null ? null : coverUrl(image);
      if (cached) {
        final page = tester.element(find.byType(Navigator).first);
        final done = precacheImage(loader.provider(_id, url!), page);
        await decodeImages(tester);
        await done;
      }
      unawaited(
        app.router.push(
          ComicRoutes.detail(_id, '/1'),
          extra: SearchItem(id: '/1', title: '雾灯岛纪事', cover: url),
        ),
      );
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final skeleton = tester.getRect(
        style == AppPlatformStyle.fluent
            ? find.byWidgetPredicate((w) => w is SkeletonBox && w.radius == 8)
            : find.byType(SkeletonCover),
      );
      final heading = tester.getTopLeft(
        style == AppPlatformStyle.fluent
            ? find.text('雾灯岛纪事')
            : find.byType(SkeletonLine).at(0),
      );
      gate.complete(Detail(id: '/1', title: '雾灯岛纪事', cover: url));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final cover = find.byType(CoverImage);
      // 图片到达前后封面左上角不动。
      // iOS 手机的封面居中，比例变化时中线不动。
      final centered = style == AppPlatformStyle.cupertino && window < 600;
      Offset anchor(Rect rect) => centered ? rect.topCenter : rect.topLeft;
      expect(anchor(tester.getRect(cover)), anchor(skeleton));
      if (cached) expect(tester.getSize(cover), skeleton.size);
      await decodeImages(tester);
      await tester.pumpAndSettle();
      final loaded = tester.getRect(cover);
      expect(anchor(loaded), anchor(skeleton));
      if (style == AppPlatformStyle.fluent && loaded.size == skeleton.size) {
        expect(tester.getTopLeft(find.text('雾灯岛纪事')), heading);
      }
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
      return (skeleton.size, loaded.size);
    }

    for (final (declared, image, before, after) in [
      (null, '300x400', const Size(160, 213), const Size(160, 213)),
      ('landscape', '640x360', const Size(284, 160), const Size(284, 160)),
      ('square', '400x400', const Size(213, 213), const Size(213, 213)),
      (null, '640x360', const Size(160, 213), const Size(284, 160)),
      ('landscape', '100x400', const Size(284, 160), const Size(160, 320)),
      ('square', '1000x100', const Size(213, 213), const Size(284, 118)),
      ('landscape', null, const Size(284, 160), const Size(284, 160)),
    ]) {
      testWidgets('Fluent 声明 $declared 图片 $image', (tester) async {
        expect(
          await open(
            tester,
            AppPlatformStyle.fluent,
            declared: declared,
            image: image,
          ),
          (before, after),
        );
      });
    }

    testWidgets('Fluent 加载失败时保持源声明的比例', (tester) async {
      expect(
        await open(
          tester,
          AppPlatformStyle.fluent,
          declared: 'square',
          image: '640x360',
          fail: true,
        ),
        (const Size(213, 213), const Size(213, 213)),
      );
    });

    testWidgets('Fluent 图片已在内存里时骨架就用真实比例', (tester) async {
      expect(
        await open(
          tester,
          AppPlatformStyle.fluent,
          image: '640x360',
          cached: true,
        ),
        (const Size(284, 160), const Size(284, 160)),
      );
    });

    testWidgets('Fluent 窄窗口方形与横版最多占内容宽 40%，竖版缩至 92', (tester) async {
      final (_, landscape) = await open(
        tester,
        AppPlatformStyle.fluent,
        declared: 'landscape',
        image: '640x360',
        window: 383,
      );
      expect(landscape.width, lessThan(150));
      expect(_ratio(landscape), closeTo(16 / 9, .02));
      final (_, portrait) = await open(
        tester,
        AppPlatformStyle.fluent,
        image: '300x400',
        window: 383,
      );
      expect(portrait, const Size(92, 123));
    });

    for (final (style, window, portrait, landscape, square) in const [
      (
        AppPlatformStyle.material,
        390.0,
        Size(112, 149),
        Size(160, 90),
        Size(132, 132),
      ),
      // docs/design/ios.md §5.3 的表：手机与 iPad。
      (
        AppPlatformStyle.cupertino,
        390.0,
        Size(132, 176),
        Size(256, 144),
        Size(176, 176),
      ),
      (
        AppPlatformStyle.cupertino,
        1280.0,
        Size(160, 213),
        Size(320, 180),
        Size(213, 213),
      ),
    ]) {
      for (final (declared, image, before, after) in [
        (null, '300x400', portrait, portrait),
        ('landscape', '640x360', landscape, landscape),
        ('square', '400x400', square, square),
        (null, '640x360', portrait, landscape),
      ]) {
        testWidgets('$style $window 声明 $declared 图片 $image', (tester) async {
          final (skeleton, loaded) = await open(
            tester,
            style,
            declared: declared,
            image: image,
            window: window,
          );
          expect(skeleton.width, before.width);
          expect(skeleton.height, closeTo(before.height, .01));
          expect(loaded, after);
        });
      }
    }
  });
}
