import 'package:flutter/widgets.dart';

import '../widgets/window_class.dart';

/// iOS 内容页的左右边距（docs/design/ios.md §1.4）：手机 16，iPad 竖屏 24、横屏 32。
EdgeInsets cupertinoPageInsets(BuildContext context) => EdgeInsets.symmetric(
  horizontal: switch (WindowClass.of(context)) {
    WindowClass.compact => 16,
    WindowClass.medium => 24,
    WindowClass.expanded => 32,
  },
);

/// 有下拉刷新的滚动视图：内容不足一屏也能拉动，并回弹。
const cupertinoRefreshPhysics = BouncingScrollPhysics(
  parent: AlwaysScrollableScrollPhysics(),
);

/// 分段控件：iPad 横屏宽 420，其他情况占满可用宽度（§5.24）。
Widget cupertinoSegmentedWidth(BuildContext context, Widget child) =>
    WindowClass.of(context) == WindowClass.expanded
    ? Align(
        alignment: AlignmentDirectional.centerStart,
        child: SizedBox(width: 420, child: child),
      )
    : child;
