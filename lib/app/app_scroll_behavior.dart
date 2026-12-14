import 'package:material_ui/material_ui.dart';

import '../shared/ui/platform_style.dart';

/// Android Material 使用拉伸越界。
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics(parent: RangeMaintainingScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.material &&
          getPlatform(context) == TargetPlatform.android
      ? StretchingOverscrollIndicator(
          axisDirection: details.direction,
          child: child,
        )
      : child;
}
