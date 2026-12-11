import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

bool isDesktopPlatform(TargetPlatform platform) => switch (platform) {
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.macOS => true,
  _ => false,
};

/// Desktop ink for interactive cards, including ones whose cover obscures ink.
class DesktopInkWell extends StatelessWidget {
  const DesktopInkWell({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.onSecondaryTapUp,
    this.radius = 8,
    this.enableFeedback = true,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapUpCallback? onSecondaryTapUp;
  final Widget child;
  final double radius;

  /// 为 false 时不触发 InkWell 自带的点按 / 长按反馈（调用方自己控制触感）。
  final bool enableFeedback;

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopPlatform(Theme.of(context).platform);
    final corners = BorderRadius.circular(radius);
    if (!desktop) {
      return InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        enableFeedback: enableFeedback,
        borderRadius: corners,
        child: child,
      );
    }
    return DesktopFocusRing(
      radius: radius,
      child: MergeSemantics(
        child: Stack(
          children: [
            child,
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  onLongPress: onLongPress,
                  enableFeedback: enableFeedback,
                  onSecondaryTapUp: onSecondaryTapUp,
                  borderRadius: corners,
                  hoverDuration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : null,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Adds an inset outline without taking a second place in focus traversal.
class DesktopFocusRing extends StatefulWidget {
  const DesktopFocusRing({super.key, required this.child, this.radius = 8});

  final Widget child;
  final double radius;

  @override
  State<DesktopFocusRing> createState() => _DesktopFocusRingState();
}

class _DesktopFocusRingState extends State<DesktopFocusRing> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightChanged);
  }

  void _highlightChanged(FocusHighlightMode mode) {
    if (_focused) setState(() {});
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform(Theme.of(context).platform)) return widget.child;
    final show =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: show
              ? Border.all(color: AppColors.of(context).accent, width: 2)
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}
