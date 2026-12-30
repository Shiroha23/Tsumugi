import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/platform_style.dart';
import '../../common/cupertino_media_controls.dart';
import 'cupertino_video_controls.dart';
import 'material_video_controls.dart';
import 'video_levels.dart';
import 'video_menu.dart';
import 'video_playback.dart';
import '../../../l10n/l10n.dart';

/// `m:ss`，一小时以上为 `h:mm:ss`。
String formatVideoTime(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// Android / iOS 的触控控件（architecture §5.2「控件」），叠在不带控件的 `Video` 上。
///
/// 单击显示 / 隐藏；双击播放 / 暂停；横向拖动定位（松手才 seek）；长按临时 [boostRate] 倍速；
/// 全屏时上下滑动调节，左半边亮度、右半边音量。
class VideoTouchControls extends StatefulWidget {
  const VideoTouchControls({
    super.key,
    required this.playback,
    required this.onToggleFullscreen,
    this.fullscreen = false,
    this.loading = false,
    this.onBack,
    this.onLeave,
    this.onPlayPause,
    this.title,
    this.subtitle,
    this.onPrevious,
    this.onNext,
    this.subtitles,
    this.menus = const [],
    this.inlineMenus = const [],
    this.more,
    this.onEpisodes,
    this.hideAfter = const Duration(seconds: 3),
    this.boostRate = 2,
    this.dragSpan = const Duration(seconds: 90),
    this.levels,
  });

  final VideoPlayback playback;
  final VoidCallback onToggleFullscreen;

  /// 在用户发出播放或暂停命令时调用。
  final VoidCallback? onPlayPause;
  final bool fullscreen;

  /// 加载中：不响应手势、不显示底栏；全屏时仍显示顶栏（返回）。
  final bool loading;

  /// 全屏顶栏的返回按钮。
  final VoidCallback? onBack;

  /// 不全屏时画面上方的返回按钮；为 null 时画面上方没有按钮。
  final VoidCallback? onLeave;
  final String? title;

  /// 标题下的集数。
  final String? subtitle;

  /// 上一集、下一集；没有时为 null。
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// 全屏时的字幕菜单：iOS 在底部控件条里，安卓在顶栏；没有字幕时为 null。
  final VideoMenu? subtitles;

  /// 全屏顶栏右侧直接显示当前值的菜单（倍速，iOS 另有清晰度）。
  final List<VideoMenu> menus;

  /// 不全屏时画面上方右侧的菜单（字幕、「更多」）。
  final List<VideoMenu> inlineMenus;

  /// 安卓全屏顶栏的「⋮」；没有内容时为 null。
  final VideoMenu? more;

  /// 安卓全屏顶栏的「选集」；为 null 时没有。
  final ValueChanged<BuildContext>? onEpisodes;

  /// 播放中无操作多久后自动隐藏。
  final Duration hideAfter;
  final double boostRate;

  /// 横向拖过整个宽度对应的时长（不超过视频时长）。
  final Duration dragSpan;

  /// 亮度与音量；为 null 时没有上下滑动的手势。
  final VideoLevels? levels;

  @override
  State<VideoTouchControls> createState() => _VideoTouchControlsState();
}

class _VideoTouchControlsState extends State<VideoTouchControls> {
  bool _visible = true;
  Timer? _hideTimer;

  /// 菜单开着：控件留着，收起后重新计时。
  bool _menuOpen = false;

  /// 横向拖动：起点与目标位置。
  Duration? _dragFrom;
  Duration? _dragTarget;
  double _dragDx = 0;

  /// 进度条拖动中的位置（秒）。
  double? _scrub;

  /// 上下滑动：正在调的是哪一项，以及起点（读到之前为 null）和滑过的比例。
  VideoLevel? _level;
  double? _levelFrom;
  double _levelDelta = 0;

  /// 已经发给系统的百分比，相同时不重复发。
  int? _levelSent;

  /// 正在显示的数值，0–1；不在调节中时为 null。
  double? get _levelValue => switch (_levelFrom) {
    final from? when _level != null => (from + _levelDelta).clamp(0.0, 1.0),
    _ => null,
  };

  /// 最近一次调节的结果，提示淡出时用。
  VideoLevel _lastLevel = VideoLevel.brightness;
  double _lastValue = 0;

  /// 控件是否显示：调亮度与音量时让出画面。
  bool get _shown => _visible && _levelValue == null;

  /// 长按倍速前的倍速；为 null 时不在长按中。
  double? _boostFrom;

  VideoPlayback get _playback => widget.playback;

  @override
  void initState() {
    super.initState();
    _wasPlaying = _playback.value.playing;
    _playback.addListener(_onPlayback);
    _scheduleHide();
  }

  @override
  void didUpdateWidget(VideoTouchControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback.removeListener(_onPlayback);
      widget.playback.addListener(_onPlayback);
    }
    // 手势被撤掉时不会再收到结束的回调。
    if (_level != null && (widget.loading || !widget.fullscreen)) _endLevel();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _playback.removeListener(_onPlayback);
    super.dispose();
  }

  bool _wasPlaying = false;

  void _onPlayback() {
    final playing = _playback.value.playing;
    if (playing != _wasPlaying) {
      _wasPlaying = playing;
      // 暂停时控件保持当前状态；开始播放时重新计时。
      if (playing) {
        _scheduleHide();
      } else {
        _hideTimer?.cancel();
      }
    }
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_visible || _menuOpen || !_playback.value.playing) return;
    _hideTimer = Timer(widget.hideAfter, () {
      if (!mounted || _scrub != null) return;
      // 读屏逐项浏览比自动隐藏慢，控件一隐藏，打开着的菜单也读不到了。
      if (MediaQuery.accessibleNavigationOf(context)) return;
      setState(() => _visible = false);
    });
  }

  void _onMenuOpenChanged(bool open) {
    _menuOpen = open;
    if (mounted) _scheduleHide();
  }

  /// 控件上的操作：保持显示并重新计时。
  void _touch() {
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _onTap() {
    setState(() => _visible = !_visible);
    _scheduleHide();
  }

  void _playOrPause() {
    widget.onPlayPause?.call();
    if (_playback.value.playing) {
      _playback.pause();
    } else {
      _playback.play();
    }
  }

  void _onDragStart(DragStartDetails _) {
    final state = _playback.value;
    if (state.duration <= Duration.zero) return; // 直播等无时长的流
    setState(() {
      _dragFrom = state.position;
      _dragTarget = state.position;
      _dragDx = 0;
    });
  }

  void _onDragUpdate(DragUpdateDetails details, double width) {
    final from = _dragFrom;
    if (from == null || width <= 0) return;
    final duration = _playback.value.duration;
    _dragDx += details.delta.dx;
    final span = widget.dragSpan < duration ? widget.dragSpan : duration;
    final offset = span * (_dragDx / width);
    var target = from + offset;
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;
    setState(() => _dragTarget = target);
  }

  void _onDragEnd([Object? _]) {
    final target = _dragTarget;
    final from = _dragFrom;
    setState(() {
      _dragFrom = null;
      _dragTarget = null;
      _dragDx = 0;
    });
    if (target != null && from != null && target != from) {
      _playback.seek(target);
    }
  }

  /// 屏幕上下边缘留给系统：下拉通知、呼出系统栏与返回主屏幕。
  static const _edge = 32.0;

  /// 手指按下的位置；识别为滑动时手指已经移开一段。
  Offset _levelDown = Offset.zero;

  void _onLevelStart(Size size) {
    final insets = MediaQuery.systemGestureInsetsOf(context);
    final at = _levelDown;
    if (at.dy < max(_edge, insets.top) ||
        at.dy > size.height - max(_edge, insets.bottom)) {
      return;
    }
    // 左右按屏幕位置分，不随文字方向变。
    final level = at.dx < size.width / 2
        ? VideoLevel.brightness
        : VideoLevel.volume;
    _level = level;
    _levelFrom = null;
    _levelDelta = 0;
    _levelSent = null;
    final gesture = ++_levelGesture;
    widget.levels!.read(level).then((value) {
      if (!mounted || gesture != _levelGesture || value == null) return;
      setState(() => _levelFrom = value);
      _levelSent = (value * 100).round();
      _sendLevel();
    }).ignore();
  }

  int _levelGesture = 0;

  void _onLevelUpdate(DragUpdateDetails details, Size size) {
    if (_level == null || size.height <= 0) return;
    final before = _levelDelta;
    var next = before - details.delta.dy / size.height;
    // 到头后往回滑立刻有反应。
    if (_levelFrom case final from?) next = next.clamp(-from, 1 - from);
    setState(() => _levelDelta = next);
    _sendLevel();
  }

  void _sendLevel() {
    final value = _levelValue;
    if (value == null) return;
    final percent = (value * 100).round();
    if (percent == _levelSent) return;
    _levelSent = percent;
    widget.levels!.write(_level!, percent / 100).ignore();
  }

  void _onLevelEnd([Object? _]) {
    if (_level == null) return;
    setState(_endLevel);
    _scheduleHide();
  }

  void _endLevel() {
    if (_levelValue case final value?) {
      _lastLevel = _level!;
      _lastValue = value;
    }
    _levelGesture++;
    _level = null;
    _levelFrom = null;
  }

  void _onLongPressStart(LongPressStartDetails _) {
    final state = _playback.value;
    if (!state.playing || state.rate >= widget.boostRate) return;
    setState(() => _boostFrom = state.rate);
    _playback.setRate(widget.boostRate);
  }

  void _onLongPressEnd([Object? _]) {
    final from = _boostFrom;
    if (from == null) return;
    setState(() => _boostFrom = null);
    _playback.setRate(from);
  }

  @override
  Widget build(BuildContext context) {
    final state = _playback.value;
    final loading = widget.loading;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final size = constraints.biggest;
        final levels = widget.levels != null && widget.fullscreen && !loading;
        return Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              label: loading
                  ? null
                  : (_visible
                        ? context.l10n.hidePlayerControls
                        : context.l10n.showPlayerControls),
              child: GestureDetector(
                key: const ValueKey('video-gesture-area'),
                behavior: HitTestBehavior.opaque,
                onTap: loading ? null : _onTap,
                onDoubleTap: loading ? null : _playOrPause,
                onHorizontalDragStart: loading ? null : _onDragStart,
                onHorizontalDragUpdate: loading
                    ? null
                    : (d) => _onDragUpdate(d, width),
                onHorizontalDragEnd: loading ? null : _onDragEnd,
                onHorizontalDragCancel: loading ? null : _onDragEnd,
                onLongPressStart: loading ? null : _onLongPressStart,
                onLongPressEnd: loading ? null : _onLongPressEnd,
                onLongPressCancel: loading ? null : _onLongPressEnd,
                // 读屏的滚动手势不调亮度与音量。
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onVerticalDragDown: levels
                      ? (d) => _levelDown = d.localPosition
                      : null,
                  onVerticalDragStart: levels
                      ? (_) => _onLevelStart(size)
                      : null,
                  onVerticalDragUpdate: levels
                      ? (d) => _onLevelUpdate(d, size)
                      : null,
                  onVerticalDragEnd: levels ? _onLevelEnd : null,
                  onVerticalDragCancel: levels ? _onLevelEnd : null,
                ),
              ),
            ),
            // 控件显示时，加载指示器在暂停按钮里。
            if (!loading && state.buffering && !_visible)
              const Center(
                child: IgnorePointer(
                  child: AppProgressRing(color: Colors.white),
                ),
              ),
            if (material)
              ..._materialLayers(state)
            else
              ..._cupertinoLayers(state),
            if (_dragTarget case final target?)
              Center(
                child: IgnorePointer(
                  child: _Badge(
                    key: const ValueKey('video-seek-indicator'),
                    text:
                        '${formatVideoTime(target)} / ${formatVideoTime(state.duration)}',
                    large: true,
                  ),
                ),
              ),
            if (material)
              if (_levelValue case final value?)
                _levelBadge(_level!, value, material: true)
              else
                const SizedBox.shrink()
            else if (widget.levels != null && widget.fullscreen)
              CupertinoControlsFade(
                visible: _levelValue != null,
                keepAlive: AppNativeControls.of(context),
                child: _levelBadge(
                  _level ?? _lastLevel,
                  _levelValue ?? _lastValue,
                  material: false,
                ),
              ),
            if (_boostFrom != null)
              Align(
                alignment: const Alignment(0, -0.7),
                child: IgnorePointer(
                  child: _Badge(
                    key: const ValueKey('video-boost-indicator'),
                    text: context.l10n.boostingSpeed(
                      _rateLabel(widget.boostRate),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 安卓：控件显示时整个画面压暗，按钮与进度条在上面；加载中只有上方的按钮。
  List<Widget> _materialLayers(VideoPlaybackState state) {
    final loading = widget.loading;
    final scrub = _scrub;
    return [
      if (!loading)
        IgnorePointer(
          child: AppFade(
            visible: _shown,
            child: const ColoredBox(color: Color(0x59000000)),
          ),
        ),
      if (!loading)
        AppFade(
          // 横向拖动定位时画面中央显示目标时间。
          visible: _shown && _dragTarget == null,
          child: VideoOverlayTheme(
            child: MaterialVideoControls(
              state: state,
              position: scrub == null
                  ? state.position
                  : Duration(milliseconds: (scrub * 1000).round()),
              fullscreen: widget.fullscreen,
              onPlayPause: () {
                _touch();
                _playOrPause();
              },
              onPrevious: widget.onPrevious,
              onNext: widget.onNext,
              onScrub: _onScrub,
              onSeek: _onSeek,
              onToggleFullscreen: () {
                _touch();
                widget.onToggleFullscreen();
              },
            ),
          ),
        ),
      if (widget.fullscreen || widget.onLeave != null)
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: AppFade(
            visible: _shown || loading,
            child: VideoOverlayTheme(
              child: widget.fullscreen
                  ? MaterialVideoTopBar(
                      title: widget.title ?? '',
                      subtitle: widget.subtitle ?? '',
                      onBack: widget.onBack,
                      menus: [?widget.subtitles, ...widget.menus],
                      onEpisodes: widget.onEpisodes,
                      more: widget.more,
                      onMenuOpenChanged: _onMenuOpenChanged,
                    )
                  : MaterialVideoInlineBar(
                      onBack: widget.onLeave!,
                      menus: widget.inlineMenus,
                      onMenuOpenChanged: _onMenuOpenChanged,
                    ),
            ),
          ),
        ),
    ];
  }

  /// iOS：压暗 30%；系统玻璃用 clear 变体时按 HIG 为 35%。
  List<Widget> _cupertinoLayers(VideoPlaybackState state) {
    final loading = widget.loading;
    final scrub = _scrub;
    // 玻璃是原生视图，隐藏时留着。
    final keepAlive = AppNativeControls.of(context);
    return [
      if (!loading) ...[
        IgnorePointer(
          child: CupertinoControlsFade(
            visible: _shown,
            child: SizedBox.expand(
              child: CupertinoControlsOpacity(
                child: ColoredBox(
                  color: Color(keepAlive ? 0x59000000 : 0x4D000000),
                ),
              ),
            ),
          ),
        ),
        CupertinoControlsFade(
          // 横向拖动定位时画面中央显示目标时间。
          visible: _shown && _dragTarget == null,
          keepAlive: keepAlive,
          child: CupertinoVideoControls(
            state: state,
            position: scrub == null
                ? state.position
                : Duration(milliseconds: (scrub * 1000).round()),
            fullscreen: widget.fullscreen,
            onPlayPause: () {
              _touch();
              _playOrPause();
            },
            onPrevious: widget.onPrevious,
            onNext: widget.onNext,
            onScrub: _onScrub,
            onSeek: _onSeek,
            onEnterFullscreen: () {
              _touch();
              widget.onToggleFullscreen();
            },
            subtitles: widget.subtitles,
            onMenuOpenChanged: _onMenuOpenChanged,
          ),
        ),
      ],
      if (widget.fullscreen)
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: CupertinoControlsFade(
            visible: _shown || loading,
            keepAlive: keepAlive,
            child: CupertinoVideoTopBar(
              title: widget.title ?? '',
              subtitle: widget.subtitle ?? '',
              onClose: widget.onBack,
              menus: widget.menus,
              onMenuOpenChanged: _onMenuOpenChanged,
            ),
          ),
        )
      else if (widget.onLeave case final onLeave?)
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: CupertinoControlsFade(
            visible: _shown || loading,
            keepAlive: keepAlive,
            child: CupertinoVideoInlineBar(
              onBack: onLeave,
              menus: widget.inlineMenus,
              onMenuOpenChanged: _onMenuOpenChanged,
            ),
          ),
        ),
    ];
  }

  Widget _levelBadge(
    VideoLevel level,
    double value, {
    required bool material,
  }) => Align(
    alignment: const Alignment(0, -0.7),
    child: IgnorePointer(
      child: _LevelBadge(
        key: const ValueKey('video-level-indicator'),
        level: level,
        value: value,
        material: material,
      ),
    ),
  );

  void _onScrub(Duration at) {
    _hideTimer?.cancel();
    setState(() => _scrub = at.inMilliseconds / 1000);
  }

  void _onSeek(Duration at) {
    setState(() => _scrub = null);
    _playback.seek(at);
    _scheduleHide();
  }
}

