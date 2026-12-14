import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/source_app/source_app_page.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

const _comic = 'com.example.comic';
const _novel = 'com.example.novel';
const _plain = 'com.example.plain';
const _empty = '没有提供分类或源应用的已启用源';

Finder _row(String id) => find.byKey(ValueKey('launcher-source-$id'));
Finder _searchOnly(String id) =>
    find.byKey(ValueKey('launcher-search-only-$id'));

AppChoiceChip _chip(WidgetTester tester, String label) =>
    tester.widget<AppChoiceChip>(find.widgetWithText(AppChoiceChip, label));

Future<AppHarness> _open(
  WidgetTester tester, {
  ExplorePreferences saved = const ExplorePreferences.empty(),
  bool comics = true,
  bool novels = true,
}) async {
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(manifest, onExplore: () async => const []),
    ),
    explorePreferences: MemoryExplorePreferencesStore(saved),
  );
  await app.install(tester, [
    if (novels)
      fakeManifestJson(
        _novel,
        name: '小说源',
        type: MediaType.novel,
        explore: true,
      ),
    if (comics)
      fakeManifestJson(_comic, name: '漫画源', lang: 'zh-CN', explore: true),
    fakeManifestJson(_plain),
  ]);
  await app.pump(tester);
  app.router.go('/sources');
  await tester.pumpAndSettle();
  return app;
}

