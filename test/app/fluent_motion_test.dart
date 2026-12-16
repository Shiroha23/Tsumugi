import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/comic/detail/comic_detail_page.dart';
import 'package:tsumugi/features/downloads/downloads_page.dart';
import 'package:tsumugi/features/library/history_page.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/library/library_repository.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

const _source = 'com.example.motion';
const _cover = ValueKey('shelf-$_source-book');
const _history = ValueKey('sidebar-history');
final _libraryTitle = find.descendant(
  of: find.byType(LibraryPage),
  matching: find.text('收藏'),
);
final _historyTitle = find.descendant(
  of: find.byType(HistoryPage),
  matching: find.text('历史'),
);
final _detail = find.byType(ComicDetailPage);

Future<AppHarness> _open(WidgetTester tester) async {
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(
        manifest,
        onDetail: (id) async => Detail(
          id: id,
          title: '星之栖处',
          units: const [Unit(id: 'chapter', title: '第一话')],
        ),
      ),
    ),
    style: AppPlatformStyle.fluent,
  );
  await app.install(tester, [fakeManifestJson(_source, name: '测试源')]);
  await tester.runAsync(
    () => LibraryRepository(app.db).add(
      const LibraryItem(
        sourceId: _source,
        itemId: 'book',
        title: '星之栖处',
        mediaType: MediaType.comic,
      ),
    ),
  );
  await app.pump(tester, size: const Size(1100, 700));
  for (var i = 0; i < 20 && find.byKey(_cover).evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(find.byKey(_cover), findsOneWidget);
  await tester.pumpAndSettle();
  return app;
}

double _opacity(WidgetTester tester, Finder finder) {
  if (finder.evaluate().isEmpty) return 0;
  var opacity = 1.0;
  RenderObject? node = tester.renderObject(finder);
  while (node != null) {
    if (node is RenderOpacity) opacity *= node.opacity;
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    node = node.parent;
  }
  return opacity;
}

double _scale(WidgetTester tester, Finder finder) =>
    tester.renderObject(finder).getTransformTo(null).entry(0, 0);

// Sample the composited frame, including any opaque route above the heading.
Future<Uint8List> _pixels(WidgetTester tester, Rect rect) async {
  final bytes = await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(rect);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
          .buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  });
  return bytes!;
}

bool _hasInk(Uint8List pixels) {
  for (var i = 4; i < pixels.length; i += 4) {
    if ((pixels[i] - pixels[0]).abs() > 12) return true;
  }
  return false;
}

Future<void> _advance(WidgetTester tester, int ms) =>
    tester.pump(Duration(milliseconds: ms));

