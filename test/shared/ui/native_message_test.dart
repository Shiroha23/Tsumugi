import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../native_tree.dart';

/// iOS 的提示条（docs/design/ios.md §13）。
void main() {
  bool shown(WidgetTester tester, String text) =>
      findNative(tester, 'text', (p) => p['text'] == text) != null;

  testWidgets('系统玻璃上的一条文字：新的替换旧的，不挡触摸，4 秒后消失', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    var taps = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nativeShellProvider.overrideWithValue(true)],
        child: MaterialApp(
          navigatorKey: navigator,
          theme: buildTheme(
            Brightness.light,
            style: AppPlatformStyle.cupertino,
          ),
          home: Scaffold(
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    // 源脚本的提示从最外层 Overlay 自己的 context 发出。
    void show(String text) => showAppMessage(
      navigator.currentState!.overlay!.context,
      replace: true,
      content: Text(text),
    );

    show('[com.example.a] 第一条');
    await tester.pump();
    expect(shown(tester, '[com.example.a] 第一条'), isTrue);
    expect(findNative(tester, 'glass', (_) => true), isNotNull);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('[com.example.a] 第一条')),
      isSemantics(isLiveRegion: true),
    );
    await tester.tapAt(tester.getCenter(find.byType(BloomNativeView)));
    expect(taps, 1);

    await tester.pump(const Duration(seconds: 3));
    show('第二条');
    await tester.pump();
    expect(find.byType(BloomNativeView), findsOneWidget);
    expect(shown(tester, '第二条'), isTrue);
    await tester.pump(const Duration(milliseconds: 3900));
    expect(shown(tester, '第二条'), isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(BloomNativeView), findsNothing);

    // 界面先被移除：不留计时器，之后还能再显示。
    show('第三条');
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });
}
