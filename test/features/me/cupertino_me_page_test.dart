import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/me/me_page.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

void main() {
  // 出处见 docs/design/ios.md §5.11。
  for (final (name, size, gap) in [
    ('竖屏：第一组紧跟大标题下方的 8', const Size(390, 844), 8.0),
    ('iPad 竖屏：与 iPhone 相同', const Size(820, 1180), 8.0),
    ('iPad 横屏：与 iPhone 相同', const Size(1180, 820), 8.0),
    ('横屏没有大标题：第一组距导航栏 35', const Size(844, 390), null),
  ]) {
    testWidgets(name, (tester) async {
      final app = AppHarness(
        FakeFactory(FakeSource.new),
        style: AppPlatformStyle.cupertino,
      );
      await app.pump(tester, size: size);
      app.router.go(MeRoutes.root);
      await tester.pumpAndSettle();
      final page = find.byType(MePage);
      Finder inPage(Finder matching) =>
          find.descendant(of: page, matching: matching);
      final group = tester.getRect(inPage(find.byType(CupertinoGroup)).first);
      if (gap != null) {
        final title = tester
            .widgetList<Text>(inPage(find.textContaining(RegExp('我的|设置'))))
            .firstWhere((text) => (text.style?.fontSize ?? 34) >= 34);
        final bottom = tester.getRect(find.byWidget(title)).bottom;
        expect(group.top - bottom, closeTo(gap, .5));
      } else {
        // 测试环境没有系统控件，导航栏高 56（§3.2）。
        expect(group.top, closeTo(56 + 35, .5));
      }
      await app.dispose(tester);
    });
  }

  // 出处见 docs/design/ios.md §4.2。
  for (final (route, top, titled) in [
    (MeRoutes.appearance, 35.0, false),
    (MeRoutes.language, 35.0, false),
    (MeRoutes.video, 35.0, false),
    (MeRoutes.sync, 28.0, true),
  ]) {
    testWidgets('下级页 $route 的第一组距导航栏 $top', (tester) async {
      final app = AppHarness(
        FakeFactory(FakeSource.new),
        style: AppPlatformStyle.cupertino,
      );
      await app.pump(tester, size: const Size(390, 844));
      app.router.go(route);
      await tester.pumpAndSettle();
      final group = find.byType(CupertinoGroup).first;
      final first = titled
          ? find.descendant(of: group, matching: find.byType(Text)).first
          : group;
      expect(tester.getRect(first).top, closeTo(56 + top, .5));
      await app.dispose(tester);
    });
  }
}
