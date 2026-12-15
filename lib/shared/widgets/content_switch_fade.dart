import 'package:material_ui/material_ui.dart';

import '../ui/fluent_layout.dart';
import '../ui/platform_style.dart';

/// 保留内容树，在同层级的选中项改变时淡入当前内容。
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
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      _opacity.duration = Duration(milliseconds: reduce ? 83 : 250);
      if (reduce && _opacity.isAnimating) _opacity.value = 1;
    } else if (reduce) {
      _opacity.value = 1;
    }
  }

  @override
  void didUpdateWidget(ContentSwitchFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selection != oldWidget.selection &&
        (AppPlatformStyle.of(context) == AppPlatformStyle.fluent ||
            !MediaQuery.disableAnimationsOf(context))) {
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
    return AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? fluentTransition(context, _opacity, child)
        : FadeTransition(opacity: _opacity, child: child);
  }
}
