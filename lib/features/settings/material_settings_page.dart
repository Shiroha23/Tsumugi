import 'package:flutter/widgets.dart';

import '../../shared/ui/app_page.dart';
import '../../shared/ui/material_layout.dart';

/// 安卓的设置类页面（android.md §5.8）：标题栏下为一列分组，左右边距统一。
class MaterialSettingsPage extends StatelessWidget {
  const MaterialSettingsPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.largeTitle = false,
    this.top = 0,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final List<AppPageAction> actions;
  final bool largeTitle;

  /// 标题栏与第一项之间的留白。
  final double top;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppPage(
    title: title,
    subtitle: subtitle,
    actions: actions,
    largeTitle: largeTitle,
    body: ListView(
      padding: materialPageInsets(context).copyWith(top: top, bottom: 24),
      children: children,
    ),
  );
}
