import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/sources/source_message_box.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

Future<void> _pump(WidgetTester tester, AppPlatformStyle style, Widget box) =>
    tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [f.FluentLocalizations.delegate],
        home: AppPlatformStyleScope(
          style: style,
          child: f.FluentTheme(
            data: f.FluentThemeData(),
            child: Scaffold(body: box),
          ),
        ),
      ),
    );

void main() {
  testWidgets('Windows 上源的提示是不可关闭的 InfoBar，错误为 Error、其余为 Warning', (
    tester,
  ) async {
    await _pump(
      tester,
      AppPlatformStyle.fluent,
      const SourceMessageBox(messages: ['甲', '乙'], error: false),
    );
    var bar = tester.widget<FluentInfoBar>(find.byType(FluentInfoBar));
    expect(bar.severity, f.InfoBarSeverity.warning);
    expect(bar.onClose, isNull);
    expect(find.text('甲\n乙'), findsOneWidget);

    await _pump(
      tester,
      AppPlatformStyle.fluent,
      const SourceMessageBox(messages: ['校验失败'], error: true),
    );
    bar = tester.widget<FluentInfoBar>(find.byType(FluentInfoBar));
    expect(bar.severity, f.InfoBarSeverity.error);
  });

  testWidgets('其他平台仍用彩色容器', (tester) async {
    await _pump(
      tester,
      AppPlatformStyle.material,
      const SourceMessageBox(messages: ['甲'], error: true),
    );
    expect(find.byType(FluentInfoBar), findsNothing);
    expect(find.text('甲'), findsOneWidget);
  });
}
