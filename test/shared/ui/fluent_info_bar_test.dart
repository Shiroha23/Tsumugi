import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

Future<void> _pump(WidgetTester tester, double width, FluentInfoBar bar) =>
    tester.pumpWidget(
      f.FluentApp(
        theme: buildFluentTheme(Brightness.light, null, false),
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: bar),
        ),
      ),
    );

void main() {
  final action = f.Button(onPressed: () {}, child: const Text('重试'));

  testWidgets('放得下时排成一行：最小高 48，说明距标题 12，按钮靠右', (tester) async {
    await _pump(
      tester,
      700,
      FluentInfoBar(
        severity: f.InfoBarSeverity.error,
        title: '加载失败',
        message: '无法连接',
        actions: [action],
      ),
    );
    final bar = tester.getRect(find.byType(FluentInfoBar));
    final title = tester.getRect(find.text('加载失败'));
    final message = tester.getRect(find.text('无法连接'));
    final button = tester.getRect(find.byType(f.Button));
    expect(bar.width, 700);
    // 描边 1、图标左 16、图标 16、图标后 14。
    expect(title.left, 47);
    expect(message.left - title.right, 12);
    expect(message.top, title.top);
    expect(bar.right - button.right, 17);
    expect(button.top, 9);
    expect(bar.height, lessThanOrEqualTo(50));
  });

  testWidgets('放不下时上下排列：说明距标题 4，按钮距说明 12，下边 18', (tester) async {
    await _pump(
      tester,
      300,
      FluentInfoBar(
        severity: f.InfoBarSeverity.warning,
        title: '需要验证',
        message: '这个源需要你在网页中完成验证，完成后会自动继续加载内容。',
        actions: [action],
      ),
    );
    final bar = tester.getRect(find.byType(FluentInfoBar));
    final title = tester.getRect(find.text('需要验证'));
    final message = tester.getRect(find.textContaining('这个源'));
    final button = tester.getRect(find.byType(f.Button));
    expect(title.top, 15);
    expect(message.top - title.bottom, 4);
    expect(message.left, title.left);
    expect(button.top - message.bottom, 12);
    expect(button.left, title.left);
    expect(bar.bottom - button.bottom, 19);
  });

  testWidgets('关闭按钮 38，点击回调', (tester) async {
    var closed = 0;
    await _pump(
      tester,
      500,
      FluentInfoBar(
        severity: f.InfoBarSeverity.info,
        title: '有更新',
        message: '2 个源可更新。',
        onClose: () => closed++,
      ),
    );
    final close = find.byType(f.IconButton);
    expect(tester.getSize(close), const Size(38, 38));
    await tester.tap(close);
    expect(closed, 1);
    await tester.pumpAndSettle();
  });
}
