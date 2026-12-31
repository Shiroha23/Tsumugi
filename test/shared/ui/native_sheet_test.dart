import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/downloads/download_dialog.dart';
import 'package:tsumugi/features/sources/source_settings_dialog.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/ui/native/native_sheet.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/registry/providers.dart';

import '../../features/app_harness.dart';
import '../../native_tree.dart';
import '../../sources/runtime/runtime_support.dart';

const _source = 'com.example.a';

/// 系统表单（docs/design/ios.md §13）。
void main() {
  Future<AppHarness> open(WidgetTester tester, {String? manifest}) async {
    final app = AppHarness(
      FakeFactory((m) => FakeSource(m)),
      style: AppPlatformStyle.cupertino,
      nativeControls: true,
      overrides: [nativeShellProvider.overrideWithValue(true)],
    );
    await app.install(tester, [manifest ?? fakeManifestJson(_source)]);
    await app.pump(tester, size: const Size(402, 874));
    await nativeFrames(tester);
    return app;
  }

  BuildContext contextOf(AppHarness app) =>
      app.router.routerDelegate.navigatorKey.currentContext!;

  Object? presented(WidgetTester tester) =>
      nativeProp(nativeNodes(tester, 'presentation').last, 'presented');

  testWidgets('关闭时先让系统收回，收回后才返回；盖上其他页面时收起', (tester) async {
    final app = await open(tester);
    int? result;
    var done = false;
    unawaited(
      showAppForm<int>(
        context: contextOf(app),
        builder: (context) => NativeSheet(
          title: '标题',
          action: (label: '好', onPressed: () => Navigator.of(context).pop(3)),
          children: const [],
        ),
      ).then((value) {
        result = value;
        done = true;
      }),
    );
    await tester.pump();
    await tester.pump();
    expect(presented(tester), isTrue);

    final navigator = app.router.routerDelegate.navigatorKey.currentState!;
    unawaited(
      navigator.push(
        PageRouteBuilder<void>(
          opaque: false,
          pageBuilder: (_, _, _) => const SizedBox(),
        ),
      ),
    );
    await nativeFrames(tester);
    expect(presented(tester), isFalse);
    // 系统报告收好了，不当作用户取消。
    await sendNative(
      tester,
      nativeNodes(tester, 'presentation').last,
      'dismiss',
    );
    navigator.pop();
    await nativeFrames(tester);
    expect(presented(tester), isTrue);
    expect(done, isFalse);

    expect(
      nativeTree(tester).dispatch({
        'id': nativeButton(tester, '好')['id'],
        'name': 'press',
        'value': null,
      }),
      isTrue,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(presented(tester), isFalse);
    expect(done, isFalse);
    await nativeFrames(tester);
    expect((done, result), (true, 3));

    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);
  });

  testWidgets('用户下滑关闭等于取消', (tester) async {
    final app = await open(tester);
    var done = false;
    unawaited(
      showAppForm<int>(
        context: contextOf(app),
        builder: (_) => const NativeSheet(title: '标题', children: []),
      ).then((value) {
        done = true;
      }),
    );
    await nativeFrames(tester);
    await sendNative(
      tester,
      nativeNodes(tester, 'presentation').last,
      'dismiss',
    );
    await nativeFrames(tester);
    expect(done, isTrue);
    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);
  });

  testWidgets('下载：选范围，章节多时用滚轮', (tester) async {
    final app = await open(tester);
    unawaited(
      showDownloadDialog(
        contextOf(app),
        item: const LibraryItem(
          sourceId: _source,
          itemId: '1',
          title: '作品',
          mediaType: MediaType.comic,
        ),
        detail: Detail(
          id: '1',
          title: '作品',
          units: [
            for (var i = 1; i <= 30; i++) Unit(id: 'c$i', title: '第 $i 话'),
          ],
        ),
      ),
    );
    await nativeFrames(tester);
    expect(nativeNodes(tester, 'picker'), isEmpty);
    await sendNative(tester, nativeButton(tester, '起止章节'), 'press');
    final pickers = nativeNodes(tester, 'picker');
    expect(pickers, hasLength(2));
    expect(nativeProp(pickers.first, 'style'), 'wheel');
    await sendNative(tester, pickers.first, 'select', 9);
    expect(nativeProp(nativeNodes(tester, 'picker').first, 'value'), 9);
    await sendNative(tester, nativeButton(tester, '取消'), 'press');
    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);
  });

  testWidgets('源设置：修改、恢复默认与保存', (tester) async {
    final manifest = fakeManifestJson(_source).replaceFirst(
      '{',
      '{"settings":[{"key":"hd","label":"高清","type":"switch","default":false},'
          '{"key":"line","label":"线路","type":"select",'
          '"options":["甲","乙"],"default":"甲"}],',
    );
    final app = await open(tester, manifest: manifest);
    app.container.listen(installedSourcesProvider(), (_, _) {});
    final source = (await tester.runAsync(
      () => app.container.read(installedSourcesProvider().future),
    ))!.single;
    bool? saved;
    unawaited(
      showSourceSettingsDialog(
        contextOf(app),
        source,
      ).then((value) => saved = value),
    );
    await nativeFrames(tester);
    await sendNative(tester, nativeNodes(tester, 'picker').single, 'select', 1);
    expect(nativeProp(nativeNodes(tester, 'picker').single, 'value'), 1);
    await sendNative(tester, nativeButton(tester, '保存'), 'press');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await nativeFrames(tester);
    await nativeFrames(tester);
    expect(saved, isTrue);
    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);
  });
}
