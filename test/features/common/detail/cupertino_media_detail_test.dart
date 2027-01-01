import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/common/detail/media_detail_page.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../../sources/runtime/runtime_support.dart';
import '../../../tooltip_finder.dart';
import '../../app_harness.dart';

const _source = 'com.example.a';
const _phone = Size(390, 844);
const _pad = Size(1280, 800);
const _item = LibraryItem(
  sourceId: _source,
  itemId: '1',
  title: '星之栖处',
  mediaType: MediaType.comic,
);

final _longText = List.filled(12, '少女在星空列车的终点站醒来，发现自己忘记了名字。').join();

Detail _detail({String? description}) => Detail(
  id: '1',
  title: '星之栖处',
  author: '示例作者',
  description: description ?? _longText,
  status: SeriesStatus.ongoing,
  units: [
    for (var i = 1; i <= 16; i++)
      Unit(id: 'c$i', title: '第 $i 话', updatedAt: i == 16 ? '3 天前' : null),
  ],
);

/// iOS 的详情页（docs/design/ios.md §5.3、§5.24）。
void main() {
  Future<AppHarness> open(
    WidgetTester tester, {
    Size size = _phone,
    Detail? detail,
    Future<Detail>? pending,
    bool progress = false,
    bool settle = true,
    List<DownloadUnit> downloads = const [],
  }) async {
    final app = AppHarness(
      FakeFactory(
        (m) => FakeSource(
          m,
          onDetail: (_) => pending ?? Future.value(detail ?? _detail()),
        ),
      ),
      style: AppPlatformStyle.cupertino,
      overrides: [
        if (downloads.isNotEmpty)
          downloadUnitsProvider.overrideWith((_, _) => Stream.value(downloads)),
      ],
    );
    await app.install(tester, [fakeManifestJson(_source, name: '示例漫画')]);
    if (progress) {
      await tester.runAsync(
        () => app.container
            .read(historyRepositoryProvider)
            .recordProgress(_item, unitId: 'c12', unitTitle: '第 12 话', page: 8),
      );
    }
    await app.pump(
      tester,
      size: size,
      app: MaterialApp.router(
        routerConfig: app.router,
        theme: buildTheme(
          Brightness.light,
          style: AppPlatformStyle.cupertino,
        ).copyWith(platform: TargetPlatform.iOS),
      ),
    );
    unawaited(app.router.push(ComicRoutes.detail(_source, '1')));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    return app;
  }

  final cover = find.byType(CoverImage);
  final list = find
      .descendant(
        of: find.byType(MediaDetailPage),
        matching: find.byType(Scrollable),
      )
      .first;
  final primary = find.byWidgetPredicate(
    (w) =>
        w is CupertinoActionButton && w.style == CupertinoActionStyle.prominent,
  );

  testWidgets('手机：从上到下依次为封面、标题、信息、操作、简介、章节', (tester) async {
    final app = await open(
      tester,
      progress: true,
      downloads: [
        DownloadUnit(
          sourceId: _source,
          itemId: '1',
          unitId: 'c1',
          title: '第 1 话',
          groupName: '',
          index: 0,
          status: DownloadStatus.done,
          completedFiles: 1,
          totalFiles: 1,
          bytes: 1,
          errorCode: null,
          queueOrder: 0,
          updatedAt: DateTime(2026),
        ),
      ],
    );
    final rects = [
      tester.getRect(cover),
      tester.getRect(find.text('星之栖处').first),
      tester.getRect(find.text('示例作者')),
      tester.getRect(primary),
      tester.getRect(find.text(_longText)),
      tester.getRect(find.textContaining('章节')),
      tester.getRect(find.text('第 1 话')),
    ];
    for (var i = 1; i < rects.length; i++) {
      expect(
        rects[i].top,
        greaterThanOrEqualTo(rects[i - 1].bottom),
        reason: '$i',
      );
    }
    expect(rects[0].size, const Size(132, 176));
    expect(rects[0].center.dx, 195);
    expect(find.text('连载中'), findsOneWidget);

    // 主按钮占满两个圆钮以外的宽度。
    expect(rects[3].left, 16);
    expect(rects[3].size, const Size(390 - 32 - 2 * 58, 50));
    expect(tester.getSize(findAction('下载')), const Size(50, 50));
    expect(tester.getRect(findAction('下载')).right, 390 - 16);
    expect(find.text('继续阅读 · 第 12 话'), findsOneWidget);

    expect(find.text('已下载'), findsOneWidget);
    expect(
      tester.getSize(find.byType(CupertinoGroupRow).first),
      const Size(390, 52),
    );
    expect(tester.getRect(find.text('已下载')).right, 390 - 16);
    expect(find.byType(CupertinoCard), findsNothing);
    await tester.tap(find.text('正序'));
    await tester.pumpAndSettle();
    expect(find.text('倒序'), findsOneWidget);
    expect(find.text('3 天前'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('读到第 9 页'),
      100,
      scrollable: list,
    );
    expect(
      tester.widget<Text>(find.text('第 12 话')).style!.color,
      AppColors.of(tester.element(cover)).accent,
    );
    await app.dispose(tester);
  });

  testWidgets('点源名进入该源，触控区高 28；收藏有成功触感', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    final app = await open(tester);
    await tester.tap(findAction('收藏'));
    await tester.pumpAndSettle();
    expect(findAction('取消收藏'), findsOneWidget);
    expect(haptics, ['HapticFeedbackType.successNotification']);
    await tester.tap(findAction('取消收藏'));
    await tester.pumpAndSettle();
    expect(haptics, hasLength(1));

    final link = tester.getRect(find.text('示例漫画'));
    await tester.tapAt(link.center - const Offset(0, 13));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, '/source/$_source');
    await app.dispose(tester);
  });

  testWidgets('简介：放得下时没有「更多」', (tester) async {
    final app = await open(tester, detail: _detail(description: '很短的简介。'));
    expect(find.text('更多'), findsNothing);
    expect(find.text('开始阅读'), findsOneWidget);
    await app.dispose(tester);
  });

  for (final (name, size) in [('手机', _phone), ('iPad', _pad)]) {
    testWidgets('$name 简介展开按弹簧变高，减弱动态效果时直接展开', (tester) async {
      final app = await open(tester, size: size);
      final text = find.text(_longText);
      final box = find.ancestor(of: text, matching: find.byType(AnimatedSize));
      final from = tester.getSize(box).height;
      expect(from, closeTo(25 * 3, 1));
      // 与 App Store 的应用介绍一样用主要文字色。
      expect(
        tester.widget<Text>(text).style!.color,
        AppColors.of(tester.element(text)).text,
      );
      expect(find.text('更多'), findsOneWidget);

      await tester.tap(text);
      await tester.pump();
      expect(find.text('更多'), findsNothing);
      await tester.pump();
      final to = tester.getSize(text).height;
      expect(to, greaterThan(from));
      double progress() => (tester.getSize(box).height - from) / (to - from);
      expect(progress(), closeTo(0, .01));
      // 临界阻尼、感知时长 0.5 s：1 - (1 + ωt)e^(-ωt)，ω = 2π / 0.5。
      for (final expected in [.466, .826, .950, .987]) {
        await tester.pump(const Duration(milliseconds: 125));
        expect(progress(), closeTo(expected, .02));
      }
      await tester.pumpAndSettle();
      expect(progress(), 1);

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      // 换设置不重建页面，简介仍是展开的。
      expect(tester.getSize(text).height, to);
      await app.dispose(tester);

      final reduced = await open(tester, size: size);
      expect(tester.getSize(text).height, closeTo(from, .01));
      await tester.tap(text);
      await tester.pump();
      expect(box, findsNothing);
      expect(tester.getSize(text).height, to);
      await reduced.dispose(tester);
    });
  }

  testWidgets('iPad：操作行与封面底边对齐，章节 3 列；信息更高时操作行跟在后面', (tester) async {
    final app = await open(
      tester,
      size: _pad,
      progress: true,
      detail: _detail(description: '很短的简介。'),
    );
    final rect = tester.getRect(cover);
    expect(rect.size, const Size(160, 213));
    expect(tester.getRect(primary).bottom, rect.bottom);
    expect(tester.getRect(primary).left, rect.right + 24);
    expect(tester.getRect(find.text('星之栖处').first).top, rect.top);
    final cells = [
      for (final i in [1, 2, 3, 4])
        tester.getRect(
          find.ancestor(
            of: find.text('第 $i 话'),
            matching: find.byType(CupertinoCard),
          ),
        ),
    ];
    expect(cells[0].height, 48);
    expect(cells[1].left - cells[0].right, closeTo(8, .01));
    expect(cells[2].top, cells[0].top);
    expect(cells[3].top, cells[0].bottom + 8);
    expect(find.text('读到第 9 页'), findsOneWidget);
    await app.dispose(tester);

    final tall = await open(
      tester,
      size: _pad,
      detail: _detail(description: List.filled(20, _longText).join()),
    );
    await tester.tap(find.text('更多'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(primary).top,
      greaterThan(tester.getRect(cover).bottom),
    );
    expect(tester.getRect(cover).top, rect.top);
    await tall.dispose(tester);
  });

  for (final (name, size) in [('手机', _phone), ('iPad', _pad)]) {
    testWidgets('$name 骨架原位替换', (tester) async {
      final pending = Completer<Detail>();
      final app = await open(
        tester,
        size: size,
        pending: pending.future,
        settle: false,
      );
      final skeleton = tester.getRect(find.byType(SkeletonCover));
      final button = tester.getRect(
        find.byWidgetPredicate((w) => w is SkeletonBox && w.height == 50).first,
      );
      pending.complete(_detail(description: '很短的简介。'));
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonBox), findsNothing);
      expect(tester.getRect(cover), skeleton);
      expect(tester.getRect(primary).topLeft, button.topLeft);
      await app.dispose(tester);
    });

    testWidgets('$name 最大辅助功能字号不溢出', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 3.1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await open(tester, size: size, progress: true);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(findAction('收藏')).top,
        greaterThanOrEqualTo(tester.getRect(primary).bottom),
      );
      await tester.scrollUntilVisible(
        find.text('读到第 9 页'),
        200,
        scrollable: list,
      );
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
    });
  }

  testWidgets('从下载页点作品进入，左上有返回按钮', (tester) async {
    final time = DateTime(2026);
    final app = AppHarness(
      FakeFactory(FakeSource.new),
      style: AppPlatformStyle.cupertino,
      overrides: [
        downloadItemsProvider.overrideWith(
          (_) => Stream.value([
            DownloadItem(
              item: _item,
              detail: null,
              createdAt: time,
              updatedAt: time,
            ),
          ]),
        ),
        downloadUnitsProvider.overrideWith(
          (_, _) => Stream.value([
            DownloadUnit(
              sourceId: _source,
              itemId: '1',
              unitId: 'c1',
              title: '第 1 话',
              groupName: '',
              index: 0,
              status: DownloadStatus.done,
              completedFiles: 1,
              totalFiles: 1,
              bytes: 1,
              errorCode: null,
              queueOrder: 0,
              updatedAt: time,
            ),
          ]),
        ),
        downloadTotalBytesProvider.overrideWith((_) async => 1),
        downloadFreeBytesProvider.overrideWith((_) async => 1),
      ],
    );
    app.router.go(MeRoutes.downloads);
    await app.pump(tester, size: _phone);
    await tester.tap(find.text('星之栖处'));
    await tester.pumpAndSettle();
    expect(find.text('第 1 话'), findsOneWidget);
    await tester.tap(findTooltip('返回').last);
    await tester.pumpAndSettle();
    expect(find.text('已占用'), findsOneWidget);
    expect(find.text('第 1 话'), findsNothing);
    await app.dispose(tester);
  });
}
