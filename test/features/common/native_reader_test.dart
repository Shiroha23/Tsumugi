import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/common/native_media_controls.dart';
import 'package:tsumugi/features/novel/novel_routes.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_preferences.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';

import '../../native_tree.dart';
import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _source = 'com.example.a';
const _chapters = 350;

/// iPhone 的阅读器控件、目录与设置（docs/design/ios.md §13）。
void main() {
  Future<(AppHarness, List<String>)> open(
    WidgetTester tester, {
    int chapter = 200,
  }) async {
    final opened = <String>[];
    final app = AppHarness(
      FakeFactory(
        (m) => FakeSource(
          m,
          onDetail: (_) async => Detail(
            id: '1',
            title: '雨季钟表铺',
            units: [
              for (var i = 0; i < _chapters; i++)
                Unit(id: 'c$i', title: '第 $i 章'),
            ],
          ),
          onContent: (id) async {
            opened.add(id);
            return NovelContent(text: '雨季来的时候，钟表铺还亮着灯。\n' * 200);
          },
        ),
      ),
      style: AppPlatformStyle.cupertino,
      nativeControls: true,
      overrides: [nativeShellProvider.overrideWithValue(true)],
    );
    await app.install(tester, [
      fakeManifestJson(_source, name: '示例小说', type: MediaType.novel),
    ]);
    await app.pump(tester, size: const Size(402, 874));
    unawaited(app.router.push(NovelRoutes.reader(_source, '1', 'c$chapter')));
    // 加载时控件显示着，加载完淡出。
    await nativeFrames(tester);
    await nativeFrames(tester);
    if (findNative(tester, 'button', (p) => p['label'] == '目录') == null) {
      await tester.tapAt(const Offset(201, 437));
      await nativeFrames(tester);
    }
    return (app, opened);
  }

  bool has(WidgetTester tester, String type, String label) =>
      findNative(tester, type, (p) => p['label'] == label) != null;

  bool hasText(WidgetTester tester, String text) =>
      findNative(tester, 'text', (p) => p['text'] == text) != null;

  testWidgets('顶栏与进度条由系统画；拖动时不跳转，松手才跳', (tester) async {
    final (app, _) = await open(tester);
    expect(hasText(tester, '雨季钟表铺'), isTrue);
    expect(hasText(tester, '第 200 章'), isTrue);
    expect(find.text('第 200 章'), findsNothing);

    double progress() =>
        (findNative(
                  tester,
                  'slider',
                  (p) => p['label'] == '章节进度',
                )!.node['props']!
                as Map)['value']
            as double;
    expect(progress(), 0);
    final slider = findNative(tester, 'slider', (_) => true)!;
    final max = (slider.node['props']! as Map)['max']! as double;
    await sendNativeTo(tester, 'slider', '章节进度', 'editing', true);
    await sendNativeTo(tester, 'slider', '章节进度', 'change', max / 2);
    await sendNativeTo(tester, 'slider', '章节进度', 'editing', false);
    expect(progress(), closeTo(max / 2, max / 10));
    await app.dispose(tester);
  });

  testWidgets('上一章、下一章', (tester) async {
    final (app, opened) = await open(tester);
    await sendNativeTo(tester, 'button', '下一章', 'press');
    expect(opened, contains('c201'));
    expect(hasText(tester, '第 201 章'), isTrue);
    await app.dispose(tester);
  });

  testWidgets('目录停在当前章节，只描述前后一段，滚到头再加，选中后跳转', (tester) async {
    final (app, _) = await open(tester);
    await sendNativeTo(tester, 'button', '目录', 'press');

    List<int> listed() => [
      for (var i = 0; i < _chapters; i++)
        if (has(tester, 'button', '第 $i 章')) i,
    ];
    Object? target() =>
        (findNative(tester, 'scroll', (_) => true)!.node['props']!
            as Map)['targetId'];
    expect(target(), 'chapter-200');
    expect((listed().first, listed().last), (100, 299));

    // 滚动后不再拉回当前章节。
    final scroll = findNative(tester, 'scroll', (_) => true)!;
    scroll.tree.dispatch({
      'id': scroll.node['id'],
      'name': 'target',
      'value': 'chapter-150',
    });

    final before = findNative(
      tester,
      'scrollTarget',
      (p) => p['targetId'] == 'before-100',
    )!;
    before.tree.dispatch({
      'id': before.node['id'],
      'name': 'visibility',
      'value': true,
    });
    await nativeFrames(tester);
    // 停在原来的第一章。
    expect(target(), 'chapter-100');
    expect((listed().first, listed().last), (0, 299));

    final after = findNative(
      tester,
      'scrollTarget',
      (p) => p['targetId'] == 'after-300',
    )!;
    after.tree.dispatch({
      'id': after.node['id'],
      'name': 'visibility',
      'value': true,
    });
    await nativeFrames(tester);
    expect(listed().last, _chapters - 1);

    await sendNativeTo(tester, 'button', '第 7 章', 'press');
    await nativeFrames(tester);
    expect(hasText(tester, '第 7 章'), isTrue);
    await app.dispose(tester);
  });

  testWidgets('阅读设置改了立刻生效，从设置能进目录', (tester) async {
    final (app, _) = await open(tester);
    NovelReaderPreferences prefs() =>
        app.container.read(novelReaderSettingsProvider).value!;
    await sendNativeTo(tester, 'button', '阅读设置', 'press');
    await sendNativeTo(tester, 'slider', '字号', 'change', 24.0);
    expect(prefs().fontSize, 24);
    await sendNativeTo(tester, 'button', '浅绿', 'press');
    expect(prefs().theme, NovelReaderTheme.green);
    await sendNativeTo(tester, 'slider', '行距', 'change', 2.0);
    expect(prefs().lineHeight, 2);

    await sendNativeTo(tester, 'button', '目录', 'press');
    await nativeFrames(tester);
    expect(
      findNative(tester, 'scrollTarget', (p) => p['targetId'] == 'chapter-200'),
      isNotNull,
    );
    await app.dispose(tester);
  });

  testWidgets('章末：提示与下一章都在系统视图里', (tester) async {
    var next = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Center(
            child: NativeEndOfChapter(
              message: '本章完',
              dark: true,
              action: (label: '下一章：第 2 章', onPressed: () => next++),
            ),
          ),
        ),
      ),
    );
    expect(hasText(tester, '本章完'), isTrue);
    await sendNativeTo(tester, 'button', '下一章：第 2 章', 'press');
    expect(next, 1);
  });
}
