import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../features/app_harness.dart';
import '../sources/runtime/runtime_support.dart';

void main() {
  testWidgets('Fluent：源应用的进入动画没结束就回到收藏，外壳不会同时出现两份', (tester) async {
    final app = AppHarness(FakeFactory(), style: AppPlatformStyle.fluent);
    await app.install(tester, [
      fakeManifestJson('com.example.comic', type: MediaType.comic),
    ]);
    await app.pump(tester, size: const Size(1280, 800));
    app.router.go('/source/com.example.comic');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    app.router.go('/library');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(StatefulNavigationShell), findsOneWidget);
    expect(find.byType(LibraryPage), findsOneWidget);
    await app.dispose(tester);
  });
}
