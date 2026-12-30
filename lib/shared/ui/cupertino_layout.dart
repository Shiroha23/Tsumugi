import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../widgets/window_class.dart';

/// iOS 内容页的左右边距（docs/design/ios.md §1.4）：手机 16，iPad 20。
EdgeInsets cupertinoPageInsets(BuildContext context) => EdgeInsets.symmetric(
  horizontal: WindowClass.of(context) == WindowClass.compact ? 16 : 20,
);

/// 辅助功能字号（HIG「Typography」：AX1 起 Body 为 28）：横排放不下的内容改为上下排（§8）。
bool cupertinoLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(17) >= 28;

/// 分组列表的左右边距：iPad 上分组最宽 648，居中（§5.24）。
double cupertinoGroupInset(double width) =>
    width < 600 ? 16 : math.max(20, (width - 648) / 2);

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
