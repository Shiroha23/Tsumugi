import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:fluentui_system_icons/fluentui_system_icons.dart' as fsi;
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart' show isFullscreen;
import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/fluent_control_motion.dart';
import 'video_playback.dart';
import 'video_touch_controls.dart' show formatVideoTime;
import '../../../l10n/l10n.dart';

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
    this.subtitle,
    this.options = const [],
    this.subtitleBuilder,
    this.optionsBuilder,
    this.fullscreen,
  });

  final VideoPlayback playback;
  final VoidCallback onPlayPause;
  final VoidCallback onFullscreen;
  final ValueChanged<double> onVolume;
  final double volume;
  final Stream<double> volumeChanges;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final Widget? subtitle;
  final List<Widget> options;
  final Widget? Function(ValueChanged<bool> onMenuOpenChanged)? subtitleBuilder;
  final List<Widget> Function(ValueChanged<bool> onMenuOpenChanged)?
  optionsBuilder;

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

  void _seekBy(int seconds) {
    final state = widget.playback.value;
    if (state.duration <= Duration.zero) return;
    final target = (state.position.inMilliseconds + seconds * 1000).clamp(
      0,
      state.duration.inMilliseconds,
    );
    widget.playback.seek(Duration(milliseconds: target));
  }

  Widget _volume() => f.FlyoutTarget(
    controller: _volumeFlyout,
    child: AppIconButton(
      label: context.l10n.volume,
      icon: const Icon(f.WindowsIcons.volume3, size: 16),
      onPressed: () => _volumeFlyout.showFlyout(
        builder: (context) => f.FlyoutContent(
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
    ),
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.space): _toggle,
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause): _toggle,
      const SingleActivator(LogicalKeyboardKey.mediaPlay): widget.playback.play,
      const SingleActivator(LogicalKeyboardKey.mediaPause):
          widget.playback.pause,
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekBy(-5),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekBy(5),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _adjustVolume(5),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
          _adjustVolume(-5),
      const SingleActivator(LogicalKeyboardKey.keyJ): () => _seekBy(-10),
      const SingleActivator(LogicalKeyboardKey.keyI): () => _seekBy(10),
      const SingleActivator(LogicalKeyboardKey.keyF): widget.onFullscreen,
      const SingleActivator(LogicalKeyboardKey.f11): widget.onFullscreen,
      const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious):
          ?widget.onPrevious,
      const SingleActivator(LogicalKeyboardKey.mediaTrackNext): ?widget.onNext,
    },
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
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: ExcludeFocus(
                      excluding: !visible,
                      child: ExcludeSemantics(
                        excluding: !visible,
                        child: _FluentVideoCardMotion(
                          visible: visible,
                          reduce: MediaQuery.disableAnimationsOf(context),
                          child: _bar(context, state),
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

  /// 卡片里的按钮照 WinUI MediaTransportControls 的 AppBarButton：无底色、无边框，
  /// 悬停和按下用 subtle 填充；高 32，文字按钮左右 10，图标按钮宽 40。
  static Widget _subtleButtons(f.ResourceDictionary resources, Widget child) {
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
          : resources.textFillColorPrimary,
    );
    const shape = WidgetStatePropertyAll<ShapeBorder>(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    );
    return f.ButtonTheme.merge(
      data: f.ButtonThemeData(
        defaultButtonStyle: f.ButtonStyle(
          backgroundColor: background,
          foregroundColor: foreground,
          shape: shape,
          padding: const WidgetStatePropertyAll(
            EdgeInsetsDirectional.fromSTEB(10, 5, 10, 6),
          ),
        ),
        iconButtonStyle: f.ButtonStyle(
          backgroundColor: background,
          foregroundColor: foreground,
          shape: shape,
          iconSize: const WidgetStatePropertyAll(16),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
        ),
      ),
      child: child,
    );
  }

  Widget _bar(BuildContext context, VideoPlaybackState state) {
    final theme = f.FluentTheme.of(context);
    final duration = state.duration.inMilliseconds.toDouble();
    final position = (_scrub ?? state.position.inMilliseconds.toDouble()).clamp(
      0.0,
      duration,
    );
    final transport = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        AppIconButton(
          label: context.l10n.previousEpisode,
          icon: const Icon(fsi.FluentIcons.previous_16_filled, size: 16),
          onPressed: widget.onPrevious,
        ),
        f.FilledButton(
          style: const f.ButtonStyle(
            shape: WidgetStatePropertyAll(CircleBorder()),
            padding: WidgetStatePropertyAll(EdgeInsets.zero),
          ),
          onPressed: _toggle,
          child: SizedBox.square(
            dimension: 40,
            child: Icon(
              state.playing
                  ? fsi.FluentIcons.pause_16_filled
                  : fsi.FluentIcons.play_16_filled,
              size: 16,
              semanticLabel: state.playing
                  ? context.l10n.pause
                  : context.l10n.play,
            ),
          ),
        ),
        AppIconButton(
          label: context.l10n.nextEpisode,
          icon: const Icon(fsi.FluentIcons.next_16_filled, size: 16),
          onPressed: widget.onNext,
        ),
      ],
    );
    final fullscreen = widget.fullscreen ?? isFullscreen(context);
    final options = [
      ...widget.options,
      ...?widget.optionsBuilder?.call(_onMenuOpenChanged),
      _volume(),
      // 照 MediaTransportControls：全屏时换成 BackToWindow（E73F）。
      AppIconButton(
        label: fullscreen
            ? context.l10n.exitFullScreen
            : context.l10n.fullScreen,
        icon: Icon(
          fullscreen
              ? f.WindowsIcons.back_to_window
              : f.WindowsIcons.full_screen,
          size: 16,
        ),
        onPressed: widget.onFullscreen,
      ),
    ];
    final subtitle =
        widget.subtitleBuilder?.call(_onMenuOpenChanged) ?? widget.subtitle;
    final isContrast = MediaQuery.highContrastOf(context);
    final light = theme.brightness == Brightness.light && !isContrast;
    final resources = light || isContrast
        ? theme.resources
        : const f.ResourceDictionary.dark();
    final content = Padding(
      key: const ValueKey('fluent-video-controls-surface'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: resources.textFillColorPrimary),
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                spacing: 12,
                children: [
                  Text(
                    formatVideoTime(Duration(milliseconds: position.round())),
                    style: theme.typography.caption?.copyWith(
                      color: resources.textFillColorPrimary,
                    ),
                  ),
                  Expanded(
                    child: AppSlider(
                      semanticLabel: context.l10n.playbackProgress,
                      max: duration > 0 ? duration : 1,
                      value: position,
                      onChanged: duration <= 0
                          ? null
                          : (value) => setState(() => _scrub = value),
                      onChangeEnd: duration <= 0
                          ? null
                          : (value) {
                              widget.playback.seek(
                                Duration(milliseconds: value.round()),
                              );
                              setState(() => _scrub = null);
                            },
                    ),
                  ),
                  Text(
                    formatVideoTime(state.duration),
                    style: theme.typography.caption?.copyWith(
                      color: resources.textFillColorPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (constraints.maxWidth < 580)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [transport, ?subtitle, ...options],
                )
              else
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: subtitle,
                        ),
                      ),
                      transport,
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          spacing: 4,
                          children: options,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final corners = BorderRadius.circular(8);
    if (light) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: const Color.fromRGBO(249, 249, 249, .92),
          borderRadius: corners,
          boxShadow: const [
            BoxShadow(
              color: Color.fromRGBO(0, 0, 0, .25),
              offset: Offset(0, 8),
              blurRadius: 24,
            ),
          ],
        ),
        child: IconTheme.merge(
          data: IconThemeData(color: resources.textFillColorPrimary),
          child: _subtleButtons(resources, content),
        ),
      );
    }
    return f.FluentTheme(
      data: isContrast
          ? theme
          : f.FluentThemeData(
              brightness: Brightness.dark,
              resources: resources,
              accentColor: theme.accentColor,
            ),
      child: f.Acrylic(
        tint: resources.solidBackgroundFillColorBase,
        fallbackColor: resources.solidBackgroundFillColorBase,
        shape: RoundedRectangleBorder(borderRadius: corners),
        child: _subtleButtons(resources, content),
      ),
    );
  }
}

class _FluentVideoCardMotion extends StatefulWidget {
  const _FluentVideoCardMotion({
    required this.visible,
    required this.reduce,
    required this.child,
  });

  final bool visible;
  final bool reduce;
  final Widget child;

  @override
  State<_FluentVideoCardMotion> createState() => _FluentVideoCardMotionState();
}

class _FluentVideoCardMotionState extends State<_FluentVideoCardMotion>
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
  void didUpdateWidget(_FluentVideoCardMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible &&
        widget.reduce == oldWidget.reduce) {
      return;
    }
    final opacity = _opacity.evaluate(_progress);
    final offset = _offset.evaluate(_progress);
    _opacity = Tween(begin: opacity, end: widget.visible ? 1 : 0);
    _offset = widget.reduce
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
