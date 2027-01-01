import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/features/sources/sources_launcher_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../sources/runtime/runtime_support.dart';
import 'app_harness.dart';

const _item = LibraryItem(
  sourceId: 'com.example.a',
  itemId: '1',
  title: '作品',
  mediaType: MediaType.comic,
);

/// 大标题、区块标题到内容的间距（docs/design/ios.md §3.2、§4.3）。
void main() {
  for (final (device, size) in const [
    ('iPhone', Size(390, 844)),
    ('iPad 竖屏', Size(820, 1180)),
    ('iPad 横屏', Size(1180, 820)),
  ]) {
    for (final nativeControls in [false, true]) {
      for (final page in ['源', '收藏', '收藏（有历史）']) {
        final native = nativeControls ? '系统控件' : '自绘控件';
        testWidgets('$device $page $native：大标题到内容 26', (tester) async {
          final app = AppHarness(
            FakeFactory(FakeSource.new),
            style: AppPlatformStyle.cupertino,
            nativeControls: nativeControls,
          );
          await app.install(tester, [
            fakeManifestJson('com.example.a', name: '源甲', explore: true),
            fakeManifestJson(
              'com.example.b',
              name: '源乙',
              type: MediaType.novel,
              explore: true,
            ),
          ]);
          final history = page == '收藏（有历史）';
          await tester.runAsync(() async {
            await app.container.read(libraryRepositoryProvider).add(_item);
            if (!history) return;
            await app.container
                .read(historyRepositoryProvider)
                .recordProgress(_item, unitId: 'c1', unitTitle: '第 1 话');
          });
          app.router.go(page == '源' ? SourcesRoutes.launcher : '/library');
          await app.pump(tester, size: size);
          await tester.pumpAndSettle();

          final root = find.byType(
            page == '源' ? SourcesLauncherPage : LibraryPage,
          );
          Finder inPage(Finder matching) =>
              find.descendant(of: root, matching: matching);
          final title = inPage(find.text(page == '源' ? '源' : '收藏'))
              .evaluate()
              .map((e) => tester.getRect(find.byWidget(e.widget)))
              .firstWhere((rect) => rect.height == 41);
          if (history) {
            final heading = tester.getRect(inPage(find.text('继续')));
            expect(heading.top - title.bottom, closeTo(26, .5));
            final card = tester.getRect(inPage(find.byType(ListView)).first);
            expect(card.top - heading.bottom, closeTo(10, .5));
          } else {
            // 触控区 48，看得见的部分 32。
            final control = tester.getRect(
              inPage(find.byType(AppSegmented<Object>)),
            );
            expect(control.height, 48);
            expect(control.top + 8 - title.bottom, closeTo(26, .5));
          }
          // 控件包首次显示时起的 0.5 s 计时器。
          await tester.pump(const Duration(seconds: 1));
          await app.dispose(tester);
        });
      }
    }
  }
}
