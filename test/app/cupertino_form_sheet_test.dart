import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNButton, CNButtonStyle;
import 'package:cupertino_ui/cupertino_ui.dart'
    show
        CupertinoAlertDialog,
        CupertinoButton,
        CupertinoDialogAction,
        CupertinoMenuItem;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/core/text/app_text.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/features/sources/source_permissions.dart';
import 'package:tsumugi/features/sources/source_settings_dialog.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';
import '../tooltip_finder.dart';

/// 非空时写成 PNG，供人工查看；参数同 cupertino_large_title_test。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

class _Repositories implements RepositoryService {
  bool fail = false;
  final subscribed = <String>[];

  @override
  Future<void> refreshAll() async {}

  @override
  Future<RepositoryIndex> fetchIndex(String input) async => fail
      ? throw RepositoryException(
          RepositoryErrorKind.network,
          AppText.raw('无法连接'),
        )
      : RepositoryIndex(
          rawJson: '{}',
          sha256: '0' * 64,
          url: Uri.parse(input),
          repoVersion: 1,
          name: '示例仓库',
          entries: const [],
        );

  @override
  Future<SubscribedRepository> subscribe(RepositoryIndex index) async {
    subscribed.add('${index.url}');
    return SubscribedRepository(
      url: '${index.url}',
      name: index.name,
      addedAt: DateTime.utc(2026),
      index: index,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// iOS 的底部表单（docs/design/ios.md §4.7）。
void main() {
  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('.AppleSystemUIFont', _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  final shotKey = GlobalKey();

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shotDir.isEmpty) return;
    final boundary =
        shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_shotDir/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    });
  }

