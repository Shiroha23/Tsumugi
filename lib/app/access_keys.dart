import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/ui/platform_style.dart';

class AccessKeys extends StatefulWidget {
  const AccessKeys({super.key, required this.child});
  final Widget child;
  @override
  State<AccessKeys> createState() => _AccessKeysState();
}

class _AccessKeysState extends State<AccessKeys> {
  final visible = ValueNotifier(false);
  final tips = <_TipState>{};
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handle);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_handle);
    visible.dispose();
    super.dispose();
  }

  KeyEventResult _handle(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight) {
      if (event is! KeyRepeatEvent) {
        visible.value = event is KeyDownEvent;
      }
    } else if (visible.value && event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.escape) {
        visible.value = false;
        return KeyEventResult.handled;
      }
      for (final tip in tips) {
        if (tip.widget.letter == key.keyLabel.toUpperCase() && tip.active) {
          tip.widget.action();
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => KeyTipScope(
    decorate: (letter, action, child) =>
        _Tip(letter: letter, action: action, owner: this, child: child),
    child: widget.child,
  );
}

class _Tip extends StatefulWidget {
  const _Tip({
    required this.letter,
    required this.action,
    required this.owner,
    required this.child,
  });
  final String letter;
  final VoidCallback action;
  final _AccessKeysState owner;
  final Widget child;
  @override
  State<_Tip> createState() => _TipState();
}

class _TipState extends State<_Tip> {
  @override
  void initState() {
    super.initState();
    widget.owner.tips.add(this);
  }

  @override
  void dispose() {
    widget.owner.tips.remove(this);
    super.dispose();
  }

  // Skip inactive branches and commands behind a root or nested dialog.
  bool get active {
    if (!TickerMode.getValuesNotifier(context).value.enabled) return false;
    for (var route = ModalRoute.of(context); route != null;) {
      if (!route.isCurrent || route.navigator?.userGestureInProgress == true) {
        return false;
      }
      final navigator = route.navigator;
      if (navigator == null) break;
      route = ModalRoute.of(navigator.context);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: widget.owner.visible,
      child: widget.child,
      // passthrough：提示层不改变被包住控件的布局。默认的 loose 会让
      // 标题栏 40×32 的按钮缩成 28×28 并贴到顶部。
      builder: (_, visible, child) => Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          child!,
          if (visible)
            Positioned(
              right: -5,
              bottom: -5,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: colors.outline),
                    ),
                    child: Text(
                      widget.letter,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 11, color: colors.onSurface),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