void main() {
  testWidgets('收藏 → 历史先淡出，随后上移，Layer 保持原位', (tester) async {
    final app = await _open(tester);
    final layer = find.byType(WindowLayer).first;
    final bounds = tester.getRect(layer);
    final backdrop = Rect.fromLTWH(bounds.left + 12, bounds.top + 8, 4, 4);
    final fill = await _pixels(tester, backdrop);
    final titleArea =
        tester.getRect(_libraryTitle).topLeft & const Size(80, 46);

    await tester.tap(find.byKey(_history));
    await tester.pump();
    await _advance(tester, 50);
    expect(_opacity(tester, _libraryTitle), allOf(greaterThan(0), lessThan(1)));
    expect(_hasInk(await _pixels(tester, titleArea)), isTrue);
    expect(_opacity(tester, _historyTitle), 0);
    expect(tester.getRect(layer), bounds);
    expect(await _pixels(tester, backdrop), fill);

    await _advance(tester, 250);
    final entering = tester.getTopLeft(_historyTitle);
    expect(_opacity(tester, _historyTitle), 1);
    expect(_opacity(tester, _libraryTitle), 0);
    expect(tester.getRect(layer), bounds);
    expect(await _pixels(tester, backdrop), fill);
    await _advance(tester, 150);
    expect(entering.dy, greaterThan(tester.getTopLeft(_historyTitle).dy));
    await app.dispose(tester);
  });

  testWidgets('封面钻取时先保留收藏，详情从中心缩放进入', (tester) async {
    final app = await _open(tester);
    final heading = tester.getTopLeft(_libraryTitle);
    final oldHeading = (heading - const Offset(24, 20)) & const Size(125, 76);
    await tester.tap(find.byKey(_cover));
    await tester.pump();
    expect(_opacity(tester, _libraryTitle), 1);
    expect(_hasInk(await _pixels(tester, oldHeading)), isTrue);
    await _advance(tester, 50);
    expect(_opacity(tester, _libraryTitle), allOf(greaterThan(0), lessThan(1)));
    expect(_hasInk(await _pixels(tester, oldHeading)), isTrue);

    await _advance(tester, 150);
    expect(_opacity(tester, _detail), allOf(greaterThan(0), lessThan(1)));
    expect(_scale(tester, _detail), allOf(greaterThan(.94), lessThan(1)));
    await app.dispose(tester);
  });

  testWidgets('详情返回时缩小离开，收藏在返回动画中可见', (tester) async {
    final app = await _open(tester);
    final heading = tester.getTopLeft(_libraryTitle);
    await tester.tap(find.byKey(_cover));
    await tester.pumpAndSettle();

    app.router.pop();
    await tester.pump();
    await _advance(tester, 50);
    expect(_opacity(tester, _detail), allOf(greaterThan(0), lessThan(1)));
    expect(_scale(tester, _detail), allOf(greaterThan(.96), lessThan(1)));

    await _advance(tester, 150);
    expect(_opacity(tester, _detail), 0);
    expect(_opacity(tester, _libraryTitle), allOf(greaterThan(0), lessThan(1)));
    final oldHeading = (heading - const Offset(24, 20)) & const Size(125, 76);
    expect(_hasInk(await _pixels(tester, oldHeading)), isTrue);
    await app.dispose(tester);
  });

  testWidgets('快速切换窗格时从当前可见的位置开始下一次刷新', (tester) async {
    final app = await _open(tester);
    await tester.tap(find.byKey(_history));
    await tester.pump();
    await _advance(tester, 200);
    final position = tester.getTopLeft(_historyTitle);

    await tester.tap(find.byKey(const ValueKey('sidebar-downloads')));
    await tester.pump();
    expect(tester.getTopLeft(_historyTitle), position);
    await _advance(tester, 50);
    expect(_opacity(tester, _historyTitle), allOf(greaterThan(0), lessThan(1)));
    expect(_opacity(tester, find.byType(DownloadsPage)), 0);
    await _advance(tester, 400);
    expect(_opacity(tester, _historyTitle), 0);
    expect(_opacity(tester, find.byType(DownloadsPage)), 1);
    await app.dispose(tester);
  });

  testWidgets('钻取中途返回时保留当前画面，并用 333 ms 完成返回', (tester) async {
    final app = await _open(tester);
    await tester.tap(find.byKey(_cover));
    await tester.pump();
    await _advance(tester, 50);
    final detailOpacity = _opacity(tester, _detail);
    final detailScale = _scale(tester, _detail);
    final libraryOpacity = _opacity(tester, _libraryTitle);

    app.router.pop();
    await tester.pump();
    expect(_opacity(tester, _detail), closeTo(detailOpacity, .001));
    expect(_scale(tester, _detail), closeTo(detailScale, .001));
    expect(_opacity(tester, _libraryTitle), closeTo(libraryOpacity, .001));
    await _advance(tester, 333);
    expect(_opacity(tester, _detail), 0);
    expect(_opacity(tester, _libraryTitle), 1);
    await tester.pumpAndSettle();
    expect(_detail, findsNothing);
    await app.dispose(tester);
  });

  testWidgets('钻取期间再推入页面时，正在淡出的收藏仍从当前画面退出', (tester) async {
    final app = await _open(tester);
    await tester.tap(find.byKey(_cover));
    await tester.pump();
    await _advance(tester, 40);
    final libraryOpacity = _opacity(tester, _libraryTitle);
    final detailOpacity = _opacity(tester, _detail);

    unawaited(app.router.push<void>(Routes.search));
    await tester.pump();
    expect(_opacity(tester, _libraryTitle), closeTo(libraryOpacity, .001));
    expect(_opacity(tester, _detail), closeTo(detailOpacity, .001));
    await _advance(tester, 50);
    expect(
      _opacity(tester, _libraryTitle),
      inExclusiveRange(0, libraryOpacity),
    );
    await _advance(tester, 400);
    await tester.pumpAndSettle();
    expect(_opacity(tester, _libraryTitle), 0);
    expect(_detail, findsNothing);
    await app.dispose(tester);
  });

  testWidgets('减弱动态效果时，窗格和路由只做 83 ms 线性淡入淡出', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final app = await _open(tester);
    await tester.tap(find.byKey(_history));
    await tester.pump();
    await _advance(tester, 41);
    expect(_opacity(tester, _libraryTitle), closeTo(42 / 83, .001));
    expect(_opacity(tester, _historyTitle), closeTo(41 / 83, .001));
    final entering = tester.getTopLeft(_historyTitle);
    await _advance(tester, 42);
    expect(_opacity(tester, _historyTitle), 1);
    expect(tester.getTopLeft(_historyTitle), entering);
    expect(_scale(tester, _historyTitle), 1);

    await tester.tap(find.byKey(const ValueKey('sidebar-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_cover));
    await tester.pump();
    await _advance(tester, 41);
    expect(_opacity(tester, _libraryTitle), closeTo(42 / 83, .001));
    expect(_opacity(tester, _detail), closeTo(41 / 83, .001));
    expect(_scale(tester, _detail), 1);
    final detailPosition = tester.getTopLeft(_detail);
    await _advance(tester, 42);
    expect(_opacity(tester, _detail), 1);
    expect(tester.getTopLeft(_detail), detailPosition);
    await app.dispose(tester);
  });
}
