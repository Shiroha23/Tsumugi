import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/source_header.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';
import 'app_harness.dart';

const _sourceId = 'com.example.accessibility';
const _sourceName = '漫画示例源';
const _item = LibraryItem(
  sourceId: _sourceId,
  itemId: 'shelf-item',
  title: '收藏上的长标题适合检查文字放大后还能否正常换行',
  mediaType: MediaType.comic,
);

Future<AppHarness> _open(
  WidgetTester tester,
  Size size,
  TargetPlatform platform,
) async {
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(
        manifest,
        onExplore: () async => const [
          ExploreCategory(id: 'latest', name: '最新更新'),
          ExploreCategory(id: 'ranking', name: '本周排行榜'),
        ],
        onExploreList: (_, _) async => const PageResult(
          items: [SearchItem(id: 'cover', title: '分类里的作品')],
          hasMore: false,
        ),
      ),
    ),
    style: AppPlatformStyle.forPlatform(platform),
  );
  await app.install(tester, [
    fakeManifestJson(_sourceId, name: _sourceName, explore: true),
  ]);
  await tester.runAsync(() async {
    await LibraryRepository(app.db).add(_item);
    await HistoryRepository(app.db).recordProgress(
      _item,
      unitId: 'chapter',
      unitTitle: '第一话',
      page: 1,
      pageCount: 20,
    );
  });
  await app.pump(
    tester,
    size: size,
    app: Consumer(
      builder: (context, ref, _) => MaterialApp.router(
        routerConfig: app.router,
        localizationsDelegates: const [f.FluentLocalizations.delegate],
        theme: buildTheme(
          Brightness.light,
          style: AppPlatformStyle.forPlatform(platform),
        ).copyWith(platform: platform),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: platform == TargetPlatform.windows
              ? f.FluentTheme(
                  data: buildFluentTheme(Brightness.light, null, false),
                  child: child!,
                )
              : child!,
        ),
      ),
    ),
  );
  return app;
}

void main() {
  for (final size in [const Size(400, 860), const Size(1280, 800)]) {
    for (final platform in [TargetPlatform.windows, TargetPlatform.iOS]) {
      testWidgets('2 倍字号 ${size.width} × ${size.height} ${platform.name}', (
        tester,
      ) async {
        final app = await _open(tester, size, platform);
        for (final (route, visibleText) in [
          ('/library', _item.title),
          ('/sources', _sourceName),
          ('/me', '外观'),
          ('/me/appearance', '外观'),
          ('/me/sync', platform == TargetPlatform.iOS ? '测试连接' : '保存'),
          // Windows 没有「视频」设置页（windows.md §5.7）。
          if (platform != TargetPlatform.windows) ('/me/video', '视频'),
          ('/me/about', '关于'),
          ('/me/history', _item.title),
          ('/me/downloads', '下载'),
          ('/sources/manage', '源管理'),
          ('/source/$_sourceId', '分类里的作品'),
          (
            Uri(path: '/search', queryParameters: {'q': '收藏上的长标题'}).toString(),
            _item.title,
          ),
        ]) {
          app.router.go(route);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: route);
          expect(find.text(visibleText), findsWidgets, reason: route);
          if (route == '/source/$_sourceId' &&
              platform != TargetPlatform.windows &&
              size.width < 600) {
            final title = find.byType(SourceTitle);
            final toolbar = find.ancestor(
              of: title,
              matching: find.byType(AppBar),
            );
            final titleBounds = tester.getRect(title);
            final toolbarBounds = tester.getRect(toolbar);
            expect(titleBounds.top, greaterThanOrEqualTo(toolbarBounds.top));
            expect(titleBounds.bottom, lessThanOrEqualTo(toolbarBounds.bottom));
          }
        }

        app.router.go('/sources/manage');
        await tester.pumpAndSettle();
        await tester.tap(
          platform == TargetPlatform.windows
              ? find.text('导入源').hitTestable().first
              : findTooltip('导入源'),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '导入源弹窗');
        final ios = platform == TargetPlatform.iOS;
        expect(find.text(ios ? '从剪贴板导入' : '下一步'), findsOneWidget);
        if (ios) {
          await tester.tapAt(const Offset(20, 400));
        } else {
          await tester.tap(find.text('取消'));
        }
        await tester.pumpAndSettle();

        await app.dispose(tester);
      });
    }
  }

  testWidgets('封面、继续卡片和顶栏按钮有中文读屏标签', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _open(
      tester,
      const Size(400, 860),
      TargetPlatform.windows,
    );
    expect(
      find.bySemanticsLabel('${_item.title}，$_sourceName'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('^继续：${_item.title}，$_sourceName，')),
      findsOneWidget,
    );

    app.router.go('/source/$_sourceId');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('分类里的作品，$_sourceName'), findsOneWidget);
    // Windows 的源主页面是窗格的一级目标，不放返回按钮。
    expect(find.bySemanticsLabel('返回'), findsNothing);
    for (final label in ['刷新', '在此源中搜索', '源菜单']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    semantics.dispose();
    await app.dispose(tester);
  });

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.windows,
  ]) {
    testWidgets('封面长按触感 ${platform.name}', (tester) async {
      final app = await _open(tester, const Size(400, 860), platform);
      final feedback = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          feedback.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final cover = find.byKey(const ValueKey('shelf-$_sourceId-shelf-item'));
      final press = await tester.startGesture(tester.getCenter(cover));
      // iOS 的预览菜单要按住 0.8 秒。
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await press.up();
      await tester.pumpAndSettle();
      expect(find.text('取消收藏'), findsOneWidget);
      expect(
        feedback,
        platform == TargetPlatform.windows
            ? isEmpty
            : [
                // iOS 的预览菜单用系统同样的强震动。
                platform == TargetPlatform.iOS
                    ? 'HapticFeedbackType.heavyImpact'
                    : 'HapticFeedbackType.mediumImpact',
              ],
      );
      await app.dispose(tester);
    });
  }
}
