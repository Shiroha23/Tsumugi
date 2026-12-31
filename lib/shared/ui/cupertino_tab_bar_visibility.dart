import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'cupertino_motion.dart';

/// 页面底部换成工具栏时，请标签栏让开（ios.md §3.5）。
abstract final class CupertinoTabBarVisibility {
  static final _hidden = ValueNotifier(false);

  static ValueListenable<bool> get hidden => _hidden;

  static void setHidden(bool value) => _hidden.value = value;
}

/// 标签栏向下滑出屏幕。一直留在树里：系统标签栏重新创建要等一会儿才出现。
class CupertinoTabBarSlot extends StatelessWidget {
  const CupertinoTabBarSlot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: CupertinoTabBarVisibility.hidden,
    builder: (context, hidden, child) => IgnorePointer(
      ignoring: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: ExcludeFocus(
          excluding: hidden,
          child: TweenAnimationBuilder(
            tween: Tween(end: hidden ? 0.0 : 1.0),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : CupertinoMotion.settle,
            curve: CupertinoMotion.curve,
            // 只改占的高度，内容不裁切，看起来就是整个往下移。
            builder: (_, value, child) => Align(
              alignment: Alignment.topCenter,
              heightFactor: value,
              child: child,
            ),
            child: child,
          ),
        ),
      ),
    ),
    child: child,
  );
}
