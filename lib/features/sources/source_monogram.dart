import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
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
    final style = AppPlatformStyle.of(context);
    final material = style == AppPlatformStyle.material;
    // iPad 侧栏的 24 尺寸等外壳改版时再换。
    final cupertino = style == AppPlatformStyle.cupertino && size > 24;
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first;
    // 安卓画板的四种尺寸：24、32（导航轨）、40（列表行）、64（启动台）。
    // iOS 画板：列表行 32（圆角 8、字 15），启动台 64（圆角 16、字 26）。
    final (radius, fontSize) = cupertino
        ? (size / 4, size > 48 ? 26.0 : size * 15 / 32)
        : !material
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
        color: material
            ? scheme.secondaryContainer
            : !cupertino
            ? colors.selected
            // 列表行在分组卡片上，深色时要比卡片再亮一级。
            : size > 48
            ? colors.card
            : CupertinoColors.tertiarySystemGroupedBackground.resolveFrom(
                context,
              ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ExcludeSemantics(
        excluding: material || cupertino,
        child: Text(
          initial,
          // 图标里的字不随系统字号放大，否则会超出图标。
          textScaler: material || cupertino ? TextScaler.noScaling : null,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            color: material
                ? scheme.onSecondaryContainer
                : cupertino
                ? colors.accent
                : colors.text,
            height: 1,
          ),
        ),
      ),
    );
  }
}
