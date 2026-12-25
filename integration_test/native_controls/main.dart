// 把原生控件小样当作普通应用启动，由 tool/ci/ios_native_controls_probe.py 从外部点按、读无障碍树。
// 测试绑定不把 Flutter 的语义树交给系统（TestWidgetsFlutterBinding.updateSemantics 是空实现），
// 触摸也要经它转发，所以读屏与触摸以这个入口为准。
import 'package:cupertino_ui/cupertino_ui.dart';

import 'page.dart';

void main() {
  runApp(
    const NativeControlsPage(brightness: Brightness.light, showEvents: true),
  );
}
