import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../common/native_media_controls.dart';
import 'video_menu.dart';
import 'video_playback.dart';
import 'video_touch_controls.dart' show formatVideoTime;

// iPhone 播放页画面上的 SwiftUI 控件（docs/design/ios.md §13）。
// 每条控件只包住按钮本身：它占的地方收不到画面的手势。

BloomNativeNode _menu(VideoMenu menu, VoidCallback onPicked) =>
    nativeControlMenu(
      label: menu.label,
      symbol: switch (menu.icon) {
        null => null,
        final icon => sfSymbolName(icon) ?? 'ellipsis',
      },
      text: menu.text,
      items: menu.items,
      onPicked: onPicked,
    );

/// 系统菜单打开与收起时不通知应用。点了菜单按钮就当作打开：选中一项后收起；
/// 点别处收起时没有消息，过 [_hold] 再当作收起，播放控件不会一直留着。
class _MenuTouch extends StatefulWidget {
  const _MenuTouch({
    required this.onOpenChanged,
    this.width,
    required this.builder,
  });

  final ValueChanged<bool>? onOpenChanged;

  /// 菜单在右端占的宽度；为 null 时整条都是。
  final double? width;
  final Widget Function(VoidCallback onPicked) builder;

  @override
  State<_MenuTouch> createState() => _MenuTouchState();
}

class _MenuTouchState extends State<_MenuTouch> {
  static const _hold = Duration(seconds: 10);

  Timer? _timer;

  void _open(PointerDownEvent event) {
    final right = (context.size?.width ?? 0) - event.localPosition.dx;
    if (widget.width case final width? when right > width) return;
    _timer?.cancel();
    _timer = Timer(_hold, _close);
    widget.onOpenChanged?.call(true);
  }

  void _close() {
    _timer?.cancel();
    _timer = null;
    widget.onOpenChanged?.call(false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _open,
    child: widget.builder(_close),
  );
}

/// 播放键与上一集、下一集。
class NativeVideoButtons extends StatelessWidget {
  const NativeVideoButtons({
    super.key,
    required this.state,
    required this.fullscreen,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
  });

