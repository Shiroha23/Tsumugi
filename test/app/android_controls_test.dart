// 安卓控件（docs/design/android.md §4、§7）的尺寸、颜色角色、语义与逐帧动画。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

/// 非空时把控件页与动画帧写成 PNG，供人工对照画板 A5。
const _shotDir = String.fromEnvironment('SHOT_DIR');

ThemeData _theme(Brightness brightness) => buildTheme(
  brightness,
  style: AppPlatformStyle.material,
).copyWith(platform: TargetPlatform.android);

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
  double textScale = 1,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: _theme(brightness),
  home: MediaQuery(
    data: MediaQueryData(
      disableAnimations: reduceMotion,
      textScaler: TextScaler.linear(textScale),
    ),
    child: Scaffold(body: Center(child: child)),
  ),
);

ColorScheme _scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme;

/// 标签所在按钮的底色容器。
Material _surface(WidgetTester tester, String label) => tester.widget(
  find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
);

Rect _surfaceRect(WidgetTester tester, String label) => tester.getRect(
  find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
);

/// 某个角的实际圆角：沿顶边找到轮廓开始的位置。
double _radius(ShapeBorder shape, Size size, {required bool left}) {
  final path = shape.getOuterPath(
    Offset.zero & size,
    textDirection: TextDirection.ltr,
  );
  for (var x = 0.0; x <= size.width / 2; x += 0.05) {
    if (path.contains(Offset(left ? x : size.width - x, 0.001))) return x;
  }
  return size.width / 2;
}

double _spring(SpringDescription spring, double from, double to, int ms) =>
    SpringSimulation(spring, from, to, 0).x(ms / 1000);

