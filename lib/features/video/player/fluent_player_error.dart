import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/fluent_layout.dart' show fluentContentMaxWidth;

import '../../../shared/widgets/source_error_view.dart';
import '../../../l10n/l10n.dart';

/// Windows 播放器加载出错（docs/design/windows.md「视频播放」，画板 19）。
///
/// 视频区保持黑色；InfoBar 内嵌在顶部，四周留 16（同控件卡片），最大宽 1000、靠左。
class FluentPlayerError extends StatelessWidget {
  const FluentPlayerError({
    super.key,
    required this.error,
    this.sourceId,
    this.onRetry,
  });

  final Object error;
  final String? sourceId;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    // Align 撑满可用空间，黑底盖住整个视频区（父级约束较松时也一样）。
    child: Align(
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SourceErrorView(
          error: error,
          sourceId: sourceId,
          onRetry: onRetry,
        ),
      ),
    ),
  );
}

/// Windows 播放中途出错（docs/design/windows.md「视频播放」）：画面和控件保留，
/// 与加载出错同一位置叠一条错误色 InfoBar，按钮靠右（同 SourceErrorView 的排法）。
class FluentPlaybackErrorBar extends StatelessWidget {
  const FluentPlaybackErrorBar({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: fluentContentMaxWidth),
        child: f.InfoBar(
          severity: f.InfoBarSeverity.error,
          title: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              width: constraints.maxWidth,
              child: Row(
                spacing: 12,
                children: [
                  Text(context.l10n.playbackError),
                  Expanded(
                    child: DefaultTextStyle.merge(
                      style: const TextStyle(fontWeight: FontWeight.w400),
                      child: Text(message),
                    ),
                  ),
                  AppButton(
                    variant: AppButtonVariant.secondary,
                    onPressed: onRetry,
                    child: Text(context.l10n.retry),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
