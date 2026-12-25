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
  });

  final String hintText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final body = AppTypography.of(context).body;
    return c.CupertinoSearchTextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      placeholder: hintText,
      style: body,
      placeholderStyle: body.copyWith(color: colors.textSecondary),
      itemColor: colors.textSecondary,
      borderRadius: BorderRadius.circular(22),
      // 图标 20 与上下各 12 撑出 44；字号放大时跟着变高。
      padding: const EdgeInsetsDirectional.fromSTEB(8, 11, 8, 11),
      prefixInsets: const EdgeInsetsDirectional.fromSTEB(14, 12, 0, 12),
      suffixInsets: const EdgeInsetsDirectional.fromSTEB(0, 12, 14, 12),
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: const Icon(Icons.cancel_rounded, semanticLabel: '清除文本'),
    );
  }
}
