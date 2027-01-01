import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/common/adaptive_cover_shape.dart';
import 'package:tsumugi/features/common/cover_shape_records.dart';
import 'package:tsumugi/features/common/search_item_card.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/cover_shape.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source.dart';

import '../../app/android_test_host.dart';
import '../../shared/image/cover_shape_support.dart';
import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _id = 'com.example.adaptive';
const _wide = '640x360';
const _tall = '300x400';
const _square = '400x400';

String _manifest({Object? app, String? shape}) => jsonEncode({
  ...jsonDecode(fakeManifestJson(_id, name: '虚构源')) as Map<String, dynamic>,
  'app': ?app,
  'coverShape': ?shape,
});

List<SearchItem> _items(List<String> sizes, {int count = 12, String id = ''}) =>
    [
      for (var i = 0; i < count; i++)
        SearchItem(
          id: '/$id$i',
          title: '虚构条目$i',
          cover: '${coverUrl(sizes[i % sizes.length])}?$id$i',
        ),
    ];

Object _app(Map<String, Object?> home) => {
  'version': 1,
  'tabs': [
    {'page': 'home', 'title': '首页', 'icon': 'home'},
  ],
  'pages': {'home': home},
};

const Map<String, Object?> _data = {
  'request': {'url': '/list'},
  'list': 'css:li',
  'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
};

const _options = [
  {'name': '日榜', 'value': 'day'},
  {'name': '周榜', 'value': 'week'},
];

double _ratio(WidgetTester tester, [Finder? within]) {
  final covers = find.descendant(
    of: within ?? find.byType(AdaptiveCoverShape),
    matching: find.byType(CoverImage),
  );
  final size = tester.getSize(covers.first);
  return size.width / size.height;
}

void _clearImages() => PaintingBinding.instance.imageCache
  ..clear()
  ..clearLiveImages();

