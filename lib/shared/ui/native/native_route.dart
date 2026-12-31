import 'package:material_ui/material_ui.dart';

import 'native_ui.dart';

/// 由路由打开的整页 SwiftUI（docs/design/ios.md §13）。[child] 自带导航栏。
///
/// 路由之间的换页动画与左滑返回仍由应用的路由提供；左边缘留一条给左滑手势，
/// 系统视图会先收到触摸，否则滑不动。
class NativeRouteView extends StatelessWidget {
  const NativeRouteView({super.key, required this.child});

  /// 与路由识别左滑的宽度相同。
  static const edge = 20.0;

  final BloomNativeNode child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          BloomNativeView(
            child: child.colorScheme(
              theme.brightness == Brightness.dark
                  ? BloomNativeColorScheme.dark
                  : BloomNativeColorScheme.light,
            ),
          ),
          if (Navigator.of(context).canPop())
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: edge + MediaQuery.paddingOf(context).left,
              child: const Listener(behavior: HitTestBehavior.opaque),
            ),
        ],
      ),
    );
  }
}
