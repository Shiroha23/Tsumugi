import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/library/history_page.dart';
import 'package:tsumugi/features/search/search_controller.dart';
import 'package:tsumugi/features/sources/sources_page.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/cupertino_search_bar.dart';
import 'package:tsumugi/shared/ui/native/native_bar.dart';
import 'package:tsumugi/shared/ui/native/native_covers.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../native_tree.dart'
    show
        allNativeNodes,
        dispatchNative,
        findNative,
        nativeBarTree,
        sendNativeTo;

/// iPhone 的 SwiftUI 外壳（docs/design/ios.md §13）。测试里没有系统视图，
/// 检查发给系统的描述，并像系统那样发回事件。
void main() {
  List<Map<String, Object?>> nodes(WidgetTester tester) =>
      allNativeNodes(tester);

  Map<String, Object?> node(
    WidgetTester tester,
    String type, [
    String? prop,
    Object? value,
  ]) => nodes(tester).firstWhere(
    (n) =>
        n['type'] == type &&
        (prop == null || (n['props']! as Map)[prop] == value),
    orElse: () => fail('没有 $type $prop=$value'),
  );

  Future<void> send(
    WidgetTester tester,
    Map<String, Object?> node,
    String event, [
    Object? value,
  ]) async {
    expect(dispatchNative(tester, node, event, value), isTrue);
    await tester.pumpAndSettle();
  }

  bool hasText(WidgetTester tester, String text) => nodes(tester)
      .any((n) => n['type'] == 'text' && (n['props']! as Map)['text'] == text);

  /// [seed] 在打开应用前写入数据。
  Future<AppHarness> pump(
    WidgetTester tester, {
    Future<void> Function(AppHarness app)? seed,
    Size size = const Size(402, 874),
  }) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.cupertino,
      nativeControls: true,
      overrides: [nativeShellProvider.overrideWithValue(true)],
    );
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester, size: size);
    return app;
  }

  /// 含有 [route] 这一页的导航。
  Map<String, Object?> stackOf(WidgetTester tester, String route) =>
      nodes(tester).firstWhere(
        (n) =>
            n['type'] == 'navigationStack' &&
            ((n['props']! as Map)['routes']! as List).contains(route),
      );

  String selected(WidgetTester tester) =>
      (node(tester, 'tabs')['props']! as Map)['value'] as String;

  testWidgets('导航栏右侧的按钮随页面变化，位置在状态栏下方', (tester) async {
    final app = await pump(tester);
    expect(nativeBarTree(tester), isNull);
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(nativeBarTree(tester), isNotNull);
    final bar = tester.getRect(find.byType(NativeBarActions));
    expect(bar.right, 402 - 16);
    expect(bar.height, 44);
    await send(tester, node(tester, 'button', 'label', '源管理'), 'press');
    for (final label in ['规则仓库', '导入源']) {
      expect(
        allNativeNodes(tester).where(
          (n) =>
              (n['type'] == 'button' || n['type'] == 'menu') &&
              (n['props']! as Map)['label'] == label,
        ),
        isNotEmpty,
        reason: label,
      );
    }
    await app.dispose(tester);
  });

  testWidgets('导航栏放不下的标题截断，放得下的不变', (tester) async {
    final app = await pump(tester);
    final context = tester.element(find.byType(BloomNativeView).first);
    expect(NativeBarActions.fitTitle(context, '短标题', 1), '短标题');
    final long = NativeBarActions.fitTitle(context, '很长的标题' * 20, 1);
    expect(long, endsWith('…'));
    expect(long.length, lessThan(40));
    await app.dispose(tester);
  });

  test('横滑一行不用按需加载的容器：它按第一项估算高度', () {
    final shelf = nativeShelf(
      spacing: 8,
      children: [BloomNativeText('一')],
    ).toMap();
    expect('$shelf', isNot(contains('lazyHStack')));
    expect('$shelf', isNot(contains('lazyRow')));
  });

  testWidgets('四个标签由系统标签栏切换，路由跟着变', (tester) async {
    final app = await pump(tester);
    expect(selected(tester), 'library');
    await send(tester, node(tester, 'tabs'), 'select', 'me');
    expect(selected(tester), 'me');
    expect(app.router.state.uri.path, '/me');
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(selected(tester), 'sources');
    await app.dispose(tester);
  });

  testWidgets('iPad：系统侧边栏切换标签，历史与下载直接打开', (tester) async {
    final app = await pump(tester, size: const Size(1194, 834));
    expect(nodes(tester).where((n) => n['type'] == 'tabs'), isEmpty);
    expect(node(tester, 'navigationSplitView'), isNotNull);
    await send(tester, node(tester, 'button', 'label', '历史'), 'press');
    expect(app.router.state.uri.path, '/me');
    expect((stackOf(tester, '/me/history')['props']! as Map)['path'], [
      '/me/history',
    ]);
    await send(tester, node(tester, 'button', 'label', '收藏'), 'press');
    expect(app.router.state.uri.path, '/library');
    await app.dispose(tester);
  });

  testWidgets('iPad：侧边栏收起后页面按整个窗口排版，转动后由系统重新决定', (tester) async {
    final app = await pump(tester, size: const Size(1194, 834));
    double width() =>
        MediaQuery.sizeOf(tester.element(find.byType(BloomNativeView).first))
            .width;
    expect(width(), 1194 - 320);
    await send(
      tester,
      node(tester, 'navigationSplitView'),
      'visibility',
      'detailOnly',
    );
    expect(width(), 1194);
    tester.view.physicalSize =
        const Size(834, 1194) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    expect(width(), 834);
    // 竖屏是顶部标签栏，历史与下载接在系统侧边栏下面。
    expect(
      nodes(tester).where((n) => n['type'] == 'navigationSplitView'),
      isEmpty,
    );
    expect((node(tester, 'tabs')['props']! as Map)['sidebarAdaptable'], isTrue);
    await send(tester, node(tester, 'button', 'label', '历史'), 'press');
    expect(selected(tester), 'me');
    expect((stackOf(tester, '/me/history')['props']! as Map)['path'], [
      '/me/history',
    ]);
    tester.view.physicalSize =
        const Size(1194, 834) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    expect(
      (node(tester, 'navigationSplitView')['props']! as Map)['visibility'],
      'automatic',
    );
    await app.dispose(tester);
  });

  testWidgets('外观在系统导航里打开，选择后保存并切换深浅色', (tester) async {
    final app = await pump(tester);
    await send(tester, stackOf(tester, '/me/appearance'), 'path', [
      '/me/appearance',
    ]);
    expect((stackOf(tester, '/me/appearance')['props']! as Map)['path'], [
      '/me/appearance',
    ]);
    await send(tester, node(tester, 'button', 'label', '深色'), 'press');
    expect(
      app.container.read(appearanceSettingsProvider).themeMode.name,
      'dark',
    );
    await app.dispose(tester);
  });

  testWidgets('没有换的页面盖在外壳上打开，返回后回到原来的标签', (tester) async {
    final app = await pump(tester);
    app.router.go('/sources');
    await tester.pumpAndSettle();
    app.router.push('/sources/manage').ignore();
    await tester.pumpAndSettle();
    expect(find.byType(SourcesPage), findsOneWidget);
    app.router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(SourcesPage), findsNothing);
    expect(selected(tester), 'sources');
    await app.dispose(tester);
  });

  testWidgets('历史在系统导航里打开，返回后内容还在，可删除', (tester) async {
    final app = await pump(
      tester,
      seed: (app) => app.container
          .read(historyRepositoryProvider)
          .recordProgress(
            const LibraryItem(
              sourceId: 'example',
              itemId: 'a',
              mediaType: MediaType.comic,
              title: '漫画甲',
            ),
            unitId: 'u1',
            unitTitle: '第 1 话',
          ),
    );
    app.router.go('/me');
    await tester.pumpAndSettle();
    // 没打开过的页不描述内容。
    expect(nodes(tester).where((n) => n['type'] == 'swipeActions'), isEmpty);
    await send(tester, stackOf(tester, '/me/history'), 'path', ['/me/history']);
    expect(
      nodes(tester).where((n) => n['type'] == 'swipeActions'),
      hasLength(1),
    );
    await send(tester, stackOf(tester, '/me/history'), 'path', <String>[]);
    expect(
      nodes(tester).where((n) => n['type'] == 'swipeActions'),
      hasLength(1),
    );
    expect(find.byType(HistoryPage), findsNothing);
    await send(tester, node(tester, 'swipeActions'), 'select', 'delete');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(nodes(tester).where((n) => n['type'] == 'swipeActions'), isEmpty);
    await app.dispose(tester);
  });

  testWidgets('下载、同步、许可证都在系统导航里', (tester) async {
    final app = await pump(tester);
    app.router.go('/me');
    await tester.pumpAndSettle();
    await send(tester, stackOf(tester, '/me/history'), 'path', [
      '/me/downloads',
    ]);
    expect(node(tester, 'contentUnavailable', 'title', '还没有下载'), isNotNull);

    await send(tester, stackOf(tester, '/me/history'), 'path', ['/me/sync']);
    await send(
      tester,
      node(tester, 'textField', 'placeholder', 'https://dav.example.com/'),
      'change',
      'https://dav.example.com/',
    );
    expect(
      (node(tester, 'button', 'label', '保存')['props']! as Map)['enabled'],
      isTrue,
    );
    expect(
      nodes(tester).where(
        (n) =>
            n['type'] == 'textField' && (n['props']! as Map)['secure'] == true,
      ),
      hasLength(1),
    );
    await app.dispose(tester);
  });

  testWidgets('源管理与规则仓库在系统导航里，开关能停用源', (tester) async {
    final app = await pump(
      tester,
      seed: (app) async {
        for (final id in ['甲', '乙']) {
          await app.registry.importText(
            fakeManifestJson(
              'com.example.${id == '甲' ? 'a' : 'b'}',
              name: '源$id',
            ),
          );
        }
      },
    );
    app.router.go('/sources');
    await tester.pumpAndSettle();
    const manage = '/sources/manage';
    await send(tester, node(tester, 'button', 'label', '源管理'), 'press');
    expect((stackOf(tester, manage)['props']! as Map)['path'], [manage]);
    expect(find.byType(SourcesPage), findsNothing);
    expect(hasText(tester, '源甲'), isTrue);

    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }

    final swipe = nodes(tester).firstWhere((n) => n['type'] == 'swipeActions');
    expect(
      ((swipe['props']! as Map)['actions']! as List).single['id'],
      'delete',
    );
    await send(tester, node(tester, 'toggle', 'value', true), 'change', false);
    await settle();
    expect(
      nodes(tester).where(
        (n) => n['type'] == 'toggle' && (n['props']! as Map)['value'] == false,
      ),
      hasLength(1),
    );

    await send(tester, node(tester, 'button', 'label', '规则仓库'), 'press');
    expect((stackOf(tester, manage)['props']! as Map)['path'], [
      manage,
      '/sources/manage/repositories',
    ]);
    expect(node(tester, 'button', 'label', '添加仓库'), isNotNull);
    await app.dispose(tester);
  });

  test('拖动排序按 SwiftUI onMove 的规则换算', () {
    const ids = ['a', 'b', 'c', 'd'];
    expect(nativeListMove(ids, ['a'], 3), ['b', 'c', 'a', 'd']);
    expect(nativeListMove(ids, ['d'], 0), ['d', 'a', 'b', 'c']);
    expect(nativeListMove(ids, ['a', 'c'], 4), ['b', 'd', 'a', 'c']);
    expect(nativeListMove(ids, ['b'], 1), ids);
  });

  testWidgets('收藏：列出条目，按类型筛选，长按菜单取消收藏', (tester) async {
    final app = await pump(
      tester,
      seed: (app) async {
        final repository = app.container.read(libraryRepositoryProvider);
        for (final (id, title, type) in [
          ('a', '漫画甲', MediaType.comic),
          ('b', '小说乙', MediaType.novel),
        ]) {
          await repository.add(
            LibraryItem(
              sourceId: 'example',
              itemId: id,
              mediaType: type,
              title: title,
            ),
          );
        }
      },
    );
    expect(hasText(tester, '漫画甲'), isTrue);
    expect(hasText(tester, '小说乙'), isTrue);

    final picker = node(tester, 'picker', 'label', '收藏');
    expect((picker['props']! as Map)['options'], ['全部', '漫画', '小说', '已下载']);
    await send(tester, picker, 'select', 2);
    expect(hasText(tester, '漫画甲'), isFalse);
    expect(hasText(tester, '小说乙'), isTrue);

    await send(tester, node(tester, 'contextMenu'), 'select', 'remove');
    await sendNativeTo(tester, 'button', '确认取消收藏', 'press');
    expect(findNative(tester, 'alert', (_) => true), isNull);
    expect(hasText(tester, '小说乙'), isFalse);
    await app.dispose(tester);
  });

  testWidgets('搜索：提交后开始，取消后清空', (tester) async {
    final app = await pump(tester);
    Map<String, Object?> page() => nodes(tester).firstWhere(
      (n) =>
          n['type'] == 'navigation' &&
          (n['props']! as Map)['searchPrompt'] != null,
    );
    // 大标题在导航栏那一行里，不另占一行。
    expect((page()['props']! as Map)['title'], '');
    expect(hasText(tester, '搜索'), isTrue);
    await send(tester, page(), 'search', '关键词');
    await send(tester, page(), 'searchSubmit', '关键词');
    expect(app.container.read(sourceSearchControllerProvider).keyword, '关键词');
    await send(tester, page(), 'search', '');
    expect(app.container.read(sourceSearchControllerProvider).started, isFalse);
    await send(tester, page(), 'searchSubmit', '关键词');
    await send(tester, page(), 'searchCancelled');
    expect(app.container.read(sourceSearchControllerProvider).started, isFalse);
    expect((page()['props']! as Map)['searchText'], '');
    await app.dispose(tester);
  });

  testWidgets('根页的大标题在页面里，滚走后显示小标题；iPad 仍用系统的', (tester) async {
    Future<AppHarness> open(Size size) => pump(
      tester,
      size: size,
      seed: (app) => app.container
          .read(libraryRepositoryProvider)
          .add(
            const LibraryItem(
              sourceId: 'example',
              itemId: 'a',
              mediaType: MediaType.comic,
              title: '漫画甲',
            ),
          ),
    );
    Iterable<Object?> titles() => nodes(tester)
        .where(
          (n) => n['type'] == 'text' && (n['props']! as Map)['text'] == '收藏',
        )
        .map((n) => (n['props']! as Map)['style']);
    bool system() => nodes(tester).any(
      (n) =>
          n['type'] == 'navigationTitle' &&
          (n['props']! as Map)['title'] == '收藏',
    );

    var app = await open(const Size(402, 874));
    expect(titles(), ['largeTitle']);
    expect(system(), isFalse);
    final title = nodes(tester).firstWhere((n) => n['type'] == 'scrollTarget');
    await send(tester, title, 'visibility', true);
    await send(tester, title, 'visibility', false);
    expect(titles(), containsAll(['largeTitle', 'headline']));
    await send(tester, title, 'visibility', true);
    expect(titles(), ['largeTitle']);
    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);

    app = await open(const Size(1194, 834));
    expect(titles(), isNot(contains('largeTitle')));
    expect(system(), isTrue);
    await app.dispose(tester);
  });

  testWidgets('源与我的的大标题叠在导航栏那一行，进下级页后收起', (tester) async {
    final app = await pump(tester);
    String? title() =>
        tester.widget<NativeBarTitle>(find.byType(NativeBarTitle)).title;
    expect(title(), isNull);
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(title(), '源');
    app.router.go('/me');
    await tester.pumpAndSettle();
    expect(title(), '我的');
    final view = tester.getRect(
      find.descendant(
        of: find.byType(NativeBarTitle),
        matching: find.byType(BloomNativeView),
      ),
    );
    expect(view.left, 16);
    expect(view.height, 44);
    await send(tester, stackOf(tester, '/me/history'), 'path', ['/me/history']);
    expect(title(), isNull);
    await send(tester, stackOf(tester, '/me/history'), 'path', <String>[]);
    expect(title(), '我的');
    await app.dispose(tester);
  });

  testWidgets('许可证的搜索框叠在列表底部，离开这一页就没有', (tester) async {
    LicenseRegistry.addLicense(
      () => Stream.value(
        const LicenseEntryWithLineBreaks(['example_package'], '许可证'),
      ),
    );
    final app = await pump(tester);
    app.router.go('/me');
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoListSearch), findsNothing);
    await send(tester, stackOf(tester, '/me/history'), 'path', [
      '/me/about',
      '/me/about/licenses',
    ]);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    final field = find.byType(CupertinoListSearch);
    expect(field, findsOneWidget);
    expect(tester.getRect(field).bottom, lessThanOrEqualTo(874 - 62));
    expect(hasText(tester, 'example_package'), isTrue);
    await tester.enterText(find.byType(EditableText), '没有这个包');
    await tester.pumpAndSettle();
    expect(hasText(tester, 'example_package'), isFalse);
    await send(tester, stackOf(tester, '/me/history'), 'path', <String>[]);
    expect(field, findsNothing);
    await app.dispose(tester);
  });

  group('封面', () {
    Future<Uint8List> picture(int width, int height) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..color = const Color(0xFFFF0000),
      );
      final image = await recorder.endRecording().toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    }

    testWidgets('裁成格子的尺寸，横竖不同时也铺满', (tester) async {
      await tester.runAsync(() async {
        for (final (w, h) in [(300, 420), (400, 200)]) {
          final png = await renderNativeCover(await picture(w, h), 90, 120);
          final codec = await ui.instantiateImageCodec(png);
          final image = (await codec.getNextFrame()).image;
          expect((image.width, image.height), (90, 120));
          final pixels = (await image.toByteData())!;
          // 四角与中间都是图片的颜色，没有露底。
          for (final (x, y) in [
            (0, 0),
            (89, 0),
            (0, 119),
            (89, 119),
            (45, 60),
          ]) {
            final at = (y * 90 + x) * 4;
            expect(pixels.getUint8(at), greaterThan(250));
            expect(pixels.getUint8(at + 3), greaterThan(250));
          }
        }
      });
    });

    testWidgets('模糊铺底的边缘不发白；带阴影的四周留透明边', (tester) async {
      await tester.runAsync(() async {
        // 横图放进方格：上下是模糊的底，边缘仍不透明。
        final square = await renderNativeCover(await picture(400, 200), 80, 80);
        final codec = await ui.instantiateImageCodec(square);
        final image = (await codec.getNextFrame()).image;
        final pixels = (await image.toByteData())!;
        for (final (x, y) in [(0, 0), (79, 0), (0, 79), (40, 0)]) {
          expect(pixels.getUint8((y * 80 + x) * 4 + 3), greaterThan(250));
        }

        final shadowed = await renderNativeCover(
          await picture(300, 400),
          90,
          120,
          shadow: (scale: 1, radius: 10),
        );
        final framed = (await (await ui.instantiateImageCodec(
          shadowed,
        )).getNextFrame()).image;
        const margin = nativeCoverShadowMargin;
        expect(framed.width, 90 + 2 * margin);
        expect(framed.height, 120 + 2 * margin);
        final data = (await framed.toByteData())!;
        int alpha(int x, int y) =>
            data.getUint8((y * framed.width + x) * 4 + 3);
        expect(alpha(0, 0), lessThan(3));
        expect(alpha(margin.toInt() + 45, margin.toInt() + 60), 255);
        // 下面的阴影。
        expect(
          alpha(margin.toInt() + 45, margin.toInt() + 124),
          inInclusiveRange(10, 60),
        );
      });
    });

    test('键区分源、地址与尺寸', () {
      final keys = {
        NativeCovers.keyOf('a', 'https://example.com/1', 90, 120),
        NativeCovers.keyOf('b', 'https://example.com/1', 90, 120),
        NativeCovers.keyOf('a', 'https://example.com/2', 90, 120),
        NativeCovers.keyOf('a', 'https://example.com/1', 56, 56),
      };
      expect(keys, hasLength(4));
      expect(File(keys.first).path, matches(RegExp(r'^[0-9a-f]{64}$')));
    });
  });
}