Future<void> _shot(WidgetTester tester, Finder finder, String name) async {
  if (_shotDir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(finder);
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_shotDir/$name.png');
    await file.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  void noop() {}

  Widget controlSheet() {
    Widget line(String title, List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 14,
      children: [
        Builder(
          builder: (context) =>
              Text(title, style: AppTypography.of(context).groupTitle),
        ),
        Wrap(
          spacing: 32,
          runSpacing: 24,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: children,
        ),
      ],
    );
    return Builder(
      builder: (context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 32,
            children: [
              line('按钮', [
                AppButton(onPressed: noop, child: const Text('继续阅读')),
                AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: noop,
                  child: const Text('继续'),
                ),
                AppButton(
                  variant: AppButtonVariant.outlined,
                  onPressed: noop,
                  child: const Text('测试连接'),
                ),
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: noop,
                  child: const Text('取消'),
                ),
                AppButton(
                  variant: AppButtonVariant.dangerText,
                  onPressed: noop,
                  child: const Text('删除配置'),
                ),
                const AppButton(onPressed: null, child: Text('安装')),
                AppButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: noop,
                  child: const Text('重试'),
                ),
              ]),
              line('大按钮与图标按钮', [
                SizedBox(
                  width: 200,
                  child: AppButton(
                    size: AppButtonSize.medium,
                    supporting: const Text('第 12 话 · 38%'),
                    onPressed: noop,
                    child: const Text('继续阅读 '),
                  ),
                ),
                for (final (label, variant) in const [
                  ('方形', AppIconButtonVariant.tonalSquare),
                  ('标准', AppIconButtonVariant.standard),
                  ('小号', AppIconButtonVariant.small),
                  ('色调', AppIconButtonVariant.tonal),
                  ('色调大', AppIconButtonVariant.tonalLarge),
                ])
                  AppIconButton(
                    label: label,
                    variant: variant,
                    icon: const Icon(Icons.download),
                    onPressed: noop,
                  ),
                AppExtendedFab(label: '导入源', icon: Icons.add, onPressed: noop),
              ]),
              line('筛选芯片', [
                AppChoiceChip(
                  label: const Text('漫画'),
                  selected: false,
                  onSelected: (_) {},
                ),
                AppChoiceChip(
                  label: const Text('全部'),
                  selected: true,
                  onSelected: (_) {},
                ),
                AppChoiceChip(
                  label: const Text('连载中'),
                  selected: true,
                  showCheckmark: false,
                  onSelected: (_) {},
                ),
                AppChoiceChip(
                  label: const Text('全部语言'),
                  selected: false,
                  dropdown: true,
                  onSelected: (_) {},
                ),
                const AppChoiceChip(
                  label: Text('已下载'),
                  selected: false,
                  onSelected: null,
                ),
              ]),
              line('开关、单选、复选', [
                AppSwitch(value: true, onChanged: (_) {}),
                AppSwitch(value: false, onChanged: (_) {}),
                const AppSwitch(value: true, onChanged: null),
                const AppSwitch(value: false, onChanged: null),
                RadioGroup<int>(
                  groupValue: 0,
                  onChanged: (_) {},
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Radio(value: 0), Radio(value: 1)],
                  ),
                ),
                Checkbox(value: true, onChanged: (_) {}),
                Checkbox(value: false, onChanged: (_) {}),
              ]),
              line('连接式按钮组', [
                AppSegmented<int>(
                  segments: const [
                    AppSegment(value: 0, label: Text('线路 1')),
                    AppSegment(value: 1, label: Text('线路 2')),
                    AppSegment(value: 2, label: Text('线路 3')),
                  ],
                  selected: 0,
                  onChanged: (_) {},
                ),
                SizedBox(
                  width: 358,
                  child: AppSegmented<int>(
                    height: 48,
                    expand: true,
                    segments: const [
                      AppSegment(value: 0, label: Text('浅色')),
                      AppSegment(value: 1, label: Text('深色')),
                      AppSegment(value: 2, label: Text('跟随系统')),
                    ],
                    selected: 1,
                    onChanged: (_) {},
                  ),
                ),
              ]),
              line('滑块', [
                SizedBox(
                  width: 280,
                  child: AppSlider(value: .47, onChanged: (_) {}),
                ),
                SizedBox(
                  width: 280,
                  child: AppSlider(
                    value: 3,
                    max: 10,
                    divisions: 10,
                    onChanged: (_) {},
                  ),
                ),
                const SizedBox(
                  width: 280,
                  child: AppSlider(value: .3, onChanged: null),
                ),
              ]),
              line('输入框', [
                SizedBox(
                  width: 260,
                  child: AppTextField(
                    labelText: '用户名',
                    controller: TextEditingController(text: 'reader'),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: AppTextField(
                    labelText: 'WebDAV 地址',
                    errorText: '地址必须以 https:// 开头',
                    controller: TextEditingController(
                      text: 'http://dav.example.com/',
                    ),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: AppDropdown<int>(
                    value: 0,
                    decoration: const InputDecoration(labelText: '格式'),
                    items: const [AppDropdownItem(value: 0, label: 'EPUB')],
                    onChanged: (_) {},
                  ),
                ),
              ]),
              SizedBox(
                width: 372,
                child: AppSearchEntry(hint: '搜索收藏和所有源', onTap: noop),
              ),
            ],
          ),
        ),
      ),
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets('控件页（${brightness.name}）尺寸照画板', (tester) async {
      tester.view.physicalSize = const Size(1120, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(width: 1120, child: controlSheet()),
            ),
          ),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();
      await _shot(tester, find.byKey(key), 'controls_${brightness.name}');

      final scheme = _scheme(tester);
      expect(_surfaceRect(tester, '继续阅读').height, 40);
      expect(_surface(tester, '继续阅读').color, scheme.primary);
      expect(_surface(tester, '继续').color, scheme.secondaryContainer);
      expect(_surfaceRect(tester, '继续阅读 ').size, const Size(200, 56));
      final danger = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text('删除配置'), matching: find.byType(RichText)),
      );
      expect(danger.text.style!.color, scheme.error);

      expect(_surfaceRect(tester, '漫画').height, 32);
      expect(
        _surfaceRect(tester, '漫画').width,
        tester.getSize(find.text('漫画')).width + 28,
      );
      // 对勾 18、间距 6，左侧内边距由 14 变为 8。
      expect(
        _surfaceRect(tester, '全部').width,
        tester.getSize(find.text('全部')).width + 46,
      );
      expect(_surface(tester, '全部').color, scheme.secondaryContainer);
      expect(
        _surfaceRect(tester, '连载中').width,
        tester.getSize(find.text('连载中')).width + 28,
      );

      expect(_surfaceRect(tester, '线路 1').height, 40);
      expect(_surface(tester, '线路 1').color, scheme.primary);
      expect(_surface(tester, '线路 2').color, scheme.surfaceContainerHigh);
      expect(
        _surfaceRect(tester, '线路 2').left - _surfaceRect(tester, '线路 1').right,
        2,
      );
      final themes = [
        for (final label in ['浅色', '深色', '跟随系统']) _surfaceRect(tester, label),
      ];
      expect(themes.map((r) => r.height), everyElement(48));
      expect(themes.map((r) => r.width.round()).toSet(), hasLength(1));

      final fab = tester.getSize(find.byType(FloatingActionButton));
      expect(fab.height, 56);
      expect(
        fab.width,
        closeTo(tester.getSize(find.text('导入源')).width + 72, 0.01),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('search-entry'))),
        const Size(340, 56),
      );
      expect(tester.getSize(find.byType(TextField).first).height, 56);
    });
  }

  testWidgets('触控目标至少 48，点在芯片外观之外也有效', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        AppChoiceChip(
          label: const Text('漫画'),
          selected: false,
          onSelected: (_) => taps++,
        ),
      ),
    );
    final size = tester.getSize(find.byType(AppChoiceChip));
    expect(size.height, 48);
    await tester.tapAt(
      tester.getTopLeft(find.byType(AppChoiceChip)) + const Offset(20, 2),
    );
    expect(taps, 1);
  });

  testWidgets('按钮组读作单选组，选中项用 checked', (tester) async {
    final handle = tester.ensureSemantics();
    int? picked;
    await tester.pumpWidget(
      _host(
        AppSegmented<int>(
          segments: const [
            AppSegment(value: 0, label: Text('甲')),
            AppSegment(value: 1, label: Text('乙')),
          ],
          selected: 0,
          onChanged: (value) => picked = value,
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('甲')),
      isSemantics(
        label: '甲',
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.text('甲'));
    expect(picked, isNull);
    await tester.tap(find.text('乙'));
    expect(picked, 1);
    handle.dispose();
  });

  testWidgets('文字放大到 200% 时按钮组与芯片不溢出', (tester) async {
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 328,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSegmented<int>(
                height: 48,
                expand: true,
                segments: const [
                  AppSegment(value: 0, label: Text('从右向左翻页')),
                  AppSegment(value: 1, label: Text('从左向右翻页')),
                  AppSegment(value: 2, label: Text('纵向滚动')),
                ],
                selected: 2,
                onChanged: (_) {},
              ),
              AppChoiceChip(
                label: const Text('一个非常非常非常非常长的筛选项名称'),
                selected: true,
                onSelected: (_) {},
              ),
              AppButton(
                size: AppButtonSize.medium,
                supporting: const Text('第 12 话 · 38%'),
                onPressed: noop,
                child: const Text('继续阅读'),
              ),
            ],
          ),
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_surfaceRect(tester, '纵向滚动').height, greaterThanOrEqualTo(48));
  });

  testWidgets('键盘焦点显示 secondary 焦点环，触摸时不显示', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(
      _host(AppButton(onPressed: noop, child: const Text('保存'))),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    BorderSide side() => (_surface(tester, '保存').shape! as OutlinedBorder).side;
    expect(side(), BorderSide(color: _scheme(tester).secondary, width: 2));
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await tester.pumpAndSettle();
    expect(side().width, isNot(2));
  });

  testWidgets('滑块触控区高 48，键盘聚焦时有焦点环', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(
      _host(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [AppSlider(value: .5, onChanged: (_) {})],
        ),
      ),
    );
    expect(tester.getSize(find.byType(AppSlider)).height, 48);
    BorderSide side() {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(AppSlider),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return ((box.decoration as ShapeDecoration).shape as OutlinedBorder).side;
    }

    expect(side(), BorderSide.none);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(side(), BorderSide(color: _scheme(tester).secondary, width: 2));
  });

  testWidgets('按住时被禁用，恢复后按钮组不停在按下外形', (tester) async {
    var enabled = true;
    late StateSetter update;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return AppSegmented<int>(
              segments: const [
                AppSegment(value: 0, label: Text('线路 1')),
                AppSegment(value: 1, label: Text('线路 2')),
              ],
              selected: 0,
              onChanged: enabled ? (_) {} : null,
            );
          },
        ),
      ),
    );
    double radius() => _radius(
      _surface(tester, '线路 2').shape!,
      _surfaceRect(tester, '线路 2').size,
      left: true,
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('线路 2')),
    );
    await tester.pump(kPressTimeout);
    await tester.pumpAndSettle();
    expect(radius(), closeTo(4, 0.6));
    update(() => enabled = false);
    await tester.pumpAndSettle();
    await gesture.up();
    update(() => enabled = true);
    await tester.pumpAndSettle();
    expect(radius(), closeTo(8, 0.6));
  });

  testWidgets('按钮换类型后不沿用旧按钮的焦点环', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    var variant = AppButtonVariant.primary;
    late StateSetter update;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return AppButton(
              variant: variant,
              onPressed: noop,
              child: const Text('保存'),
            );
          },
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    BorderSide side() => (_surface(tester, '保存').shape! as OutlinedBorder).side;
    expect(side().width, 2);
    update(() => variant = AppButtonVariant.outlined);
    await tester.pumpAndSettle();
    expect(side().width, 1);
  });

  testWidgets('按钮按下：圆角按 Default Effects 弹簧变为 8', (tester) async {
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 120,
          child: AppButton(onPressed: noop, child: const Text('保存')),
        ),
      ),
    );
    double radius() => _radius(
      _surface(tester, '保存').shape!,
      _surfaceRect(tester, '保存').size,
      left: true,
    );
    expect(radius(), closeTo(20, 0.6));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('保存')),
    );
    // InkWell 在按住 100 ms 后确认按下。
    await tester.pump(kPressTimeout);
    await tester.pump();
    final values = <double>[];
    for (var ms = 0; ms <= 200; ms += 50) {
      if (ms > 0) await tester.pump(const Duration(milliseconds: 50));
      values.add(radius());
    }
    for (var i = 1; i < values.length; i++) {
      expect(values[i], lessThanOrEqualTo(values[i - 1] + 0.1));
    }
    await tester.pumpAndSettle();
    expect(radius(), closeTo(8, 0.6));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(radius(), closeTo(20, 0.6));
  });

  testWidgets('按钮组：选中项圆角按 Fast Spatial 弹簧逐帧变化', (tester) async {
    var selected = 0;
    late StateSetter update;
    final key = GlobalKey();
    await tester.pumpWidget(
      _host(
        RepaintBoundary(
          key: key,
          child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return AppSegmented<int>(
                segments: const [
                  AppSegment(value: 0, label: Text('线路 1')),
                  AppSegment(value: 1, label: Text('线路 2')),
                  AppSegment(value: 2, label: Text('线路 3')),
                ],
                selected: selected,
                onChanged: (_) {},
              );
            },
          ),
        ),
      ),
    );
    double radius() => _radius(
      _surface(tester, '线路 2').shape!,
      _surfaceRect(tester, '线路 2').size,
      left: true,
    );
    expect(radius(), closeTo(8, 0.6));
    update(() => selected = 1);
    await tester.pump();
    for (final ms in [0, 50, 100, 200, 300]) {
      final step = switch (ms) {
        0 => 0,
        50 => 50,
        100 => 50,
        _ => 100,
      };
      if (step > 0) await tester.pump(Duration(milliseconds: step));
      // 过冲超过全圆角时按半高截断。
      final expected = _spring(
        Springs.expressiveFastSpatial,
        8,
        20,
        ms,
      ).clamp(0.0, 20.0);
      expect(radius(), closeTo(expected, 0.8), reason: '$ms ms');
      await _shot(
        tester,
        find.byKey(key),
        'segmented_${'$ms'.padLeft(3, '0')}',
      );
    }
    await tester.pumpAndSettle();
    expect(radius(), closeTo(20, 0.6));
    expect(_surface(tester, '线路 2').color, _scheme(tester).primary);
  });

  group('开关', () {
    testWidgets('拇指的位置与直径按 Fast Spatial 弹簧逐帧变化', (tester) async {
      var value = false;
      late StateSetter update;
      final key = GlobalKey();
      await tester.pumpWidget(
        _host(
          RepaintBoundary(
            key: key,
            child: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return AppSwitch(value: value, onChanged: (_) {});
              },
            ),
          ),
        ),
      );
      final box = find.descendant(
        of: find.byType(AppSwitch),
        matching: find.byType(CustomPaint),
      );
      expect(tester.getSize(find.byType(AppSwitch)), const Size(52, 48));
      void expectThumb(double position, double diameter, String reason) {
        expect(
          tester.renderObject(box.last),
          paints
            ..rrect()
            ..rrect()
            ..something((method, arguments) {
              if (method != #drawCircle) return false;
              final center = arguments[0] as Offset;
              final radius = arguments[1] as double;
              expect(
                center.dx,
                closeTo(16 + 20 * position, 0.2),
                reason: reason,
              );
              expect(radius * 2, closeTo(diameter, 0.2), reason: reason);
              return true;
            }),
        );
      }

      expectThumb(0, 16, '静止');
      update(() => value = true);
      await tester.pump();
      var last = 0;
      for (final ms in [0, 50, 100, 200, 300]) {
        if (ms > last) await tester.pump(Duration(milliseconds: ms - last));
        last = ms;
        expectThumb(
          _spring(Springs.expressiveFastSpatial, 0, 1, ms).clamp(-0.1, 1.1),
          _spring(Springs.expressiveFastSpatial, 16, 24, ms),
          '$ms ms',
        );
        await _shot(tester, find.byKey(key), 'switch_${'$ms'.padLeft(3, '0')}');
      }
      await tester.pumpAndSettle();
      expectThumb(1, 24, '结束');
    });

    testWidgets('拖过一半才切换，上层不接受时弹回', (tester) async {
      final changes = <bool>[];
      await tester.pumpWidget(
        _host(AppSwitch(value: false, onChanged: changes.add)),
      );
      final start = tester.getCenter(find.byType(AppSwitch));
      await tester.dragFrom(start, const Offset(26, 0));
      await tester.pumpAndSettle();
      expect(changes, isEmpty);
      await tester.dragFrom(start, const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(changes, [true]);
    });

    testWidgets('按住时被禁用不报错，拇指恢复 16', (tester) async {
      var enabled = true;
      late StateSetter update;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return AppSwitch(
                value: false,
                onChanged: enabled ? (_) {} : null,
              );
            },
          ),
        ),
      );
      final thumb = find
          .descendant(
            of: find.byType(AppSwitch),
            matching: find.byType(CustomPaint),
          )
          .last;
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(AppSwitch)),
      );
      await tester.pump(kPressTimeout);
      await tester.pumpAndSettle();
      expect(
        tester.renderObject(thumb),
        paints
          ..circle(radius: 20)
          ..circle(x: 16, radius: 14),
      );
      update(() => enabled = false);
      await tester.pumpAndSettle();
      await gesture.up();
      expect(tester.renderObject(thumb), paints..circle(x: 16, radius: 8));
    });

    testWidgets('拖动中被禁用时拇指归位', (tester) async {
      var enabled = true;
      late StateSetter update;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return AppSwitch(
                value: false,
                onChanged: enabled ? (_) {} : null,
              );
            },
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(AppSwitch)),
      );
      await gesture.moveBy(const Offset(25, 0));
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
      update(() => enabled = false);
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.renderObject(
          find
              .descendant(
                of: find.byType(AppSwitch),
                matching: find.byType(CustomPaint),
              )
              .last,
        ),
        paints
          ..rrect()
          ..rrect()
          ..circle(x: 16, radius: 8),
      );
    });

    testWidgets('关闭动画时直接切换', (tester) async {
      var value = false;
      late StateSetter update;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return AppSwitch(value: value, onChanged: (_) {});
            },
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      update(() => value = true);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('开关行整行可点，读作开关', (tester) async {
      final handle = tester.ensureSemantics();
      bool? changed;
      await tester.pumpWidget(
        _host(
          AppSwitchTile(
            title: const Text('自动同步'),
            value: true,
            onChanged: (value) => changed = value,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text('自动同步')),
        isSemantics(
          label: '自动同步',
          hasToggledState: true,
          isToggled: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.text('自动同步'));
      expect(changed, isFalse);
      handle.dispose();
    });
  });
}
