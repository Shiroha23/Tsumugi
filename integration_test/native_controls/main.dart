// 带示例数据的完整应用，当作普通应用启动，由 tool/ci/ios_native_controls_probe.py 从外部点按、
// 截图、读无障碍树，核对必须由系统控件接收真实触摸的几步（docs/design/ios.md §3、§4.7、§8）。
// 其余页面由 ../ios_screens_test.dart 在应用内点按。
//
// 这几步不能写成集成测试：测试绑定不把 Flutter 的语义树交给系统
// （TestWidgetsFlutterBinding.updateSemantics 是空实现），手势也到不了原生视图。
// 本文件不在 lib/ 里，不会进入发布产物。
//
// 环境变量（simctl 用 SIMCTL_CHILD_ 前缀传入）：
//   TSUMUGI_SCENE   library（默认）| source（从「源」标签进到源应用）| history
//   TSUMUGI_COVERS  1 时收藏有封面图
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';

import 'sample_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final app = await createSampleApp(covers: env['TSUMUGI_COVERS'] == '1');
  runApp(sampleAppWidget(app));
  await WidgetsBinding.instance.endOfFrame;
  switch (env['TSUMUGI_SCENE']) {
    case 'source':
      app.router.go('/sources');
      await WidgetsBinding.instance.endOfFrame;
      app.router.push(SourceHomeRoutes.path(sampleSourceId));
    case 'history':
      app.router.go(MeRoutes.history);
  }
}
