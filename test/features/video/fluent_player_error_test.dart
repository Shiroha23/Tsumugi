import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/fluent_player_error.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/source.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

void main() {
  testWidgets('播放器出错照画板 19：黑底，InfoBar 在顶部、四周留 16、撑满宽度', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 720);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(
        child: AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentApp(
            // Row 的交叉轴约束是松的：黑底仍要铺满整个视频区。
            home: Row(
              children: [
                Expanded(
                  child: FluentPlayerError(
                    error: SourceException(SourceErrorCode.network),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final box = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(FluentPlayerError),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(box.color, Colors.black);
    expect(
      tester.getSize(find.byType(FluentPlayerError)),
      const Size(1400, 720),
    );
    final infoBar = tester.getRect(find.byType(FluentInfoBar));
    expect(infoBar.topLeft, const Offset(16, 16));
    expect(infoBar.width, 1400 - 32);
  });

  testWidgets('播放中途出错：画面不换黑底，错误色 InfoBar 叠在顶部，重试靠右', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 720);
    addTearDown(tester.view.reset);
    var retried = 0;
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: AppPlatformStyle.fluent,
        child: f.FluentApp(
          home: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Colors.green)),
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                child: FluentPlaybackErrorBar(
                  message: '示例解码错误',
                  onRetry: () => retried++,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final bar = find.byType(FluentInfoBar);
    expect(tester.widget<FluentInfoBar>(bar).severity, f.InfoBarSeverity.error);
    final rect = tester.getRect(bar);
    expect(rect.topLeft, const Offset(16, 16));
    expect(rect.width, 1400 - 32);
    expect(find.text('播放出错'), findsOneWidget);
    expect(find.text('示例解码错误'), findsOneWidget);
    final retry = find.text('重试');
    expect(tester.getRect(retry).right, greaterThan(rect.right - 80));
    expect(find.byType(FluentPlayerError), findsNothing);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retried, 1);
  });
}
