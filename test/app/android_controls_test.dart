// 安卓控件（docs/design/android.md §4、§7）的尺寸、颜色角色、语义与逐帧动画。
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EFocusInteraction;
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import 'android_test_host.dart';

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

/// 开关拇指当前画出的矩形：轨道、描边、光晕之后画的最后一个形状。
Rect _thumb(WidgetTester tester) {
  Rect? last;
  expect(
    tester.renderObject(
      find
          .descendant(
            of: find.byType(Switch),
            matching: find.byType(CustomPaint),
          )
          .last,
    ),
    paints..everything((method, arguments) {
      switch (method) {
        case #drawRRect:
          last = (arguments[0] as RRect).outerRect;
        case #drawPath:
          last = (arguments[0] as Path).getBounds();
        case #drawCircle:
          last = Rect.fromCircle(
            center: arguments[0] as Offset,
            radius: arguments[1] as double,
          );
      }
      return true;
    }),
  );
  return last!;
}

void _keyboardMode() {
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );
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
        androidHost(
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
      await shot(tester, find.byKey(key), 'controls_${brightness.name}');

      final scheme = schemeOf(tester);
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
      expect(_surfaceRect(tester, '全部').height, 32);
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
      expect(themes.map((r) => r.height), everyElement(40));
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
      androidHost(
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

  testWidgets('撑满宽度的按钮组外观高 40，触控区高 48', (tester) async {
    int? picked;
    await tester.pumpWidget(
      androidHost(
        SizedBox(
          width: 328,
          child: AppSegmented<int>(
            expand: true,
            segments: const [
              AppSegment(value: 0, label: Text('甲')),
              AppSegment(value: 1, label: Text('乙')),
            ],
            selected: 0,
            onChanged: (value) => picked = value,
          ),
        ),
      ),
    );
    final group = tester.getRect(find.byType(AppSegmented<int>));
    final surface = _surfaceRect(tester, '乙');
    expect(group.height, 48);
    expect(surface.height, 40);
    expect(surface.top - group.top, 4);
    // 外观上下各 4 的留白也可点，并落在对应的那一项。
    await tester.tapAt(Offset(surface.center.dx, group.top + 1));
    await tester.pumpAndSettle();
    expect(picked, 1);
    picked = null;
    await tester.tapAt(Offset(surface.center.dx, group.bottom - 1));
    await tester.pumpAndSettle();
    expect(picked, 1);
    picked = null;
    await tester.tapAt(
      Offset(_surfaceRect(tester, '甲').center.dx, group.top + 1),
    );
    await tester.pumpAndSettle();
    expect(picked, isNull); // 已选中的项再点不回调
  });

  testWidgets('芯片读作可选的按钮，单选组的另读作单选', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      androidHost(
        Column(
          children: [
            AppChoiceChip(
              label: const Text('连载中'),
              selected: true,
              showCheckmark: false,
              onSelected: (_) {},
            ),
            AppFilterChip(
              label: const Text('隐藏'),
              selected: false,
              onSelected: (_) {},
            ),
          ],
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('连载中')),
      isSemantics(
        label: '连载中',
        isButton: true,
        isEnabled: true,
        hasEnabledState: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('隐藏')),
      isSemantics(
        label: '隐藏',
        isButton: true,
        hasSelectedState: true,
        isSelected: false,
        isInMutuallyExclusiveGroup: false,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('芯片键盘聚焦时显示焦点环，尺寸不变，触摸时不显示', (tester) async {
    _keyboardMode();
    await tester.pumpWidget(
      androidHost(
        AppFilterChip(
          label: const Text('隐藏'),
          selected: false,
          onSelected: (_) {},
        ),
      ),
    );
    BorderSide ring() {
      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(of: find.text('隐藏'), matching: find.byType(DecoratedBox))
            .first,
      );
      return ((box.decoration as ShapeDecoration).shape as OutlinedBorder).side;
    }

    final scheme = schemeOf(tester);
    final size = _surfaceRect(tester, '隐藏').size;
    expect(
      (_surface(tester, '隐藏').shape! as OutlinedBorder).side,
      BorderSide(color: scheme.outlineVariant),
    );
    expect(ring(), BorderSide.none);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(ring(), BorderSide(color: scheme.secondary, width: 2));
    expect(_surfaceRect(tester, '隐藏').size, size);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await tester.pumpAndSettle();
    expect(ring(), BorderSide.none);
  });

  testWidgets('芯片的对勾按 Default Effects 弹簧逐帧展开并淡入，取消时反向', (tester) async {
    var selected = false;
    late StateSetter update;
    final key = GlobalKey();
    await tester.pumpWidget(
      androidHost(
        RepaintBoundary(
          key: key,
          child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return AppFilterChip(
                label: const Text('漫画'),
                selected: selected,
                onSelected: (_) {},
              );
            },
          ),
        ),
      ),
    );
    final check = find.byIcon(Icons.check_rounded);
    double width() => _surfaceRect(tester, '漫画').width;
    final idle = width();
    expect(check, findsNothing);
    for (final to in [true, false]) {
      update(() => selected = to);
      await tester.pump();
      for (var ms = 0; ms <= 160; ms += 16) {
        if (ms > 0) await tester.pump(const Duration(milliseconds: 16));
        final t = springAt(
          Springs.expressiveDefaultEffects,
          to ? 0 : 1,
          to ? 1 : 0,
          ms,
        ).clamp(0.0, 1.0);
        expect(width(), closeTo(idle + 18 * t, 0.1), reason: '$to $ms ms');
        expect(_surfaceRect(tester, '漫画').height, 32, reason: '$to $ms ms');
        if (t > 0.01) {
          final opacity = tester.widget<Opacity>(
            find.ancestor(of: check, matching: find.byType(Opacity)).first,
          );
          expect(opacity.opacity, closeTo(t, 0.01), reason: '$to $ms ms');
        }
        await shot(
          tester,
          find.byKey(key),
          'chip_${to ? 'on' : 'off'}_${'$ms'.padLeft(3, '0')}',
        );
      }
      await tester.pumpAndSettle();
      expect(width(), closeTo(idle + (to ? 18 : 0), 0.01));
      expect(check, to ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('文字放大到 200% 时对勾仍为 18', (tester) async {
    await tester.pumpWidget(
      androidHost(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: AppFilterChip(
              label: const Text('漫画'),
              selected: true,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byIcon(Icons.check_rounded)),
      const Size.square(18),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('按钮组可以放在询问固有宽度的对话框里', (tester) async {
    await tester.pumpWidget(
      androidHost(
        AlertDialog(
          content: AppSegmented<int>(
            segments: const [
              AppSegment(value: 0, label: Text('TXT')),
              AppSegment(value: 1, label: Text('EPUB')),
            ],
            selected: 0,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // 没有被缩小。
    expect(_surfaceRect(tester, 'EPUB').height, 40);
  });

  testWidgets('按钮组读作单选组，选中项用 checked', (tester) async {
    final handle = tester.ensureSemantics();
    int? picked;
    await tester.pumpWidget(
      androidHost(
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
      androidHost(
        SizedBox(
          width: 328,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSegmented<int>(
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
    // 按钮组高度不变，文字缩小到完整放下。
    for (final label in ['从右向左翻页', '纵向滚动']) {
      final item = _surfaceRect(tester, label);
      final text = tester.getRect(find.text(label));
      expect(item.height, 40);
      expect(text.left, greaterThanOrEqualTo(item.left + 7.9));
      expect(text.right, lessThanOrEqualTo(item.right - 7.9));
      expect(text.height, lessThanOrEqualTo(40));
    }
  });

  testWidgets('键盘焦点显示 secondary 焦点环，触摸时不显示', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(
      androidHost(AppButton(onPressed: noop, child: const Text('保存'))),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    BorderSide side() => (_surface(tester, '保存').shape! as OutlinedBorder).side;
    expect(side(), BorderSide(color: schemeOf(tester).secondary, width: 2));
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await tester.pumpAndSettle();
    expect(side().width, isNot(2));
  });

  testWidgets('自行实现的可点区域：键盘聚焦时画焦点环，触摸时与其他平台不画', (tester) async {
    Widget host(AppPlatformStyle style) => MaterialApp(
      theme: buildTheme(Brightness.light, style: style).copyWith(
        platform: style == AppPlatformStyle.material
            ? TargetPlatform.android
            : TargetPlatform.iOS,
      ),
      home: Scaffold(
        body: Center(
          child: AppFocusRing(
            shape: const StadiumBorder(),
            child: InkWell(onTap: () {}, child: const Text('排行')),
          ),
        ),
      ),
    );
    Finder ring() => find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.position == DecorationPosition.foreground &&
          w.decoration is ShapeDecoration &&
          (w.decoration as ShapeDecoration).shape is StadiumBorder &&
          ((w.decoration as ShapeDecoration).shape as StadiumBorder).side ==
              BorderSide(color: schemeOf(tester).secondary, width: 2),
    );
    await tester.pumpWidget(host(AppPlatformStyle.material));
    expect(ring(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ring(), findsOneWidget);
    await tester.tap(find.text('排行'));
    await tester.pump();
    expect(ring(), findsNothing);

    await tester.pumpWidget(host(AppPlatformStyle.cupertino));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ring(), findsNothing);
  });

  testWidgets('滑块触控区高 48，键盘聚焦时有焦点环', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(
      androidHost(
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
    expect(side(), BorderSide(color: schemeOf(tester).secondary, width: 2));
  });

  testWidgets('按钮组的项键盘聚焦时在边缘内画焦点环，空格选中', (tester) async {
    _keyboardMode();
    // 包的焦点状态是全局单例，监听会随上一个测试一起清掉。
    M3EFocusInteraction.resetForTest();
    int? picked;
    await tester.pumpWidget(
      androidHost(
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
    final scheme = schemeOf(tester);
    final ring = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).border ==
              Border.all(color: scheme.secondary, width: 2),
    );
    expect(ring, findsNothing);
    final before = _surfaceRect(tester, '乙');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(tester.getRect(ring), _surfaceRect(tester, '乙'));
    expect(_surfaceRect(tester, '乙'), before);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(picked, 1);
  });

  testWidgets('方向键能在按钮组内移动，也能移出按钮组', (tester) async {
    _keyboardMode();
    final below = FocusNode();
    addTearDown(below.dispose);
    await tester.pumpWidget(
      androidHost(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSegmented<int>(
              segments: const [
                AppSegment(value: 0, label: Text('甲')),
                AppSegment(value: 1, label: Text('乙')),
              ],
              selected: 0,
              onChanged: (_) {},
            ),
            TextButton(
              focusNode: below,
              onPressed: noop,
              child: const Text('下方'),
            ),
          ],
        ),
      ),
    );
    Rect focused() => primaryFocus!.rect;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(focused().center.dx, _surfaceRect(tester, '甲').center.dx);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused().center.dx, _surfaceRect(tester, '乙').center.dx);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(below.hasPrimaryFocus, isTrue);
  });

  testWidgets('移除动画时按钮组一两帧内切换完', (tester) async {
    var selected = 0;
    late StateSetter update;
    await tester.pumpWidget(
      androidHost(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return AppSegmented<int>(
              segments: const [
                AppSegment(value: 0, label: Text('线路 1')),
                AppSegment(value: 1, label: Text('线路 2')),
              ],
              selected: selected,
              onChanged: (_) {},
            );
          },
        ),
        reduceMotion: true,
      ),
    );
    update(() => selected = 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      _radius(
        _surface(tester, '线路 2').shape!,
        _surfaceRect(tester, '线路 2').size,
        left: true,
      ),
      closeTo(20, 0.6),
    );
    expect(_surface(tester, '线路 2').color, schemeOf(tester).primary);
  });

  testWidgets('按住时被禁用，恢复后按钮组不停在按下外形', (tester) async {
    var enabled = true;
    late StateSetter update;
    await tester.pumpWidget(
      androidHost(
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
    // 包在这时于构建中通知状态变化，调试模式会报断言；应用里没有会被禁用的按钮组。
    await tester.pump();
    tester.takeException();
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
      androidHost(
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
      androidHost(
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
      androidHost(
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
      final expected = springAt(
        Springs.expressiveFastSpatial,
        8,
        20,
        ms,
      ).clamp(0.0, 20.0);
      expect(radius(), closeTo(expected, 0.8), reason: '$ms ms');
      await shot(tester, find.byKey(key), 'segmented_${'$ms'.padLeft(3, '0')}');
    }
    await tester.pumpAndSettle();
    expect(radius(), closeTo(20, 0.6));
    expect(_surface(tester, '线路 2').color, schemeOf(tester).primary);
  });

  group('开关', () {
    testWidgets('拇指逐帧移动，不跳变也不离开轨道', (tester) async {
      var value = false;
      late StateSetter update;
      final key = GlobalKey();
      await tester.pumpWidget(
        androidHost(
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
      expect(tester.getSize(find.byType(AppSwitch)), const Size(52, 48));
      Rect circle(double x, double diameter) =>
          Rect.fromCircle(center: Offset(x, 24), radius: diameter / 2);
      expect(_thumb(tester), rectMoreOrLessEquals(circle(16, 16)));
      for (final to in [true, false]) {
        update(() => value = to);
        await tester.pump();
        var last = _thumb(tester);
        for (var ms = 0; ms <= 320; ms += 16) {
          if (ms > 0) await tester.pump(const Duration(milliseconds: 16));
          final thumb = _thumb(tester);
          // 位移过冲约 2，仍在 52×32 的轨道内。
          expect(thumb.left, greaterThanOrEqualTo(0), reason: '$ms ms');
          expect(thumb.right, lessThanOrEqualTo(52), reason: '$ms ms');
          expect(
            (thumb.center.dx - last.center.dx).abs(),
            lessThan(6),
            reason: '$ms ms',
          );
          expect((thumb.width - last.width).abs(), lessThan(12));
          last = thumb;
          await shot(
            tester,
            find.byKey(key),
            'switch_${to ? 'on' : 'off'}_${'$ms'.padLeft(3, '0')}',
          );
        }
        await tester.pumpAndSettle();
        expect(
          _thumb(tester),
          rectMoreOrLessEquals(to ? circle(36, 24) : circle(16, 16)),
        );
      }
    });

    testWidgets('颜色照画板，打开且禁用时整体减淡', (tester) async {
      await tester.pumpWidget(
        androidHost(const AppSwitch(value: true, onChanged: null)),
      );
      expect(
        tester
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.byType(Switch),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        0.38,
      );
      final scheme = schemeOf(tester);
      final colors = Theme.of(tester.element(find.byType(Switch))).switchTheme;
      const pressed = {WidgetState.pressed};
      const on = {WidgetState.selected, WidgetState.pressed};
      expect(colors.thumbColor!.resolve(pressed), scheme.outline);
      expect(colors.thumbColor!.resolve(on), scheme.onPrimary);
      expect(
        colors.trackColor!.resolve(pressed),
        scheme.surfaceContainerHighest,
      );
      expect(colors.trackColor!.resolve(on), scheme.primary);
    });

    testWidgets('键盘聚焦时有焦点环，空格切换', (tester) async {
      _keyboardMode();
      bool? changed;
      await tester.pumpWidget(
        androidHost(
          AppSwitch(value: false, onChanged: (value) => changed = value),
        ),
      );
      final ring = find.descendant(
        of: find.byType(AppSwitch),
        matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
        ),
      );
      expect(ring, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(ring, findsOneWidget);
      expect(tester.getSize(ring), const Size(60, 40));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(changed, isTrue);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTouch;
      await tester.pumpAndSettle();
      expect(ring, findsNothing);
    });

    testWidgets('拖过一半才切换，上层不接受时弹回', (tester) async {
      final changes = <bool>[];
      await tester.pumpWidget(
        androidHost(AppSwitch(value: false, onChanged: changes.add)),
      );
      final start = tester.getCenter(find.byType(AppSwitch));
      await tester.dragFrom(start, const Offset(26, 0));
      await tester.pumpAndSettle();
      expect(changes, isEmpty);
      await tester.dragFrom(start, const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(changes, [true]);
    });

    testWidgets('按住时被禁用，之后拇指恢复 16', (tester) async {
      var enabled = true;
      late StateSetter update;
      await tester.pumpWidget(
        androidHost(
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
      await tester.pump(kPressTimeout);
      await tester.pumpAndSettle();
      expect(_thumb(tester).width, closeTo(28, 0.1));
      update(() => enabled = false);
      await tester.pump();
      // 框架的 ToggleableStateMixin 此时在构建中 setState，调试模式会报断言。
      tester.takeException();
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_thumb(tester).width, closeTo(16, 0.1));
    });

    testWidgets('拖动中被禁用时拇指归位', (tester) async {
      var enabled = true;
      late StateSetter update;
      await tester.pumpWidget(
        androidHost(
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
      expect(_thumb(tester).center.dx, closeTo(16, 0.1));
      expect(_thumb(tester).width, closeTo(16, 0.1));
    });

    testWidgets('系统移除动画时一两帧内切换完', (tester) async {
      // 官方控件按系统标志把时长缩到 5%。
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      var value = false;
      late StateSetter update;
      await tester.pumpWidget(
        androidHost(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSwitch(value: value, onChanged: (_) {}),
                  AppFilterChip(
                    label: const Text('漫画'),
                    selected: value,
                    onSelected: (_) {},
                  ),
                ],
              );
            },
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      update(() => value = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 1));
      expect(tester.hasRunningAnimations, isFalse);
      expect(_thumb(tester).width, closeTo(24, 0.1));
    });

    testWidgets('开关行整行可点，读作开关', (tester) async {
      final handle = tester.ensureSemantics();
      bool? changed;
      await tester.pumpWidget(
        androidHost(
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
