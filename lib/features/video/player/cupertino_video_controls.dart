import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/bold_text.dart';
import '../../common/cupertino_media_controls.dart';
import '../../../shared/ui/native/native_ui.dart' show nativeShellOf;
import 'native_video_controls.dart';
import 'video_menu.dart';
import 'video_playback.dart';
import 'video_touch_controls.dart' show formatVideoTime;
import '../../../l10n/l10n.dart';

// iOS 播放页画面上的控件（docs/design/ios.md §5.20）。

/// 全屏时左右的留白：横屏 60，竖屏 16，都不小于安全区。
EdgeInsets _fullscreenInsets(BuildContext context) {
  final media = MediaQuery.of(context);
  final side = media.orientation == Orientation.landscape ? 60.0 : 16.0;
  return EdgeInsets.fromLTRB(
    math.max(side, media.padding.left),
    math.max(20, media.padding.top + 4),
    math.max(side, media.padding.right),
    math.max(24, media.padding.bottom),
  );
}

/// 底部控件条在 iOS 26 起用系统的液态玻璃；真机上播放卡顿时，用构建参数
/// `VIDEO_BAR_GLASS=false` 单独退回 Flutter 画的底色。
const _barGlass = bool.fromEnvironment('VIDEO_BAR_GLASS', defaultValue: true);

/// 播放键、上一集与下一集、底部控件条。画面压暗由外面画。
class CupertinoVideoControls extends StatelessWidget {
  const CupertinoVideoControls({
    super.key,
    required this.state,
    required this.position,
    required this.fullscreen,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onScrub,
    required this.onSeek,
    required this.onEnterFullscreen,
    this.subtitles,
    this.onMenuOpenChanged,
    this.barGlass = _barGlass,
  });

  final VideoPlaybackState state;

  /// 显示的位置；拖动进度条时为拖到的位置。
  final Duration position;
  final bool fullscreen;
  final VoidCallback onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final ValueChanged<Duration> onScrub;
  final ValueChanged<Duration> onSeek;

  /// 全屏时由左上角的关闭退出，控件条里没有全屏按钮。
  final VoidCallback onEnterFullscreen;

  /// 全屏时控件条里的字幕菜单；没有字幕时为 null。
  final VideoMenu? subtitles;
  final ValueChanged<bool>? onMenuOpenChanged;

  /// 控件条用系统的液态玻璃。
  final bool barGlass;

  // 控件条看得见的部分高 34，触控区 44。
  static const _bar = 34.0;
  static const _target = 44.0;

