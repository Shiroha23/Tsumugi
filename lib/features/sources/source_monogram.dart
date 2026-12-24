import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/platform_style.dart';

/// 源的首字占位图标（启动台、源管理与桌面侧栏共用）。
class SourceMonogram extends StatelessWidget {
  const SourceMonogram({super.key, required this.name, required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first;
    // 安卓画板的四种尺寸：24、32（导航轨）、40（列表行）、64（启动台）。
    final (radius, fontSize) = !material
        ? (math.min(14.0, size * 0.28), size * 0.42)
        : switch (size) {
            <= 24 => (8.0, 12.0),
            <= 32 => (10.0, size * 0.42),
            <= 40 => (12.0, 16.0),
            _ => (20.0, 24.0),
          };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: material ? scheme.secondaryContainer : colors.selected,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ExcludeSemantics(
        excluding: material,
        child: Text(
          initial,
          // 图标里的字不随系统字号放大，否则会超出图标。
          textScaler: material ? TextScaler.noScaling : null,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            color: material ? scheme.onSecondaryContainer : colors.text,
            height: 1,
          ),
        ),
      ),
    );
  }
}
