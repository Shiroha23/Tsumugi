import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/fluent_layout.dart' show fluentRepositionCurve;
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/window_class.dart';
import 'video_detail_sheet.dart';
import 'video_episode_panel.dart';
import 'video_page_data.dart';
import 'video_page_info.dart';
import 'cupertino_video_controls.dart';
import 'material_video_controls.dart';
import 'video_fullscreen.dart';
import 'video_menu.dart';
import 'video_player_layout.dart';

/// 离开视频页；没有上一页时（从通知、快捷方式进入）回到收藏。
void leaveVideoPage(BuildContext context) {
  if (!(ModalRoute.of(context)?.canPop ?? false) &&
      GoRouter.maybeOf(context) != null) {
    context.go('/library');
  } else {
    Navigator.maybePop(context);
  }
}

/// iPhone 竖屏没有导航栏，按钮浮在画面上（ios.md §5.20）。
bool videoBarOnPicture(BuildContext context) =>
    AppPlatformStyle.of(context) == AppPlatformStyle.cupertino &&
    MediaQuery.sizeOf(context).width < WindowClass.mediumMinWidth;

/// 视频页的外框：顶栏、画面、作品信息与选集，打开中与播放时共用
/// （architecture §5.2「视频详情与播放合并为一页」）。
class VideoPageFrame extends StatefulWidget {
  const VideoPageFrame({
    super.key,
    required this.data,
    this.unitTitle,
    required this.player,
    this.fullscreen = false,
    this.backOnPlayer = true,
    this.onExitFullscreen,
    this.actions = const [],
    this.barMenus = const [],
  });

  final VideoPageData data;

  /// Windows 标题栏里作品名后面的集名。
  final String? unitTitle;
  final Widget player;

  /// 用按钮或转动手机进入了全屏。手机横着时不管它是什么都铺满整屏。
  final bool fullscreen;

  /// 全屏或没有导航栏时，在画面上加返回按钮；播放控件自己有时为 false。
  final bool backOnPlayer;
  final VoidCallback? onExitFullscreen;

  /// 安卓顶栏右侧的按钮。
  final List<Widget> actions;

  /// iOS 顶栏右侧的菜单：在 iPad 的导航栏上，或 iPhone 的画面上。
  final List<VideoMenu> barMenus;

  @override
  State<VideoPageFrame> createState() => _VideoPageFrameState();
}

class _VideoPageFrameState extends State<VideoPageFrame> {
  /// 排列方式切换时保留倒序与滚动位置。
  final _episodes = GlobalKey();
  bool _detailOpen = false;

  /// 平板与 Windows：画面与信息的滚动位置，右栏在与不在时各用一个。
  final _wideScroll = ScrollController();
  final _stackedScroll = ScrollController();

  @override
  void dispose() {
    _wideScroll.dispose();
    _stackedScroll.dispose();
    super.dispose();
  }

  /// 点了剧集：滚回顶部，看得到画面。
  void _showPlayer() {
    for (final controller in [_wideScroll, _stackedScroll]) {
      if (!controller.hasClients || controller.offset <= 0) continue;
      if (MediaQuery.disableAnimationsOf(context)) {
        controller.jumpTo(0);
      } else {
        controller
            .animateTo(
              0,
              duration: const Duration(milliseconds: 250),
              curve: fluentRepositionCurve,
            )
            .ignore();
      }
    }
  }

  void _setDetail(bool open) => setState(() => _detailOpen = open);

  @override
  Widget build(BuildContext context) {
    final style = AppPlatformStyle.of(context);
    final size = MediaQuery.sizeOf(context);
    final touch = style != AppPlatformStyle.fluent;
    final phone = touch && size.width < WindowClass.mediumMinWidth;
    final fullscreen =
        widget.fullscreen || touch && isPhoneLandscape(View.of(context));
    final data = widget.data;
    final side = touch && size.width >= videoSideBySideWidth;
    // 平板竖屏与只有一集时没有面板；全屏时先不显示，退出后还在。
    if (!fullscreen && (!phone && !side || data.single)) _detailOpen = false;
    return switch (style) {
      AppPlatformStyle.fluent => _fluent(context),
      _ => _layout(
        context,
        phone: phone,
        side: side,
        style: style,
        fullscreen: fullscreen,
      ),
    };
  }

  Widget _fluent(BuildContext context) {
    final title = [
      ?widget.data.title,
      ?widget.unitTitle,
    ].where((part) => part.isNotEmpty).join(' · ');
    final shown = title.isEmpty ? context.l10n.playback : title;
    return WindowCaptionContent(
      title: shown,
      child: _layout(
        context,
        phone: false,
        style: AppPlatformStyle.fluent,
        fullscreen: widget.fullscreen,
        appBar: AppBar(
          automaticallyImplyLeading:
              !(WindowCaptionScope.maybeOf(context)?.hasBack ?? false),
          title: Text(shown),
        ),
      ),
    );
  }