void main() {
  testWidgets('可用 app 无分类也显示，非法 app 无分类时隐藏', (tester) async {
    const valid = 'com.example.entry-points';
    const invalid = 'com.example.invalid-app';
    final fixture = File('test/fixtures/sources/app_entry_points.json')
        .readAsStringSync();
    final rejected = jsonDecode(fixture) as Map<String, dynamic>;
    rejected['id'] = invalid;
    (rejected['app'] as Map)['tabs'] = [];
    final app = AppHarness(FakeFactory(FakeSource.new));
    await app.install(tester, [fixture, jsonEncode(rejected)]);
    await app.pump(tester);
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(_row(valid), findsOneWidget);
    expect(_row(invalid), findsNothing);
    await tester.tap(_row(valid));
    await tester.pumpAndSettle();
    expect(find.byType(SourceAppPage), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('图块显示名称与类型，按最近打开排序，点击进入源主页', (tester) async {
    final app = await _open(
      tester,
      saved: ExplorePreferences().opened(_comic, 100),
    );
    expect(find.text('源'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.widgetWithText(TextButton, '管理'),
      ),
      findsOneWidget,
    );
    expect(findTooltip('刷新'), findsNothing);
    expect(findTooltip('打开源主页'), findsNothing);
    for (final (id, name, type, initial) in [
      (_comic, '漫画源', '漫画', '漫'),
      (_novel, '小说源', '小说', '小'),
    ]) {
      for (final text in [name, type, initial]) {
        expect(
          find.descendant(of: _row(id), matching: find.text(text)),
          findsOneWidget,
          reason: '$id: $text',
        );
      }
    }
    // 图块按网格排列：最近打开的在前（同一行时更靠左）。
    final comicAt = tester.getTopLeft(_row(_comic));
    final novelAt = tester.getTopLeft(_row(_novel));
    expect(
      comicAt.dy < novelAt.dy ||
          (comicAt.dy == novelAt.dy && comicAt.dx < novelAt.dx),
      isTrue,
    );
    expect(_row(_plain), findsNothing);
    expect(app.factory.created, isEmpty);

    await tester.tap(_row(_comic));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, SourceHomeRoutes.path(_comic));
    expect(app.factory.created.single.manifest.id, _comic);
    await app.dispose(tester);
  });

  testWidgets('多种类型时按枚举顺序显示筛选，恢复并保存选择', (tester) async {
    final app = await _open(
      tester,
      saved: ExplorePreferences(type: MediaType.novel),
    );
    expect(
      tester
          .widgetList<AppChoiceChip>(find.byType(AppChoiceChip))
          .map((chip) => (chip.label as Text).data),
      ['全部', '漫画', '小说'],
    );
    expect(_chip(tester, '小说').selected, isTrue);
    expect(_row(_comic), findsNothing);
    expect(_row(_novel), findsOneWidget);

    await tester.tap(find.widgetWithText(AppChoiceChip, '漫画'));
    await tester.pumpAndSettle();
    expect(_chip(tester, '漫画').selected, isTrue);
    expect(_row(_comic), findsOneWidget);
    expect(_row(_novel), findsNothing);
    expect(app.explorePreferences.value.type, MediaType.comic);

    await tester.tap(find.widgetWithText(AppChoiceChip, '全部'));
    await tester.pumpAndSettle();
    expect(_chip(tester, '全部').selected, isTrue);
    expect(_row(_comic), findsOneWidget);
    expect(_row(_novel), findsOneWidget);
    expect(app.explorePreferences.value.type, isNull);
    await app.dispose(tester);
  });

  testWidgets('保存的类型没有匹配源时显示全部并保留偏好', (tester) async {
    final app = await _open(
      tester,
      saved: ExplorePreferences(type: MediaType.music),
    );
    expect(_chip(tester, '全部').selected, isTrue);
    expect(_row(_comic), findsOneWidget);
    expect(_row(_novel), findsOneWidget);
    expect(app.explorePreferences.value.type, MediaType.music);
    await app.dispose(tester);
  });

  testWidgets('禁用和删除的源从列表消失，只剩一种类型时隐藏筛选', (tester) async {
    final app = await _open(
      tester,
      saved: ExplorePreferences(type: MediaType.novel)
          .opened(_comic, 50)
          .opened(_novel, 100),
    );
    await tester.runAsync(() => app.registry.setEnabled(_novel, false));
    await tester.pumpAndSettle();
    expect(_row(_comic), findsOneWidget);
    expect(_row(_novel), findsNothing);
    expect(find.byType(AppChoiceChip), findsNothing);
    expect(app.explorePreferences.value.type, MediaType.novel);

    await tester.runAsync(() => app.registry.remove(_comic));
    await tester.pumpAndSettle();
    expect(_row(_comic), findsNothing);
    expect(find.text(_empty), findsOneWidget);
    expect(app.explorePreferences.value.recent.map((entry) => entry.sourceId), [
      _novel,
      _comic,
    ]);
    await app.dispose(tester);
  });

  testWidgets('只支持搜索的源折叠在末尾，展开后可进入', (tester) async {
    final app = await _open(tester, comics: false, novels: false);
    expect(find.text(_empty), findsOneWidget);
    expect(find.byType(AppChoiceChip), findsNothing);
    expect(_row(_plain), findsNothing);
    expect(find.text('仅支持搜索（1）'), findsOneWidget);
    expect(_searchOnly(_plain), findsNothing);
    await tester.tap(find.text('仅支持搜索（1）'));
    await tester.pumpAndSettle();
    await tester.tap(_searchOnly(_plain));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, SourceHomeRoutes.path(_plain));
    await app.dispose(tester);
  });

  testWidgets('没有启用的源时显示导入与规则仓库入口', (tester) async {
    final app = AppHarness(FakeFactory(FakeSource.new));
    await app.pump(tester);
    app.router.go('/sources');
    await tester.pumpAndSettle();
    expect(find.text('还没有启用的源\n导入一个源，或从规则仓库安装'), findsOneWidget);
    expect(find.text('仅支持搜索', findRichText: true), findsNothing);
    await tester.tap(find.widgetWithText(AppButton, '浏览规则仓库'));
    await tester.pumpAndSettle();
    expect(find.text('规则仓库'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, '导入源'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await app.dispose(tester);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('文字缩放 ${scale}x 时图块不溢出', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _open(tester);
      // 溢出会在布局时报错（测试框架把 FlutterError 视为失败）。
      expect(tester.takeException(), isNull);
      final tile = tester.getRect(_row(_comic));
      final label = tester.getRect(
        find.descendant(of: _row(_comic), matching: find.text('漫画')),
      );
      expect(label.bottom, lessThanOrEqualTo(tile.bottom));
      await app.dispose(tester);
    });
  }
}
