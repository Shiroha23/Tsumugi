import 'package:fluent_ui/fluent_ui.dart' as f;

// Windows 逐页验收（省略 SHOT_STYLES 可跑全部，多个风格用逗号分隔）：
// flutter test integration_test/screenshots_test.dart -d windows --dart-define=SHOT_DIR=C:/Temp/tsumugi --dart-define=SHOT_STYLES=fluent
// Android（PowerShell，先设置电脑上的输出目录）：
// $env:SHOT_DIR='C:/Temp/tsumugi'
// flutter drive --driver=test_driver/screenshots_driver.dart --target=integration_test/screenshots_test.dart -d <设备>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/history/history_repository.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/library/library_repository.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../test/features/app_harness.dart';
import '../test/fixtures/sources/screenshot_source.dart';
import '../test/sources/runtime/runtime_support.dart';

const _out = String.fromEnvironment('SHOT_DIR');

LibraryItem _item(String src, String id, String title, MediaType type) =>
    LibraryItem(sourceId: src, itemId: id, title: title, mediaType: type);

Future<void> _shot(WidgetTester tester, String name, Size size) async {
  await tester.pumpAndSettle();
  if (Platform.isAndroid) {
    await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(name);
    return;
  }
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & size);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerScreenshots();
}

void registerScreenshots({bool layoutOnly = false}) {
  // flutter test 会显式关闭原生结果上报，flutter drive 保留默认值。
  const nativeReporting = bool.fromEnvironment(
    'INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE',
    defaultValue: true,
  );
  final device = Platform.isAndroid;
  const styles = String.fromEnvironment('SHOT_STYLES');
  for (final style in AppPlatformStyle.values) {
    if (layoutOnly) {
      if (style != AppPlatformStyle.fluent) continue;
    } else if (device) {
      if (style != AppPlatformStyle.material) continue;
    } else if (styles.isNotEmpty && !styles.split(',').contains(style.name)) {
      continue;
    }
    testWidgets('逐页${layoutOnly ? "布局" : "截图"} ${style.name}', (tester) async {
      if (device) {
        await IntegrationTestWidgetsFlutterBinding.instance
            .convertFlutterSurfaceToImage();
        await tester.pump();
      } else if (!layoutOnly) {
        await tester.runAsync(() => Directory(_out).create(recursive: true));
      }
      final platform = switch (style) {
        AppPlatformStyle.material => TargetPlatform.android,
        AppPlatformStyle.fluent => TargetPlatform.windows,
        AppPlatformStyle.cupertino => TargetPlatform.iOS,
      };
      const results = [
        SearchItem(id: 'a', title: '星之栖处'),
        SearchItem(id: 'g', title: '星空列车'),
        SearchItem(id: 'h', title: '星海拾光'),
      ];
      final app = AppHarness(
        FakeFactory(
          (manifest) => FakeSource(
            manifest,
            onExplore: () async => const [],
            onSearch: (keyword, page) async =>
                const PageResult(items: results, hasMore: false),
            onDetail: (id) async => Detail(
              id: id,
              title: results.first.title,
              author: "示例作者",
              units: [
                for (var i = 1; i <= 16; i++) Unit(id: "c$i", title: "第 $i 话"),
              ],
            ),
            onAppData: (_) async => AppSearchItemsResult(results, false),
          ),
        ),
        style: style,
      );
      try {
        await app.install(tester, [
          screenshotSource('com.example.comic'),
          fakeManifestJson(
            'com.example.novel',
            name: '小说样例',
            type: MediaType.novel,
            explore: true,
          ),
          fakeManifestJson(
            'com.example.video',
            name: '影视样例',
            type: MediaType.video,
            explore: true,
          ),
          fakeManifestJson('com.example.plain', name: '搜索样例'),
        ]);
        final items = [
          _item('com.example.comic', 'a', '星之栖处', MediaType.comic),
          _item('com.example.novel', 'b', '雨夜纸鹤', MediaType.novel),
          _item('com.example.comic', 'c', '青石巷的钟表匠', MediaType.comic),
          _item('com.example.video', 'd', '北方的灯塔', MediaType.video),
          _item('com.example.novel', 'e', '白昼航线', MediaType.novel),
          _item('com.example.comic', 'f', '猫与图书馆', MediaType.comic),
        ];
        await tester.runAsync(() async {
          final library = LibraryRepository(app.db);
          final history = HistoryRepository(app.db);
          for (final i in items) {
            await library.add(i);
          }
          await history.recordProgress(
            items[1],
            unitId: 'c3',
            unitTitle: '第 3 章',
            page: 7,
            pageCount: 10,
          );
          await history.recordProgress(
            items[0],
            unitId: 'c12',
            unitTitle: '第 12 话',
            page: 8,
            pageCount: 20,
          );
        });

        final pages = {
          'library': '/library',
          'history': '/me/history',
          'downloads': '/me/downloads',
          'sources': '/sources',
          'manage': '/sources/manage',
          'search': Uri(
            path: '/search',
            queryParameters: {'q': '星'},
          ).toString(),
          'detail': '/comic/com.example.comic/a',
          'source-app': '/source/com.example.comic',
          'me': '/me',
          'appearance': '/me/appearance',
          'about': '/me/about',
        };
        final sizes = device
            ? [tester.view.physicalSize / tester.view.devicePixelRatio]
            : const [Size(390, 844), Size(800, 900), Size(1280, 800)];
        for (final size in sizes) {
          for (final brightness in Brightness.values) {
            await app.pump(
              tester,
              size: device ? null : size,
              app: style == AppPlatformStyle.fluent
                  ? f.FluentApp.router(
                      debugShowCheckedModeBanner: false,
                      routerConfig: app.router,
                      theme: buildFluentTheme(brightness, null, false),
                      builder: (context, child) => Theme(
                        data: fluentBridge(
                          f.FluentTheme.of(context),
                          false,
                        ).copyWith(platform: platform),
                        child: ScaffoldMessenger(child: child!),
                      ),
                    )
                  : MaterialApp.router(
                      debugShowCheckedModeBanner: false,
                      routerConfig: app.router,
                      theme: buildTheme(
                        brightness,
                        style: style,
                      ).copyWith(platform: platform),
                    ),
            );
            for (final page in pages.entries) {
              app.router.go(page.value);
              if (layoutOnly) {
                await tester.pumpAndSettle();
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '${page.key} $size $brightness',
                );
                continue;
              }
              await _shot(
                tester,
                '${style.name}-${brightness.name}-${size.width.toInt()}-${page.key}',
                size,
              );
            }
          }
        }
      } finally {
        await app.dispose(tester);
      }
    }, skip: !layoutOnly && (device ? !nativeReporting : _out.isEmpty));
  }
}