  Widget _layout(
    BuildContext context, {
    required bool phone,
    bool side = false,
    required AppPlatformStyle style,
    required bool fullscreen,
    PreferredSizeWidget? appBar,
  }) {
    final data = widget.data;
    final material = style == AppPlatformStyle.material;
    final cupertino = style == AppPlatformStyle.cupertino;
    final onPicture = videoBarOnPicture(context);
    // 没有上一页时（从通知、快捷方式进入）回到收藏。
    final fallback =
        material &&
            !(ModalRoute.canPopOf(context) ?? false) &&
            GoRouter.maybeOf(context) != null
        ? AppIconButton(
            label: context.l10n.back,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => leaveVideoPage(context),
          )
        : null;
    return VideoPlayerLayout(
      fullscreen: fullscreen,
      exitsFullscreen: widget.fullscreen,
      onExitFullscreen: () => widget.onExitFullscreen?.call(),
      // iOS 的左缘右滑仍是返回上一页，只有安卓的返回先关面板。
      canPop: !(_detailOpen && material),
      onBlockedPop: () => _setDetail(false),
      appBar:
          appBar ??
          (cupertino
              ? null
              : AppBar(leading: fallback, actions: widget.actions)),
      scaffold: onPicture
          ? _barless
          : cupertino
          ? (body) => AppPage(
              actions: [
                for (final menu in widget.barMenus)
                  AppPageAction.bar(
                    AppBarItem(
                      label: menu.label,
                      icon: menu.icon,
                      menu: menu.items,
                    ),
                  ),
              ],
              body: body,
            )
          : null,
      player: widget.backOnPlayer && (fullscreen || onPicture)
          ? _withBack(
              widget.player,
              cupertino: cupertino,
              fullscreen: fullscreen,
            )
          : widget.player,
      panel: phone ? _phone() : const SizedBox.shrink(),
      stacked: phone ? (player) => _phone(player: player) : null,
      wide: phone
          ? null
          : (
              info: side
                  ? null
                  : SafeArea(
                      top: false,
                      right: false,
                      child: VideoWideInfo(data: data),
                    ),
              episodes: side ? _side() : _panel(fixedHeader: true),
              stacked: _stacked,
              controller: _wideScroll,
            ),
    );
  }

  /// 没有导航栏的页面：画面紧接状态栏。
  Widget _barless(Widget body) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark,
    child: Scaffold(
      body: SafeArea(left: false, right: false, bottom: false, child: body),
    ),
  );

  /// 加载、出错等没有播放控件时，画面上的返回按钮；位置与控件的顶栏一致。
  Widget _withBack(
    Widget player, {
    required bool cupertino,
    required bool fullscreen,
  }) => Stack(
    fit: StackFit.expand,
    children: [
      player,
      Positioned(
        left: 0,
        top: 0,
        right: 0,
        child: VideoOverlayTheme(
          child: !fullscreen
              ? CupertinoVideoInlineBar(
                  onBack: () => leaveVideoPage(context),
                  menus: widget.barMenus,
                )
              : cupertino
              ? CupertinoVideoTopBar(
                  title: '',
                  subtitle: '',
                  onClose: _leaveFullscreen,
                )
              : MaterialVideoTopBar(
                  title: '',
                  subtitle: '',
                  onBack: _leaveFullscreen,
                  actions: const [],
                ),
        ),
      ),
    ],
  );

  void _leaveFullscreen() {
    if (widget.fullscreen) {
      widget.onExitFullscreen?.call();
    } else {
      Navigator.maybePop(context);
    }
  }

  /// 平板与 Windows 的窄窗口：画面、信息与选集一起滚动。
  Widget _stacked(Widget player) => _panel(
    info: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        player,
        VideoWideInfo(data: widget.data),
      ],
    ),
    horizontal: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? videoFluentMargin
        : 24,
    controller: _stackedScroll,
  );

  /// 手机：作品名一行与选集；详情面板盖在它们上面。给了 [player] 时画面也在里面，一起滚动。
  Widget _phone({Widget? player}) => _withDetail(player: player);

  /// 平板横屏的右栏：内容同手机，详情面板从右边滑入。
  Widget _side() => _withDetail(side: true);

  Widget _withDetail({Widget? player, bool side = false}) {
    final data = widget.data;
    if (data.single) {
      return Builder(
        builder: (context) => SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?player,
              VideoWorkRow(data: data, onDetails: null, narrow: side),
              VideoInlineDetail(data: data),
            ],
          ),
        ),
      );
    }
    return VideoDetailSheet(
      open: _detailOpen,
      fromRight: side,
      sheet: (context) => data.detail == null
          ? const SizedBox.expand()
          : VideoDetailContent(data: data, onClose: () => _setDetail(false)),
      child: _panel(
        info: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?player,
            VideoWorkRow(
              data: data,
              onDetails: () => _setDetail(true),
              narrow: side,
            ),
          ],
        ),
        phone: !side,
        fixedHeader: player == null,
        controller: player == null ? null : _stackedScroll,
      ),
    );
  }

  Widget _panel({
    Widget? info,
    bool phone = false,
    double horizontal = 16,
    bool fixedHeader = false,
    ScrollController? controller,
  }) {
    final data = widget.data;
    return VideoEpisodePanel(
      key: _episodes,
      playlist: data.playlist,
      current: data.current,
      readUnitIds: data.read,
      downloaded: data.downloaded,
      progress: data.progress,
      onOpen: (at) {
        data.onOpen?.call(at);
        _showPlayer();
      },
      onSwitchLine: (line) => data.onSwitchLine?.call(line),
      info: info,
      phone: phone,
      horizontal: horizontal,
      fixedHeader: fixedHeader,
      controller: controller,
    );
  }
}
