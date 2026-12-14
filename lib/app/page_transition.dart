import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../shared/theme/app_tokens.dart';
import '../shared/ui/platform_style.dart';

class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  static const duration = Duration(milliseconds: 200);

  @override
  Duration get transitionDuration => duration;

  @override
  Duration get reverseTransitionDuration => duration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => buildContentTransition(context, route, animation, child);

  static Widget buildContentTransition(
    BuildContext context,
    PageRoute<dynamic> route,
    Animation<double> animation,
    Widget child, {
    bool drillIn = false,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final progress = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return drillIn
          ? f.DrillInPageTransition(animation: progress, child: child)
          : f.EntrancePageTransition(
              animation: progress,
              startFrom: 0.06,
              child: child,
            );
    }

    return ColoredBox(
      // 背景覆盖整个内容区，只有前景随动画改变透明度和位置。
      color: WindowCaptionScope.maybeOf(context) == null
          ? AppColors.of(context).background
          : Colors.transparent,
      child: ClipRect(
        child: ValueListenableBuilder<bool>(
          valueListenable: route.navigator!.userGestureInProgressNotifier,
          child: Material(type: MaterialType.transparency, child: child),
          builder: (context, gesturing, child) {
            final progress = gesturing
                ? animation
                : animation.drive(CurveTween(curve: Curves.easeOutCubic));
            return FadeTransition(
              opacity: progress,
              child: AnimatedBuilder(
                animation: progress,
                child: child,
                builder: (context, child) => Transform.translate(
                  offset: Offset(24 * (1 - progress.value), 0),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
