import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ui/adaptive/adaptive.dart' show AppNativeControls;
import '../ui/cupertino_motion.dart';
import '../ui/platform_style.dart';
import 'fluent_page_motion.dart';

class AppRoutePage<T> extends Page<T> {
  const AppRoutePage({
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
    required this.child,
    this.fluentDrillIn = false,
    this.frame,
    this.coversFrame = false,
  });

  final Widget child;
  final bool fluentDrillIn;
  final Widget Function(BuildContext, Widget)? frame;

  /// Windows：盖住整个窗口且自己不画底色的页面。与它相邻的页面转场时，
  /// [frame]（窗格与内容层）跟着页面一起动，不会留在原处透出来。
  final bool coversFrame;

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

  /// 执行 [go]，由此进入与离开的页面直接换掉，没有转场。
  /// 用于同级切换：iPad 的侧边栏与标签栏（ios.md §3.3）。
  static void switchPages(VoidCallback go) {
    _switching = true;
    go();
    // 导航器在下一帧更新页面。
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _switching = false)
      ..ensureVisualUpdate();
  }

  static bool _switching = false;

  final WidgetBuilder? _builder;

  NavigatorState? _gestureNavigator;
  AppPageRoute<dynamic>? _previousPage;
  AppPageRoute<dynamic>? _nextPage;
  AppPageRoute<dynamic>? _showUnderlayUntil;
  AppPageRoute<dynamic>? _carriedBy;
  final _handoffClock = ProxyAnimation();
  FluentPagePose? _carriedPose;
  FluentPagePose? _exitStart;
  FluentPagePose? _returnStart;
  double? _interruptedPush;
  bool _pushReduced = false;
  bool _reduced = false;
  bool get _fluent =>
      AppPlatformStyle.of(navigator!.context) == AppPlatformStyle.fluent;
  bool get _cupertino =>
      AppPlatformStyle.of(navigator!.context) == AppPlatformStyle.cupertino;

  /// 返回手势松手时的速度，单位为每秒多少个页宽，向返回方向为正。
  double _releaseVelocity = 0;

  /// iOS 的进度由弹簧给出（ios.md §7），从当前位置与速度接着走，
  /// 所以中途反向、松手后继续都不会跳动。减弱动态效果时按时长淡入淡出。
  @override
  Simulation? createSimulation({required bool forward}) {
    if (!_cupertino || _switching || _disableAnimations) return null;
    final animation = controller!;
    final velocity = _releaseVelocity == 0
        ? animation.velocity
        : -_releaseVelocity;
    final spring = fullscreenDialog || !AppNativeControls.of(navigator!.context)
        ? CupertinoMotion.modal
        : CupertinoMotion.push;
    return spring.simulation(
      from: animation.value,
      to: forward ? 1 : 0,
      velocity: velocity,
    );
  }

  @override
  bool get maintainState => true;

  @override
  bool get opaque =>
      super.opaque &&
      (navigator == null ||
          !_fluent ||
          controller?.isCompleted == true && _showUnderlayUntil == null);

  @override
  Widget buildContent(BuildContext context) {
    final page = settings is AppRoutePage<T>
        ? settings as AppRoutePage<T>
        : null;
    final child = _builder?.call(context) ?? page!.child;
    if (!_fluent) return page?.frame?.call(context, child) ?? child;
    final content = _posed(
      child,
      () => page?.frame != null && _frameMoves ? const FluentPagePose() : _pose,
    );
    final framed = page?.frame?.call(context, content);
    if (framed == null) return content;
    // 位置移动时不画到标题栏上。
    return ClipRect(
      child: _posed(framed, () => _frameMoves ? _pose : const FluentPagePose()),
    );
  }

  Widget _posed(Widget child, FluentPagePose Function() poseOf) =>
      AnimatedBuilder(
        animation: Listenable.merge([
          controller,
          secondaryAnimation,
          _handoffClock,
        ]),
        child: child,
        builder: (context, child) {
          final pose = poseOf();
          return IgnorePointer(
            ignoring: pose.opacity == 0,
            child: pose.apply(child!),
          );
        },
      );

  bool get _coversFrame =>
      settings is AppRoutePage && (settings as AppRoutePage).coversFrame;

  /// [AppRoutePage.frame] 是否跟着页面一起动：正在让位给、或正在盖住 [AppRoutePage.coversFrame] 的页面。
  bool get _frameMoves {
    final next = _nextPage;
    if (next != null && next.controller?.isDismissed == false) {
      return next._coversFrame;
    }
    return !controller!.isCompleted && (_previousPage?._coversFrame ?? false);
  }

  // MaterialRouteTransitionMixin 会在 push 和 pop 时重新读取时长。
  bool get _disableAnimations =>
      MediaQuery.disableAnimationsOf(navigator!.context);

  bool get fluentDrillIn =>
      settings is AppRoutePage<T> &&
      (settings as AppRoutePage<T>).fluentDrillIn;

  FluentPageMotion get _pushMotion =>
      fluentDrillIn ? FluentPageMotion.drillIn : FluentPageMotion.entrance;

  @override
  Duration get transitionDuration => _switching
      ? Duration.zero
      : _fluent
      ? _pushMotion.duration(reduced: _disableAnimations)
      : _disableAnimations
      ? (_cupertino ? CupertinoMotion.fade : Duration.zero)
      : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _switching
      ? Duration.zero
      : _fluent
      ? FluentPageMotion.drillOut.duration(reduced: _disableAnimations)
      : _disableAnimations
      ? (_cupertino ? CupertinoMotion.fade : Duration.zero)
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
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _fluent
      ? child
      : super.buildTransitions(context, animation, secondaryAnimation, child);

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) => _fluent
      ? nextRoute is AppPageRoute<dynamic> && !nextRoute.fullscreenDialog
      : super.canTransitionTo(nextRoute);

  @override
  TickerFuture didPush() {
    if (_fluent) _pushReduced = _disableAnimations;
    return super.didPush();
  }

  @override
  bool didPop(T? result) {
    if (_fluent && !willHandlePopInternally) {
      final clock = controller!;
      _interruptedPush = clock.isForwardOrCompleted && !clock.isCompleted
          ? clock.value
          : null;
      if (_interruptedPush case final value?) {
        _returnStart = _pushPose(value, entering: true);
        clock.value = 1;
      }
      _reduced = _disableAnimations;
    }
    return super.didPop(result);
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    if (_fluent && nextRoute != _nextPage) {
      final previous = _nextPage;
      final current = _pose;
      if (nextRoute is AppPageRoute<dynamic> && canTransitionTo(nextRoute)) {
        if (controller!.status == AnimationStatus.forward) {
          _carryUnderlayInto(nextRoute);
        }
        nextRoute._previousPage = this;
        _nextPage = nextRoute;
      } else {
        _nextPage = null;
      }
      _exitStart = current;
      // Finish the previous route controller outside Navigator's update lock.
      scheduleMicrotask(() {
        if (previous?.controller?.status == AnimationStatus.reverse) {
          previous!.controller!.value = 0;
        }
        if (navigator != null &&
            _nextPage != null &&
            controller?.status == AnimationStatus.forward) {
          controller!.value = 1;
        }
      });
    }
    super.didChangeNext(nextRoute);
  }

  // A second push can arrive before the first incoming content has covered
  // its predecessor. Keep those visible pixels in the new exit, too.
  void _carryUnderlayInto(AppPageRoute<dynamic> target) {
    final clock = target.controller!;
    AppPageRoute<dynamic> covering = this;
    while (true) {
      final underneath = covering._previousPage;
      if (underneath == null ||
          underneath.navigator == null ||
          covering.overlayEntries.first.opaque) {
        break;
      }
      final start = underneath._pose;
      final cover = covering;
      if (start.opacity > 0) {
        underneath._carriedBy = target;
        underneath._carriedPose = start;
        underneath._handoffClock.parent = clock;
      }
      cover._showUnderlayUntil = target;
      void release(AnimationStatus status) {
        if (status.isAnimating) return;
        // A partial push is reset to 1 immediately before starting its pop.
        scheduleMicrotask(() {
          if (clock.isAnimating) return;
          clock.removeStatusListener(release);
          if (cover._showUnderlayUntil == target) {
            cover._showUnderlayUntil = null;
            if (cover.controller?.isCompleted == true &&
                cover.overlayEntries.isNotEmpty) {
              cover.overlayEntries.first.opaque = true;
            }
          }
          if (underneath._carriedBy == target) {
            underneath._carriedBy = null;
            underneath._carriedPose = null;
            underneath._handoffClock.parent = null;
          }
        });
      }

      clock.addStatusListener(release);
      covering = underneath;
    }
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    if (_fluent &&
        nextRoute is AppPageRoute<dynamic> &&
        canTransitionTo(nextRoute)) {
      _nextPage = nextRoute;
    }
    super.didPopNext(nextRoute);
  }

  FluentPagePose _pushPose(double value, {required bool entering}) =>
      _pushMotion.at(
        value * _pushMotion.duration(reduced: _pushReduced).inMilliseconds,
        entering: entering,
        reduced: _pushReduced,
      );

  FluentPagePose _popPose(double value, {required bool entering}) =>
      FluentPageMotion.drillOut.at(
        (1 - value) *
            FluentPageMotion.drillOut
                .duration(reduced: _reduced)
                .inMilliseconds,
        entering: entering,
        reduced: _reduced,
      );

  FluentPagePose get _pose {
    if ((_carriedBy, _carriedPose) case (final target?, final start?)) {
      if (_handoffClock.status == AnimationStatus.reverse) {
        final previous = target._pushPose(
          target._interruptedPush ?? 1,
          entering: false,
        );
        return target
            ._popPose(_handoffClock.value, entering: false)
            .exitFrom(previous.exitFrom(start));
      }
      return target
          ._pushPose(_handoffClock.value, entering: false)
          .exitFrom(_startForMotion(start, target._pushReduced));
    }
    // HeroController briefly supplies a completed proxy while it measures the
    // incoming route offstage. The page motion must still start at time zero.
    final primary = controller!;
    if (primary.status == AnimationStatus.reverse) {
      final pose = _popPose(primary.value, entering: false);
      final start = _returnStart;
      return start == null
          ? pose
          : pose.exitFrom(_startForMotion(start, _reduced));
    }
    final next = _nextPage;
    final nextAnimation = next?.controller;
    if (next != null && nextAnimation != null && !nextAnimation.isDismissed) {
      // Flutter can retain the previous train in secondaryAnimation during a
      // rapid change of neighbours. Use the new route's clock in that case.
      final secondary = secondaryAnimation!;
      final value =
          secondary.status == nextAnimation.status &&
              secondary.value == nextAnimation.value
          ? secondary.value
          : nextAnimation.value;
      if (nextAnimation.status == AnimationStatus.reverse) {
        final pose = next._popPose(value, entering: true);
        final interrupted = next._interruptedPush;
        if (interrupted == null) return pose;
        final start = next._pushPose(interrupted, entering: false);
        return pose.returnFrom(
          _startForMotion(
            start.exitFrom(_exitStart ?? const FluentPagePose()),
            next._reduced,
          ),
        );
      }
      final pose = next._pushPose(value, entering: false);
      final start = _exitStart;
      return start == null
          ? pose
          : pose.exitFrom(_startForMotion(start, next._pushReduced));
    }
    return primary.isCompleted
        ? const FluentPagePose()
        : _pushPose(primary.value, entering: true);
  }

  static FluentPagePose _startForMotion(FluentPagePose pose, bool reduced) =>
      reduced ? FluentPagePose(opacity: pose.opacity) : pose;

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
    _releaseVelocity = canceled ? 0 : velocity;
    if (isCurrent && shouldPop && popDisposition == RoutePopDisposition.pop) {
      navigator.pop();
    } else if (isActive) {
      if (createSimulation(forward: true) case final spring?) {
        animation.animateWith(spring);
      } else {
        animation.forward();
      }
    }
    _releaseVelocity = 0;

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