  final VideoPlaybackState state;
  final bool fullscreen;
  final VoidCallback onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final size = fullscreen ? 64.0 : 60.0;
    return NativeControlStrip(
      dark: true,
      width: fullscreen ? 260 : 220,
      height: size,
      child: BloomNativeRow(
        spacing: 0,
        children: [
          nativeControlIcon(
            label: l10n.previousEpisode,
            symbol: 'backward.end.fill',
            size: 26,
            onPressed: onPrevious,
          ),
          BloomNativeSpacer(key: 'before'),
          nativeGlass(
            state.buffering
                ? BloomNativeProgress(key: 'buffering')
                      .frame(width: size, height: size)
                : nativeControlIcon(
                    label: state.playing ? l10n.pause : l10n.play,
                    symbol: state.playing ? 'pause.fill' : 'play.fill',
                    size: 30,
                    box: size,
                    onPressed: onPlayPause,
                  ),
            clear: true,
          ),
          BloomNativeSpacer(key: 'after'),
          nativeControlIcon(
            label: l10n.nextEpisode,
            symbol: 'forward.end.fill',
            size: 26,
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// 底部的时间、进度条与全屏（全屏时为字幕）。
class NativeVideoBar extends StatefulWidget {
  const NativeVideoBar({
    super.key,
    required this.state,
    required this.position,
    required this.onScrub,
    required this.onSeek,
    required this.onEnterFullscreen,
    this.subtitles,
    this.onMenuOpenChanged,
  });

  final VideoPlaybackState state;
  final Duration position;
  final ValueChanged<Duration> onScrub;
  final ValueChanged<Duration> onSeek;

  /// 为 null 时已经全屏。
  final VoidCallback? onEnterFullscreen;
  final VideoMenu? subtitles;
  final ValueChanged<bool>? onMenuOpenChanged;

  @override
  State<NativeVideoBar> createState() => _NativeVideoBarState();
}

class _NativeVideoBarState extends State<NativeVideoBar> {
  /// 拖到的位置：松手的消息可能比重建先到，不能用 widget 里的。
  Duration? _scrub;

  @override
  Widget build(BuildContext context) {
    final NativeVideoBar(:state, :position, :onEnterFullscreen) = widget;
    final l10n = context.l10n;
    final max = state.duration.inMilliseconds / 1000;
    final seekable = max > 0;
    final subtitles = widget.subtitles;
    Duration at(double seconds) =>
        Duration(milliseconds: (seconds * 1000).round());
    BloomNativeNode time(String text, String key) => BloomNativeText(
      text,
      key: key,
      style: BloomNativeTextStyle.caption,
      bold: true,
      maxLines: 1,
    );
    return _MenuTouch(
      // 只有字幕按钮打开菜单，拖动进度条不算。
      width: subtitles == null || onEnterFullscreen != null ? 0 : 52,
      onOpenChanged: widget.onMenuOpenChanged,
      builder: (onPicked) => NativeControlStrip(
        dark: true,
        child: nativeGlass(
          BloomNativeRow(
            spacing: 10,
            children: [
              BloomNativeSpacer(key: 'left').frame(width: 4, height: 1),
              time(formatVideoTime(position), 'position'),
              if (seekable)
                BloomNativeSlider(
                  key: 'progress',
                  label: l10n.playbackProgress,
                  value: (position.inMilliseconds / 1000).clamp(0, max),
                  max: max,
                  showsThumb: false,
                  onChanged: (value) {
                    _scrub = at(value);
                    widget.onScrub(_scrub!);
                  },
                  onEditingChanged: (editing) {
                    final to = _scrub;
                    if (editing || to == null) return;
                    _scrub = null;
                    widget.onSeek(to);
                  },
                ).tint(Colors.white)
              else
                BloomNativeSpacer(key: 'progress'),
              if (seekable)
                time(
                  '-${formatVideoTime(state.duration - position)}',
                  'remaining',
                ),
              if (onEnterFullscreen != null)
                nativeControlIcon(
                  label: l10n.fullScreen,
                  symbol: 'arrow.up.left.and.arrow.down.right',
                  size: 16,
                  onPressed: onEnterFullscreen,
                )
              else if (subtitles != null)
                _menu(subtitles, onPicked)
              else
                BloomNativeSpacer(key: 'right').frame(width: 4, height: 1),
            ],
          ).frame(height: 44),
          clear: true,
        ),
      ),
    );
  }
}

BloomNativeNode _leading(
  String label,
  String symbol,
  VoidCallback? onPressed,
) => nativeGlass(
  nativeControlIcon(label: label, symbol: symbol, onPressed: onPressed),
  clear: true,
);

/// 全屏时画面顶部：关闭、作品名与集数、清晰度与倍速。
class NativeVideoTopBar extends StatelessWidget {
  const NativeVideoTopBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onClose,
    required this.menus,
    this.onMenuOpenChanged,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onClose;
  final List<VideoMenu> menus;
  final ValueChanged<bool>? onMenuOpenChanged;

  /// 文字按钮的宽度：文字加两侧各 14，留一点余量给系统字体。
  double _widthOf(BuildContext context, VideoMenu menu) {
    if (menu.icon != null) return 44;
    final painter = TextPainter(
      text: TextSpan(
        text: menu.text,
        style: DefaultTextStyle.of(context).style
            .merge(const TextStyle(fontSize: 17)),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 34;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    children: [
      NativeControlStrip(
        dark: true,
        width: 44,
        child: _leading(context.l10n.exitFullScreen, 'xmark', onClose),
      ),
      Expanded(
        // 作品名不挡画面的手势。
        child: IgnorePointer(
          child: title.isEmpty && subtitle.isEmpty
              ? const SizedBox(height: 44)
              : NativeControlStrip(
                  dark: true,
                  child: BloomNativeRow(
                    children: [
                      BloomNativeColumn(
                        spacing: 0,
                        children: [
                          if (title.isNotEmpty)
                            BloomNativeText(
                              title,
                              key: 'title',
                              style: BloomNativeTextStyle.subheadline,
                              bold: true,
                              maxLines: 1,
                            ),
                          if (subtitle.isNotEmpty)
                            BloomNativeText(
                              subtitle,
                              key: 'subtitle',
                              style: BloomNativeTextStyle.caption,
                              secondary: true,
                              maxLines: 1,
                            ),
                        ],
                      ),
                      BloomNativeSpacer(),
                    ],
                  ),
                ),
        ),
      ),
      if (menus.isNotEmpty)
        _MenuTouch(
          onOpenChanged: onMenuOpenChanged,
          builder: (onPicked) => NativeControlStrip(
            dark: true,
            width: [for (final menu in menus) _widthOf(context, menu)]
                .fold<double>(10.0 * (menus.length - 1), (a, b) => a + b),
            child: BloomNativeRow(
              spacing: 10,
              children: [
                for (final menu in menus)
                  nativeGlass(
                    _menu(
                      menu,
                      onPicked,
                    ).frame(width: _widthOf(context, menu), height: 44),
                    clear: true,
                  ),
              ],
            ),
          ),
        ),
    ],
  );
}

/// 竖屏时浮在画面上方：返回在左，字幕与「···」在右。
class NativeVideoInlineBar extends StatelessWidget {
  const NativeVideoInlineBar({
    super.key,
    required this.onBack,
    required this.menus,
    this.onMenuOpenChanged,
  });

  final VoidCallback onBack;
  final List<VideoMenu> menus;
  final ValueChanged<bool>? onMenuOpenChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      NativeControlStrip(
        dark: true,
        width: 44,
        child: _leading(context.l10n.back, 'chevron.backward', onBack),
      ),
      if (menus.isNotEmpty)
        _MenuTouch(
          onOpenChanged: onMenuOpenChanged,
          builder: (onPicked) => NativeControlStrip(
            dark: true,
            width: 44.0 * menus.length,
            child: nativeGlassGroup([
              for (final menu in menus) _menu(menu, onPicked),
            ], clear: true),
          ),
        ),
    ],
  );
}

/// 手势的提示：一行文字，或图标加进度条。
class NativeVideoBadge extends StatelessWidget {
  const NativeVideoBadge.text(String this.text, {super.key, this.large = false})
    : symbol = null,
      value = 0;

  const NativeVideoBadge.level(
    String this.symbol, {
    super.key,
    required this.value,
  }) : text = null,
       large = false;

  final String? text;
  final bool large;
  final String? symbol;
  final double value;

  @override
  Widget build(BuildContext context) => NativeControlStrip(
    dark: true,
    width: 240,
    height: large ? 48 : 40,
    child: nativeGlass(
      switch (text) {
        final text? => BloomNativeText(
          text,
          style: large
              ? BloomNativeTextStyle.title3
              : BloomNativeTextStyle.subheadline,
          maxLines: 1,
        ),
        null => BloomNativeRow(
          children: [
            BloomNativeSymbol(symbol!, size: 17),
            BloomNativeProgress(value: value.clamp(0, 1))
                .tint(Colors.white)
                .frame(width: 120),
          ],
        ),
      }.padding(10),
      clear: true,
    ),
  );
}
