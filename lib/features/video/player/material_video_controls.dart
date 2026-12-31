import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/webview/providers.dart';
import '../../../shared/source_error_text.dart';
import '../../common/cupertino_media_controls.dart';
import '../../../shared/ui/native/native_source_error.dart';
import '../../../shared/ui/native/native_ui.dart';
import 'video_menu.dart';
import 'video_playback.dart';
import 'video_touch_controls.dart' show formatVideoTime;
import '../../../l10n/l10n.dart';

/// 视频浮层固定用深色方案（docs/design/android.md §5.9）。
class VideoOverlayTheme extends StatelessWidget {
  const VideoOverlayTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: appThemeOf(context, Brightness.dark), // 滑块与水波需要 Material；全屏时外面不一定有。
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// 画面上的按钮与进度条（画板 A1-21、横屏 A2-17），要放在 [VideoOverlayTheme] 里。
class MaterialVideoControls extends StatelessWidget {
  const MaterialVideoControls({
    super.key,
    required this.state,
    required this.position,
    required this.fullscreen,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onScrub,
    required this.onSeek,
    required this.onToggleFullscreen,
  });

  final VideoPlaybackState state;

  /// 显示的位置；拖动进度条时为拖到的位置。
  final Duration position;
  final bool fullscreen;
  final VoidCallback onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final ValueChanged<Duration>? onScrub;
  final ValueChanged<Duration>? onSeek;
  final VoidCallback onToggleFullscreen;

  static const _target = kMinInteractiveDimension;

  @override
  Widget build(BuildContext context) {
    final side = fullscreen ? 24.0 : 12.0;
    final bottom = fullscreen ? 16.0 : 8.0;
    // 时间一行高 22（全屏图标），字号放大后随文字变高；进度条的手柄高 20，横屏时两者间距 4。
    const icon = 22.0;
    const fontSize = 12.0;
    const lineHeight = 16 / fontSize;
    final row = math.max(
      icon,
      MediaQuery.textScalerOf(context).scale(fontSize) * lineHeight,
    );
    final trackCenter = bottom + row + (fullscreen ? 4 : 0) + 10;
    final button = fullscreen ? 72.0 : 64.0;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white38,
        ),
      ),
      child: SafeArea(
        // 横屏时避开挖孔；竖屏的画面在顶栏下面，用不到。
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Transform.translate(
                offset: Offset(0, fullscreen ? 0 : -button * 0.1),
                child: _buttons(button, context.l10n),
              ),
            ),
            Positioned(
              left: side,
              right: side,
              bottom: trackCenter - _target / 2,
              child: _progress(context),
            ),
            Positioned(
              left: side,
              right: side + _target,
              bottom: bottom,
              height: row,
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    state.duration > Duration.zero
                        ? '${formatVideoTime(position)} / ${formatVideoTime(state.duration)}'
                        : formatVideoTime(position),
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: fontSize,
                      height: lineHeight,
                    ),
                  ),
                ),
              ),
            ),
            // 触控区 48，图标中心在时间那一行。
            Positioned(
              right: side + icon / 2 - _target / 2,
              bottom: bottom + row / 2 - _target / 2,
              child: AppIconButton(
                label: fullscreen
                    ? context.l10n.exitFullScreen
                    : context.l10n.fullScreen,
                icon: Icon(
                  fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                  size: icon,
                ),
                onPressed: onToggleFullscreen,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buttons(double size, AppLocalizations l10n) {
    final glyph = fullscreen ? 32.0 : 28.0;
    Widget skip(String label, IconData icon, VoidCallback? onPressed) =>
        Opacity(
          opacity: fullscreen ? 1 : 0.9,
          child: AppIconButton(
            label: label,
            icon: Icon(icon, size: glyph),
            onPressed: onPressed,
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      // 画板的间距从图标边缘算起，按钮的触控区比图标大一圈。
      spacing: (fullscreen ? 48 : 24) - (_target - glyph) / 2,
      children: [
        skip(l10n.previousEpisode, Icons.skip_previous, onPrevious),
        AppVideoPlayButton(
          label: state.playing ? l10n.pause : l10n.play,
          size: size,
          onPressed: onPlayPause,
          child: state.buffering
              ? const AppProgressRing(color: Colors.white)
              : Icon(
                  state.playing ? Icons.pause : Icons.play_arrow,
                  size: fullscreen ? 34 : 30,
                  color: Colors.white,
                ),
        ),
        skip(l10n.nextEpisode, Icons.skip_next, onNext),
      ],
    );
  }

  Widget _progress(BuildContext context) {
    final max = state.duration.inMilliseconds / 1000;
    Duration at(double seconds) =>
        Duration(milliseconds: (seconds * 1000).round());
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 6,
        trackGap: 4,
        trackShape: const VideoProgressTrackShape(),
        thumbSize: const WidgetStatePropertyAll(Size(4, 20)),
        inactiveTrackColor: Colors.white.withValues(alpha: 0.3),
      ),
      child: AppSlider(
        semanticLabel: context.l10n.playbackProgress,
        value: (position.inMilliseconds / 1000).clamp(0, max > 0 ? max : 0),
        max: max > 0 ? max : 1,
        semanticFormatterCallback: (v) => context.l10n.positionOfTotal(
          formatVideoTime(at(v)),
          formatVideoTime(state.duration),
        ),
        onChanged: max > 0 && onScrub != null ? (v) => onScrub!(at(v)) : null,
        onChangeEnd: max > 0 && onSeek != null ? (v) => onSeek!(at(v)) : null,
      ),
    );
  }
}

