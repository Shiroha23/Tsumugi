import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/platform_style.dart';

/// 播放页的布局（architecture §5.2「移动端全屏」）。
///
/// 非全屏：标题栏 + 播放器 + 选集面板。宽 ≥ 900 时面板在右侧（Fluent 宽 300，
/// 其他样式宽 320），否则面板在下方、播放器 16:9。Fluent 在高度不足时等比缩小播放器。
/// 全屏：只有黑底上的播放器；返回键 / 返回手势先调用 [onExitFullscreen]，不离开页面。
/// [player] 应带 `GlobalKey`，切换时保留状态。
class VideoPlayerLayout extends StatelessWidget {
  const VideoPlayerLayout({
    super.key,
    required this.fullscreen,
    required this.appBar,
    required this.player,
    required this.panel,
    required this.onExitFullscreen,
  });

  final bool fullscreen;
  final PreferredSizeWidget appBar;
  final Widget player;
  final Widget panel;
  final VoidCallback onExitFullscreen;

  @override
  Widget build(BuildContext context) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    return PopScope(
      canPop: !fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && fullscreen) onExitFullscreen();
      },
      child: fullscreen
          ? Scaffold(backgroundColor: Colors.black, body: player)
          : Scaffold(
              appBar:
                  fluent && WindowCaptionScope.maybeOf(context)?.caption != null
                  ? null
                  : appBar,
              body: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 900) {
                    return Row(
                      children: [
                        Expanded(child: player),
                        SizedBox(width: fluent ? 300 : 320, child: panel),
                      ],
                    );
                  }
                  final video = AspectRatio(aspectRatio: 16 / 9, child: player);
                  return Column(
                    children: [
                      if (fluent)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            // 为选集标题、线路和列表留出空间；极矮窗口时保留原先的半高限制。
                            maxHeight: math.max(
                              constraints.maxHeight - 144,
                              constraints.maxHeight / 2,
                            ),
                          ),
                          child: video,
                        )
                      else
                        video,
                      Expanded(child: panel),
                    ],
                  );
                },
              ),
            ),
    );
  }
}
