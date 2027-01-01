part of 'adaptive.dart';

/// iOS 内容顶部的搜索框（docs/design/ios.md §4.5）：高 44 的胶囊，聚焦时没有描边，
/// 有内容时右侧显示清除按钮。
class CupertinoSearchField extends StatelessWidget {
  const CupertinoSearchField({
    super.key,
    required this.hintText,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.fill = 1,
  });

  final String hintText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  /// 灰底的透明度：底下另有玻璃时为 0。
  final double fill;

  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final body = AppTypography.of(context).body.copyWith(
      fontSize: 17,
      fontWeight: systemWeight(context, FontWeight.w500),
      letterSpacing: appleTracking(context, 17),
      height: 22 / 17,
    );
    final field = c.CupertinoSearchTextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      placeholder: hintText,
      style: body,
      placeholderStyle: body.copyWith(color: colors.textSecondary),
      itemColor: colors.textSecondary,
      backgroundColor: fill == 1 ? null : _fade(context),
      borderRadius: BorderRadius.circular(22),
      // 图标 20 与上下各 12 撑出 44；字号放大时跟着变高。
      padding: const EdgeInsetsDirectional.fromSTEB(8, 11, 8, 11),
      prefixInsets: const EdgeInsetsDirectional.fromSTEB(14, 12, 0, 12),
      suffixInsets: EdgeInsets.zero,
      prefixIcon: AppIcon(Icons.search_rounded, color: colors.text),
      suffixIcon: _ClearIcon(
        Icons.cancel_rounded,
        semanticLabel: context.l10n.clearText,
      ),
    );
    // 有内容时占位文字不显示，读屏仍要知道这是什么输入框。
    return Semantics(label: hintText, child: field);
  }

  Color _fade(BuildContext context) {
    final color = c.CupertinoColors.tertiarySystemFill.resolveFrom(context);
    return color.withValues(alpha: color.a * fill);
  }
}

/// 库里按钮的触控区只有图标大小，把留白算进图标，触控区为 46 × 44。
class _ClearIcon extends Icon {
  const _ClearIcon(super.icon, {super.semanticLabel});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 14, 12),
    child: super.build(context),
  );
}