/// 进度条的轨道：两段都是全圆角，没有停止点。
class VideoProgressTrackShape extends SliderTrackShape
    with BaseSliderTrackShape {
  const VideoProgressTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    // 手柄半宽 2 加间隙。
    final clearance = 2 + sliderTheme.trackGap!;
    final ltr = textDirection == TextDirection.ltr;
    void segment(double left, double right, Color color) {
      if (right <= left) return;
      context.canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          track.top,
          right,
          track.bottom,
          Radius.circular(track.height / 2),
        ),
        Paint()..color = color,
      );
    }

    final active = sliderTheme.activeTrackColor!;
    final inactive = sliderTheme.inactiveTrackColor!;
    final (before, after) = ltr ? (active, inactive) : (inactive, active);
    // 轨道区域按手柄缩进了半宽 2，画到控件两端，与时间和全屏图标对齐。
    segment(track.left - 2, thumbCenter.dx - clearance, before);
    segment(thumbCenter.dx + clearance, track.right + 2, after);
  }
}

/// 横屏全屏的顶栏（画板 A2-17）。
class MaterialVideoTopBar extends StatelessWidget {
  const MaterialVideoTopBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onBack,
    this.menus = const [],
    this.onEpisodes,
    this.more,
    this.onMenuOpenChanged,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onBack;

  /// 字幕与倍速，依次排在标题右边。
  final List<VideoMenu> menus;
  final ValueChanged<BuildContext>? onEpisodes;
  final VideoMenu? more;
  final ValueChanged<bool>? onMenuOpenChanged;

  @override
  Widget build(BuildContext context) => IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: Colors.white),
    ),
    child: SafeArea(
      bottom: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              AppIconButton(
                label: context.l10n.exitFullScreen,
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: onBack,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white),
                  child: AppPageTitle(title, subtitle),
                ),
              ),
              for (final menu in menus) _MenuButton(menu, onMenuOpenChanged),
              if (onEpisodes case final open?)
                VideoTextButton(
                  context.l10n.selectEpisode,
                  onPressed: () => open(context),
                ),
              if (more case final more?) _MenuButton(more, onMenuOpenChanged),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 不全屏时浮在画面上方的按钮，代替顶栏：返回、字幕与「⋮」。
class MaterialVideoInlineBar extends StatelessWidget {
  const MaterialVideoInlineBar({
    super.key,
    required this.onBack,
    this.menus = const [],
    this.onMenuOpenChanged,
  });

  final VoidCallback onBack;
  final List<VideoMenu> menus;
  final ValueChanged<bool>? onMenuOpenChanged;

  @override
  Widget build(BuildContext context) => IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: Colors.white),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Row(
        children: [
          AppIconButton(
            label: context.l10n.back,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: onBack,
          ),
          const Spacer(),
          for (final menu in menus) _MenuButton(menu, onMenuOpenChanged),
        ],
      ),
    ),
  );
}

/// 画面上打开 [menu] 的按钮：有图标时显示图标，否则显示当前值。
class _MenuButton extends StatelessWidget {
  _MenuButton(this.menu, this.onOpenChanged) : super(key: ValueKey(menu.label));

  final VideoMenu menu;
  final ValueChanged<bool>? onOpenChanged;

  @override
  Widget build(BuildContext context) => AppMenuButton<VoidCallback>(
    tooltip: menu.label,
    items: menu.items,
    onSelected: (choose) => choose(),
    onOpenChanged: onOpenChanged,
    icon: menu.icon == null ? null : Icon(menu.icon),
    triggerBuilder: menu.icon != null
        ? null
        : (open) => VideoTextButton(menu.text, onPressed: open),
  );
}

