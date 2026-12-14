import 'package:material_ui/material_ui.dart';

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
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _opacity.value = 1;
  }

  @override
  void didUpdateWidget(ContentSwitchFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selection != oldWidget.selection &&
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
  Widget build(BuildContext context) => FadeTransition(
    opacity: _opacity,
    child: Material(type: MaterialType.transparency, child: widget.child),
  );
}
