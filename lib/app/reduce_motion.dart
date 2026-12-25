import 'package:flutter/widgets.dart';

/// 让 iOS 的「减弱动态效果」生效：引擎只报 `reduceMotion`，
/// 不设置应用各处读取的 [MediaQueryData.disableAnimations]。
class ReduceMotion extends StatefulWidget {
  const ReduceMotion({super.key, required this.child});

  final Widget child;

  @override
  State<ReduceMotion> createState() => _ReduceMotionState();
}

class _ReduceMotionState extends State<ReduceMotion>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final reduce = View.of(context)
        .platformDispatcher
        .accessibilityFeatures
        .reduceMotion;
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || reduce,
      ),
      child: widget.child,
    );
  }
}
