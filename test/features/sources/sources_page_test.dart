import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoActionSheet, CupertinoAlertDialog, CupertinoMenuItem;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/network/session_persistence.dart';
import 'package:tsumugi/core/network/source_session.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/sources/manifest_file_picker.dart';
import 'package:tsumugi/features/sources/material_source_views.dart';
import 'package:tsumugi/features/sources/sources_page.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/webview/providers.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/repository/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';
import 'package:tsumugi/sources/source.dart';

import '../../core/storage/test_database.dart';
import '../../shared/webview/webview_fakes.dart';
import '../../tooltip_finder.dart';

String fixture(String name) =>
    File('test/fixtures/sources/$name').readAsStringSync();

String comicWith(Map<String, Object?> changes) => jsonEncode({
  ...jsonDecode(fixture('declarative_comic.json')) as Map,
  ...changes,
});

class _FakePicker implements ManifestFilePicker {
  PickedManifestFile? next;

  @override
  Future<PickedManifestFile?> pick() async => next;
}

void main() {
  late AppDatabase db;
  late SourceRegistry registry;
  late _FakePicker picker;
  late FakeSourceVerification verification;

  setUp(() {
    db = openTestDatabase();
    registry = SourceRegistry(db);
    picker = _FakePicker();
    verification = FakeSourceVerification();
  });
  tearDown(() => db.close());

  Future<void> pumpPage(
    WidgetTester tester, {
    SessionPersistence? persistence,
    bool fluent = false,
    bool cupertino = false,
  }) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sessionPersistenceProvider.overrideWithValue(persistence),
          manifestFilePickerProvider.overrideWithValue(picker),
          sourceVerificationProvider.overrideWithValue(verification),
        ],
        child: fluent
            ? const AppPlatformStyleScope(
                style: AppPlatformStyle.fluent,
                child: f.FluentApp(home: SourcesPage()),
              )
            // 与外壳一样，页面外还有一层 Scaffold。
            : cupertino
            ? const AppPlatformStyleScope(
                style: AppPlatformStyle.cupertino,
                child: MaterialApp(home: Scaffold(body: SourcesPage())),
              )
            : const MaterialApp(home: Scaffold(body: SourcesPage())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openImportDialog(WidgetTester tester) async {
    await tester.tap(
      find.widgetWithText(AppButton, '导入源').evaluate().isEmpty
          ? find.byType(AppExtendedFab)
          : find.widgetWithText(AppButton, '导入源'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  }

  /// 卸载页面，让 drift 的 stream 在测试结束前关闭。
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('Fluent 源管理空状态和导入操作统一定位', (tester) async {
    await pumpPage(tester, fluent: true);
    final empty = find.byType(FluentEmptyPosition);
    final icon = find.descendant(of: empty, matching: find.byType(AppIcon));
    final top = tester.getTopLeft(icon).dy;
    expect(top, 236);
    expect(
      find.descendant(of: empty, matching: find.text('导入源')),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('Fluent 源管理页头与选择栏按画板排布', (tester) async {
    await tester.runAsync(
      () => registry.importText(fixture('declarative_comic.json')),
    );
    await pumpPage(tester, fluent: true);
    final title = find.text('源管理');
    final all = find.text('全部');
    final comics = find.text('漫画');
    final resources = f.FluentTheme.of(tester.element(all)).resources;
    final selected = DefaultTextStyle.of(tester.element(all)).style;
    final unselected = DefaultTextStyle.of(tester.element(comics)).style;
    expect(
      tester.getCenter(all).dy - tester.getCenter(title).dy,
      closeTo(43, 0.5),
    );
    expect(selected.fontWeight, FontWeight.w600);
    expect(selected.color, resources.textFillColorPrimary);
    expect(unselected.fontWeight, FontWeight.w400);
    expect(unselected.color, resources.textFillColorSecondary);
    expect(
      tester.getSize(find.byKey(const ValueKey('manage-source-filter'))).width,
      200,
    );
    expect(find.widgetWithText(f.Button, '规则仓库'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Fluent 源操作从「···」下方弹出 MenuFlyout，不是底部面板', (tester) async {
    await tester.runAsync(
      () => registry.importText(fixture('declarative_comic.json')),
    );
    await pumpPage(tester, fluent: true);
    final button = find.bySemanticsLabel('源操作');
    final anchor = tester.getRect(button.first);
    await tester.tap(button.first);
    await tester.pumpAndSettle();
    expect(find.byType(f.MenuFlyout), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    final menu = tester.getRect(find.byType(f.MenuFlyout));
    expect(menu.top, greaterThanOrEqualTo(anchor.bottom - 1));
    expect(find.text('删除'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await unmount(tester);
  });

  testWidgets('iOS：点行从该行弹出菜单，不是底部的操作表', (tester) async {
    await tester.runAsync(
      () => registry.importText(fixture('declarative_comic.json')),
    );
    await pumpPage(tester, cupertino: true);
    final row = tester.getRect(find.text('示例漫画'));
    await tester.tap(find.text('示例漫画'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoMenuItem), findsWidgets);
    expect(find.byType(CupertinoActionSheet), findsNothing);
    final delete = find.widgetWithText(CupertinoMenuItem, '删除');
    expect(tester.getRect(delete).top, lessThan(row.bottom + 400));
    // 删除仍要确认。
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Fluent 源管理分组标题为主文字色 Body Strong', (tester) async {
    await tester.runAsync(
      () => registry.importText(fixture('declarative_comic.json')),
    );
    await pumpPage(tester, fluent: true);
    final heading = find.byType(FluentGroupHeading);
    final label = find.text('漫画（1）');
    expect(find.descendant(of: heading, matching: label), findsOneWidget);
    final style = tester.widget<Text>(label).style;
    expect(style?.fontSize, 14);
    expect(style?.fontWeight, FontWeight.w600);
    expect(
      style?.color,
      f.FluentTheme.of(tester.element(heading)).resources.textFillColorPrimary,
    );
    await unmount(tester);
  });

  testWidgets('Fluent 源管理切换类型时列表从右滑入', (tester) async {
    await tester.runAsync(
      () => registry.importText(fixture('declarative_comic.json')),
    );
    await pumpPage(tester, fluent: true);
    final selector = find.text('漫画');
    final title = find.text('源管理');
    final stationary = [title, selector].map(tester.getTopLeft).toList();
    await tester.tap(selector);
    await tester.pump();
    final source = find.text('示例漫画');
    expect(source.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 150));
    final entering = tester.getTopLeft(source);
    await tester.pump(const Duration(milliseconds: 300));
    expect(entering - tester.getTopLeft(source), const Offset(200, 0));
    expect([title, selector].map(tester.getTopLeft), stationary);
    await unmount(tester);
  });

  testWidgets('没有源时显示空状态与导入按钮', (tester) async {
    await pumpPage(tester);
    expect(find.text('还没有安装任何源'), findsOneWidget);
    expect(find.widgetWithText(AppButton, '导入源'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('粘贴 JSON → 预览名称、类型、版本、主机 → 安装后出现在列表', (tester) async {
    await pumpPage(tester);
    await openImportDialog(tester);

    await tester.enterText(
      find.byType(TextField),
      fixture('declarative_comic.json'),
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    final dialog = find.byType(BottomSheet);
    Finder inDialog(String text) =>
        find.descendant(of: dialog, matching: find.text(text));
    expect(inDialog('安装源'), findsOneWidget);
    expect(inDialog('示例漫画'), findsOneWidget);
    expect(inDialog('来自粘贴的内容'), findsOneWidget);
    expect(inDialog('v1.0.0 · 漫画 · 声明式'), findsOneWidget);
    expect(inDialog('example.com、*.example-cdn.com'), findsOneWidget);
    expect(inDialog('网络请求'), findsOneWidget);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('someFutureField'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(AppButton, '安装'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('已安装「示例漫画」'), findsOneWidget);
    expect(find.text('漫画（1）'), findsOneWidget);
    expect(find.text('示例漫画'), findsOneWidget);
    expect(find.textContaining('v1.0.0 · 漫画 · example.com'), findsOneWidget);
    expect((await registry.getAll()).single.id, 'com.example.comic');
    await unmount(tester);
  });

  testWidgets('点遮罩或下滑不关闭导入面板，已粘贴的内容保留', (tester) async {
    await pumpPage(tester);
    await openImportDialog(tester);
    await tester.enterText(find.byType(TextField), '已粘贴的内容');
    await tester.pump();

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.fling(
      find.text('从文件、剪贴板或粘贴的内容导入。'),
      const Offset(0, 400),
      2000,
    );
    await tester.pumpAndSettle();
    expect(find.text('已粘贴的内容'), findsOneWidget);

    await tester.tap(find.widgetWithText(AppButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await unmount(tester);
  });

  testWidgets('非法 JSON 显示错误并停留在输入步骤', (tester) async {
    await pumpPage(tester);
    await openImportDialog(tester);

    await tester.enterText(find.byType(TextField), '{"id": ');
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    expect(find.textContaining('JSON 格式错误'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await unmount(tester);
  });

  testWidgets('不支持的 apiVersion 给出明确提示', (tester) async {
    await pumpPage(tester);
    await openImportDialog(tester);

    await tester.enterText(
      find.byType(TextField),
      fixture('future_api_version.json'),
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.textContaining('需要更新版本的客户端'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('选择文件导入，按类型分组', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    await pumpPage(tester);
    await openImportDialog(tester);

    picker.next = (
      name: 'script_novel.json',
      bytes: Uint8List.fromList(utf8.encode(fixture('script_novel.json'))),
    );
    await tester.tap(find.text('选择文件'));
    await tester.pumpAndSettle();

    expect(find.text('示例小说'), findsOneWidget);
    expect(find.text('来自文件 script_novel.json'), findsOneWidget);
    expect(find.textContaining('NSFW'), findsOneWidget);
    for (final host in [
      'novel.example.com',
      'api.example.com',
      '*.img.example.com',
    ]) {
      expect(find.textContaining(host), findsOneWidget);
    }

    await tester.tap(find.widgetWithText(AppButton, '安装'));
    await tester.pumpAndSettle();

    expect(find.text('漫画（1）'), findsOneWidget);
    expect(find.text('小说（1）'), findsOneWidget);
    final s = await registry.get('com.example.novel');
    expect(s!.origin.label, 'script_novel.json');
    await unmount(tester);
  });

  testWidgets('从剪贴板导入；更新时显示版本变化', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {
              'text': comicWith({'version': '1.2.0'}),
            }
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await pumpPage(tester);
    await openImportDialog(tester);
    await tester.tap(find.text('从剪贴板粘贴'));
    await tester.pumpAndSettle();

    expect(find.text('更新源'), findsOneWidget);
    expect(find.textContaining('v1.0.0 → v1.2.0'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, '更新'));
    await tester.pumpAndSettle();

    expect(find.textContaining('v1.2.0'), findsOneWidget);
    expect((await registry.get('com.example.comic'))!.version, '1.2.0');
    await unmount(tester);
  });

  testWidgets('本地更新只确认一次新增主机和登录存储键', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    await pumpPage(tester);
    await openImportDialog(tester);
    await tester.enterText(
      find.byType(TextField),
      comicWith({
        'version': '1.2.0',
        'allowedHosts': ['new.example.com'],
        'loginStorageKeys': ['access_token'],
      }),
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.textContaining('new.example.com（新增）'), findsOneWidget);
    expect(find.textContaining('access_token（新增）'), findsOneWidget);

    await tester.tap(find.widgetWithText(AppButton, '更新'));
    await tester.pumpAndSettle();
    final confirmation = find.ancestor(
      of: find.text('确认新增的源权限'),
      matching: find.byType(AlertDialog),
    );
    expect(
      find.descendant(of: confirmation, matching: find.text('new.example.com')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: confirmation, matching: find.text('access_token')),
      findsOneWidget,
    );
    expect((await registry.get('com.example.comic'))!.version, '1.0.0');

    await tester.tap(find.text('确认并更新'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      (await registry.get('com.example.comic'))!.manifest!.loginStorageKeys,
      ['access_token'],
    );
    await unmount(tester);
  });

  testWidgets('降级被拒绝', (tester) async {
    await registry.importText(comicWith({'version': '2.0.0'}));
    await pumpPage(tester);
    await openImportDialog(tester);

    await tester.enterText(
      find.byType(TextField),
      fixture('declarative_comic.json'),
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    expect(find.textContaining('不能降级'), findsOneWidget);
    expect(find.text('安装'), findsNothing);
    await unmount(tester);
  });

  testWidgets('开关启用状态', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    await pumpPage(tester);

    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isTrue);
    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();

    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isFalse);
    expect((await registry.get('com.example.comic'))!.enabled, isFalse);
    expect(find.textContaining('已停用'), findsOneWidget);

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    expect((await registry.get('com.example.comic'))!.enabled, isTrue);
    await unmount(tester);
  });

  Future<void> openMenuItem(WidgetTester tester, String item) async {
    await tester.tap(find.byType(MaterialSourceRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  testWidgets('源菜单清除该源的 Cookie 与登录状态（需要确认）', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    await pumpPage(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SourcesPage)),
    );
    final session = container
        .read(sourceSessionsProvider)
        .of('com.example.comic');
    final site = Uri.parse('https://example.com/');
    await tester.runAsync(() async {
      await session.cookieJar.saveFromResponse(site, [Cookie('session', 'ok')]);
    });
    session.userAgent = 'UA';

    await openMenuItem(tester, '清除 Cookie 与登录状态');
    expect(find.textContaining('确定清除「示例漫画」'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(session.userAgent, 'UA');

    await openMenuItem(tester, '清除 Cookie 与登录状态');
    await tester.tap(find.widgetWithText(TextButton, '清除'));
    await tester.pumpAndSettle();
    expect(find.text('已清除「示例漫画」的 Cookie 与登录状态'), findsOneWidget);
    expect(session.userAgent, isNull);
    final left = await tester.runAsync(
      () => session.cookieJar.loadForRequest(site),
    );
    expect(left, isEmpty);
    // 源仍然安装着。
    expect(await registry.get('com.example.comic'), isNotNull);
    await unmount(tester);
  });

  testWidgets('删除源时立即删除其 Cookie 文件（会话管理器此前未创建也一样）', (tester) async {
    const id = 'com.example.comic';
    await registry.importText(fixture('declarative_comic.json'));
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('tsumugi_sessions_'),
    ))!;
    addTearDown(() => dir.deleteSync(recursive: true));
    final persistence = SessionPersistence.at(dir);
    final file = File('${dir.path}/${SessionPersistence.fileNameFor(id)}');
    // 上次运行登录留下的会话文件。
    await tester.runAsync(() async {
      final previous = SourceSession.persistent(id, SessionPersistence.at(dir));
      await previous.cookieJar.saveFromResponse(
        Uri.parse('https://example.com/'),
        [Cookie('session', 'ok')],
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(file.existsSync(), isTrue);

    await pumpPage(tester, persistence: persistence);
    await openMenuItem(tester, '删除');
    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();
    // 删除在 fake async 区域中排队：交替让真实 IO 完成并推进 fake 时间。
    for (var i = 0; i < 50 && file.existsSync(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(file.existsSync(), isFalse);
    await unmount(tester);
  });

  testWidgets('删除需要确认', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    await pumpPage(tester);

    await openMenuItem(tester, '删除');
    expect(find.text('确定删除「示例漫画」吗？此操作不可撤销。'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('示例漫画'), findsOneWidget);

    await openMenuItem(tester, '删除');
    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();

    expect(find.text('还没有安装任何源'), findsOneWidget);
    expect(await registry.getAll(), isEmpty);
    await unmount(tester);
  });

  testWidgets('排序模式中拖动排序，完成后恢复开关', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    await registry.importText(
      comicWith({'id': 'com.example.comic2', 'name': '漫画二'}),
    );
    await registry.importText(
      comicWith({'id': 'com.example.comic3', 'name': '漫画三'}),
    );
    await pumpPage(tester);

    final handles = find.byWidgetPredicate(
      (w) => w is AppIcon && w.semanticLabel == '拖动排序',
    );
    expect(handles, findsNothing, reason: '排序模式外不显示拖动柄');
    await tester.tap(findTooltip('排序'));
    await tester.pumpAndSettle();
    expect(find.text('排序'), findsOneWidget);
    expect(find.byType(AppSwitch), findsNothing);
    final handle = handles.first;
    final tileHeight = tester
        .getSize(find.byType(MaterialSourceRow).first)
        .height;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, tileHeight * 2.2 / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect((await registry.getAll()).map((s) => s.id), [
      'com.example.comic2',
      'com.example.comic3',
      'com.example.comic',
    ]);
    final titles = tester
        .widgetList<MaterialSourceRow>(find.byType(MaterialSourceRow))
        .map((t) => t.name)
        .toList();
    expect(titles, ['漫画二', '漫画三', '示例漫画']);
    await tester.tap(find.widgetWithText(TextButton, '完成'));
    await tester.pumpAndSettle();
    expect(handles, findsNothing);
    expect(find.byType(AppSwitch), findsNWidgets(3));
    await unmount(tester);
  });

  testWidgets('安卓：排序跨类型排成一列，系统返回退出排序', (tester) async {
    await registry.importText(fixture('declarative_comic.json'));
    await registry.importText(fixture('script_novel.json'));
    await pumpPage(tester);
    await tester.tap(findTooltip('排序'));
    await tester.pumpAndSettle();
    final handles = find.byWidgetPredicate(
      (w) => w is AppIcon && w.semanticLabel == '拖动排序',
    );
    final gesture = await tester.startGesture(tester.getCenter(handles.first));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 9));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(AppDraggedRow), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await registry.getAll()).map((s) => s.id), [
      'com.example.novel',
      'com.example.comic',
    ]);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('源管理'), findsOneWidget);
    expect(find.byType(AppSwitch), findsNWidgets(2));
    await unmount(tester);
  });

  testWidgets('安卓：安装后的提示条在悬浮按钮上方', (tester) async {
    await registry.importText(fixture('script_novel.json'));
    await pumpPage(tester);
    await openImportDialog(tester);
    await tester.enterText(
      find.byType(TextField),
      fixture('declarative_comic.json'),
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, '安装'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      tester
          .getRect(find.byType(SnackBar))
          .overlaps(tester.getRect(find.byType(AppExtendedFab))),
      isFalse,
    );
    await unmount(tester);
  });

  group('源设置（#58）', () {
    String settingsFixture() => fixture('settings_comic.json');

    testWidgets('没有可显示设置的源不显示「源设置」', (tester) async {
      await registry.importText(comicWith({'settings': []}));
      await pumpPage(tester);
      await tester.tap(find.byType(MaterialSourceRow).first);
      await tester.pumpAndSettle();
      expect(find.text('源设置'), findsNothing);
      expect(find.text('登录 / 打开网页'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await unmount(tester);
    });

    testWidgets('只有未知类型的设置时同样不显示', (tester) async {
      await registry.importText(
        comicWith({
          'settings': [
            {'key': 'f', 'label': '将来', 'type': 'slider'},
          ],
        }),
      );
      await pumpPage(tester);
      await tester.tap(find.byType(MaterialSourceRow).first);
      await tester.pumpAndSettle();
      expect(find.text('源设置'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await unmount(tester);
    });

    testWidgets('文本超长（按 UTF-16 码元）时提示错误、不关闭、不保存', (tester) async {
      final s = await registry.importText(settingsFixture());
      await pumpPage(tester);
      await openMenuItem(tester, '源设置');
      await tester.enterText(find.byType(AppTextField), '😀' * 513);
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('最长 1024 个字符'), findsOneWidget);
      expect((await registry.get(s.id))!.storedSettings, isEmpty);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await unmount(tester);
    });

    testWidgets('源在对话框打开期间被删除：提示未保存', (tester) async {
      final s = await registry.importText(settingsFixture());
      await pumpPage(tester);
      await openMenuItem(tester, '源设置');
      await registry.remove(s.id);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('源不可用，设置未保存'), findsOneWidget);
      expect(find.textContaining('已保存「'), findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await unmount(tester);
    });

    testWidgets('按清单渲染并保存；取消不保存', (tester) async {
      final s = await registry.importText(settingsFixture());
      await pumpPage(tester);

      await openMenuItem(tester, '源设置');
      expect(find.text('源设置 · 设置示例'), findsOneWidget);
      expect(find.text('画质'), findsOneWidget);
      expect(find.text('mid'), findsOneWidget); // 清单默认值
      expect(find.text('高清封面'), findsOneWidget);
      expect(find.text('镜像路径'), findsOneWidget);
      expect(find.text('将来的类型'), findsNothing); // 未知类型不显示
      expect(
        tester.widget<AppSwitchTile>(find.byType(AppSwitchTile)).value,
        isTrue,
      );

      // 取消：不写库。
      await tester.tap(find.byType(AppSwitchTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect((await registry.get(s.id))!.storedSettings, isEmpty);

      await openMenuItem(tester, '源设置');
      await tester.tap(find.text('mid'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('low').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppSwitchTile));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(AppTextField), '/m\nirror');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('已保存「设置示例」的设置，下一次请求时生效'), findsOneWidget);
      final saved = (await registry.get(s.id))!;
      expect(saved.storedSettings, {
        'quality': 'low',
        'hd': false,
        'mirror': '/mirror', // 换行被过滤
      });

      // 再次打开显示已保存的值；恢复默认后保存清空。
      await openMenuItem(tester, '源设置');
      expect(find.text('low'), findsOneWidget);
      expect(find.text('/mirror'), findsOneWidget);
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(find.text('mid'), findsOneWidget);
      expect(find.text('/mirror'), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();
      expect((await registry.get(s.id))!.storedSettings, isEmpty);
      await unmount(tester);
    });
  });

  group('登录 / 打开网页（#59）', () {
    testWidgets('调用验证流程打开登录页', (tester) async {
      await registry.importText(fixture('declarative_comic.json'));
      await pumpPage(tester);

      await openMenuItem(tester, '登录 / 打开网页');
      expect(verification.loginCalls, ['com.example.comic']);
      expect(verification.calls, isEmpty, reason: '不走「打开验证页」的地址选择');
      await unmount(tester);
    });

    testWidgets('用户取消时不提示', (tester) async {
      verification.result = false;
      await registry.importText(fixture('declarative_comic.json'));
      await pumpPage(tester);
      await openMenuItem(tester, '登录 / 打开网页');
      expect(verification.loginCalls, hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
      await unmount(tester);
    });

    testWidgets('失败时提示原因', (tester) async {
      verification.error = const SourceException(
        SourceErrorCode.unsupported,
        '当前平台不支持 WebView',
      );
      await registry.importText(fixture('declarative_comic.json'));
      await pumpPage(tester);
      await openMenuItem(tester, '登录 / 打开网页');
      expect(find.textContaining('无法打开登录页'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('清单不可用的源不显示登录与设置', (tester) async {
      await registry.importText(fixture('declarative_comic.json'));
      await db.customStatement(
        "UPDATE installed_sources SET manifest_json = '{oops'",
      );
      await pumpPage(tester);
      await tester.tap(find.byType(MaterialSourceRow).first);
      await tester.pumpAndSettle();
      expect(find.text('登录 / 打开网页'), findsNothing);
      expect(find.text('源设置'), findsNothing);
      expect(find.text('删除'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await unmount(tester);
    });
  });

  group('规则仓库状态', () {
    const repoUrl = 'https://repo.example.com/repo/live/index.json';

    Future<RepositoryService> setUpRepository(String published) async {
      final service = RepositoryService(db, registry, RepositoryHttpClient());
      // 已安装 flow-v1；仓库索引为 [published]。
      await registry.install(
        await registry.prepareImportBytes(
          File('test/fixtures/repository/flow-v1/sources/flow.json')
              .readAsBytesSync(),
          origin: const SourceOrigin.repository(
            'https://repo.example.com/repo/live/sources/flow.json',
            repositoryUrl: repoUrl,
          ),
        ),
      );
      await service.subscribe(
        parseRepositoryIndex(
          File('test/fixtures/repository/$published/index.json')
              .readAsBytesSync(),
          Uri.parse(repoUrl),
        ),
      );
      return service;
    }

    testWidgets('仓库有更高版本：标“可更新”，入口显示数量，菜单有「更新」', (tester) async {
      await setUpRepository('flow-v2');
      await pumpPage(tester);
      expect(find.text('v1.0.0 · 漫画 · 可更新'), findsOneWidget);
      expect(
        find.descendant(
          of: findTooltip('规则仓库，1 个可更新'),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byType(MaterialSourceRow).first);
      await tester.pumpAndSettle();
      expect(find.text('更新到 v1.1.0'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      expect(
        (await registry.get('com.example.repo.flow'))!.version,
        '1.0.0',
        reason: '只提示，不自动安装',
      );
      await unmount(tester);
    });

    testWidgets('退订后显示“仓库已移除”', (tester) async {
      final service = await setUpRepository('flow-v1');
      await pumpPage(tester);
      expect(find.textContaining('可更新'), findsNothing);
      expect(find.textContaining('仓库已移除'), findsNothing);
      await service.unsubscribe(repoUrl);
      await tester.pumpAndSettle();
      expect(find.textContaining('仓库已移除'), findsOneWidget);
      await tester.tap(find.byType(MaterialSourceRow).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('更新到'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await unmount(tester);
    });
  });
}
