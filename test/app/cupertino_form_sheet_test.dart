import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoAlertDialog, CupertinoButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/core/text/app_text.dart';
import 'package:tsumugi/features/sources/import_source_dialog.dart';
import 'package:tsumugi/features/sources/repository/repositories_page.dart';
import 'package:tsumugi/features/sources/source_permissions.dart';
import 'package:tsumugi/features/sources/source_settings_dialog.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

/// 非空时写成 PNG，供人工查看；参数同 cupertino_large_title_test。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

class _Repositories implements RepositoryService {
  bool fail = false;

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
  Future<SubscribedRepository> subscribe(RepositoryIndex index) async =>
      SubscribedRepository(
        url: '${index.url}',
        name: index.name,
        addedAt: DateTime.utc(2026),
        index: index,
      );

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

  testWidgets('导入源：贴着屏幕底部的表单，两种来源各一行；从剪贴板读到后核对并安装', (tester) async {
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
    final result = showImportSourceDialog(page(tester));
    await tester.pumpAndSettle();
    // 卡片距屏幕边 8，四角圆角 38，顶部有抓手（画板第 12 屏）。
    final grabber = find.byKey(const ValueKey('sheet-grabber'));
    final card = tester.getRect(
      find.ancestor(of: grabber, matching: find.byType(ClipRSuperellipse)),
    );
    expect(card.left, 8);
    expect(card.right, 382);
    expect(card.bottom, 836);
    // 高 5，上下各留 10。
    expect(tester.getRect(grabber).top, card.top);
    expect(tester.getSize(grabber).height, 25);
    expect(
      find.byType(AppNavigationBar).hitTestable(),
      findsNothing,
      reason: '遮罩盖住标签栏',
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('下一步'), findsNothing);
    expect(find.text('从文件导入'), findsOneWidget);
    await shot(tester, 'import');

    await tester.tap(find.text('从剪贴板导入'));
    await tester.pumpAndSettle();
    expect(find.text('剪贴板中没有文本'), findsOneWidget);

    clipboard = fakeManifestJson('com.example.a', name: '源甲');
    await tester.tap(find.text('从剪贴板导入'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('安装源'), findsOneWidget);
    await shot(tester, 'import-preview');

    // 「返回」回到选择来源。
    await tester.tap(find.bySemanticsLabel('返回').last);
    await tester.pumpAndSettle();
    expect(find.text('从文件导入'), findsOneWidget);
    await tester.tap(find.text('从剪贴板导入'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tester.tap(button('安装'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect((await result)?.name, '源甲');
    expect(find.byType(BottomSheet), findsNothing);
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
    expect(save.top, sheet.top + 25);
    expect(save.right, 366);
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

  testWidgets('添加仓库：填地址后才能下一步，核对后订阅，可返回修改', (tester) async {
    final repositories = _Repositories();
    final app = await open(tester, [
      repositoryServiceProvider.overrideWithValue(repositories),
    ]);
    final result = showAppDialog<SubscribedRepository>(
      context: page(tester),
      form: true,
      builder: (_) => const AddRepositoryDialog(),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue, reason: '打开就能输入');
    expect(tester.widget<CupertinoButton>(button('下一步')).onPressed, isNull);
    await shot(tester, 'add-repository');

    await tester.enterText(find.byType(EditableText), 'https://example.com/x');
    await tester.pumpAndSettle();
    repositories.fail = true;
    await tester.tap(button('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('无法连接'), findsOneWidget);
    await shot(tester, 'add-repository-error');

    repositories.fail = false;
    await tester.tap(button('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('订阅仓库'), findsOneWidget);
    expect(find.text('共 0 个源'), findsOneWidget);
    await shot(tester, 'add-repository-confirm');

    await tester.tap(find.bySemanticsLabel('返回').last);
    await tester.pumpAndSettle();
    expect(find.text('https://example.com/x'), findsOneWidget);
    await tester.tap(button('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(button('订阅'));
    await tester.pumpAndSettle();
    expect((await result)?.name, '示例仓库');
    expect(find.byType(BottomSheet), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('标题栏按钮：iOS 26 起是玻璃，主按钮着色；停用时不着色；旧系统是普通底色', (tester) async {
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

    List<Color?> tints() => [
      for (final glass in tester.widgetList<CupertinoGlassSurface>(
        find.byType(CupertinoGlassSurface),
      ))
        glass.tint,
    ];
    await pump(native: true, enabled: true);
    expect(tints(), [null, const Color(0xFF0088FF)]);
    await pump(native: true, enabled: false);
    expect(tints(), [null, null]);
    // 玻璃组件自己的定时器。
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await pump(native: false, enabled: true);
    expect(tints(), isEmpty);
    expect(
      tester.getSize(find.byType(CupertinoSheetButtonSurface).first),
      const Size(44, 44),
    );
  });

  testWidgets('下面两角与屏幕圆角同心；键盘弹出或比屏幕窄时为 38', (tester) async {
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
          find.ancestor(
            of: find.byKey(const ValueKey('sheet-grabber')),
            matching: find.byType(ClipRSuperellipse),
          ),
        )
        .borderRadius
        .resolve(TextDirection.ltr);
    const plain = BorderRadius.all(Radius.circular(38));

    final app = await open(tester);
    showImportSourceDialog(page(tester)).ignore();
    await tester.pumpAndSettle();
    expect(calls, [8.0]);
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
    expect(corners(), plain);
    await app.dispose(tester);
  });

  testWidgets('往下拉等于取消，返回空', (tester) async {
    final app = await open(tester);
    final result = showImportSourceDialog(page(tester));
    await tester.pumpAndSettle();
    await tester.fling(
      find.byKey(const ValueKey('sheet-grabber')),
      const Offset(0, 300),
      1500,
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(await result, isNull);
    await app.dispose(tester);
  });
}
