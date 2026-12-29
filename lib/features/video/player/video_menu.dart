import 'package:flutter/widgets.dart';

import '../../../shared/ui/adaptive/adaptive.dart';

/// 播放页的一个菜单：字幕、清晰度、倍速或「···」。Windows 与 iOS 共用。
@immutable
class VideoMenu {
  const VideoMenu({
    required this.label,
    this.icon,
    required this.text,
    required this.items,
  });

  final String label;

  /// 非空时按钮只有图标，否则显示 [text]。
  final IconData? icon;

  /// 当前选择。
  final String text;
  final List<AppMenuItem<VoidCallback>> items;
}
