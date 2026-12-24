import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';

/// 源的导入 / 安装对话框与规则仓库页里的提示（多条消息逐行列出）。
///
/// Windows 用 InfoBar（docs/design/windows.md §4 InfoBar）：[error] 为 Error，
/// 否则为 Warning，不可关闭；安卓用信息卡片，iOS 用彩色容器。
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
    final scheme = Theme.of(context).colorScheme;
    final bg = error ? scheme.errorContainer : scheme.tertiaryContainer;
    final fg = error ? scheme.onErrorContainer : scheme.onTertiaryContainer;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(
            error ? Icons.error_outline : Icons.info_outline,
            size: 20,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final m in messages) Text(m, style: TextStyle(color: fg)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
