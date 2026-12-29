import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/platform_style.dart';

// 为选集标题、线路和一行剧集留出空间。
const _minStackedPanelHeight = 144.0;

// 平板与 Windows：画面下方露出作品名，看得出下面还有内容。
const _infoPeek = 56.0;

// 平板与 Windows：窗口再矮，画面也不低于这个高度。
const _minPlayerHeight = 200.0;

/// Windows：画面、信息与窄窗口里剧集的左右边距。右边正好放下滚动条（WinUI `ScrollBarSize`），
/// 不盖在画面上。
const videoFluentMargin = 12.0;

// Windows：画面的圆角，与信息里的封面相同（WinUI `OverlayCornerRadius`）。全屏时没有。
const _fluentPictureRadius = BorderRadius.all(Radius.circular(8));

/// 平板与 Windows：达到这个宽度时选集在右栏。
const videoSideBySideWidth = 900.0;

/// 平板与 Windows 的内容。
///
/// - `info`：作品信息，在画面下方，与画面一起滚动；宽 ≥ 900 而没有它时，画面在左侧上下居中，
///   其余为黑色。
/// - `episodes`：宽 ≥ [videoSideBySideWidth] 时的右栏，单独滚动。
/// - `stacked`：更窄时的整页，画面、信息与选集一起滚动。
/// - `controller`：宽 ≥ 900 时画面与信息的滚动位置。
typedef VideoWideContent = ({
  Widget? info,
  Widget episodes,
  Widget Function(Widget player) stacked,
  ScrollController controller,
});

/// 视频页的布局（architecture §5.2「视频详情与播放合并为一页」「移动端全屏」）。
///
/// - 平板与 Windows（给了 [wide]）：16:9 的画面与信息一起滚动。宽 ≥ 900 时选集在右栏，
///   平板的信息也在右栏；
///   更窄时选集接在信息下面，也一起滚动。
/// - 手机：满宽 16:9 的画面固定在上方，[panel] 占据剩余高度；下方不足 144（分屏）时用 [stacked]，
///   整页一起滚动。
/// - 全屏：只有黑底上的播放器；[exitsFullscreen] 时返回键 / 返回手势先调用 [onExitFullscreen]，不离开页面。
///
/// 平板与 Windows 的右栏：Fluent 宽 300，其他样式宽 320。[player] 应带 `GlobalKey`，切换时保留状态。
class VideoPlayerLayout extends StatelessWidget {
  const VideoPlayerLayout({
    super.key,
    required this.fullscreen,
    bool? exitsFullscreen,
    this.appBar,
    this.scaffold,
    required this.player,
    this.panel = const SizedBox.shrink(),
    this.stacked,
    this.wide,
    required this.onExitFullscreen,
    this.canPop = true,
    this.onBlockedPop,
  }) : exitsFullscreen = exitsFullscreen ?? fullscreen;

  final bool fullscreen;

  /// 返回先退出全屏；为 false 时直接离开页面。
  final bool exitsFullscreen;
  final PreferredSizeWidget? appBar;

  /// 代替默认的 `Scaffold`（iOS 的顶栏由 `AppPage` 生成）。
  final Widget Function(Widget body)? scaffold;
  final Widget player;
  final Widget panel;
  final Widget Function(Widget player)? stacked;
  final VideoWideContent? wide;
  final VoidCallback onExitFullscreen;

  /// 为 false 时返回键调用 [onBlockedPop] 而不离开页面。
  final bool canPop;
  final VoidCallback? onBlockedPop;

  @override
  Widget build(BuildContext context) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final body = LayoutBuilder(
      builder: (context, constraints) => _body(context, constraints, fluent),
    );
    return PopScope(
      canPop: fullscreen ? !exitsFullscreen : canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (fullscreen) {
          onExitFullscreen();
        } else {
          onBlockedPop?.call();
        }
      },
      child: fullscreen
          ? Scaffold(backgroundColor: Colors.black, body: player)
          : scaffold?.call(body) ??
                Scaffold(
                  appBar:
                      fluent &&
                          WindowCaptionScope.maybeOf(context)?.caption != null
                      ? null
                      : appBar,
                  body: body,
                ),
    );
  }

  Widget _body(BuildContext context, BoxConstraints constraints, bool fluent) {
    // 面板挡在画面与屏幕边缘之间，画面上的控件不用再让出那一侧的系统栏。
    Widget inner({bool right = false, bool bottom = false}) => fluent
        ? player
        : MediaQuery.removePadding(
            context: context,
            removeRight: right,
            removeBottom: bottom,
            child: player,
          );
    final width = constraints.maxWidth;
    // 右栏让出右侧的刘海与系统导航栏，内容宽度不变。
    final inset = fluent ? 0.0 : MediaQuery.paddingOf(context).right;
    final sideWidth = (fluent ? 300 : 320) + inset;
    Widget side(Widget child) => Container(
      width: sideWidth,
      padding: EdgeInsets.only(right: inset),
      child: child,
    );
    if (wide case final wide?) {
      final besides = width >= videoSideBySideWidth;
      final margin = fluent ? videoFluentMargin : 0.0;
      final playerWidth = (besides ? width - sideWidth : width) - margin * 2;
      final info = wide.info;
      final alone = besides && info == null;
      final pictureHeight = math.min(
        playerWidth * 9 / 16,
        alone
            ? constraints.maxHeight
            : math.max(constraints.maxHeight - _infoPeek, _minPlayerHeight),
      );
      final picture = Padding(
        padding: EdgeInsets.symmetric(horizontal: margin),
        child: SizedBox(
          key: const ValueKey('video-picture'),
          height: pictureHeight,
          child: ClipRRect(
            borderRadius: fluent ? _fluentPictureRadius : BorderRadius.zero,
            child: inner(
              right: besides,
              // 画面占满高度时，控件自己让出底部的系统栏。
              bottom:
                  !alone ||
                  (constraints.maxHeight - pictureHeight) / 2 >=
                      MediaQuery.paddingOf(context).bottom,
            ),
          ),
        ),
      );
      if (!besides) return wide.stacked(picture);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: info == null
                ? ColoredBox(
                    color: Colors.black,
                    child: Center(child: picture),
                  )
                : SingleChildScrollView(
                    controller: wide.controller,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [picture, info],
                    ),
                  ),
          ),
          side(wide.episodes),
        ],
      );
    }
    final height = width * 9 / 16;
    if (stacked case final stacked?
        when constraints.maxHeight - height < _minStackedPanelHeight) {
      return stacked(
        SizedBox(
          height: math.min(
            height,
            math.max(constraints.maxHeight - _infoPeek, _minPlayerHeight),
          ),
          child: inner(bottom: true),
        ),
      );
    }
    return Column(
      children: [
        SizedBox(width: width, height: height, child: inner(bottom: true)),
        Expanded(child: panel),
      ],
    );
  }
}
