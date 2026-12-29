import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:fluentui_system_icons/fluentui_system_icons.dart' as fsi;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import 'fluent_video_controls.dart';
import 'video_playback.dart';

/// 小窗里一直显示的说明：出错或需要验证。[onRetry] 为 null 时只能回到原窗口。
typedef PipNotice = ({String text, VoidCallback? onRetry});

/// 画中画小窗的控件：平时什么都不显示，鼠标移上来才压暗并显示按钮
/// （docs/design/windows.md §5.9「画中画小窗」）。
class FluentPipControls extends StatefulWidget {
  const FluentPipControls({
    super.key,
    required this.playback,
    required this.onPlayPause,
    required this.onRestore,
    required this.onClose,
    required this.onDrag,
    required this.onVolume,
    required this.volume,
    required this.volumeChanges,
    this.onPrevious,
    this.onNext,
    this.loading = false,
    this.notice,
  });

  final VideoPlayback playback;
  final VoidCallback onPlayPause;

  /// 回到原窗口，播放不变。
  final VoidCallback onRestore;

  /// 暂停并回到原窗口。
  final VoidCallback onClose;

  /// 开始移动窗口。
  final VoidCallback onDrag;
  final ValueChanged<double> onVolume;
  final double volume;
  final Stream<double> volumeChanges;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// 正在打开：黑底和进度环。
  final bool loading;
  final PipNotice? notice;

  @override
  State<FluentPipControls> createState() => _FluentPipControlsState();
}

class _FluentPipControlsState extends State<FluentPipControls> {
  final _focus = FocusNode(debugLabel: 'pip');
  Timer? _hideTimer;
  bool _hovered = false;

  /// 用 Tab 走到按钮上：动鼠标之前一直显示。
  bool _keyboardFocus = false;
  PointerDeviceKind? _pointer;
  late double _latestVolume = widget.volume;
  late final StreamSubscription<double> _volumeSub;