  Future<AppHarness> open(
    WidgetTester tester, [
    List<Override> overrides = const [],
  ]) async {
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.cupertino,
      overrides: overrides,
    );
    await app.pump(
      tester,
      size: const Size(390, 844),
      app: RepaintBoundary(key: shotKey, child: const TsumugiApp()),
    );
    await tester.pumpAndSettle();
    return app;
  }

  BuildContext page(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).last);

  Finder button(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(CupertinoButton),
  );

  final card = find.byType(CupertinoFloatingCard);

  Future<bool?> form(WidgetTester tester) => showAppDialog<bool>(
    context: page(tester),
    form: true,
    builder: (_) => AppDialog<bool>(
      title: const Text('标题'),
      content: const Text('内容'),
      actions: [AppDialogAction(label: '取消', onPressed: () => false)],
    ),
  );

  Future<void> import(WidgetTester tester) async {
    await tester.tap(find.text('从剪贴板导入'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('导入源：从「+」弹出菜单；读不到时用警告框说明，读到后核对并安装', (tester) async {
    var clipboard = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': clipboard} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final app = await open(tester);
    app.router.go(SourcesRoutes.manage);
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('导入源'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoMenuItem), findsNWidgets(2));
    expect(find.text('从文件导入…'), findsOneWidget);
    await shot(tester, 'import-menu');

    await import(tester);
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(find.text('无法导入'), findsOneWidget);
    expect(find.text('剪贴板中没有文本'), findsOneWidget);
    await shot(tester, 'import-failed');
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();

    // 空状态的按钮是同一个菜单。
    clipboard = fakeManifestJson('com.example.a', name: '源甲');
    await tester.tap(find.text('导入源'));
    await tester.pumpAndSettle();
    await import(tester);
    expect(find.text('安装源'), findsOneWidget);
    expect(find.text('只导入你信任的源。'), findsOneWidget);
    // 卡片距屏幕边 8，没有抓手，标题栏距上边 16。
    final rect = tester.getRect(card);
    expect(rect.right, 390);
    final body = tester.getRect(
      find.descendant(of: card, matching: find.byType(ClipRSuperellipse)).first,
    );
    expect((body.left, body.right, body.bottom), (6, 384, 838));
    expect(tester.getRect(button('安装')).top, body.top + 16);
    expect(tester.getRect(find.bySemanticsLabel('取消')).left, lessThan(60));
    await shot(tester, 'import-preview');

    await tester.tap(button('安装'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('源甲'), findsWidgets);
    await app.dispose(tester);
  });

  testWidgets('源设置：取消、保存在顶部，恢复默认在内容下方', (tester) async {
    final app = await open(tester);
    final source = (await tester.runAsync(
      () => app.registry.importText(
        File('test/fixtures/sources/settings_comic.json').readAsStringSync(),
      ),
    ))!;
    showSourceSettingsDialog(page(tester), source);
    await tester.pumpAndSettle();
    final sheet = tester.getRect(find.byType(BottomSheet));
    final save = tester.getRect(button('保存'));
    expect(save.top, sheet.top + 16);
    expect(save.right, 368);
    expect(tester.getRect(find.bySemanticsLabel('取消')).left, lessThan(60));
    expect(
      tester.getTopLeft(find.text('恢复默认')).dy,
      greaterThan(tester.getBottomLeft(find.text('保存后从下一次请求起生效。')).dy),
    );
    await shot(tester, 'settings');
    // 键盘弹出时表单让到键盘上面。
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('恢复默认')).bottom,
      lessThanOrEqualTo(844 - 300 - 8),
    );
    tester.view.resetViewInsets();
    await tester.tap(find.bySemanticsLabel('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('更新源时新增的主机与登录存储键：警告框里逐行列出', (tester) async {
    final app = await open(tester);
    final json = jsonDecode(
      File('test/fixtures/sources/declarative_comic.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final installed = (await tester.runAsync(
      () => app.registry.importText(jsonEncode(json)),
    ))!;
    final preview = ImportPreview(
      parsed: parseManifest(
        jsonEncode({
          ...json,
          'version': '9.0.0',
          'allowedHosts': ['new.example.com'],
          'loginStorageKeys': ['access_token'],
        }),
      ),
      origin: installed.origin,
      existing: installed,
    );
    final result = confirmNewSourcePermissions(page(tester), preview);
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(
      find.text('新增主机\nnew.example.com\n\n登录后读取的网页存储\naccess_token'),
      findsOneWidget,
    );
    await tester.tap(find.text('确认并更新'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    await app.dispose(tester);
  });

  testWidgets('添加仓库：警告框里填地址，底部表单核对后订阅；出错可重试，取消后保留地址', (tester) async {
    final repositories = _Repositories();
    final app = await open(tester, [
      repositoryServiceProvider.overrideWithValue(repositories),
      subscribedRepositoriesProvider.overrideWith((_) => Stream.value([])),
    ]);
    app.router.go(SourcesRoutes.manage);
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('规则仓库'));
    await tester.pumpAndSettle();
    Future<void> add() async {
      await tester.tap(findTooltip('添加仓库'));
      await tester.pumpAndSettle();
    }

    CupertinoDialogAction next() =>
        tester.widget(find.widgetWithText(CupertinoDialogAction, '下一步'));

    await add();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue, reason: '打开就能输入');
    expect(next().onPressed, isNull);
    await shot(tester, 'add-repository');

    await tester.enterText(find.byType(EditableText), 'https://example.com/x');
    await tester.pump();
    expect(next().onPressed, isNotNull);
    repositories.fail = true;
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(find.text('订阅仓库'), findsOneWidget);
    expect(find.text('无法连接'), findsOneWidget);
    await shot(tester, 'add-repository-error');

    // 取消后再点添加，地址还在。
    await tester.tap(find.bySemanticsLabel('取消'));
    await tester.pumpAndSettle();
    await add();
    expect(find.text('https://example.com/x'), findsOneWidget);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    repositories.fail = false;
    await tester.tap(button('重试'));
    await tester.pumpAndSettle();
    expect(find.text('共 0 个源'), findsOneWidget);
    await shot(tester, 'add-repository-confirm');
    await tester.tap(button('订阅'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await add();
    expect(find.text('https://example.com/x'), findsNothing);
    expect(repositories.subscribed, ['https://example.com/x']);
    await app.dispose(tester);
  });

  testWidgets('iOS 26 起底板是上下圆角不同的系统玻璃，更早的系统是实底；都没有抓手，标题栏距上边 16', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('io.github.tsumugi/display');
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (_) async => 54.0);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final native in [true, false]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        AppPlatformStyleScope(
          style: AppPlatformStyle.cupertino,
          child: AppNativeControlsScope(
            enabled: native,
            child: MaterialApp(
              theme: buildTheme(
                Brightness.light,
                style: AppPlatformStyle.cupertino,
              ),
              home: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showAppDialog<void>(
                    context: context,
                    form: true,
                    builder: (_) => AppDialog<void>(
                      title: const Text('标题'),
                      content: const Text('内容'),
                      actions: [
                        AppDialogAction<void>(label: '取消', onPressed: () {}),
                      ],
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      final glass = tester.widgetList<CupertinoSheetGlass>(
        find.descendant(of: card, matching: find.byType(CupertinoSheetGlass)),
      );
      final solid = find.descendant(
        of: card,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is ShapeDecoration &&
              (w.decoration as ShapeDecoration).shadows != null,
        ),
      );
      if (native) {
        expect((glass.single.topRadius, glass.single.bottomRadius), (38, 54));
        expect(solid, findsNothing);
        // 点卡片空白处不会穿到遮罩上把它关掉。
        await tester.tapAt(tester.getRect(card).topCenter + const Offset(0, 8));
        await tester.pumpAndSettle();
        expect(card, findsOneWidget);
      } else {
        expect(glass, isEmpty);
        expect(solid, findsOneWidget);
      }
      expect(
        tester.getRect(find.bySemanticsLabel('取消')).top,
        tester.getRect(card).top + 16,
      );
    }
  });

  testWidgets('标题栏按钮：iOS 26 起是系统按钮，主按钮着色；停用时点不动；旧系统是普通底色', (tester) async {
    Future<void> pump({required bool native, required bool enabled}) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        AppPlatformStyleScope(
          style: AppPlatformStyle.cupertino,
          child: AppNativeControlsScope(
            enabled: native,
            child: MaterialApp(
              theme: buildTheme(
                Brightness.light,
                style: AppPlatformStyle.cupertino,
              ),
              home: Material(
                child: AppDialog<void>(
                  title: const Text('标题'),
                  content: const Text('内容'),
                  actions: [
                    AppDialogAction<void>(label: '取消', onPressed: () {}),
                    AppDialogAction<void>(
                      label: '保存',
                      isDefault: true,
                      onPressed: enabled ? () {} : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    List<CNButton> buttons() =>
        tester.widgetList<CNButton>(find.byType(CNButton)).toList();
    await pump(native: true, enabled: true);
    // 符号画在系统按钮里，表单移动时不会和玻璃错开。
    expect(buttons().first.icon?.name, 'xmark');
    expect(find.byType(CupertinoGlassSurface), findsNothing);
    expect(
      [for (final button in buttons()) button.config.style],
      [CNButtonStyle.glass, CNButtonStyle.prominentGlass],
    );
    expect(
      [for (final button in buttons()) button.tint],
      [null, const Color(0xFF0088FF)],
    );
    expect([for (final button in buttons()) button.enabled], [true, true]);
    await pump(native: true, enabled: false);
    expect([for (final button in buttons()) button.enabled], [true, false]);
    // 玻璃组件自己的定时器。
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await pump(native: false, enabled: true);
    expect(buttons(), isEmpty);
    expect(
      tester.getSize(find.byType(CupertinoSheetButton).first),
      const Size(44, 44),
    );
  });

  testWidgets('下面两角与屏幕圆角同心；键盘弹出时为 38，iPad 为 32', (tester) async {
    const channel = MethodChannel('io.github.tsumugi/display');
    final calls = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.arguments);
      return 54.0;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    BorderRadius corners() => tester
        .widget<ClipRSuperellipse>(
          find
              .descendant(of: card, matching: find.byType(ClipRSuperellipse))
              .first,
        )
        .borderRadius
        .resolve(TextDirection.ltr);
    const plain = BorderRadius.all(Radius.circular(38));

    final app = await open(tester);
    form(tester).ignore();
    await tester.pumpAndSettle();
    expect(calls, [6.0]);
    expect(
      corners(),
      const BorderRadius.vertical(
        top: Radius.circular(38),
        bottom: Radius.circular(54),
      ),
    );
    await shot(tester, 'concentric');
    addTearDown(tester.view.reset);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(corners(), plain);
    tester.view.resetViewInsets();
    tester.view.physicalSize = const Size(844, 600);
    await tester.pumpAndSettle();
    expect(corners(), const BorderRadius.all(Radius.circular(32)));
    await app.dispose(tester);
  });

  testWidgets('往下拉等于取消，返回空', (tester) async {
    final app = await open(tester);
    final result = form(tester);
    await tester.pumpAndSettle();
    await tester.fling(find.text('标题'), const Offset(0, 300), 1500);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(await result, isNull);
    await app.dispose(tester);
  });
}
