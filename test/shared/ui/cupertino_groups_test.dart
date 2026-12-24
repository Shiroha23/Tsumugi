import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoSwitch;
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool reduceMotion = false,
}) => MaterialApp(
  theme: buildTheme(
    brightness,
    style: AppPlatformStyle.cupertino,
  ).copyWith(platform: TargetPlatform.iOS),
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      textScaler: TextScaler.linear(textScale),
      disableAnimations: reduceMotion,
    ),
    child: Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(width: 358, child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets('行高 48，分隔线从文字开始，最后一行没有分隔线', (tester) async {
    await tester.pumpWidget(
      _host(
        CupertinoGroup(
          title: '标题',
          footer: '脚注',
          children: [
            const CupertinoGroupRow(
              leading: SizedBox.square(dimension: 30),
              title: Text('历史'),
              value: '自动',
              disclosure: true,
            ),
            const CupertinoGroupRow(title: Text('下载')),
            const AppListTile(
              title: Text('源'),
              subtitle: Text('说明'),
              minTileHeight: 64,
            ),
          ],
        ),
      ),
    );
    final rows = find.byType(CupertinoGroupRow);
    expect(
      [for (var i = 0; i < 3; i++) tester.getSize(rows.at(i)).height],
      [48, 48, 64],
    );
    final card = tester.getRect(find.byType(ClipRSuperellipse));
    // 前置图：左 16 + 30 + 12。
    expect(tester.getTopLeft(find.text('历史')).dx - card.left, 16 + 30 + 12);
    expect(tester.getTopLeft(find.text('下载')).dx - card.left, 16);
    // 值距右边 16，中间隔着 14 的箭头与 8 的间距。
    expect(card.right - tester.getTopRight(find.text('自动')).dx, 16 + 14 + 8);
    final lines = [
      for (final e
          in find
              .descendant(of: rows, matching: find.byType(DecoratedBox))
              .evaluate())
        if ((e.widget as DecoratedBox).decoration case BoxDecoration(
          border: Border(bottom: BorderSide(style: BorderStyle.solid)),
        ))
          tester.getTopLeft(find.byWidget(e.widget)).dx - card.left,
    ];
    expect(lines, [16 + 30 + 12, 16]);
    expect(card.top - tester.getBottomLeft(find.text('标题')).dy, 6);
    expect(tester.getTopLeft(find.text('脚注')).dy - card.bottom, 8);
    expect(tester.getTopLeft(find.text('脚注')).dx - card.left, 16);
  });

  testWidgets('按下立即变为 systemGray4，松开后淡出；减弱动态效果时直接恢复', (tester) async {
    for (final reduceMotion in [false, true]) {
      var taps = 0;
      await tester.pumpWidget(
        _host(
          CupertinoGroup(
            children: [
              CupertinoGroupRow(title: const Text('行'), onTap: () => taps++),
            ],
          ),
          reduceMotion: reduceMotion,
        ),
      );
      Color? color() {
        final box = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byType(AnimatedContainer),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        return (box.decoration as BoxDecoration).color;
      }

      final pressed = CupertinoColors.systemGrey4.color;
      expect(color()!.a, 0);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('行')),
      );
      await tester.pump(kPressTimeout);
      await tester.pump();
      expect(color(), isSameColorAs(pressed));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      if (reduceMotion) {
        expect(color()!.a, 0);
      } else {
        expect(color()!.a, closeTo(0.5, 0.01));
      }
      await tester.pumpAndSettle();
      expect(color()!.a, 0);
      expect(taps, 1);
    }
  });

  testWidgets('辅助功能字号下值换到标题下一行，不截断', (tester) async {
    for (final (scale, stacked) in [(1.0, false), (1.35, false), (3.1, true)]) {
      await tester.pumpWidget(
        _host(
          const CupertinoGroup(
            children: [
              CupertinoGroupRow(
                title: Text('外观'),
                value: '自动',
                disclosure: true,
              ),
            ],
          ),
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.text('自动')).dy >=
            tester.getBottomLeft(find.text('外观')).dy,
        stacked,
        reason: '$scale',
      );
    }
  });

  testWidgets('组内开关行只有开关可点，读屏合成一个开关，打开为系统绿', (tester) async {
    final semantics = tester.ensureSemantics();
    var value = false;
    for (final brightness in Brightness.values) {
      value = false;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (_, setState) => CupertinoGroup(
              children: [
                AppSwitchTile(
                  title: const Text('自动同步'),
                  value: value,
                  onChanged: (v) => setState(() => value = v),
                ),
              ],
            ),
          ),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(CupertinoGroupRow)).height, 48);
      await tester.tap(find.text('自动同步'));
      await tester.pumpAndSettle();
      expect(value, isFalse);
      await tester.tap(find.byType(CupertinoSwitch));
      await tester.pumpAndSettle();
      expect(value, isTrue);
      expect(
        tester
            .widget<CupertinoSwitch>(find.byType(CupertinoSwitch))
            .activeTrackColor,
        isSameColorAs(AppleColors.resolve(AppleColors.green, brightness)),
      );
      expect(
        tester.getSemantics(find.byType(CupertinoSwitch)),
        isSemantics(
          label: '自动同步',
          hasToggledState: true,
          isToggled: true,
          hasTapAction: true,
        ),
      );
    }
    semantics.dispose();
  });

  testWidgets('禁用的行只淡化文字，开关不叠加；按住时禁用会取消高亮', (tester) async {
    Widget build(bool enabled) => _host(
      CupertinoGroup(
        children: [
          CupertinoGroupRow(
            title: const Text('行'),
            enabled: enabled,
            onTap: () {},
          ),
          const AppSwitchTile(title: Text('开关'), value: true, onChanged: null),
        ],
      ),
    );
    await tester.pumpWidget(build(true));
    double opacity(Finder of) => tester
        .widgetList<Opacity>(
          find.ancestor(of: of, matching: find.byType(Opacity)),
        )
        .fold(1, (value, widget) => value * widget.opacity);
    expect(opacity(find.text('行')), 1);
    expect(opacity(find.text('开关')), 0.35);
    expect(opacity(find.byType(CupertinoSwitch)), 1);

    final gesture = await tester.startGesture(tester.getCenter(find.text('行')));
    await tester.pump(kPressTimeout);
    await tester.pumpWidget(build(false));
    await tester.pumpAndSettle();
    final row = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer).first,
    );
    expect((row.decoration! as BoxDecoration).color!.a, 0);
    await gesture.up();
  });

  testWidgets('键盘可以聚焦并激活行', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        CupertinoGroup(
          children: [
            CupertinoGroupRow(title: const Text('行'), onTap: () => taps++),
          ],
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(taps, 1);
  });
}
