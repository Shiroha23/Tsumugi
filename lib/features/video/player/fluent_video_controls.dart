import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:fluentui_system_icons/fluentui_system_icons.dart' as fsi;
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart' show isFullscreen;
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/fluent_control_motion.dart';
import 'video_menu.dart';
import 'video_playback.dart';
import 'video_touch_controls.dart' show formatVideoTime;
import '../../../l10n/l10n.dart';

/// 画面上的控件一律用深色主题，浅色模式下也一样；高对比度跟随系统。
class FluentVideoDarkTheme extends StatelessWidget {
  const FluentVideoDarkTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.highContrastOf(context)) return child;
    if (f.FluentTheme.of(context).brightness == Brightness.dark) return child;
    // 应用的深色主题带着字体与强调色。
    final theme =
        context.findAncestorWidgetOfExactType<f.FluentApp>()?.darkTheme ??
        buildFluentTheme(Brightness.dark, null, false);
    return Theme(
      data: fluentBridge(theme, false),
      child: f.FluentTheme(data: theme, child: child),
    );
  }
}

/// 播放页的快捷键（windows.md §6）；画中画小窗也用它。
Map<ShortcutActivator, VoidCallback> videoShortcuts({
  required VideoPlayback playback,
  required VoidCallback toggle,
  required ValueChanged<int> adjustVolume,
  required VoidCallback onFullscreen,
  VoidCallback? onPrevious,
  VoidCallback? onNext,
}) {
  void seekBy(int seconds) {
    final state = playback.value;
    if (state.duration <= Duration.zero) return;
    final target = (state.position.inMilliseconds + seconds * 1000).clamp(
      0,
      state.duration.inMilliseconds,
    );
    playback.seek(Duration(milliseconds: target));
  }

  return {
    const SingleActivator(LogicalKeyboardKey.space): toggle,
    const SingleActivator(LogicalKeyboardKey.mediaPlayPause): toggle,
    const SingleActivator(LogicalKeyboardKey.mediaPlay): playback.play,
    const SingleActivator(LogicalKeyboardKey.mediaPause): playback.pause,
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () => seekBy(-5),
    const SingleActivator(LogicalKeyboardKey.arrowRight): () => seekBy(5),
    const SingleActivator(LogicalKeyboardKey.arrowUp): () => adjustVolume(5),
    const SingleActivator(LogicalKeyboardKey.arrowDown): () => adjustVolume(-5),
    const SingleActivator(LogicalKeyboardKey.keyJ): () => seekBy(-10),
    const SingleActivator(LogicalKeyboardKey.keyI): () => seekBy(10),
    const SingleActivator(LogicalKeyboardKey.keyF): onFullscreen,
    const SingleActivator(LogicalKeyboardKey.f11): onFullscreen,
    const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): ?onPrevious,
    const SingleActivator(LogicalKeyboardKey.mediaTrackNext): ?onNext,
  };
}

/// 按钮照 WinUI MediaTransportControls 的 AppBarButton：无底色、无边框，
/// 悬停和按下用 subtle 填充；高 40，文字按钮左右 10，图标按钮宽 40。
Widget fluentVideoButtons(f.ResourceDictionary resources, Widget child) {
  final background = WidgetStateProperty.resolveWith<Color>(
    (states) => states.isDisabled
        ? resources.subtleFillColorDisabled
        : states.isPressed
        ? resources.subtleFillColorTertiary
        : states.isHovered
        ? resources.subtleFillColorSecondary
        : resources.subtleFillColorTransparent,
  );
  final foreground = WidgetStateProperty.resolveWith<Color>(
    (states) => states.isDisabled
        ? resources.textFillColorDisabled
        : states.isPressed
        ? resources.textFillColorSecondary
        : resources.textFillColorPrimary,
  );
  const shape = WidgetStatePropertyAll<ShapeBorder>(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4))),
  );
  return f.ButtonTheme.merge(
    data: f.ButtonThemeData(
      defaultButtonStyle: f.ButtonStyle(
        backgroundColor: background,
        foregroundColor: foreground,
        shape: shape,
        padding: const WidgetStatePropertyAll(
          EdgeInsetsDirectional.symmetric(horizontal: 10),
        ),
      ),
      iconButtonStyle: f.ButtonStyle(
        backgroundColor: background,
        foregroundColor: foreground,
        shape: shape,
        iconSize: const WidgetStatePropertyAll(16),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      ),
    ),
    child: child,
  );
}

/// Windows 播放控件：贴着画面底边、没有卡片（windows.md §5.9「播放控件」）。
class FluentVideoControls extends StatefulWidget {
  const FluentVideoControls({
    super.key,
    required this.playback,
    required this.onPlayPause,
    required this.onFullscreen,
    required this.onVolume,
    required this.volume,
    required this.volumeChanges,
    this.onPrevious,
    this.onNext,
    this.onPip,
    this.menus = const [],
    this.fullscreen,
  });

