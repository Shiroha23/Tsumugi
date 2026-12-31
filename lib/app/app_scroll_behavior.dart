import 'package:material_ui/material_ui.dart';

import '../shared/ui/platform_style.dart';

/// iOS 滚到头回弹，Android 用拉伸越界，Windows 到头即停。
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
      ? const BouncingScrollPhysics(parent: RangeMaintainingScrollPhysics())
      : const ClampingScrollPhysics(parent: RangeMaintainingScrollPhysics());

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
