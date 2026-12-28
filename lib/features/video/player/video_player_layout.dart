import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/platform_style.dart';

// 为选集标题、线路和一行剧集留出空间。
const _minStackedPanelHeight = 144.0;

// 平板与 Windows：信息区露出整张封面（128 加上下边距 16）。
const _minInfoHeight = 160.0;

// 平板与 Windows：窗口不够高时画面最多缩到这么高，再矮才改为左右排列。
const _minPlayerHeight = 360.0;

/// 视频页的布局（architecture §5.2「视频详情与播放合并为一页」「移动端全屏」）。
///
/// - 宽 ≥ 900 且给了 [wide]：左边上为 16:9 的播放器、下为信息，右边为选集。
/// - 更窄：满宽 16:9 的播放器在上方，[panel] 占据剩余高度。
/// - 画面下方不够高：给了 [wide] 时先把画面缩矮，留出 160，画面高不低于 360；
///   仍放不下，或没有给 [wide]（手机横屏）时，画面在左，[sidePanel] 在右。
/// - 全屏：只有黑底上的播放器；返回键 / 返回手势先调用 [onExitFullscreen]，不离开页面。
///
/// 右栏 Fluent 宽 300，其他样式宽 320。[player] 应带 `GlobalKey`，切换时保留状态。
class VideoPlayerLayout extends StatelessWidget {
  const VideoPlayerLayout({
    super.key,
    required this.fullscreen,
    this.appBar,
    this.scaffold,
    required this.player,
    required this.panel,
    Widget? sidePanel,
    this.wide,
    required this.onExitFullscreen,
    this.canPop = true,
    this.onBlockedPop,
  }) : sidePanel = sidePanel ?? panel;

  final bool fullscreen;
  final PreferredSizeWidget? appBar;

  /// 代替默认的 `Scaffold`（iOS 的顶栏由 `AppPage` 生成）。
  final Widget Function(Widget body)? scaffold;
  final Widget player;
  final Widget panel;
  final Widget sidePanel;
  final ({Widget info, Widget episodes})? wide;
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
      canPop: !fullscreen && canPop,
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
    // 上下排列时画面的高度；放不下时为 null。
    double? playerHeight(double width) {
      final full = width * 9 / 16;
      final room =
          constraints.maxHeight -
          (wide == null ? _minStackedPanelHeight : _minInfoHeight);
      if (full <= room) return full;
      return wide != null && room >= _minPlayerHeight ? room : null;
    }

    if (wide case final wide?
        when width >= 900 && playerHeight(width - sideWidth) != null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: playerHeight(width - sideWidth),
                  child: inner(right: true, bottom: true),
                ),
                Expanded(child: wide.info),
              ],
            ),
          ),
          side(wide.episodes),
        ],
      );
    }
    final height = width >= 900 ? null : playerHeight(width);
    if (height == null) {
      return Row(
        children: [
          Expanded(child: inner(right: true)),
          side(sidePanel),
        ],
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