void main() {
  tearDown(_clearImages);

  group('判断', () {
    late MemoryCoverShapeStore store;
    late SizedImageLoader loader;
    final shapes = <CoverShape>[];

    setUp(() {
      store = MemoryCoverShapeStore();
      loader = SizedImageLoader();
      shapes.clear();
    });

    Future<void> pump(
      WidgetTester tester,
      List<String> sizes, {
      String filter = 'day',
      CoverShape hint = CoverShape.portrait,
      int count = 12,
    }) async {
      final items = _items(sizes, count: count, id: filter);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(store),
          overrides: [
            coverShapeStoreProvider.overrideWithValue(store),
            sourceImageLoaderProvider.overrideWithValue(loader),
          ],
          child: MaterialApp(
            home: AdaptiveCoverShape(
              sourceId: _id,
              list: ['feed', filter],
              hint: hint,
              hasItems: items.isNotEmpty,
              builder: (_, shape) {
                if (shapes.lastOrNull != shape) shapes.add(shape);
                return Material(
                  child: ListView(
                    children: [
                      for (final item in items)
                        SizedBox(
                          key: ValueKey(item.id),
                          height: 150,
                          child: CoverImage(sourceId: _id, url: item.cover),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await decodeImages(tester);
    }

    for (final (name, sizes, hint, count, expected) in [
      ('提示写错时换一次', [_wide], CoverShape.portrait, 12, CoverShape.landscape),
      ('提示写对时不变', [_wide], CoverShape.landscape, 12, CoverShape.landscape),
      (
        '按多数决定',
        [_tall, _square, _square],
        CoverShape.landscape,
        12,
        CoverShape.square,
      ),
      ('只有一张也判断', [_square], CoverShape.portrait, 1, CoverShape.square),
      (
        '并列时保持提示',
        [_square, _wide],
        CoverShape.portrait,
        2,
        CoverShape.portrait,
      ),
      ('没有条目时用提示', [_wide], CoverShape.square, 0, CoverShape.square),
    ]) {
      testWidgets(name, (tester) async {
        await pump(tester, sizes, hint: hint, count: count);
        expect(shapes, [hint, if (expected != hint) expected]);
        expect(store.value.values, expected == hint ? isEmpty : [expected]);
      });
    }

    testWidgets('全部加载失败时不换也不记录', (tester) async {
      loader.fail = true;
      await pump(tester, [_wide]);
      expect(shapes, [CoverShape.portrait]);
      expect(store.value, isEmpty);
    });

    testWidgets('换过之后，再出现别的比例也不变', (tester) async {
      await pump(tester, [_wide, _wide, _wide, _wide, _wide, _tall, _tall]);
      expect(shapes, [CoverShape.portrait, CoverShape.landscape]);
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await decodeImages(tester);
      }
      expect(shapes, [CoverShape.portrait, CoverShape.landscape]);
    });

    testWidgets('加载完之前已经往下滚时只记录，下次打开生效', (tester) async {
      loader.fail = true;
      await pump(tester, [_wide]);
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      loader.fail = false;
      await decodeImages(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await decodeImages(tester);
      expect(shapes, [CoverShape.portrait]);
      expect(store.value.values, [CoverShape.landscape]);

      await tester.pumpWidget(const SizedBox());
      shapes.clear();
      await pump(tester, [_wide]);
      expect(shapes.last, CoverShape.landscape);
    });

    for (final (name, scroll, top, expected) in [
      ('整页没有滚动时照常换', 0.0, 100.0, CoverShape.landscape),
      ('整页滚动后，看得见的分区只记录', 60.0, 100.0, CoverShape.portrait),
      ('整页滚动后，视口下方的分区照常换', 60.0, 700.0, CoverShape.landscape),
    ]) {
      testWidgets(name, (tester) async {
        late CoverShape shape;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coverShapeStoreProvider.overrideWithValue(store),
              sourceImageLoaderProvider.overrideWithValue(loader),
            ],
            child: MaterialApp(
              home: ListView(
                children: [
                  SizedBox(height: top),
                  AdaptiveCoverShape(
                    sourceId: _id,
                    list: const ['section'],
                    hint: CoverShape.portrait,
                    hasItems: true,
                    builder: (_, value) {
                      shape = value;
                      return Row(
                        children: [
                          for (final item in _items([_wide], count: 3))
                            CoverImage(
                              sourceId: _id,
                              url: item.cover,
                              width: 90,
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        );
        if (scroll > 0) {
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(scroll);
          await tester.pump();
        }
        expect(shape, CoverShape.portrait);
        await decodeImages(tester);
        expect(shape, expected);
        expect(store.value.values, [CoverShape.landscape]);
      });
    }

    testWidgets('换筛选后重新判断，各记各的，切回时直接用记录', (tester) async {
      await pump(tester, [_wide]);
      await pump(tester, [_square], filter: 'week');
      // 新筛选先沿用刚才的结果，再按图片换一次。
      expect(shapes, [
        CoverShape.portrait,
        CoverShape.landscape,
        CoverShape.square,
      ]);
      expect(store.value, {
        coverShapeRecordKey(_id, ['feed', 'day']): CoverShape.landscape,
        coverShapeRecordKey(_id, ['feed', 'week']): CoverShape.square,
      });
      await pump(tester, const [], count: 0);
      expect(shapes.last, CoverShape.landscape);
    });

    testWidgets('记录过时后按图片更正', (tester) async {
      store.value = {
        coverShapeRecordKey(_id, ['feed', 'day']): CoverShape.square,
      };
      await pump(tester, [_tall]);
      expect(shapes.last, CoverShape.portrait);
      expect(store.value.values, [CoverShape.portrait]);
    });
  });

  group('记录', () {
    test('写入文件后能读回，不留可读内容，坏文件当作没有记录', () async {
      final dir = await Directory.systemTemp.createTemp('cover_shapes');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/a/cover_shapes.json');
      final store = FileCoverShapeStore(() async => file);
      expect(await store.load(), isEmpty);
      final key = coverShapeRecordKey(_id, ['feed', '虚构筛选']);
      await store.save({key: CoverShape.square});
      expect(await store.load(), {key: CoverShape.square});
      expect(await file.readAsString(), isNot(contains('虚构')));
      await file.writeAsString('{"version":1,"shapes":{"a":"round","b":1}}');
      expect(await store.load(), isEmpty);
      await file.writeAsString('坏');
      expect(await store.load(), isEmpty);
    });

    test('超过上限时去掉最久没有更新的', () async {
      final store = MemoryCoverShapeStore({
        for (var i = 0; i < CoverShapeRecords.limit; i++)
          '$i': CoverShape.square,
      });
      final container = ProviderContainer(
        overrides: [coverShapeStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final records = container.read(coverShapeRecordsProvider.notifier);
      await records.remember('0', CoverShape.landscape, CoverShape.portrait);
      await records.remember('new', CoverShape.landscape, CoverShape.portrait);
      expect(store.value.length, CoverShapeRecords.limit);
      expect(store.value['0'], CoverShape.landscape);
      expect(store.value['1'], isNull);
      expect(store.value.keys.last, 'new');
    });
  });

  for (final style in AppPlatformStyle.values) {
    final name = style.name;
    final fluent = style == AppPlatformStyle.fluent;
    final size = fluent ? const Size(1200, 800) : const Size(390, 844);

    AppHarness harness(FakeSource Function(SourceManifest) build) => AppHarness(
      FakeFactory(build),
      style: style,
      overrides: [
        sourceImageLoaderProvider.overrideWithValue(
          SizedImageLoader(patterned: true),
        ),
      ],
    );

    Future<void> settle(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 400));
      await decodeImages(tester);
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('$name 源应用：切换筛选后格子跟着图片换', (tester) async {
      final app = harness(
        (m) => FakeSource(
          m,
          onAppData: (request) async {
            final week = request.filters['rank'] == 'week';
            return AppSearchItemsResult(
              _items([week ? _tall : _wide], count: 20, id: '$week'),
              false,
            );
          },
        ),
      );
      await app.install(tester, [
        _manifest(
          app: _app({
            'type': 'feed',
            'filters': [
              {'key': 'rank', 'name': '榜单', 'options': _options},
            ],
            'data': _data,
          }),
        ),
      ]);
      await app.pump(tester, size: size);
      app.router.go(SourceHomeRoutes.path(_id));
      await settle(tester);
      await settle(tester);
      expect(_ratio(tester), closeTo(16 / 9, .001));
      await shot(tester, find.byType(RepaintBoundary).first, '$name-day');
      await tester.tap(find.text('周榜').first);
      await settle(tester);
      await settle(tester);
      expect(_ratio(tester), closeTo(3 / 4, .001));
      await shot(tester, find.byType(RepaintBoundary).first, '$name-week');
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
    });

    testWidgets('$name 源应用分区各自判断，列表分区不判断', (tester) async {
      final app = harness(
        (m) => FakeSource(
          m,
          onAppData: (request) async => AppSearchItemsResult(
            _items([
              request.limit == 30 && request.filters['rank'] == 'day'
                  ? _square
                  : _wide,
            ], id: '${request.limit}${request.filters['rank']}'),
            false,
          ),
        ),
      );
      Map<String, Object?> section(String type) => {
        'type': type,
        'title': type,
        if (type == 'row') 'switch': {'key': 'rank', 'options': _options},
        'data': _data,
      };
      await app.install(tester, [
        _manifest(
          app: _app({
            'sections': [section('row'), section('grid'), section('list')],
          }),
        ),
      ]);
      await app.pump(tester, size: size);
      app.router.go(SourceHomeRoutes.path(_id));
      await settle(tester);
      await settle(tester);
      final lists = find.byType(AdaptiveCoverShape);
      expect(lists, findsNWidgets(2));
      await shot(tester, find.byType(RepaintBoundary).first, '$name-sections');
      // 封面行默认 30 条（日榜方形），网格 12 条（横版）。
      expect(_ratio(tester, lists.at(0)), closeTo(1, .001));
      expect(_ratio(tester, lists.at(1)), closeTo(16 / 9, .001));
      await tester.tap(find.text('周榜'));
      await settle(tester);
      await settle(tester);
      expect(_ratio(tester, lists.at(0)), closeTo(16 / 9, .001));
      expect(app.coverShapes.value.length, 3);
      await app.dispose(tester);
    });

    testWidgets('$name 搜索页的分组按图片换格子，源内搜索沿用记录', (tester) async {
      final app = harness(
        (m) => FakeSource(
          m,
          onSearch: (_, _) async =>
              PageResult(items: _items([_wide]), hasMore: false),
        ),
      );
      await app.install(tester, [_manifest()]);
      await app.pump(tester, size: size);
      app.router.go(SearchRoutes.location('虚构'));
      await settle(tester);
      await settle(tester);
      expect(
        _ratio(tester, find.byType(SearchItemCard)),
        closeTo(16 / 9, .001),
      );
      await shot(tester, find.byType(RepaintBoundary).first, '$name-search');
      expect(app.coverShapes.value, {
        coverShapeRecordKey(_id, coverShapeSearchList): CoverShape.landscape,
      });
      await app.dispose(tester);
    });
  }
}
