import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';

/// 源的导入 / 安装对话框与规则仓库页里的提示（多条消息逐行列出）。
///
/// Windows 用 InfoBar（docs/design/windows.md §4 InfoBar）：[error] 为 Error，
/// 否则为 Warning，不可关闭；安卓用信息卡片；iOS 没有对应控件，
/// 用图标加普通文字，颜色只作辅助。
class SourceMessageBox extends StatelessWidget {
  const SourceMessageBox({
    super.key,
    required this.messages,
    required this.error,
  });

  final List<String> messages;
  final bool error;

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return f.InfoBar(
        severity: error ? f.InfoBarSeverity.error : f.InfoBarSeverity.warning,
        isLong: true,
        title: Text(
          messages.join('\n'),
          style: const TextStyle(fontWeight: FontWeight.w400),
        ),
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return AppInfoCard(
        icon: error ? Icons.error_outline : Icons.info_outline,
        message: messages.join('\n'),
        error: error,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Icon(
          Icons.warning_rounded,
          size: 20,
          color: (error ? AppleColors.red : AppleColors.orange).resolveFrom(
            context,
          ),
        ),
        Expanded(
          child: Text(
            messages.join('\n'),
            style: AppTypography.of(context).supporting
                .copyWith(color: AppColors.of(context).text),
          ),
        ),
      ],
    );
  }
}
