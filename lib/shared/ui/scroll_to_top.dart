import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// 把 [context] 里正在显示的页面滚到顶部：再点一次当前标签时用（ios.md §3.1）。
void scrollVisibleToTop(BuildContext context) {
  ScrollPosition? position;
  void find(Element element) {
    if (position != null) return;
    final hidden = switch (element.widget) {
      Offstage(:final offstage) => offstage,
      Visibility(:final visible) => !visible,
      TickerMode(:final enabled) => !enabled,
      _ => false,
    };
    if (hidden) return;
    if (element case StatefulElement(:final ScrollableState state)
        when axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
      position = state.position;
    } else {
      element.visitChildElements(find);
    }
  }

  context.visitChildElements(find);
  final target = position;
  if (target == null) return;
  // 时长与曲线同框架的点状态栏回到顶部。
  unawaited(
    target.animateTo(
      target.minScrollExtent,
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutCirc,
    ),
  );
}
