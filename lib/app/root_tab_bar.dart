import 'package:material_ui/material_ui.dart';

import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/cupertino_motion.dart';

/// 各标签的根页被下级页盖住的进度，由根页的转场登记（ios.md §7）。
class RootPageMotion extends ChangeNotifier {
  final _covered = <NavigatorState, Animation<double>>{};
  bool _disposed = false;

  static RootPageMotion? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RootPageMotionScope>()?.motion;

  Animation<double>? operator [](NavigatorState? navigator) =>
      _covered[navigator];

  void attach(NavigatorState navigator, Animation<double> covered) {
    if (identical(_covered[navigator], covered)) return;
    _covered
      ..removeWhere((navigator, _) => !navigator.mounted)
      ..[navigator] = covered;
    // 转场在构建期间登记，下一帧再通知标签栏。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class RootPageMotionScope extends InheritedWidget {
  const RootPageMotionScope({
    super.key,
    required this.motion,
    required super.child,
  });

  final RootPageMotion motion;

  @override
  bool updateShouldNotify(RootPageMotionScope oldWidget) =>
      motion != oldWidget.motion;
}

/// iPhone 的标签栏只在四个根页显示。进入下级页时随旧页左移、被新页盖住，返回相反，
/// 进度取自页面本身的动画，所以手指拖动时也跟手（ios.md §7）。
class RootTabBar extends StatelessWidget {
  const RootTabBar({
    super.key,
    required this.motion,
    required this.navigator,
    required this.visible,
    required this.child,
  });

  final RootPageMotion motion;

  /// 当前标签的导航器。
  final GlobalKey<NavigatorState> navigator;

  /// 当前地址是不是根页；根页的转场还没登记时用它。
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: motion,
    child: child,
    builder: (context, child) {
      final covered = motion[navigator.currentState];
      return AnimatedBuilder(
        animation: covered ?? kAlwaysDismissedAnimation,
        child: child,
        builder: (context, child) => _build(context, switch (covered) {
          null => visible ? 1 : 0,
          // 减弱动态效果时直接切换。
          _ when MediaQuery.disableAnimationsOf(context) =>
            covered.isForwardOrCompleted ? 0 : 1,
          _ => (1 - covered.value).clamp(0, 1),
        }, child!),
      );
    },
  );

  Widget _build(BuildContext context, double shown, Widget child) {
    // 移出后仍占底部安全区，下级页的末尾才不会压在主屏指示条上。
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    // 玻璃标签栏四周透明，盖黑会连同已经变暗的旧页再暗一次。
    final dim = AppNativeControls.of(context) ? 0.0 : CupertinoMotion.dim;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: inset),
      child: Align(
        // 占位随进度变小，标签栏本身不上下移动。
        alignment: Alignment.bottomCenter,
        heightFactor: shown,
        child: Offstage(
          offstage: shown == 0,
          child: IgnorePointer(
            ignoring: shown < 1,
            child: ClipRect(
              clipper: _UncoveredClipper(shown),
              clipBehavior: shown == 1 ? Clip.none : Clip.hardEdge,
              child: FractionalTranslation(
                translation: Offset(-CupertinoMotion.parallax * (1 - shown), 0),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    color: dim == 0
                        ? null
                        : Colors.black.withValues(alpha: dim * (1 - shown)),
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 新页左缘以左、还没有被盖住的部分。
class _UncoveredClipper extends CustomClipper<Rect> {
  const _UncoveredClipper(this.shown);

  final double shown;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * shown, size.height);

  @override
  bool shouldReclip(_UncoveredClipper old) => shown != old.shown;
}
