import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../test/features/video/video_page_app.dart';

/// 带真实路由的应用外壳：Windows 的页面要有 Fluent 主题，与真实应用一样（#206）。
Widget routedApp() => defaultTargetPlatform == TargetPlatform.windows
    ? styledVideoApp(AppPlatformStyle.fluent, Brightness.light, 1)
    : Consumer(
        builder: (context, ref, _) =>
            MaterialApp.router(routerConfig: ref.watch(routerProvider)),
      );

/// Windows 的漫画阅读器平时不显示页码：把鼠标移到窗口底部，让控制条出来。
Future<void> showComicControls(WidgetTester tester) async {
  if (defaultTargetPlatform != TargetPlatform.windows) return;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(mouse.removePointer);
  await mouse.addPointer(location: size.center(Offset.zero));
  await mouse.moveTo(Offset(size.width / 2, size.height - 20));
  await tester.pump();
}