  @override
  void initState() {
    super.initState();
    _volumeSub = widget.volumeChanges.listen((v) => _latestVolume = v);
    // 原来的焦点在播放控件上，已随它一起消失。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _volumeSub.cancel();
    _hideTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _reveal() {
    if (!_hovered || _keyboardFocus) {
      setState(() {
        _hovered = true;
        _keyboardFocus = false;
      });
    }
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), _hide);
  }

  void _hide() {
    _hideTimer?.cancel();
    if (mounted && _hovered) setState(() => _hovered = false);
  }

  void _toggle() {
    if (widget.loading || widget.notice != null) return;
    widget.onPlayPause();
    if (widget.playback.value.playing) {
      widget.playback.pause();
    } else {
      widget.playback.play();
    }
  }

  void _tap() {
    // 触摸没有悬停：先显示按钮，再点才播放 / 暂停。
    if (_pointer == PointerDeviceKind.touch && !_hovered) {
      _reveal();
    } else {
      _toggle();
    }
  }

  void _adjustVolume(int step) {
    _latestVolume = (_latestVolume + step).clamp(0, 100).toDouble();
    widget.onVolume(_latestVolume);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      ...videoShortcuts(
        playback: widget.playback,
        toggle: _toggle,
        adjustVolume: _adjustVolume,
        onFullscreen: widget.onRestore,
        onPrevious: widget.onPrevious,
        onNext: widget.onNext,
      ),
      const SingleActivator(LogicalKeyboardKey.escape): widget.onRestore,
    },
    child: Focus(
      focusNode: _focus,
      onKeyEvent: (_, event) {
        if (!_keyboardFocus &&
            event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.tab) {
          setState(() => _keyboardFocus = true);
        }
        return KeyEventResult.ignored;
      },
      child: ValueListenableBuilder(
        valueListenable: widget.playback,
        builder: (context, state, _) {
          final notice = widget.notice;
          final visible = _hovered || _keyboardFocus;
          final busy = widget.loading || state.buffering;
          return MouseRegion(
            cursor: visible || notice != null
                ? MouseCursor.defer
                : SystemMouseCursors.none,
            onEnter: (_) => _reveal(),
            onHover: (_) => _reveal(),
            onExit: (_) => _hide(),
            child: FluentVideoDarkTheme(
              child: Builder(
                builder: (context) {
                  final resources = f.FluentTheme.of(context).resources;
                  final contrast = MediaQuery.highContrastOf(context);
                  final reduce = MediaQuery.disableAnimationsOf(context);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (widget.loading) const ColoredBox(color: Colors.black),
                      if (notice != null)
                        ColoredBox(
                          key: const ValueKey('pip-notice-scrim'),
                          color: contrast
                              ? resources.solidBackgroundFillColorBase
                              : const Color.fromRGBO(0, 0, 0, .6),
                        )
                      else if (!contrast)
                        FluentVideoMotion(
                          visible: visible,
                          reduce: reduce,
                          slide: false,
                          child: const ColoredBox(
                            key: ValueKey('pip-scrim'),
                            color: Color.fromRGBO(0, 0, 0, .45),
                          ),
                        ),
                      Listener(
                        onPointerDown: (event) => _pointer = event.kind,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _tap,
                          onDoubleTap: widget.onRestore,
                          onPanStart: (_) => widget.onDrag(),
                        ),
                      ),
                      if (notice != null)
                        _notice(context, notice)
                      else ...[
                        if (busy)
                          const Center(
                            child: IgnorePointer(
                              child: SizedBox.square(
                                dimension: 32,
                                child: AppProgressRing(),
                              ),
                            ),
                          ),
                        IgnorePointer(
                          ignoring: !visible,
                          child: ExcludeFocus(
                            excluding: !visible,
                            child: ExcludeSemantics(
                              excluding: !visible,
                              child: FluentVideoMotion(
                                visible: visible,
                                reduce: reduce,
                                slide: false,
                                child: _buttons(
                                  context,
                                  playing: state.playing,
                                  busy: busy,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _buttons(
    BuildContext context, {
    required bool playing,
    required bool busy,
  }) {
    final resources = f.FluentTheme.of(context).resources;
    // 高对比度不压暗画面，按钮自己带实底。
    Widget plate(Widget child) => MediaQuery.highContrastOf(context)
        ? ColoredBox(
            color: resources.solidBackgroundFillColorBase,
            child: child,
          )
        : child;
    Widget button(
      double size,
      String label,
      IconData icon,
      double iconSize,
      VoidCallback onPressed,
    ) => SizedBox.square(
      dimension: size,
      child: AppIconButton(
        label: label,
        icon: Icon(icon, size: iconSize),
        onPressed: onPressed,
      ),
    );
    return IconTheme.merge(
      data: IconThemeData(color: resources.textFillColorPrimary),
      child: fluentVideoButtons(
        resources,
        Stack(
          children: [
            if (!busy)
              Center(
                child: plate(
                  button(
                    48,
                    playing ? context.l10n.pause : context.l10n.play,
                    playing
                        ? fsi.FluentIcons.pause_24_filled
                        : fsi.FluentIcons.play_24_filled,
                    24,
                    _toggle,
                  ),
                ),
              ),
            Positioned(
              top: 8,
              right: 8,
              child: plate(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    button(
                      40,
                      context.l10n.backToWindow,
                      f.WindowsIcons.mini_expand2_mirrored,
                      16,
                      widget.onRestore,
                    ),
                    // 字形占满整格，16 会比旁边的图标大。
                    button(
                      40,
                      context.l10n.close,
                      f.WindowsIcons.chrome_close,
                      12,
                      widget.onClose,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notice(BuildContext context, PipNotice notice) {
    final theme = f.FluentTheme.of(context);
    return Center(
      // 小窗很矮或字号很大时缩小，不溢出。
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              IgnorePointer(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    notice.text,
                    style: theme.typography.body?.copyWith(
                      color: theme.resources.textFillColorPrimary,
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (notice.onRetry case final retry?)
                    AppButton(
                      variant: AppButtonVariant.secondary,
                      onPressed: retry,
                      child: Text(context.l10n.retry),
                    ),
                  AppButton(
                    variant: AppButtonVariant.secondary,
                    onPressed: widget.onRestore,
                    child: Text(context.l10n.backToWindow),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
