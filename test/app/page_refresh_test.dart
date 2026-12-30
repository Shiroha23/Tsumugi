import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/page_refresh.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/source.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../shot_fonts.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

const _shotDir = String.fromEnvironment('SHOT_DIR');
const _id = 'com.example.refresh';
const _short = '短标题';
const _long = '这是一个特别特别长的作品名称，长到两行也放不下，只能在末尾显示省略号，所以鼠标停上去时要显示全名';

String _manifest() {
  final manifest =
      jsonDecode(fakeManifestJson(_id, name: '示例应用')) as Map<String, dynamic>;
  Map<String, Object?> data(String name) => {
    'request': {'url': '/$name'},
    'list': 'css:li',
    'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
  };
  Map<String, Object?> page(String name) => {
    'sections': [
      {'type': 'grid', 'title': name, 'data': data(name)},
    ],
  };
  manifest['app'] = {
    'version': 1,
    'tabs': [
      {'page': 'home', 'title': '首页', 'icon': 'home'},
      {'page': 'other', 'title': '分类', 'icon': 'category'},
    ],
    'pages': {'home': page('home'), 'other': page('other')},
  };
  return jsonEncode(manifest);
}

void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  setUpAll(loadShotFonts);

  Future<(AppHarness, List<String>)> open(WidgetTester tester) async {
    final calls = <String>[];
    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(
          manifest,
          onAppData: (request) async {
            calls.add(
              (((request.rule as DeclarativeAppDataRule).json['request'])
                      as Map)['url']
                  as String,
            );
            return const AppSearchItemsResult([
              SearchItem(id: '/1', title: _long),
              SearchItem(id: '/2', title: _short),
            ], false);
          },
        ),
      ),
      overrides: [repositoryUpdateSchedulerProvider.overrideWith((ref) {})],
    );
    await app.install(tester, [_manifest()]);
    app.router.go(SourceHomeRoutes.path(_id));
    await app.pump(
      tester,
      size: const Size(1200, 800),
      app: const TsumugiApp(),
    );
    return (app, calls);
  }

  Future<void> f5(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
  }

  testWidgets('源应用：F5 与源菜单的「刷新」只重新请求当前标签页', variant: windows, (tester) async {
    final (app, calls) = await open(tester);
    expect(calls, ['/home']);
    await f5(tester);
    expect(calls, ['/home', '/home']);

    await tester.tap(find.text('分类'));
    await tester.pumpAndSettle();
    calls.clear();
    await f5(tester);
    expect(calls, ['/other']);

    await tester.tap(findTooltip('源菜单'));
    await tester.pumpAndSettle();
    // 菜单打开时不刷新下面的页面。
    await f5(tester);
    expect(calls, ['/other']);
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(calls, ['/other', '/other']);

    // 离开后不再刷新这一页。
    app.router.go('/');
    await tester.pumpAndSettle();
    calls.clear();
    await f5(tester);
    expect(calls, isEmpty);
    await app.dispose(tester);
  });

  testWidgets('F5 重新读取源管理的列表', variant: windows, (tester) async {
    final (app, _) = await open(tester);
    app.router.go(SourcesRoutes.manage);
    await tester.pumpAndSettle();
    var reads = 0;
    final sub = app.container.listen(
      installedSourcesProvider(),
      (_, next) => reads += next.isLoading ? 1 : 0,
    );
    await f5(tester);
    expect(reads, greaterThan(0));
    sub.close();
    await app.dispose(tester);
  });

  testWidgets('每个路由只刷新自己；不能刷新时返回 false', (tester) async {
    final calls = <String>[];
    Widget page(String name, {bool enabled = true}) => PageRefresh(
      onRefresh: enabled ? () => calls.add(name) : null,
      child: Text(name),
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: page('下层')),
    );
    final bottom = ModalRoute.of(tester.element(find.text('下层')))!;
    final top = AppPageRoute<void>.imperative(
      builder: (_) => page('上层', enabled: false),
    );
    navigator.currentState!.push(top);
    await tester.pumpAndSettle();
    expect(PageRefresh.run(top), isFalse);
    expect(PageRefresh.run(bottom), isTrue);
    expect(calls, ['下层']);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(PageRefresh.run(top), isFalse);
  });

  testWidgets('标题显示不全时悬停显示全名，显示得全时没有提示', variant: windows, (tester) async {
    final (app, _) = await open(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    Future<void> hover(String title) async {
      final center = tester.getCenter(find.text(title).first);
      await mouse.moveTo(center);
      await tester.pump();
      await mouse.moveTo(center + const Offset(2, 0));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }

    await hover(_short);
    expect(find.text(_short), findsOneWidget);
    await hover(_long);
    expect(find.text(_long), findsNWidgets(2));
    if (_shotDir.isNotEmpty) {
      await tester.runAsync(() async {
        final layer =
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        final image = await layer.toImage(
          const Offset(0, 0) & const Size(1200, 800),
        );
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shotDir/tooltip.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text(_long), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('截断提示只用于 Windows', (tester) async {
    for (final (style, count) in [
      (AppPlatformStyle.fluent, 1),
      (AppPlatformStyle.material, 0),
    ]) {
      await tester.pumpWidget(
        AppPlatformStyleScope(
          style: style,
          child: f.FluentApp(
            home: Align(
              child: SizedBox(
                key: ValueKey(style),
                width: 80,
                child: const TruncationTooltip(
                  message: _long,
                  child: Text(
                    _long,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text(_long)));
      await tester.pumpAndSettle();
      expect(find.byType(f.Tooltip), findsNWidgets(count));
      await mouse.removePointer();
    }
  });
}
