import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../../sources/runtime/runtime_support.dart';
import '../../../native_tree.dart';
import '../../app_harness.dart';

const _source = 'com.example.a';
final _long = '简介' * 100;
const _item = LibraryItem(
  sourceId: _source,
  itemId: '1',
  title: '星之栖处',
  mediaType: MediaType.comic,
);

/// iPhone 的详情页（docs/design/ios.md §13）：检查发给系统的描述与事件。
void main() {
  Future<AppHarness> open(
    WidgetTester tester,
    Future<Detail> Function() detail,
  ) async {
    final app = AppHarness(
      FakeFactory((m) => FakeSource(m, onDetail: (_) => detail())),
      style: AppPlatformStyle.cupertino,
      nativeControls: true,
      overrides: [nativeShellProvider.overrideWithValue(true)],
    );
    await app.install(tester, [fakeManifestJson(_source, name: '示例漫画')]);
    await tester.runAsync(
      () => app.container
          .read(historyRepositoryProvider)
          .recordProgress(_item, unitId: 'c12', unitTitle: '第 12 话', page: 8),
    );
    await app.pump(tester, size: const Size(402, 874));
    unawaited(app.router.push(ComicRoutes.detail(_source, '1')));
    await nativeFrames(tester);
    return app;
  }

  testWidgets('进度、收藏、简介展开、章节分批与倒序', (tester) async {
    final app = await open(
      tester,
      () async => Detail(
        id: '1',
        title: '星之栖处',
        author: '示例作者',
        description: _long,
        status: SeriesStatus.ongoing,
        units: [
          for (var i = 1; i <= 230; i++) Unit(id: 'c$i', title: '第 $i 话'),
        ],
      ),
    );
    Iterable<Object?> labels() =>
        nativeNodes(tester, 'button').map((n) => nativeProp(n, 'label'));
    Iterable<Object?> texts() =>
        nativeNodes(tester, 'text').map((n) => nativeProp(n, 'text'));

    expect(labels(), contains('继续阅读 · 第 12 话'));
    expect(texts(), containsAll(['示例作者', '章节  230', '读到第 9 页']));

    // 先描述 100 章，滚到末尾再加 100 章。
    expect(labels(), contains('第 100 话'));
    expect(labels(), isNot(contains('第 101 话')));
    await sendNative(
      tester,
      nativeNodes(tester, 'scrollTarget').single,
      'visibility',
      true,
    );
    expect(labels(), contains('第 200 话'));
    expect(labels(), isNot(contains('第 201 话')));

    // 倒序后从头开始。
    await sendNative(tester, nativeButton(tester, '正序'), 'press');
    expect(labels(), contains('第 230 话'));
    expect(labels(), isNot(contains('第 1 话')));

    // 收起时三行，末尾是「更多」。
    int lines() => texts().where((text) => '$text'.contains('简介')).length;
    expect(lines(), 3);
    expect(texts().where((text) => '$text'.endsWith('… 更多')), hasLength(1));
    await sendNative(tester, nativeButton(tester, _long), 'press');
    expect(lines(), greaterThan(3));
    expect(texts().where((text) => '$text'.endsWith('… 更多')), isEmpty);
    // 分行不丢字。
    expect(
      texts().where((text) => '$text'.contains('简介')).join(),
      _long.replaceAll('\n', ''),
    );

    await sendNative(tester, nativeButton(tester, '收藏'), 'press');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await nativeFrames(tester);
    final saved = await tester.runAsync(
      () => app.container
          .read(libraryRepositoryProvider)
          .watchContains(_source, '1')
          .first,
    );
    expect(saved, isTrue);
    expect(nativeButton(tester, '取消收藏'), isNotNull);

    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);
  });

  testWidgets('加载失败时可以重试并返回', (tester) async {
    final app = await open(tester, () async => throw StateError('失败'));
    expect(nativeButton(tester, '重试'), isNotNull);
    await sendNative(tester, nativeButton(tester, '返回'), 'press');
    expect(app.router.canPop(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);
  });
}