  /// 控件占用的高度：进度条 32、按钮行 40、下边距 8。
  static const height = 80.0;

  final VideoPlayback playback;
  final VoidCallback onPlayPause;
  final VoidCallback onFullscreen;
  final ValueChanged<double> onVolume;
  final double volume;
  final Stream<double> volumeChanges;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// 缩成画中画小窗；为 null 时没有这个按钮。
  final VoidCallback? onPip;
  final List<VideoMenu> menus;

  /// 是否全屏；为 null 时读 media_kit 的全屏状态（全屏路由里的控件为 true）。
  final bool? fullscreen;

  @override
  State<FluentVideoControls> createState() => _FluentVideoControlsState();
}

class _FluentVideoControlsState extends State<FluentVideoControls> {
  final _volumeFlyout = f.FlyoutController();
  bool _hovered = false;
  bool _keyboardFocus = false;
  bool _menuOpen = false;
  double? _scrub;
  Timer? _hideTimer;

  /// 最近一次已知的音量；快捷键以它为基准累加，而不是构建时的 [FluentVideoControls.volume]。
  late double _latestVolume = widget.volume;
  StreamSubscription<double>? _volumeSub;

  @override
  void initState() {
    super.initState();
    _listenVolume();
  }

  @override
  void didUpdateWidget(FluentVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.volume != widget.volume) _latestVolume = widget.volume;
    if (oldWidget.volumeChanges != widget.volumeChanges) {
      _volumeSub?.cancel();
      _listenVolume();
    }
  }

  void _listenVolume() {
    _volumeSub = widget.volumeChanges.listen((v) => _latestVolume = v);
  }

  @override
  void dispose() {
    _volumeSub?.cancel();
    _hideTimer?.cancel();
    _volumeFlyout.dispose();
    super.dispose();
  }

  void _reveal() {
    if (_menuOpen) return;
    if (!_hovered || _keyboardFocus) {
      setState(() {
        _hovered = true;
        _keyboardFocus = false;
      });
    }
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _hovered) setState(() => _hovered = false);
    });
  }

  void _onMenuOpenChanged(bool open) {
    if (!mounted) return;
    setState(() => _menuOpen = open);
    if (open) {
      _hideTimer?.cancel();
    } else {
      _reveal();
    }
  }

  void _adjustVolume(int step) {
    _latestVolume = (_latestVolume + step).clamp(0, 100).toDouble();
    widget.onVolume(_latestVolume);
  }

  void _toggle() {
    widget.onPlayPause();
    if (widget.playback.value.playing) {
      widget.playback.pause();
    } else {
      widget.playback.play();
    }
  }

  Widget _volume(BuildContext context) => f.FlyoutTarget(
    controller: _volumeFlyout,
    child: AppIconButton(
      label: context.l10n.volume,
      icon: const Icon(f.WindowsIcons.volume3, size: 16),
      onPressed: () async {
        _onMenuOpenChanged(true);
        await _volumeFlyout.showFlyout<void>(
          builder: (_) => FluentVideoDarkTheme(
            child: f.FlyoutContent(
              padding: fluentFlyoutPadding,
              // Material Slider 在有界高度里会拉满可用高度；照 WinUI SliderHorizontalHeight 给 32。
              child: SizedBox(
                height: 32,
                width: 160,
                child: StreamBuilder<double>(
                  stream: widget.volumeChanges,
                  initialData: _latestVolume,
                  builder: (context, value) => AppSlider(
                    semanticLabel: context.l10n.volume,
                    value: (value.data ?? _latestVolume).clamp(0, 100),
                    max: 100,
                    onChanged: widget.onVolume,
                  ),
                ),
              ),
            ),
          ),
        );
        _onMenuOpenChanged(false);
      },
    ),
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: videoShortcuts(
      playback: widget.playback,
      toggle: _toggle,
      adjustVolume: _adjustVolume,
      onFullscreen: widget.onFullscreen,
      onPrevious: widget.onPrevious,
      onNext: widget.onNext,
    ),
    child: Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (!_keyboardFocus && event is KeyDownEvent) {
          setState(() => _keyboardFocus = true);
        }
        return KeyEventResult.ignored;
      },
      child: ValueListenableBuilder(
        valueListenable: widget.playback,
        builder: (context, state, _) {
          final visible =
              _menuOpen ||
              _hovered ||
              _keyboardFocus ||
              !state.playing ||
              _scrub != null;
          return MouseRegion(
            cursor: visible ? MouseCursor.defer : SystemMouseCursors.none,
            onEnter: (_) => _reveal(),
            onHover: (_) => _reveal(),
            onExit: (_) {
              if (_menuOpen) return;
              _hideTimer?.cancel();
              if (_hovered) setState(() => _hovered = false);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggle,
                  onDoubleTap: widget.onFullscreen,
                ),
                if (state.buffering)
                  Center(
                    child: IgnorePointer(
                      child: AppProgressRing(
                        color: const f.ResourceDictionary.dark()
                            .textOnAccentFillColorSelectedText,
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: ExcludeFocus(
                      excluding: !visible,
                      child: ExcludeSemantics(
                        excluding: !visible,
                        child: FluentVideoDarkTheme(
                          child: Builder(
                            builder: (context) =>
                                _bottom(context, state, visible),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  /// 底部的压暗与控件；压暗只淡入淡出，控件同时上移。
  Widget _bottom(BuildContext context, VideoPlaybackState state, bool visible) {
    final resources = f.FluentTheme.of(context).resources;
    final contrast = MediaQuery.highContrastOf(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Stack(
      alignment: Alignment.bottomCenter,
      // 压暗比控件高，超出的部分是渐变淡出的上半截，不能裁掉。
      clipBehavior: Clip.none,
      children: [
        // 高对比度下是实底，只铺到控件的高度，不多挡画面。
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          top: contrast ? 0 : null,
          height: contrast ? null : _scrimHeight,
          child: IgnorePointer(
            child: FluentVideoMotion(
              visible: visible,
              reduce: reduce,
              slide: false,
              child: DecoratedBox(
                key: const ValueKey('fluent-video-controls-scrim'),
                decoration: contrast
                    ? BoxDecoration(
                        color: resources.solidBackgroundFillColorBase,
                      )
                    : const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          stops: [0, .5, 1],
                          colors: [
                            Color.fromRGBO(0, 0, 0, .75),
                            Color.fromRGBO(0, 0, 0, .55),
                            Color.fromRGBO(0, 0, 0, 0),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
        FluentVideoMotion(
          visible: visible,
          reduce: reduce,
          child: IconTheme.merge(
            data: IconThemeData(color: resources.textFillColorPrimary),
            child: fluentVideoButtons(resources, _controls(context, state)),
          ),
        ),
      ],
    );
  }

  static const _scrimHeight = 160.0;

  Widget _controls(BuildContext context, VideoPlaybackState state) {
    final theme = f.FluentTheme.of(context);
    final duration = state.duration.inMilliseconds.toDouble();
    final position = (_scrub ?? state.position.inMilliseconds.toDouble()).clamp(
      0.0,
      duration > 0 ? duration : double.infinity,
    );
    final time = formatVideoTime(Duration(milliseconds: position.round()));
    final fullscreen = widget.fullscreen ?? isFullscreen(context);
    final slider = AppSlider(
      semanticLabel: context.l10n.playbackProgress,
      max: duration > 0 ? duration : 1,
      value: duration > 0 ? position : 0,
      onChanged: duration <= 0
          ? null
          : (value) => setState(() => _scrub = value),
      onChangeEnd: duration <= 0
          ? null
          : (value) {
              widget.playback.seek(Duration(milliseconds: value.round()));
              setState(() => _scrub = null);
            },
    );
    Widget icon(
      String label,
      IconData icon,
      VoidCallback? onPressed, {
      double size = 16,
    }) => SizedBox.square(
      dimension: _button,
      child: AppIconButton(
        label: label,
        icon: Icon(icon, size: size),
        onPressed: onPressed,
      ),
    );
    return Column(
      key: const ValueKey('fluent-video-controls-surface'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          // 轨道两端在滑块控件里各缩进 10，合起来离画面边 20。
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: SizedBox(
            height: 32,
            child: MediaQuery.highContrastOf(context)
                ? slider
                : f.SliderTheme.merge(
                    data: const f.SliderThemeData(
                      inactiveColor: WidgetStatePropertyAll(
                        Color.fromRGBO(255, 255, 255, .4),
                      ),
                    ),
                    child: slider,
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: LayoutBuilder(
            builder: (context, box) {
              // 画面宽 < 640（按钮行左右各让出 12）。
              final compact = box.maxWidth + 24 < 640;
              return SizedBox(
                height: _button,
                child: Row(
                  children: [
                    icon(
                      state.playing ? context.l10n.pause : context.l10n.play,
                      state.playing
                          ? fsi.FluentIcons.pause_20_filled
                          : fsi.FluentIcons.play_20_filled,
                      _toggle,
                      size: 20,
                    ),
                    icon(
                      context.l10n.previousEpisode,
                      fsi.FluentIcons.previous_16_filled,
                      widget.onPrevious,
                    ),
                    icon(
                      context.l10n.nextEpisode,
                      fsi.FluentIcons.next_16_filled,
                      widget.onNext,
                    ),
                    SizedBox.square(
                      dimension: _button,
                      child: _volume(context),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          duration > 0
                              ? '$time / ${formatVideoTime(state.duration)}'
                              : time,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.caption?.copyWith(
                            color: theme.resources.textFillColorPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    if (!compact)
                      for (final menu in widget.menus)
                        _FluentVideoMenuButton(
                          menu: menu,
                          onOpenChanged: _onMenuOpenChanged,
                        )
                    else if (widget.menus.isNotEmpty)
                      _FluentVideoMoreButton(
                        menus: widget.menus,
                        onOpenChanged: _onMenuOpenChanged,
                      ),
                    if (widget.onPip case final onPip?)
                      icon(
                        context.l10n.pictureInPicture,
                        f.WindowsIcons.mini_contract2_mirrored,
                        onPip,
                      ),
                    // 照 MediaTransportControls：全屏时换成 BackToWindow（E73F）。
                    icon(
                      fullscreen
                          ? context.l10n.exitFullScreen
                          : context.l10n.fullScreen,
                      fullscreen
                          ? f.WindowsIcons.back_to_window
                          : f.WindowsIcons.full_screen,
                      widget.onFullscreen,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  static const _button = 40.0;
}

class _FluentVideoMenuButton extends StatelessWidget {
  const _FluentVideoMenuButton({
    required this.menu,
    required this.onOpenChanged,
  });

  final VideoMenu menu;
  final ValueChanged<bool> onOpenChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    width: menu.icon == null ? null : 40,
    child: AppMenuButton<VoidCallback>(
      tooltip: menu.label,
      onOpenChanged: onOpenChanged,
      onSelected: (select) => select(),
      items: menu.items,
      icon: menu.icon == null ? null : Icon(menu.icon, size: 16),
      child: menu.icon == null ? Text(menu.text) : null,
    ),
  );
}

/// 画面窄时的「更多」：先选字幕、清晰度或倍速，再在同一处打开它的菜单。
class _FluentVideoMoreButton extends StatelessWidget {
  const _FluentVideoMoreButton({
    required this.menus,
    required this.onOpenChanged,
  });

  final List<VideoMenu> menus;
  final ValueChanged<bool> onOpenChanged;

  Future<void> _open(BuildContext context) async {
    final trigger = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromSize(
      trigger.localToGlobal(Offset.zero, ancestor: overlay) & trigger.size,
      overlay.size,
    );
    onOpenChanged(true);
    try {
      final menu = await showAppMenu<VideoMenu>(
        context: context,
        position: position,
        items: [
          for (final menu in menus)
            AppMenuItem(value: menu, label: '${menu.label} · ${menu.text}'),
        ],
      );
      if (menu == null || !context.mounted) return;
      final select = await showAppMenu<VoidCallback>(
        context: context,
        position: position,
        items: menu.items,
      );
      select?.call();
    } finally {
      onOpenChanged(false);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 40,
    child: AppIconButton(
      label: context.l10n.more,
      icon: const Icon(f.WindowsIcons.more, size: 16),
      onPressed: () => _open(context),
    ),
  );
}

/// 控件与压暗的淡入淡出（windows.md §7「视频播放控件卡片」）。
class FluentVideoMotion extends StatefulWidget {
  const FluentVideoMotion({
    super.key,
    required this.visible,
    required this.reduce,
    this.slide = true,
    required this.child,
  });

  final bool visible;
  final bool reduce;

  /// 出现时上移 50。
  final bool slide;
  final Widget child;

  @override
  State<FluentVideoMotion> createState() => _FluentVideoMotionState();
}

class _FluentVideoMotionState extends State<FluentVideoMotion>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    value: 1,
    animationBehavior: AnimationBehavior.preserve,
  );
  late var _opacity = Tween<double>(
    begin: widget.visible ? 1 : 0,
    end: widget.visible ? 1 : 0,
  );
  var _offset = Tween<double>(begin: 0, end: 0);

  @override
  void didUpdateWidget(FluentVideoMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible &&
        widget.reduce == oldWidget.reduce) {
      return;
    }
    final opacity = _opacity.evaluate(_progress);
    final offset = _offset.evaluate(_progress);
    _opacity = Tween(begin: opacity, end: widget.visible ? 1 : 0);
    _offset = widget.reduce || !widget.slide
        ? Tween(begin: 0, end: 0)
        : widget.visible
        ? Tween(begin: opacity == 0 ? 50 : offset, end: 0)
        : Tween(begin: offset, end: offset);
    _progress.duration = widget.reduce
        ? fluentControlFadeDuration
        : Duration(milliseconds: widget.visible ? 300 : 700);
    _progress.forward(from: 0);
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    child: widget.child,
    builder: (context, child) => Opacity(
      opacity: _opacity.evaluate(_progress),
      child: Transform.translate(
        offset: Offset(0, _offset.evaluate(_progress)),
        child: child,
      ),
    ),
  );
}
