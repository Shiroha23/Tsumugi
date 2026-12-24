// 安卓控件测试共用：主题外壳、弹簧解析值与截图。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

/// 非空时把控件页与动画帧写成 PNG，供人工对照画板 A5。
const _shotDir = String.fromEnvironment('SHOT_DIR');

ThemeData androidTheme(Brightness brightness) => buildTheme(
  brightness,
  style: AppPlatformStyle.material,
).copyWith(platform: TargetPlatform.android);

Widget androidHost(
  Widget child, {
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
  double textScale = 1,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: androidTheme(brightness),
  home: MediaQuery(
    data: MediaQueryData(
      disableAnimations: reduceMotion,
      textScaler: TextScaler.linear(textScale),
    ),
    child: Scaffold(body: Center(child: child)),
  ),
);

ColorScheme schemeOf(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme;

double springAt(SpringDescription spring, double from, double to, int ms) =>
    SpringSimulation(spring, from, to, 0).x(ms / 1000);

Future<void> shot(WidgetTester tester, Finder finder, String name) async {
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
