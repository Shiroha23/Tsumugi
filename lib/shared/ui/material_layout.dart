import 'package:flutter/widgets.dart';

import '../widgets/window_class.dart';

/// 安卓页面内容的左右边距（android.md §2）：手机 16；更宽时导航轨自带留白，左 8、右 24。
/// 源应用、详情等自成一体的页面把 [besideRail] 设为 false，左右都是 24。
EdgeInsets materialPageInsets(BuildContext context, {bool besideRail = true}) =>
    WindowClass.of(context) == WindowClass.compact
    ? const EdgeInsets.symmetric(horizontal: 16)
    : besideRail
    ? const EdgeInsets.only(left: 8, right: 24)
    : const EdgeInsets.symmetric(horizontal: 24);

/// 顶层页（搜索栏在上）的第一行内容前的留白：手机的搜索栏下方已有 8，补到 14；宽屏为 24。
Widget materialPageTop(BuildContext context) =>
    SizedBox(height: WindowClass.of(context) == WindowClass.compact ? 6 : 24);