String _rateLabel(double rate) =>
    rate == rate.roundToDouble() ? '${rate.toInt()}x' : '${rate}x';

/// 图标加一条横条；调节时放在上方，不挡画面中间。
/// Android 的外观同 [_Badge]，iOS 为玻璃胶囊（ios.md §5.20「上下滑动」）。
class _LevelBadge extends StatelessWidget {
  const _LevelBadge({
    super.key,
    required this.level,
    required this.value,
    required this.material,
  });

  final VideoLevel level;
  final double value;
  final bool material;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (icon, label) = switch (level) {
      VideoLevel.brightness => (
        material ? Icons.brightness_6 : Icons.light_mode_rounded,
        l10n.brightness,
      ),
      VideoLevel.volume when value == 0 => (
        material ? Icons.volume_off : Icons.volume_off_rounded,
        l10n.volume,
      ),
      VideoLevel.volume => (
        material ? Icons.volume_up : Icons.volume_up_rounded,
        l10n.volume,
      ),
    };
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Icon(icon, size: 20, color: Colors.white),
          SizedBox(
            width: 120,
            height: 4,
            child: DecoratedBox(
              decoration: const ShapeDecoration(
                color: Color(0x4DFFFFFF),
                shape: StadiumBorder(),
              ),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: value,
                child: const DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Colors.white,
                    shape: StadiumBorder(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      label: label,
      value: '${(value * 100).round()}%',
      child: material
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xAA000000),
                borderRadius: BorderRadius.circular(8),
              ),
              child: content,
            )
          // 调节时没有压暗层，用阅读器那种着色的玻璃。
          : CupertinoGlass(style: CupertinoGlassStyle.dark, child: content),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.text, this.large = false});

  final String text;
  final bool large;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xAA000000),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: large ? 16 : 12,
        vertical: large ? 10 : 6,
      ),
      child: Text(
        text,
        style: TextStyle(color: Colors.white, fontSize: large ? 20 : 14),
      ),
    ),
  );
}
