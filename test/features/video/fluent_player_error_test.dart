import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/fluent_player_error.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/source.dart';

void main() {
  testWidgets('播放器出错照画板 19：黑底，InfoBar 在顶部、四周留 16、最大宽 900', (tester) async {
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
    final infoBar = tester.getRect(find.byType(f.InfoBar));
    expect(infoBar.topLeft, const Offset(16, 16));
    expect(infoBar.width, 900);
  });
}
