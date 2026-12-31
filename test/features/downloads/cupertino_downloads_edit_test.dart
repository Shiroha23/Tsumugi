// iOS 下载页的多选（docs/design/ios.md §5.5）。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_tab_bar_visibility.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');
const _source = 'com.example.download';
const _names = ['下载中作品', '已下载作品', '已暂停作品'];
const _ios = TargetPlatformVariant({TargetPlatform.iOS});

class _FakeManager extends Fake implements DownloadManager {
  final log = <String>[];

  @override
  Future<void> pauseItem(String sourceId, String itemId) async =>
      log.add('暂停 $itemId');

  @override
  Future<void> resumeItem(String sourceId, String itemId) async =>
      log.add('继续 $itemId');

  @override
  Future<void> deleteItem(String sourceId, String itemId) async =>
      log.add('删除 $itemId');
}

Future<(AppHarness, _FakeManager)> _open(
  WidgetTester tester, {
  bool native = false,
  Size size = const Size(390, 844),
}) async {
  final now = DateTime(2026, 12, 17);
  final manager = _FakeManager();
  DownloadUnit unit(String item, int index, DownloadStatus status) =>
      DownloadUnit(
        sourceId: _source,
        itemId: item,
        unitId: 'c$index',
        title: '第 $index 话',
        groupName: '',
        index: index,
        status: status,
        completedFiles: 1,
        totalFiles: 2,
        bytes: 1024,
        errorCode: null,
        queueOrder: index,
        updatedAt: now,
      );
  final app = AppHarness(
    FakeFactory(),
    style: AppPlatformStyle.cupertino,
    nativeControls: native,
    overrides: [
      repositoryUpdateSchedulerProvider.overrideWith((ref) {}),
      downloadManagerProvider.overrideWithValue(manager),
      downloadItemsProvider.overrideWith(
        (ref) => Stream.value([
          for (final name in _names)
            DownloadItem(
              item: LibraryItem(
                sourceId: _source,
                itemId: name,
                title: name,
                mediaType: MediaType.comic,
              ),
              detail: null,
              createdAt: now,
              updatedAt: now,
            ),
        ]),
      ),
      allDownloadUnitsProvider.overrideWith(
        (ref) => Stream.value([
          unit(_names[0], 1, DownloadStatus.running),
          unit(_names[1], 1, DownloadStatus.done),
          unit(_names[2], 1, DownloadStatus.paused),
        ]),
      ),
      downloadTotalBytesProvider.overrideWith((ref) async => 1024),
      downloadFreeBytesProvider.overrideWith((ref) async => 3072),
    ],
  );
  app.router.go(MeRoutes.downloads);
  await app.pump(
    tester,
    size: size,
    app: const RepaintBoundary(key: ValueKey('shot'), child: TsumugiApp()),
  );
  await tester.pumpAndSettle();
  return (app, manager);
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shotDir.isEmpty) return;
  await tester.runAsync(() async {
    final image = await tester
        .renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')))
        .toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_shotDir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('Roboto', _shotFont),
      (appleSystemFont, _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });
  tearDown(() => CupertinoTabBarVisibility.setHidden(false));

  final done = findTooltip('完成');
  Finder tool(String label) => find.descendant(
    of: find.byType(CupertinoToolbar),
    matching: findTooltip(label),
  );
  bool enabled(WidgetTester tester, String label) =>
      tester
          .widgetList<CupertinoToolbar>(find.byType(CupertinoToolbar))
          .expand((bar) => [...bar.leading, ...bar.trailing])
          .singleWhere((item) => item.label == label)
          .onPressed !=
      null;

  testWidgets('「编辑」：选中后暂停、继续、删除，标签栏换成工具栏', (tester) async {
    final (app, manager) = await _open(tester);
    final bar = find.byType(AppNavigationBar);
    final row = find.text(_names[1]);
    final left = tester.getTopLeft(row).dx;
    final barTop = tester.getTopLeft(bar).dy;
    await _shot(tester, 'dl-0');

    await tester.tap(find.text('编辑'));
    await tester.pump();
    var last = (left, barTop);
    for (final ms in [40, 80, 120, 200]) {
      await tester.pump(const Duration(milliseconds: 40));
      if (ms == 200) await tester.pump(const Duration(milliseconds: 40));
      await _shot(tester, 'dl-t$ms');
      // 圆圈往右、标签栏往下，同时逐帧移动。
      final now = (tester.getTopLeft(row).dx, tester.getTopLeft(bar).dy);
      expect(now.$1, inExclusiveRange(last.$1, left + 36));
      expect(tester.getTopLeft(find.text(_names[0])).dx, now.$1);
      expect(now.$2, inExclusiveRange(last.$2, 844));
      last = now;
    }
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row).dx, left + 36);
    expect(tester.getTopLeft(bar).dy, greaterThanOrEqualTo(844));
    expect(find.text('选择项目'), findsOneWidget);
    expect(find.text('编辑'), findsNothing);
    expect([
      for (final label in ['继续', '暂停', '删除']) enabled(tester, label),
    ], everyElement(isFalse));

    // 点行只是选中，不进入下一页。
    await tester.tap(find.text(_names[0]));
    await tester.pump();
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(enabled(tester, '暂停'), isTrue);
    expect(enabled(tester, '继续'), isFalse);
    expect(enabled(tester, '删除'), isTrue);
    await _shot(tester, 'dl-1');

    // 编辑时不能左滑。
    await tester.drag(row, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('swipe-action')), findsNothing);

    await tester.tap(find.text('全选'));
    await tester.pump();
    expect(find.text('已选 3 项'), findsOneWidget);
    await tester.tap(find.text('取消全选'));
    await tester.pump();
    expect(find.text('选择项目'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pump();

    // 只暂停正在下载的；操作后结束编辑，标签栏回来。
    await tester.tap(tool('暂停'));
    await tester.pumpAndSettle();
    expect(manager.log, ['暂停 ${_names[0]}']);
    expect(find.text('编辑'), findsOneWidget);
    expect(tester.getTopLeft(bar).dy, barTop);
    expect(tester.getTopLeft(row).dx, left);

    // 删除先询问；取消后仍在编辑，选中不变。
    manager.log.clear();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.tap(find.text(_names[2]));
    await tester.pump();
    await tester.tap(tool('删除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('所选 2 部作品'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);
    await tester.tap(tool('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(manager.log, ['删除 ${_names[1]}', '删除 ${_names[2]}']);
    expect(CupertinoTabBarVisibility.hidden.value, isFalse);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('返回、换标签或离开页面都会结束编辑，标签栏恢复', (tester) async {
    final (app, _) = await _open(tester);
    Future<void> edit() async {
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(CupertinoTabBarVisibility.hidden.value, isTrue);
    }

    await edit();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(CupertinoTabBarVisibility.hidden.value, isFalse);

    await edit();
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(CupertinoTabBarVisibility.hidden.value, isFalse);

    await edit();
    app.router.go('/library');
    await tester.pumpAndSettle();
    expect(CupertinoTabBarVisibility.hidden.value, isFalse);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('iPad：工具栏在内容区底部', (tester) async {
    final (app, manager) = await _open(tester, size: const Size(1180, 820));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_names[2]));
    await tester.pump();
    await _shot(tester, 'dl-pad');
    final toolbar = tester.getRect(find.byType(CupertinoToolbar));
    expect(toolbar.left, greaterThanOrEqualTo(320));
    expect(toolbar.bottom, lessThanOrEqualTo(820));
    await tester.tap(tool('继续'));
    await tester.pumpAndSettle();
    expect(manager.log, ['继续 ${_names[2]}']);
    await app.dispose(tester);
  }, variant: _ios);

  testWidgets('iOS 26：工具栏是系统玻璃按钮，左边两个合成一个胶囊', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppNativeControlsScope(
        enabled: true,
        child: MaterialApp(
          theme: buildTheme(
            Brightness.light,
            style: AppPlatformStyle.cupertino,
          ).copyWith(platform: TargetPlatform.iOS),
          home: Center(
            child: SizedBox(
              width: 358,
              height: CupertinoToolbar.height,
              child: CupertinoToolbar(
                leading: [
                  AppBarItem(label: '继续', icon: Icons.play_arrow_rounded),
                  AppBarItem(
                    label: '暂停',
                    icon: Icons.pause_rounded,
                    onPressed: () {},
                  ),
                ],
                trailing: [
                  AppBarItem(
                    label: '删除',
                    icon: Icons.delete_outline_rounded,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final [play, pause, trash] = tester
        .widgetList<CNButton>(find.byType(CNButton))
        .toList();
    expect((play.enabled, pause.enabled, trash.enabled), (false, true, true));
    expect(trash.icon?.name, 'trash');
    expect(tester.getSize(find.byType(CNButton).last), const Size(44, 44));
  }, variant: _ios);
}
