import 'package:material_ui/material_ui.dart';

import '../ui/platform_style.dart';

class AppRoutePage<T> extends Page<T> {
  const AppRoutePage({
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
    required this.child,
    this.fluentDrillIn = false,
  });

  final Widget child;
  final bool fluentDrillIn;

  @override
  Route<T> createRoute(BuildContext context) => AppPageRoute<T>(this);
}

class AppPageRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T> {
  AppPageRoute(AppRoutePage<T> page) : _builder = null, super(settings: page);

  AppPageRoute.imperative({
    required WidgetBuilder this._builder,
    super.fullscreenDialog,
  });

  final WidgetBuilder? _builder;

  NavigatorState? _gestureNavigator;

  @override
  bool get maintainState => true;

  @override
  Widget buildContent(BuildContext context) =>
      _builder?.call(context) ?? (settings as AppRoutePage<T>).child;

  // MaterialRouteTransitionMixin 会在 push 和 pop 时重新读取时长。
  bool get _disableAnimations =>
      MediaQuery.disableAnimationsOf(navigator!.context);

  bool get _fluent =>
      AppPlatformStyle.of(navigator!.context) == AppPlatformStyle.fluent;

  bool get fluentDrillIn =>
      settings is AppRoutePage<T> &&
      (settings as AppRoutePage<T>).fluentDrillIn;

  @override
  Duration get transitionDuration => _fluent
      ? Duration(milliseconds: _disableAnimations ? 83 : 250)
      : _disableAnimations
      ? Duration.zero
      : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _fluent
      ? transitionDuration
      : _disableAnimations
      ? Duration.zero
      : super.reverseTransitionDuration;

  @override
  AnimationController createAnimationController() {
    if (!_fluent) return super.createAnimationController();
    return AnimationController(
      duration: transitionDuration,
      reverseDuration: reverseTransitionDuration,
      animationBehavior: AnimationBehavior.preserve,
      vsync: navigator!,
    );
  }

  @override
  bool get popGestureEnabled =>
      isCurrent && !popGestureInProgress && super.popGestureEnabled;

  bool startEdgeBack() {
    if (!popGestureEnabled) return false;
    _gestureNavigator = navigator!;
    _gestureNavigator!.didStartUserGesture();
    return true;
  }

  void updateEdgeBack(double delta) {
    if (_gestureNavigator == null || !isCurrent) return;
    controller!.value -= delta;
  }

  void endEdgeBack({double velocity = 0, bool canceled = false}) {
    final navigator = _gestureNavigator;
    if (navigator == null) return;
    final animation = controller!;
    final shouldPop =
        !canceled &&
        (velocity.abs() >= 1 ? velocity > 0 : animation.value <= 0.5);
    if (isCurrent && shouldPop && popDisposition == RoutePopDisposition.pop) {
      navigator.pop();
    } else if (isActive) {
      animation.forward();
    }

    // 手势结束后的补间仍使用同一组转场，直到动画停在端点。
    if (animation.isAnimating) {
      void onStatus(AnimationStatus status) {
        animation.removeStatusListener(onStatus);
        _stopEdgeBack();
      }

      animation.addStatusListener(onStatus);
    } else {
      _stopEdgeBack();
    }
  }

  void _stopEdgeBack() {
    final navigator = _gestureNavigator;
    _gestureNavigator = null;
    if (navigator != null && navigator.mounted) navigator.didStopUserGesture();
  }

  @override
  void dispose() {
    if (_gestureNavigator case final navigator?) {
      _gestureNavigator = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (navigator.mounted) navigator.didStopUserGesture();
      });
    }
    super.dispose();
  }
}