  @override
  Widget build(BuildContext context) {
    final insets = fullscreen
        ? _fullscreenInsets(context)
        : EdgeInsets.fromLTRB(
            math.max(12, MediaQuery.paddingOf(context).left),
            0,
            math.max(12, MediaQuery.paddingOf(context).right),
            math.max(10, MediaQuery.paddingOf(context).bottom),
          );
    if (nativeShellOf(context)) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: NativeVideoButtons(
              state: state,
              fullscreen: fullscreen,
              onPlayPause: onPlayPause,
              onPrevious: onPrevious,
              onNext: onNext,
            ),
          ),
          Positioned(
            left: insets.left,
            right: insets.right,
            bottom: insets.bottom,
            child: NativeVideoBar(
              state: state,
              position: position,
              onScrub: onScrub,
              onSeek: onSeek,
              onEnterFullscreen: fullscreen ? null : onEnterFullscreen,
              subtitles: subtitles,
              onMenuOpenChanged: onMenuOpenChanged,
            ),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: CupertinoControlsOpacity(
            child: IconTheme.merge(
              data: const IconThemeData(color: Colors.white),
              child: _buttons(context.l10n),
            ),
          ),
        ),
        Positioned(
          left: insets.left,
          right: insets.right,
          bottom: insets.bottom - (_target - _bar) / 2,
          height: _target,
          child: _controlBar(context, context.l10n),
        ),
      ],
    );
  }

  Widget _buttons(AppLocalizations l10n) {
    final size = fullscreen ? 64.0 : 60.0;
    return SizedBox(
      width: fullscreen ? 260 : 220,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          CupertinoControlIcon(
            label: l10n.previousEpisode,
            icon: Icons.skip_previous_rounded,
            iconSize: 34,
            onPressed: onPrevious,
          ),
          CupertinoGlass(
            style: CupertinoGlassStyle.video,
            clear: true,
            child: CupertinoControlButton(
              label: state.playing ? l10n.pause : l10n.play,
              onPressed: onPlayPause,
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: state.buffering
                      ? const AppProgressRing(color: Colors.white)
                      : AppIcon(
                          state.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 38,
                        ),
                ),
              ),
            ),
          ),
          CupertinoControlIcon(
            label: l10n.nextEpisode,
            icon: Icons.skip_next_rounded,
            iconSize: 34,
            onPressed: onNext,
          ),
        ],
      ),
    );
  }

  Widget _controlBar(BuildContext context, AppLocalizations l10n) {
    final max = state.duration.inMilliseconds / 1000;
    final seekable = max > 0;
    Duration at(double seconds) =>
        Duration(milliseconds: (seconds * 1000).round());
    final trailing = fullscreen
        ? switch (subtitles) {
            null => null,
            final menu => _VideoMenuButton(
              menu: menu,
              onOpenChanged: onMenuOpenChanged,
              builder: (open) => CupertinoControlIcon(
                label: menu.label,
                icon: Icons.subtitles_outlined,
                iconSize: 20,
                onPressed: open,
              ),
            ),
          }
        : CupertinoControlIcon(
            label: l10n.fullScreen,
            icon: Icons.fullscreen_rounded,
            iconSize: 22,
            onPressed: onEnterFullscreen,
          );
    final side = fullscreen ? 14.0 : 12.0;
    final remaining = state.duration - position;
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: (_target - _bar) / 2),
          child: CupertinoGlass(
            style: CupertinoGlassStyle.video,
            clear: true,
            native: barGlass,
          ),
        ),
        CupertinoControlsOpacity(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: IconTheme.merge(
              data: const IconThemeData(color: Colors.white),
              child: DefaultTextStyle.merge(
                maxLines: 1,
                // clear 玻璃上的小字要粗一些才看得清（§1.2）。
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  height: 16 / 12,
                  letterSpacing: appleTracking(context, 12),
                  fontWeight: systemWeight(context, FontWeight.w600),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                child: Padding(
                  padding: EdgeInsets.only(
                    left: side,
                    // 图标在 44 的触控区里居中，自带约 12 的右边距。
                    right: trailing == null ? side : 0,
                  ),
                  child: Row(
                    children: [
                      Text(formatVideoTime(position)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CupertinoTrackSlider(
                          label: l10n.playbackProgress,
                          value: (position.inMilliseconds / 1000).clamp(
                            0,
                            seekable ? max : 0,
                          ),
                          max: seekable ? max : 1,
                          trackHeight: 5,
                          thumb: 0,
                          color: Colors.white,
                          trackColor: Colors.white.withValues(alpha: .3),
                          format: (v) => l10n.positionOfTotal(
                            formatVideoTime(at(v)),
                            formatVideoTime(state.duration),
                          ),
                          onChanged: seekable ? (v) => onScrub(at(v)) : null,
                          onChangeEnd: seekable ? (v) => onSeek(at(v)) : null,
                        ),
                      ),
                      if (seekable) ...[
                        const SizedBox(width: 10),
                        ExcludeSemantics(
                          child: Text('-${formatVideoTime(remaining)}'),
                        ),
                      ],
                      ?trailing,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 全屏时画面顶部：关闭、作品名与集数、右侧的胶囊。
class CupertinoVideoTopBar extends StatelessWidget {
  const CupertinoVideoTopBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onClose,
    this.menus = const [],
    this.onMenuOpenChanged,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onClose;

  /// 右侧的按钮：清晰度为文字胶囊，倍速有 [VideoMenu.icon]，为圆形图标。
  final List<VideoMenu> menus;
  final ValueChanged<bool>? onMenuOpenChanged;

  @override
  Widget build(BuildContext context) {
    final insets = _fullscreenInsets(context);
    return Padding(
      padding: insets.copyWith(bottom: 0),
      child: nativeShellOf(context)
          ? NativeVideoTopBar(
              title: title,
              subtitle: subtitle,
              onClose: onClose,
              menus: menus,
              onMenuOpenChanged: onMenuOpenChanged,
            )
          : MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Row(
                spacing: 10,
                children: [
                  CupertinoGlass(
                    style: CupertinoGlassStyle.dark,
                    clear: true,
                    child: CupertinoControlIcon(
                      label: context.l10n.exitFullScreen,
                      icon: Icons.close_rounded,
                      onPressed: onClose,
                    ),
                  ),
                  Expanded(
                    child: CupertinoControlsOpacity(
                      child: DefaultTextStyle.merge(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          letterSpacing: 0,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                letterSpacing: appleTracking(context, 15),
                                height: 20 / 15,
                                fontWeight: systemWeight(
                                  context,
                                  FontWeight.w600,
                                ),
                              ),
                            ),
                            if (subtitle.isNotEmpty)
                              Text(
                                subtitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 16 / 12,
                                  color: Colors.white.withValues(alpha: .7),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  for (final menu in menus)
                    _VideoMenuButton(
                      key: ValueKey(menu.label),
                      menu: menu,
                      onOpenChanged: onMenuOpenChanged,
                      builder: (open) => switch (menu.icon) {
                        final icon? => CupertinoGlass(
                          style: CupertinoGlassStyle.dark,
                          clear: true,
                          child: CupertinoControlIcon(
                            label: context.l10n.labelAndValue(
                              menu.label,
                              menu.text,
                            ),
                            icon: icon,
                            onPressed: open,
                          ),
                        ),
                        null => CupertinoVideoPill(
                          label: menu.label,
                          text: menu.text,
                          onPressed: open,
                        ),
                      },
                    ),
                ],
              ),
            ),
    );
  }
}

/// iPhone 竖屏时浮在画面上方的按钮，代替导航栏：返回、字幕与「···」。
class CupertinoVideoInlineBar extends StatelessWidget {
  const CupertinoVideoInlineBar({
    super.key,
    required this.onBack,
    this.menus = const [],
    this.onMenuOpenChanged,
  });

  final VoidCallback onBack;

  /// 右侧同一个胶囊里的图标，都要有 [VideoMenu.icon]。
  final List<VideoMenu> menus;
  final ValueChanged<bool>? onMenuOpenChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
    child: nativeShellOf(context)
        ? NativeVideoInlineBar(
            onBack: onBack,
            menus: menus,
            onMenuOpenChanged: onMenuOpenChanged,
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              CupertinoGlass(
                style: CupertinoGlassStyle.video,
                clear: true,
                child: CupertinoControlIcon(
                  label: context.l10n.back,
                  icon: Icons.arrow_back_ios_new_rounded,
                  onPressed: onBack,
                ),
              ),
              if (menus.isNotEmpty)
                CupertinoGlass(
                  style: CupertinoGlassStyle.video,
                  clear: true,
                  child: CupertinoControlIconGroup(
                    children: [
                      for (final menu in menus)
                        _VideoMenuButton(
                          key: ValueKey(menu.label),
                          menu: menu,
                          onOpenChanged: onMenuOpenChanged,
                          builder: (open) => CupertinoControlIcon(
                            label: menu.label,
                            icon: menu.icon!,
                            onPressed: open,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
  );
}

class _VideoMenuButton extends StatelessWidget {
  const _VideoMenuButton({
    super.key,
    required this.menu,
    required this.onOpenChanged,
    required this.builder,
  });

  final VideoMenu menu;
  final ValueChanged<bool>? onOpenChanged;
  final Widget Function(VoidCallback? open) builder;

  @override
  Widget build(BuildContext context) => CupertinoDarkMenuButton(
    label: menu.label,
    items: menu.items,
    onOpenChanged: onOpenChanged,
    builder: builder,
  );
}

/// 顶部右侧的文字胶囊：清晰度。
class CupertinoVideoPill extends StatelessWidget {
  const CupertinoVideoPill({
    super.key,
    required this.label,
    required this.text,
    required this.onPressed,
  });

  /// 读屏读的名称，后面接 [text]。
  final String label;
  final String text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => CupertinoGlass(
    style: CupertinoGlassStyle.dark,
    clear: true,
    child: CupertinoControlButton(
      label: context.l10n.labelAndValue(label, text),
      onPressed: onPressed,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(
            fontSize: 15,
            letterSpacing: appleTracking(context, 15),
            fontWeight: systemWeight(context, FontWeight.w600),
          ),
        ),
      ),
    ),
  );
}
