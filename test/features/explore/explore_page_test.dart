import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/features/source_app/source_app_page.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _comic = 'com.example.comic';
const _novel = 'com.example.novel';
const _plain = 'com.example.plain';
const _empty = '没有提供分类或源应用的已启用源\n点右上「管理」导入并启用';

Finder _row(String id) => find.byKey(ValueKey('explore-source-$id'));

ChoiceChip _chip(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));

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
  app.router.go('/explore');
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
    app.router.go('/explore');
    await tester.pumpAndSettle();
    expect(_row(valid), findsOneWidget);
    expect(_row(invalid), findsNothing);
    await tester.tap(_row(valid));
    await tester.pumpAndSettle();
    expect(find.byType(SourceAppPage), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('源行显示类型和语言，按最近打开排序，点击进入源主页', (tester) async {
    final app = await _open(
      tester,
      saved: ExplorePreferences().opened(_comic, 100),
    );
    expect(find.text('源'), findsWidgets);
    expect(find.widgetWithText(TextButton, '管理'), findsOneWidget);
    expect(find.byTooltip('刷新'), findsNothing);
    expect(find.byTooltip('打开源主页'), findsNothing);
    expect(find.text('漫画 · zh-CN'), findsOneWidget);
    expect(find.text('小说'), findsWidgets);
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: _row(_comic), matching: find.byType(Icon)),
          )
          .icon,
      Icons.photo_library_outlined,
    );
    expect(
      tester.getTopLeft(_row(_comic)).dy,
      lessThan(tester.getTopLeft(_row(_novel)).dy),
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
          .widgetList<ChoiceChip>(find.byType(ChoiceChip))
          .map((chip) => (chip.label as Text).data),
      ['全部', '漫画', '小说'],
    );
    expect(_chip(tester, '小说').selected, isTrue);
    expect(_row(_comic), findsNothing);
    expect(_row(_novel), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, '漫画'));
    await tester.pumpAndSettle();
    expect(_chip(tester, '漫画').selected, isTrue);
    expect(_row(_comic), findsOneWidget);
    expect(_row(_novel), findsNothing);
    expect(app.explorePreferences.value.type, MediaType.comic);

    await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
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
    expect(find.byType(ChoiceChip), findsNothing);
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

  testWidgets('没有提供分类的源时提示导入', (tester) async {
    final app = await _open(tester, comics: false, novels: false);
    expect(find.text(_empty), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(_row(_plain), findsNothing);
    await app.dispose(tester);
  });
}