/// 顶栏里的白色文字按钮（倍速、选集）。
class VideoTextButton extends StatelessWidget {
  const VideoTextButton(this.label, {super.key, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(primary: Colors.white),
      ),
      child: AppButton(
        variant: AppButtonVariant.text,
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

/// 播放器报错时，还没有播放过就用整块说明代替 [child]；已经在播放的（包括没有时长的
/// 直播、报错后又恢复的）保留画面和控件。
class PlayerErrorCover extends StatelessWidget {
  const PlayerErrorCover({
    super.key,
    required this.playback,
    required this.message,
    required this.sourceId,
    required this.onRetry,
    required this.child,
  });

  final VideoPlayback playback;

  /// 为 null 时没有出错。
  final String? message;
  final String sourceId;
  final VoidCallback onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: playback,
    builder: (context, state, child) => switch (message) {
      final message?
          when state.duration == Duration.zero &&
              state.position == Duration.zero =>
        VideoPlayerError(
          message: message,
          sourceId: sourceId,
          onRetry: onRetry,
        ),
      _ => child!,
    },
    child: child,
  );
}

/// 安卓与 iOS 画面区的出错说明（安卓画板 A2-15、ios.md §5.20）。[error] 为源的错误，[message] 为播放器的错误。
class VideoPlayerError extends ConsumerStatefulWidget {
  const VideoPlayerError({
    super.key,
    this.error,
    this.message,
    required this.sourceId,
    required this.onRetry,
  }) : assert(error != null || message != null);

  final Object? error;
  final String? message;
  final String sourceId;
  final VoidCallback onRetry;

  @override
  ConsumerState<VideoPlayerError> createState() => _VideoPlayerErrorState();
}

class _VideoPlayerErrorState extends ConsumerState<VideoPlayerError> {
  bool _verifying = false;

  /// iOS：打不开验证页的原因，写在说明下面（ios.md §4.6）。
  String? _problem;

  Future<void> _verify() async {
    setState(() {
      _verifying = true;
      _problem = null;
    });
    try {
      final done = await ref
          .read(sourceVerificationProvider)
          .verifySource(widget.sourceId);
      if (done && mounted) widget.onRetry();
    } on Object catch (e) {
      if (!mounted) return;
      final info = describeSourceError(e, context.l10n);
      final text = context.l10n.cannotOpenVerification(
        info.detail ?? info.title,
      );
      if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
        setState(() => _problem = text);
      } else {
        showAppMessage(context, content: Text(text));
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: VideoOverlayTheme(
      child: Builder(
        builder: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
            ? _cupertino
            : _content,
      ),
    ),
  );

  /// iPhone：系统的「内容不可用」；验证页打不开时用警告框说明。
  Widget _native(BuildContext context) => BloomNativeView(
    child: switch (widget.error) {
      final error? => nativeSourceError(
        context,
        ref,
        error: error,
        sourceId: widget.sourceId,
        onRetry: widget.onRetry,
      ),
      null => BloomNativeContentUnavailable(
        title: context.l10n.cannotPlay,
        description: widget.message,
        systemImage: 'exclamationmark.triangle',
        actions: BloomNativeButton(
          label: context.l10n.retry,
          style: BloomNativeButtonStyle.bordered,
          onPressed: widget.onRetry,
        ),
      ),
    }.colorScheme(BloomNativeColorScheme.dark),
  );

  Widget _cupertino(BuildContext context) {
    if (nativeShellOf(context)) return _native(context);
    final info = widget.error == null
        ? null
        : describeSourceError(widget.error!, context.l10n);
    final verify = info?.needsVerification ?? false;
    Widget pill(String label, VoidCallback? onPressed) =>
        CupertinoControlButton(
          label: label,
          onPressed: onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            decoration: ShapeDecoration(
              color: Colors.white.withValues(alpha: .2),
              shape: const StadiumBorder(),
            ),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 15,
                height: 20 / 15,
                letterSpacing: 0,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        child: DefaultTextStyle.merge(
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, letterSpacing: 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 30,
                color: Colors.white,
              ),
              const SizedBox(height: 8),
              Text(
                verify ? info!.title : context.l10n.cannotPlay,
                style: const TextStyle(
                  fontSize: 17,
                  height: 22 / 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                [info?.description ?? widget.message!, ?_problem].join('\n'),
                maxLines: _problem == null ? 3 : 6,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 18 / 13,
                  color: Colors.white.withValues(alpha: .7),
                ),
              ),
              // 胶囊高 34，触控区上下各多出 5。
              const SizedBox(height: 7),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (verify)
                    pill(
                      context.l10n.openVerification,
                      _verifying ? null : _verify,
                    ),
                  pill(context.l10n.retry, widget.onRetry),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final info = widget.error == null
        ? null
        : describeSourceError(widget.error!, context.l10n);
    final verify = info?.needsVerification ?? false;
    final message = info?.description ?? widget.message!;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 32, color: scheme.error),
            const SizedBox(height: 10),
            Text(
              verify ? info!.title : context.l10n.playbackError,
              style: theme.textTheme.bodyLarge!.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium!.copyWith(
                fontSize: 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
            // 按钮高 40，触控区上下各多出 4。
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (verify)
                  AppButton(
                    onPressed: _verifying ? null : _verify,
                    child: Text(context.l10n.openVerification),
                  ),
                AppButton(
                  variant: verify
                      ? AppButtonVariant.text
                      : AppButtonVariant.primary,
                  onPressed: widget.onRetry,
                  child: Text(context.l10n.retry),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
