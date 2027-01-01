import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoSwitch;
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_motion.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

Widget _host(
  Widget child, {
  Key? key,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool reduceMotion = false,
}) => MaterialApp(
  key: key,
  locale: localeZhHans,
  supportedLocales: appLocales,
  localizationsDelegates: appLocalizations,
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
  testWidgets('行高 52，带副标题 68，分隔线从文字开始，最后一行没有分隔线', (tester) async {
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
            const AppListTile(title: Text('源'), subtitle: Text('说明')),
          ],
        ),
      ),
    );
    final rows = find.byType(CupertinoGroupRow);
    expect(
      [for (var i = 0; i < 3; i++) tester.getSize(rows.at(i)).height],
      [52, 52, 68],
    );
    final card = tester.getRect(find.byType(ClipRSuperellipse));
    // 标题 17 / 22 Semibold、上 12 下 6；脚注 13 / 16、上 8（iOS 27「设置」）。
    final title = tester.getRect(find.text('标题'));
    expect((title.top, title.height), (12, 22));
    expect(card.top - title.bottom, 10);
    final style = tester.widget<Text>(find.text('标题')).style!;
    expect((style.fontSize, style.fontWeight), (17, FontWeight.w600));
    final footer = tester.getRect(find.text('脚注'));
    expect((footer.top - card.bottom, footer.height), (8, 16));
    // 前置图：左 20 + 30 + 12。
    expect(tester.getTopLeft(find.text('历史')).dx - card.left, 20 + 30 + 12);
    expect(tester.getTopLeft(find.text('下载')).dx - card.left, 20);
    // 值距右边 20，中间隔着 14 的箭头与 8 的间距。
    expect(card.right - tester.getTopRight(find.text('自动')).dx, 20 + 14 + 8);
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
    expect(lines, [20 + 30 + 12, 20]);
    expect(card.top - tester.getBottomLeft(find.text('标题')).dy, 10);
    expect(tester.getTopLeft(find.text('脚注')).dy - card.bottom, 8);
    expect(tester.getTopLeft(find.text('脚注')).dx - card.left, 20);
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
      await tester.pump(CupertinoMotion.highlight ~/ 2);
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
      expect(tester.getSize(find.byType(CupertinoGroupRow)).height, 52);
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

  testWidgets('左滑先询问：取消滑回，确认后执行；读屏有同名操作', (tester) async {
    var answer = false;
    var asked = 0;
    var deleted = 0;
    await tester.pumpWidget(
      _host(
        CupertinoGroup(
          children: [
            CupertinoSwipeAction(
              key: const ValueKey('row'),
              confirm: () async {
                asked++;
                return answer;
              },
              onAction: () => deleted++,
              child: CupertinoGroupRow(title: const Text('行'), onTap: () {}),
            ),
          ],
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    await tester.pump();
    final home = tester.getTopLeft(find.text('行'));
    // 向右滑没有反应。
    await tester.drag(find.text('行'), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(asked, 0);
    await tester.drag(find.text('行'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect((asked, deleted), (1, 0));
    expect(tester.getTopLeft(find.text('行')), home);
    // 没划过阈值时不询问。
    await tester.drag(find.text('行'), const Offset(-60, 0));
    await tester.pumpAndSettle();
    expect(asked, 1);
    answer = true;
    tester.semantics.customAction(
      find.semantics.byLabel('行'),
      const CustomSemanticsAction(label: '删除'),
    );
    await tester.pumpAndSettle();
    expect((asked, deleted), (2, 1));
    await tester.drag(find.text('行'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect((asked, deleted), (3, 2));
    expect(find.text('行'), findsNothing);
    semantics.dispose();
  });

  testWidgets('左滑露出按钮时点别的行只收起按钮，再点才打开；滚动不受影响', (tester) async {
    final opened = <int>[];
    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 300,
          child: ListView(
            children: [
              for (var i = 0; i < 12; i++)
                CupertinoSwipeAction(
                  key: ValueKey(i),
                  onAction: () {},
                  child: CupertinoGroupRow(
                    title: Text('行 $i'),
                    onTap: () => opened.add(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final home = tester.getTopLeft(find.text('行 0'));
    Future<void> open() async {
      await tester.drag(find.text('行 0'), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('行 0')).dx, lessThan(home.dx));
    }

    await open();
    await tester.tap(find.text('行 1'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(tester.getTopLeft(find.text('行 0')), home);
    await tester.tap(find.text('行 1'));
    await tester.pumpAndSettle();
    expect(opened, [1]);

    await open();
    final before = tester.getTopLeft(find.text('行 2')).dy;
    await tester.drag(find.text('行 2'), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('行 2')).dy, lessThan(before));
    expect(opened, [1]);
  });

  testWidgets('左滑停在露出按钮的位置：点按钮执行，点别处滑回；矮行只有图标', (tester) async {
    for (final tall in [true, false]) {
      final deleted = <String>[];
      await tester.pumpWidget(
        _host(
          key: ValueKey(tall),
          CupertinoGroup(
            children: [
              for (final name in ['甲', '乙'])
                CupertinoSwipeAction(
                  key: ValueKey(name),
                  onAction: () => deleted.add(name),
                  child: CupertinoGroupRow(
                    title: Text(name),
                    subtitle: tall ? const Text('说明') : null,
                    onTap: () {},
                  ),
                ),
            ],
          ),
        ),
      );
      final action = find.byKey(const ValueKey('swipe-action'));
      final card = tester.getRect(find.byType(CupertinoGroup));
      final home = tester.getTopLeft(find.text('甲'));
      await tester.drag(find.text('甲'), const Offset(-100, 0));
      await tester.pumpAndSettle();
      // 按钮宽 60，距右 16，与行相距 10。
      expect(tester.getTopLeft(find.text('甲')).dx, home.dx - 86);
      final rect = tester.getRect(action);
      expect(rect.width, 60);
      expect(card.right - rect.right, 16);
      expect(rect.height, tall ? 38 + 5 + 15 : 44);
      expect(find.text('删除'), tall ? findsOneWidget : findsNothing);

      // 滑开另一行时这一行滑回。
      await tester.drag(find.text('乙'), const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('甲')), home);
      expect(action, findsOneWidget);
      await tester.tapAt(const Offset(195, 500));
      await tester.pumpAndSettle();
      expect(action, findsNothing);
      expect(deleted, isEmpty);

      await tester.drag(find.text('乙'), const Offset(-100, 0));
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(deleted, ['乙']);
    }
  });

  testWidgets('长列表只构建可见的行；长按拖动排序，读屏可上移、下移', (tester) async {
    final moves = <(int, int)>[];
    final built = <int>{};
    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 480,
          child: CustomScrollView(
            slivers: [
              CupertinoSliverGroup(
                title: '标题',
                itemCount: 200,
                onReorder: (from, to) => moves.add((from, to)),
                itemBuilder: (_, i) {
                  built.add(i);
                  return CupertinoGroupRow(
                    key: ValueKey(i),
                    title: Text('第 $i 行'),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(built.length, lessThan(40));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('第 0 行')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 11));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, [(0, 2)]);
    tester.semantics.customAction(
      find.semantics.byLabel('第 1 行'),
      const CustomSemanticsAction(label: '上移'),
    );
    expect(moves.last, (1, 0));
    semantics.dispose();
  });

  testWidgets('行尾按钮与整行是两个读屏元素', (tester) async {
    await tester.pumpWidget(
      _host(
        CupertinoGroup(
          children: [
            CupertinoGroupRow(
              title: const Text('作品'),
              trailing: CupertinoActionButton(
                style: CupertinoActionStyle.tinted,
                label: '继续',
                onPressed: () {},
              ),
              onTap: () {},
            ),
          ],
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    await tester.pump();
    for (final label in ['作品', '继续']) {
      expect(
        tester.getSemantics(find.text(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    // 胶囊高 30，触控区 44。
    expect(
      tester.getSize(find.byType(CupertinoActionButton)).height,
      greaterThanOrEqualTo(44),
    );
    semantics.dispose();
  });

  testWidgets('点输入行的任何位置都能开始输入', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        CupertinoGroup(
          children: [CupertinoFieldRow(label: '地址', controller: controller)],
        ),
      ),
    );
    await tester.tap(find.text('地址'));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(EditableText), 'example.com');
    expect(controller.text, 'example.com');
  });

  testWidgets('滑走后下面的行用弹簧补位，补完才执行操作', (tester) async {
    var deleted = 0;
    await tester.pumpWidget(
      _host(
        CupertinoGroup(
          children: [
            CupertinoSwipeAction(
              key: const ValueKey('row'),
              onAction: () => deleted++,
              child: CupertinoGroupRow(title: const Text('第一行'), onTap: () {}),
            ),
            const CupertinoGroupRow(title: Text('第二行')),
          ],
        ),
      ),
    );
    double top() => tester.getTopLeft(find.text('第二行')).dy;
    final start = top();
    final height = tester.getSize(find.byType(CupertinoSwipeAction)).height;
    await tester.drag(find.text('第一行'), const Offset(-600, 0));
    for (var i = 0; i < 40 && find.text('第一行').evaluate().isNotEmpty; i++) {
      expect(top(), start);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(top(), start);
    await tester.pump(const Duration(milliseconds: 100));
    // 弹簧 0.3 s 在 100 ms 时还剩 38%。
    expect(start - top(), closeTo(height * .62, 1));
    expect(deleted, 0);
    await tester.pumpAndSettle();
    expect(start - top(), closeTo(height, .1));
    expect(deleted, 1);
  });

  testWidgets('减弱动态效果时滑走后直接补位，操作只执行一次', (tester) async {
    var deleted = 0;
    await tester.pumpWidget(
      _host(
        reduceMotion: true,
        StatefulBuilder(
          builder: (context, setState) => CupertinoGroup(
            children: [
              CupertinoSwipeAction(
                key: const ValueKey('row'),
                // 与真实页面一样，操作会让列表重建。
                onAction: () => setState(() => deleted++),
                child: const CupertinoGroupRow(title: Text('第一行')),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.text('第一行'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(deleted, 1);
    expect(tester.getSize(find.byType(CupertinoSwipeAction)).height, 0);
  });
}
