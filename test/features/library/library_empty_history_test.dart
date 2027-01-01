// 一部都没收藏时，有没有历史决定上面显不显示「继续」（architecture「书架」）。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../app/android_test_host.dart' show shot;
import '../../shot_fonts.dart';
import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';
import '../video/video_page_app.dart';

const _names = ['砂糖城的纸船', '第七个夏天', '海边来信'];

void main() {
  setUpAll(loadShotFonts);

  LibraryItem item(int i) => LibraryItem(
    sourceId: 'com.example.comic',
    itemId: '$i',
    title: _names[i],
    mediaType: MediaType.comic,
  );

  for (final (style, size, brightness, scale) in const [
    (AppPlatformStyle.material, Size(390, 844), Brightness.light, 1.0),
    (AppPlatformStyle.material, Size(1280, 800), Brightness.dark, 1.0),
    (AppPlatformStyle.material, Size(390, 560), Brightness.light, 2.0),
    (AppPlatformStyle.cupertino, Size(390, 844), Brightness.light, 1.0),
    (AppPlatformStyle.cupertino, Size(1180, 820), Brightness.dark, 1.0),
    (AppPlatformStyle.cupertino, Size(390, 560), Brightness.light, 2.0),
    (AppPlatformStyle.fluent, Size(1280, 800), Brightness.light, 1.0),
    (AppPlatformStyle.fluent, Size(560, 420), Brightness.dark, 1.0),
  ]) {
    final name = '${style.name}-${size.width.toInt()}x${size.height.toInt()}';
    testWidgets('$name：没有收藏但有历史时仍显示「继续」', (tester) async {
      final app = AppHarness(FakeFactory(FakeSource.new), style: style);
      final library = LibraryRepository(app.db);
      final history = HistoryRepository(app.db);
      await app.pump(
        tester,
        size: size,
        app: styledVideoApp(style, brightness, scale),
      );
      final resume = find.text('继续');
      final empty = find.text('还没有收藏');
      final segments = switch (style) {
        AppPlatformStyle.material => find.byType(AppChoiceChip),
        AppPlatformStyle.cupertino => find.byType(AppSegmented<Object>),
        AppPlatformStyle.fluent => find.byType(FluentSelectorBar<Object>),
      };
      expect(empty, findsOneWidget);
      expect(resume, findsNothing);

      // 看过一部没收藏的作品后回到这里。
      // 页面开着时不能用 runAsync 写库：读取的流在测试时钟里，会互相等。
      for (var i = 0; i < _names.length; i++) {
        final saved = history.recordProgress(
          item(i),
          unitId: 'c1',
          unitTitle: '第 ${i + 1} 话',
        );
        await tester.pumpAndSettle();
        await saved;
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(resume, findsOneWidget);
      expect(empty, findsOneWidget);
      expect(segments, findsNothing);
      final card = find.byKey(const ValueKey('continue-com.example.comic-2'));
      expect(
        tester.getRect(empty).top,
        greaterThan(tester.getRect(card).bottom),
      );
      if (style == AppPlatformStyle.cupertino) {
        final cover = find.descendant(
          of: card,
          matching: find.byType(CoverImage),
        );
        expect(tester.getSize(cover), const Size.square(56));
      }
      await shot(tester, find.byKey(videoShotBoundary), 'library-empty-$name');
      final import = find.text('导入源');
      await tester.ensureVisible(import);
      await tester.pumpAndSettle();
      expect(import.hitTestable(), findsOneWidget);

      // 收藏第一部后换成筛选与网格。
      final added = library.add(item(0));
      await tester.pumpAndSettle();
      await added;
      await tester.pumpAndSettle();
      expect(empty, findsNothing);
      expect(resume, findsOneWidget);
      expect(segments, findsWidgets);
      await app.dispose(tester);
    });
  }
}
