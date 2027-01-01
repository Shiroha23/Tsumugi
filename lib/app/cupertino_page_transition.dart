import 'package:cupertino_native_better/utils/slice_bridge.dart'
    show CNSliceGroup;
import 'package:material_ui/material_ui.dart';

import '../shared/theme/app_tokens.dart';
import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/cupertino_motion.dart';

/// iOS 的推入 / 返回与全屏模态（docs/design/ios.md §7）。
///
/// 进度由 AppPageRoute 的弹簧或手指直接给出，这里只按进度线性摆放，
/// 所以推入、返回、跟手、松手与中途反向用的是同一套画面，不会跳动。
class CupertinoPageMotionBuilder extends PageTransitionsBuilder {
  const CupertinoPageMotionBuilder();

  @override
  Duration get transitionDuration => CupertinoMotion.modal.settle;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _PageMotion(
    modal: route.fullscreenDialog,
    dragging: route.popGestureInProgress,
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    child: child,
  );
}

class _PageMotion extends StatelessWidget {
  const _PageMotion({
    required this.modal,
    required this.dragging,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final bool modal;
  final bool dragging;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget page = ColoredBox(
      color: AppColors.of(context).background,
      child: Material(type: MaterialType.transparency, child: child),
    );
    // 每张封面上都有一个透明的系统长按菜单视图。换页期间它们合成在整页内容之后，
    // 不再各占一个叠加层（ios.md §7）。
    if (AppNativeControls.of(context)) {
      page = CNSliceGroup(transparentOnly: true, child: page);
    }
    // 减弱动态效果时淡入淡出，但手指拖动的页面仍跟手。
    if (MediaQuery.disableAnimationsOf(context) && !dragging) {
      return FadeTransition(opacity: animation, child: page);
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: page,
      builder: (context, child) {
        final shown = animation.value;
        final covered = secondaryAnimation.value;
        return FractionalTranslation(
          translation: modal
              ? Offset(0, 1 - shown)
              : Offset(
                  (rtl ? -1 : 1) *
                      (1 - shown - CupertinoMotion.parallax * covered),
                  0,
                ),
          transformHitTests: covered == 0,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              color: Colors.black.withValues(
                alpha: CupertinoMotion.dim * covered,
              ),
            ),
            child: child,
          ),
        );
      },
    );
  }
}
