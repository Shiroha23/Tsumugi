import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/common/detail/media_detail_provider.dart';
import 'package:tsumugi/features/novel/novel_routes.dart';
import 'package:tsumugi/features/source_app/source_app_page.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _id = 'com.example.entry-points';
const _fixture = 'test/fixtures/sources/app_entry_points.json';

void main() {
  final routes = {
    MediaType.comic: ComicRoutes.detail,
    MediaType.novel: NovelRoutes.detail,
    MediaType.video: VideoRoutes.detail,
  };
  for (final entry in routes.entries) {
    testWidgets('${entry.key.name} 详情简介下显示本源链接并处理各类跳转', (tester) async {
      final manifest = jsonDecode(File(_fixture).readAsStringSync()) as Map;
      manifest['type'] = entry.key.name;
      final requests = <AppDataRequest>[];
      final app = AppHarness(
        FakeFactory(
          (manifest) => FakeSource(
            manifest,
            onDetail: (id) async => Detail(
              id: id,
              title: id == '/one' ? '详情一' : '详情二',
              description: '这里是简介',
              links: id == '/one'
                  ? [
                      const LinkItem(title: '<同源条目>', link: ItemLink('/two')),
                      LinkItem(
                        title: '作者入口',
                        link: PageLink('author', params: {'id': '作者甲'}),
                      ),
                      LinkItem(
                        title: '分类入口',
                        link: PageLink(
                          'browse',
                          params: {'id': '参数 /&', 'extra': '丢弃'},
                        ),
                      ),
                      const LinkItem(title: '搜索入口', link: SearchLink('关键词 /&')),
                    ]
                  : [],
            ),
            onAppData: (request) async {
              requests.add(request);
              return const AppSearchItemsResult([], false);
            },
          ),
        ),
      );
      await app.install(tester, [jsonEncode(manifest)]);
      await app.pump(tester);
      app.router.go(entry.value(_id, '/one'));
      await tester.pumpAndSettle();
      final chip = find.widgetWithText(AppActionChip, '<同源条目>');
      expect(
        tester.getTopLeft(chip).dy,
        greaterThan(tester.getTopLeft(find.text('这里是简介')).dy),
      );
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(app.factory.created.single.details, ['/one', '/two']);
      expect(find.byType(AppActionChip), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(AppActionChip, '作者入口'));
      await tester.pumpAndSettle();
      expect(find.byType(SourceAppSubpage), findsOneWidget);
      expect(find.text('作者 作者甲'), findsOneWidget);
      expect(requests.last.params, {'id': '作者甲'});
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(chip, findsOneWidget);

      await tester.tap(find.widgetWithText(AppActionChip, '分类入口'));
      await tester.pumpAndSettle();
      expect(find.byType(SourceAppPage), findsOneWidget);
      expect(
        tester
            .widget<AppTabBar>(
              find.byKey(const ValueKey('source-app-top-tabs')),
            )
            .controller
            .index,
        1,
      );
      expect(requests.last.params, {'id': '参数 /&'});
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(chip, findsOneWidget);

      await tester.tap(find.widgetWithText(AppActionChip, '搜索入口'));
      await tester.pumpAndSettle();
      expect(find.byType(SourceAppPage), findsOneWidget);
      expect(app.factory.created.single.searches, [('关键词 /&', 1)]);
      await app.dispose(tester);
    });
  }

  testWidgets('详情压栈打开同源标签后，原来的源应用状态仍在', (tester) async {
    var feedLoads = 0;
    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(
          manifest,
          onAppData: (request) async {
            final number = ++feedLoads;
            return AppSearchItemsResult([
              SearchItem(id: '/one', title: '条目$number'),
            ], false);
          },
          onDetail: (id) async => Detail(
            id: id,
            title: '详情',
            links: [LinkItem(title: '分类入口', link: PageLink('browse'))],
          ),
        ),
      ),
    );
    await app.install(tester, [File(_fixture).readAsStringSync()]);
    await app.pump(tester);
    app.router.go(SourceHomeRoutes.path(_id));
    await tester.pumpAndSettle();
    await tester.tap(find.text('条目1'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppActionChip, '分类入口'));
    await tester.pumpAndSettle();
    expect(find.text('条目2'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('条目1'), findsOneWidget);
    expect(feedLoads, 2);
    await app.dispose(tester);
  });

  testWidgets('源未提供搜索时详情隐藏搜索链接', (tester) async {
    final manifest = jsonDecode(File(_fixture).readAsStringSync()) as Map;
    (manifest['rules'] as Map).remove('search');
    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(
          manifest,
          onDetail: (id) async => Detail(
            id: id,
            title: '详情',
            links: const [
              LinkItem(title: '搜索入口', link: SearchLink('关键词')),
              LinkItem(title: '同源条目', link: ItemLink('/two')),
            ],
          ),
        ),
      ),
    );
    await app.install(tester, [jsonEncode(manifest)]);
    await app.pump(tester);
    app.router.go(ComicRoutes.detail(_id, '/one'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppActionChip, '搜索入口'), findsNothing);
    expect(find.widgetWithText(AppActionChip, '同源条目'), findsOneWidget);
    await app.dispose(tester);
  });
  for (final change in ['禁用源', '移除目标页', '升级为不支持的 app 版本']) {
    testWidgets('详情打开后$change，隐藏失效链接', (tester) async {
      final manifest = jsonDecode(File(_fixture).readAsStringSync()) as Map;
      final app = AppHarness(
        FakeFactory((manifest) => FakeSource(manifest)),
        overrides: [
          // 模拟详情数据仍保留旧链接，由界面按当前源状态过滤。
          mediaDetailProvider(_id, '/one').overrideWith(
            (ref) async => MediaDetailData(
              detail: Detail(
                id: '/one',
                title: '详情',
                links: [
                  LinkItem(title: '作者入口', link: PageLink('author')),
                  LinkItem(title: '分类入口', link: PageLink('browse')),
                  const LinkItem(title: '同源条目', link: ItemLink('/two')),
                  const LinkItem(title: '搜索入口', link: SearchLink('关键词')),
                ],
              ),
              sourceHeaders: const {},
            ),
          ),
        ],
      );
      final author = find.widgetWithText(AppActionChip, '作者入口');
      final otherLinks = [
        for (final title in ['分类入口', '同源条目', '搜索入口'])
          find.widgetWithText(AppActionChip, title),
      ];
      await app.install(tester, [jsonEncode(manifest)]);
      await app.pump(tester);
      app.router.go(ComicRoutes.detail(_id, '/one'));
      await tester.pumpAndSettle();
      for (final chip in [author, ...otherLinks]) {
        expect(chip, findsOneWidget);
      }

      if (change == '禁用源') {
        await tester.runAsync(() => app.registry.setEnabled(_id, false));
      } else {
        manifest['version'] = '2.0.0';
        final structure = manifest['app'] as Map;
        if (change == '移除目标页') {
          (structure['pages'] as Map).remove('author');
        } else {
          structure['version'] = 999;
        }
        await app.install(tester, [jsonEncode(manifest)]);
      }
      await tester.pumpAndSettle();
      expect(find.text('详情'), findsWidgets);
      expect(author, findsNothing);
      for (final chip in otherLinks) {
        expect(chip, change == '移除目标页' ? findsOneWidget : findsNothing);
      }
      await app.dispose(tester);
    });
  }
}
