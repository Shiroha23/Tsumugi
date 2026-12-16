import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/source_error_view.dart';

/// Windows 播放器加载出错（docs/design/windows.md「视频播放」，画板 19）。
///
/// 视频区保持黑色；InfoBar 内嵌在顶部，四周留 16（同控件卡片），最大宽 900、靠左。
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
