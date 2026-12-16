import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/widgets/fluent_selector_transition.dart';

const _frameDir = String.fromEnvironment('SELECTOR_MOTION_FRAMES');
const _panel = ValueKey('panel');
const _colors = [Color(0xff164d9c), Color(0xffba351d), Color(0xff376524)];

Future<void> _show(
  WidgetTester tester,
  int index, {
  bool reduced = false,
  VoidCallback? onTap,
}) => tester.pumpWidget(
  Center(
    child: SizedBox(
      width: 480,
      height: 180,
      child: ColoredBox(
        color: const Color(0xffeeeeee),
        child: Column(
          children: [
            const SizedBox(
              height: 36,
              child: Center(
                child: Text('Selector', textDirection: TextDirection.ltr),
              ),
            ),
            Expanded(
              child: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: FluentSelectorTransition(
                    index: index,
                    child: GestureDetector(
                      onTap: onTap,
                      child: ColoredBox(
                        key: _panel,
                        color: _colors[index],
                        child: Center(
                          child: Text(
                            'Content ${index + 1}',
                            style: const TextStyle(color: Color(0xffffffff)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

void _expectPose(
  WidgetTester tester,
  Finder content,
  double opacity,
  double x,
) {
  final transform = tester.widget<Transform>(
    find.ancestor(of: content, matching: find.byType(Transform)).first,
  );
  final fade = tester.widget<Opacity>(
    find.ancestor(of: content, matching: find.byType(Opacity)).first,
  );
  expect(transform.transform.entry(0, 3), closeTo(x, .001));
  expect(transform.transform.entry(1, 3), 0);
  expect(fade.opacity, closeTo(opacity, .0001));
}

Future<ui.Image> _capture(WidgetTester tester) {
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final panel = find.byType(FluentSelectorTransition);
  return layer.toImage(
    (tester.getTopLeft(panel) - const Offset(0, 36)) & const Size(480, 180),
  );
}

Future<void> _frame(WidgetTester tester, String name) async {
  if (_frameDir.isEmpty) return;
  await tester.runAsync(() async {
    final directory = await Directory(_frameDir).create(recursive: true);
    final image = await _capture(tester);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('${directory.path}/$name.png')
          .writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<List<int>> _pixel(WidgetTester tester, int x) async =>
    (await tester.runAsync(() async {
      final image = await _capture(tester);
      try {
        final bytes = (await image.toByteData())!;
        final index = (60 * image.width + x) * 4;
        return bytes.buffer.asUint8List(index, 4).toList();
      } finally {
        image.dispose();
      }
    }))!;

List<int> _rgba(Color color) {
  final argb = color.toARGB32();
  return [(argb >> 16) & 255, (argb >> 8) & 255, argb & 255, argb >> 24];
}

void _configureView(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 600);
  addTearDown(tester.view.reset);
}

void main() {
  final old = find.byType(RawImage);
  final incoming = find.byKey(_panel);

  for (final (name, start, end, direction) in [
    ('FromRight', 0, 1, 1),
    ('FromLeft', 1, 0, -1),
  ]) {
    testWidgets('$name 在 0、75、149、150、300、450 ms 的透明度与水平位移', (tester) async {
      _configureView(tester);
      var taps = 0;
      await _show(tester, start, onTap: () => taps++);
      final header = tester.getRect(find.text('Selector'));
      await _show(tester, end, onTap: () => taps++);

      var previous = 0;
      for (final ms in [0, 75, 149, 150, 300, 450]) {
        if (ms > previous) {
          await tester.pump(Duration(milliseconds: ms - previous));
        }
        previous = ms;
        final exit = const Cubic(
          .7,
          0,
          1,
          .5,
        ).transform((ms / 150).clamp(0.0, 1.0));
        final enter = const Cubic(
          .1,
          .9,
          .2,
          1,
        ).transform(((ms - 150) / 300).clamp(0.0, 1.0));
        if (ms < 450) {
          _expectPose(tester, old, ms < 150 ? 1 : 0, -direction * 150 * exit);
        } else {
          expect(old, findsNothing);
        }
        _expectPose(
          tester,
          incoming,
          ms < 150 ? 0 : 1,
          direction * 200 * (1 - enter),
        );
        expect(tester.getRect(find.text('Selector')), header);
        await _frame(tester, '$name-${ms.toString().padLeft(3, '0')}');
        if (ms == 0 || ms == 450) {
          final color = _colors[ms == 0 ? start : end];
          expect(await _pixel(tester, 40), _rgba(color));
          expect(await _pixel(tester, 440), _rgba(color));
        }
        if (ms == 150) {
          expect(
            await _pixel(tester, direction == 1 ? 40 : 440),
            _rgba(const Color(0xffeeeeee)),
          );
          expect(
            await _pixel(tester, direction == 1 ? 440 : 40),
            _rgba(_colors[end]),
          );
        }
        if (ms == 75 || ms == 450) {
          await tester.tapAt(header.center + const Offset(0, 60));
          expect(taps, ms == 75 ? 0 : 1);
        }
      }
    });
  }

  testWidgets('退出和滑入阶段再次切换都从当时的画面开始', (tester) async {
    _configureView(tester);
    for (final ms in [75, 150, 250]) {
      await _show(tester, 0);
      await tester.pumpAndSettle();
      await _show(tester, 2);
      await tester.pump(Duration(milliseconds: ms));
      final pixels = [
        for (final x in [5, 210, 475]) await _pixel(tester, x),
      ];

      // 2 → 1 reverses direction, even while the 0 → 2 exit is still visible.
      await _show(tester, 1);
      _expectPose(tester, old, 1, 0);
      _expectPose(tester, incoming, 0, -200);
      expect([
        for (final x in [5, 210, 475]) await _pixel(tester, x),
      ], pixels);
      await tester.pump(const Duration(milliseconds: 150));
      _expectPose(tester, old, 0, 150);
      _expectPose(tester, incoming, 1, -200);
      await tester.pump(const Duration(milliseconds: 300));
      expect(old, findsNothing);
      _expectPose(tester, incoming, 1, 0);
    }
  });

  testWidgets('减弱动态效果使用 83 ms 线性淡入淡出且无位移', (tester) async {
    _configureView(tester);
    await _show(tester, 0, reduced: true);
    await _show(tester, 1, reduced: true);
    _expectPose(tester, old, 1, 0);
    _expectPose(tester, incoming, 0, 0);
    await tester.pump(const Duration(microseconds: 41500));
    _expectPose(tester, old, .5, 0);
    _expectPose(tester, incoming, .5, 0);
    await tester.pump(const Duration(microseconds: 41500));
    expect(old, findsNothing);
    _expectPose(tester, incoming, 1, 0);
  });
}
