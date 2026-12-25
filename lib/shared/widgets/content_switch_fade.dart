import 'package:material_ui/material_ui.dart';

import '../ui/platform_style.dart';
import 'fluent_page_motion.dart';

/// 保留内容树，在同层级的选中项改变时淡入当前内容；iOS 直接换内容（ios.md §7「标签切换」）。
class ContentSwitchFade extends StatefulWidget {
  const ContentSwitchFade({
    super.key,
    required this.selection,
    required this.child,
  });

  final Object? selection;
  final Widget child;

  @override
  State<ContentSwitchFade> createState() => _ContentSwitchFadeState();
}

class _ContentSwitchFadeState extends State<ContentSwitchFade>
    with SingleTickerProviderStateMixin {
  late final _opacity = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    animationBehavior: AnimationBehavior.preserve,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _opacity.value = 1;
    }
  }

  @override
  void didUpdateWidget(ContentSwitchFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selection != oldWidget.selection &&
        AppPlatformStyle.of(context) != AppPlatformStyle.cupertino &&
        !MediaQuery.disableAnimationsOf(context)) {
      _opacity.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = Material(
      type: MaterialType.transparency,
      child: widget.child,
    );
    return FadeTransition(opacity: _opacity, child: child);
  }
}

/// Keeps the outgoing navigator mounted and painted until its exit finishes.
class FluentBranchTransition extends StatefulWidget {
  const FluentBranchTransition({
    super.key,
    required this.index,
    required this.branches,
  });

  final int index;
  final List<Widget> branches;

  @override
  State<FluentBranchTransition> createState() => _FluentBranchTransitionState();
}

class _FluentBranchTransitionState extends State<FluentBranchTransition>
    with SingleTickerProviderStateMixin {
  static const _motion = FluentPageMotion.entrance;
  late final _clock = AnimationController(
    vsync: this,
    value: 1,
    animationBehavior: AnimationBehavior.preserve,
  );
  int? _outgoing;
  FluentPagePose _exitStart = const FluentPagePose();
  bool _returning = false;
  bool _reduced = false;
  double get _elapsed => _clock.value * _clock.duration!.inMilliseconds;

  FluentPagePose _pose(bool entering) {
    if (_clock.isCompleted) {
      return FluentPagePose(opacity: entering ? 1 : 0);
    }
    if (_returning) {
      final remaining = 1 - _clock.value;
      return FluentPagePose(
        opacity: 1 - (1 - _exitStart.opacity) * remaining,
        translateY: _exitStart.translateY * remaining,
      );
    }
    final pose = _motion.at(_elapsed, entering: entering, reduced: _reduced);
    return entering ? pose : pose.exitFrom(_exitStart);
  }

  @override
  void didUpdateWidget(FluentBranchTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;

    final oldIncoming = _pose(true);
    final oldOutgoing = _pose(false);
    final keepOutgoing =
        _outgoing != null && oldOutgoing.opacity > oldIncoming.opacity;
    final visible = keepOutgoing ? _outgoing! : oldWidget.index;
    _exitStart = keepOutgoing ? oldOutgoing : oldIncoming;
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _exitStart = FluentPagePose(opacity: _exitStart.opacity);
    _returning = visible == widget.index;
    _outgoing = _returning ? null : visible;
    _clock.duration = _motion.duration(reduced: _reduced || _returning);
    _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    builder: (context, _) => Stack(
      fit: StackFit.expand,
      children: [
        for (final (index, branch) in widget.branches.indexed)
          Builder(
            builder: (context) {
              final selected = index == widget.index;
              final visible = selected || index == _outgoing;
              final pose = visible
                  ? _pose(selected)
                  : const FluentPagePose(opacity: 0);
              final hidden = pose.opacity == 0;
              return Offstage(
                offstage: hidden && !selected || !visible,
                child: TickerMode(
                  enabled: selected,
                  child: ExcludeFocus(
                    excluding: !selected || hidden,
                    child: ExcludeSemantics(
                      excluding: !selected || hidden,
                      child: IgnorePointer(
                        ignoring: !selected || hidden,
                        child: pose.apply(branch),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    ),
  );
}
