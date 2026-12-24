import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/platform_style.dart';

// 为选集标题、线路和一行剧集留出空间。
const _minStackedPanelHeight = 144.0;

/// 播放页的布局（architecture §5.2「移动端全屏」）。
///
/// 非全屏：宽 < 900 时，满宽 16:9 的播放器在上方，选集面板占据剩余高度。
/// Fluent 仅在剩余高度 ≥ 144 时采用上下布局。其余情况面板在右侧（Fluent 宽 300，
/// 其他样式宽 320）。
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
    final style = AppPlatformStyle.of(context);
    final fluent = style == AppPlatformStyle.fluent;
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
                  // 面板挡在画面与屏幕边缘之间，画面上的控件不用再让出那一侧的系统栏。
                  Widget inner({bool right = false, bool bottom = false}) =>
                      fluent
                      ? player
                      : MediaQuery.removePadding(
                          context: context,
                          removeRight: right,
                          removeBottom: bottom,
                          child: player,
                        );
                  final remainingHeight =
                      constraints.maxHeight - constraints.maxWidth * 9 / 16;
                  if (constraints.maxWidth >= 900 ||
                      (style != AppPlatformStyle.material &&
                          remainingHeight < _minStackedPanelHeight)) {
                    // 面板让出右侧的刘海，内容宽度不变。
                    final inset = style == AppPlatformStyle.cupertino
                        ? MediaQuery.paddingOf(context).right
                        : 0.0;
                    return Row(
                      children: [
                        Expanded(child: inner(right: true)),
                        Container(
                          width: (fluent ? 300 : 320) + inset,
                          padding: EdgeInsets.only(right: inset),
                          child: panel,
                        ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: inner(bottom: true),
                      ),
                      Expanded(child: panel),
                    ],
                  );
                },
              ),
            ),
    );
  }
}
