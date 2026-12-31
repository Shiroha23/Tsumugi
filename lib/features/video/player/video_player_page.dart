import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActivityIndicator;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../app/theme.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/ui/window_fullscreen.dart';
import '../../../shared/ui/window_pip.dart';
import '../../../shared/download/providers.dart';
import '../../../shared/history/providers.dart';
import '../../../shared/image/image_providers.dart';
import '../../../shared/library/providers.dart';
import '../../../shared/media_session/audio_session.dart';
import '../../../shared/media_session/media_session.dart';
import '../../../shared/video/media_proxy_providers.dart';
import '../../../shared/video/player_options.dart';
import '../../../shared/video/subtitle_providers.dart';
import '../../../shared/video/video_settings.dart';
import '../../../sources/model/common.dart';
import '../../../sources/model/content.dart';
import '../../../sources/network_error_mapping.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/runtime/source_runtime.dart';
import '../../../sources/source.dart';
import '../../common/detail/media_detail_provider.dart';
import '../../../shared/ui/native/native_ui.dart';
import 'fluent_pip_controls.dart';
import 'fluent_player_error.dart';
import 'fluent_video_controls.dart';
import 'video_audio_session.dart';
import 'video_background_playback.dart';
import 'video_media_session.dart';
import 'video_player_detail.dart';
import 'material_video_controls.dart';
import 'video_episode_panel.dart';
import 'video_fullscreen.dart';
import 'video_levels.dart';
import 'video_playback.dart';
import 'video_menu.dart';
import 'video_page_data.dart';
import 'video_page_frame.dart';
import 'video_playlist.dart';
import 'video_progress.dart';
import 'video_subtitles.dart';
import 'video_touch_controls.dart';
import '../../../l10n/l10n.dart';
import '../../../core/text/app_text.dart';

part 'video_player_session.dart';

/// 视频页（architecture §5.2「视频详情与播放合并为一页」「视频播放」、§6.4）：取 `content(unitId)` 的流，经本地媒体代理交给
/// media_kit（libmpv）播放。桌面用 media_kit 的桌面控件（快捷键、窗口全屏）；Android / iOS 用
/// [VideoTouchControls] 与页面内全屏（[VideoFullscreenController]）。清晰度与倍速在标题栏菜单
/// （移动端全屏时在顶栏）；作品信息与选集由 [VideoPageFrame] 排在画面旁边。字幕菜单同在标题栏，字幕由
/// [VideoSubtitleOverlay] 显示（外挂字幕不经播放器，architecture §6.4.7）。
///
/// 播放器只拿到 `http://127.0.0.1:<port>/…` 的代理地址；上游请求全部由该源的网络层发出。
class VideoPlayerPage extends ConsumerStatefulWidget {
  const VideoPlayerPage({
    super.key,
    required this.sourceId,
    required this.itemId,
    required this.unitId,
    this.title,
    this.preview,
    this.start,
  });

  final String sourceId;
  final String itemId;
  final String unitId;

  /// 剧集标题，详情没取到时使用。
  final String? title;

  /// 打开这一页的条目：详情没取到时先显示它的标题，封面用它的 headers。
  final SearchItem? preview;

  /// 起始位置；为 null 时使用该剧集记录的进度。
  final Duration? start;

  @override
  ConsumerState<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

final videoPlayerFactoryProvider =
    Provider<({Player player, VideoController? controller}) Function()>((ref) {
      return () {
        final player = createVideoPlayer();
        return (player: player, controller: createVideoController(player));
      };
    });

class _VideoPlayerPageState extends _VideoPlayerSession {
  @override
  Widget build(BuildContext context) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    return VideoPageFrame(
      data: _pageData(),
      unitTitle: _unitTitle,
      // 小窗与全屏一样只有画面，返回先回到原窗口。
      fullscreen: _fullscreen.isFullscreen || _pip,
      onExitFullscreen: _pip ? _exitPip : _exitFullscreen,
      backOnPlayer: _missing || _error != null || _playerError != null,
      barMenus: fluent ? const [] : _barMenus(),
      player: KeyedSubtree(key: _playerKey, child: _buildPlayer(context)),
    );
  }

  VideoPageData _pageData() {
    final data = _detail;
    return watchVideoPageData(
      context,
      ref,
      sourceId: widget.sourceId,
      itemId: widget.itemId,
      title: _workTitle,
      data: data,
      preview: widget.preview,
      playlist: _playlist,
      current: _missing ? null : _location,
      onLeave: _leaveForPage,
      onOpen: _openEpisode,
      onSwitchLine: _switchLine,
    );
  }

  /// 不全屏时画面上方右侧：字幕与「更多」。
  List<VideoMenu> _barMenus() => [
    ?_subtitleChoices(),
    _moreMenu(_streamAndRate()),
  ];

  /// 「更多」：直接列出 [groups] 里的选项，每组之间一条分隔线。
  VideoMenu _moreMenu(List<VideoMenu> groups) => VideoMenu(
    label: context.l10n.more,
    icon: AppPlatformStyle.of(context) == AppPlatformStyle.material
        ? Icons.more_vert
        : Icons.more_horiz,
    text: '',
    items: [
      for (final (group, menu) in groups.indexed)
        for (final (index, item) in menu.items.indexed)
          AppMenuItem(
            value: item.value,
            label: item.label,
            selected: item.selected,
            dividerBefore: group > 0 && index == 0,
          ),
    ],
  );

  Future<void> _showEpisodes(BuildContext context) => showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      void close(VoidCallback then) {
        Navigator.of(context).pop();
        if (mounted) then();
      }

      return Consumer(
        builder: (context, ref, _) => VideoEpisodePanel(
          playlist: _playlist!,
          current: _location,
          readUnitIds:
              ref
                  .watch(readUnitIdsProvider(widget.sourceId, widget.itemId))
                  .value ??
              const {},
          downloaded: {
            for (final unit in _downloads)
              if (unit.status == DownloadStatus.done) unit.unitId,
          },
          shrinkWrap: true,
          onOpen: (at) => close(() => _openEpisode(at)),
          onSwitchLine: (line) => close(() => _switchLine(line)),
        ),
      );
    },
  );

  /// Windows 按钮行右侧的菜单。
  List<VideoMenu> _fluentMenus() => [?_subtitleChoices(), ..._streamAndRate()];

  /// 没有字幕时为 null。
  VideoMenu? _subtitleChoices() {
    if (_externalSubs.isEmpty && _embeddedSubs.isEmpty) return null;
    final subtitles = _subtitleItems();
    return VideoMenu(
      label: context.l10n.subtitles,
      icon: _subChoice is SubtitleChoiceOff
          ? Icons.subtitles_off_outlined
          : Icons.subtitles,
      text:
          subtitles.where((item) => item.selected).firstOrNull?.label ??
          context.l10n.close,
      items: [
        for (final item in subtitles)
          AppMenuItem(
            value: () => _chooseSubtitle(item.value),
            selected: item.selected,
            label: item.label,
          ),
      ],
    );
  }

  /// 清晰度（只有一个时没有）与倍速。
  List<VideoMenu> _streamAndRate() => [?_streamMenu(), _rateMenu()];

  VideoMenu? _streamMenu() {
    final streams = _streams;
    if (streams.length < 2) return null;
    return VideoMenu(
      label: context.l10n.quality,
      text: _streamIndex >= 0
          ? streamText(context.l10n, streamLabel(_streams, _streamIndex))
          : context.l10n.quality,
      items: [
        for (var i = 0; i < _streams.length; i++)
          AppMenuItem(
            // 菜单开着时可能已自动换到下一集，序号对不上了。
            value: () {
              if (identical(streams, _streams)) _switchStream(i);
            },
            selected: i == _streamIndex,
            label: streamText(context.l10n, streamLabel(_streams, i)),
          ),
      ],
    );
  }

  VideoMenu _rateMenu() => VideoMenu(
    label: context.l10n.speed,
    // iOS 的工具栏优先用图标（ios.md §5.20）；Windows 与安卓显示当前倍速。
    icon: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
        ? Icons.speed_rounded
        : null,
    text: '$_rate×',
    items: [
      for (final s in _speeds)
        AppMenuItem(
          value: () => _player.setRate(s),
          selected: s == _rate,
          label: '$s×',
        ),
    ],
  );

  List<AppMenuItem<SubtitleChoice>> _subtitleItems() => [
    AppMenuItem(
      value: const SubtitleChoiceOff(),
      selected: _subChoice is SubtitleChoiceOff,
      label: context.l10n.close,
    ),
    for (var i = 0; i < _externalSubs.length; i++)
      AppMenuItem(
        value: SubtitleChoiceExternal(i),
        selected: _subChoice == SubtitleChoiceExternal(i),
        label: subtitleText(
          context.l10n,
          externalSubtitleLabel(_externalSubs, i),
        ),
      ),
    for (var i = 0; i < _embeddedSubs.length; i++)
      AppMenuItem(
        value: SubtitleChoiceEmbedded(embeddedSubtitleLabel(_embeddedSubs, i)),
        selected:
            _subChoice ==
            SubtitleChoiceEmbedded(embeddedSubtitleLabel(_embeddedSubs, i)),
        label: context.l10n.embeddedNamed(
          subtitleText(context.l10n, embeddedSubtitleLabel(_embeddedSubs, i)),
        ),
      ),
  ];

  Widget _fluentControls(VideoState state) {
    final playlist = _playlist;
    final location = _location;
    final previous = location == null ? null : playlist?.neighbor(location, -1);
    final next = location == null ? null : playlist?.neighbor(location, 1);
    return Stack(
      fit: StackFit.expand,
      children: [
        VideoSubtitleOverlay(
          cues: _subtitles,
          minBottom: FluentVideoControls.height + 8,
        ),
        FluentVideoControls(
          playback: _playback,
          onPlayPause: _audioSession.cancelInterruptionResume,
          onFullscreen: state.toggleFullscreen,
          onVolume: _player.setVolume,
          volume: _player.state.volume,
          volumeChanges: _player.stream.volume,
          onPrevious: previous == null ? null : () => _openEpisode(previous),
          onNext: next == null ? null : () => _openEpisode(next),
          onPip: () => _enterPip(state).ignore(),
          menus: _fluentMenus(),
        ),
      ],
    );
  }

  // 方法引用而不是闭包：Video 按 == 比较 controls，每次 build 新建闭包会让它反复更新。
  // 桌面窗口全屏：先隐藏自绘标题栏再让窗口全屏；退出时反过来。
  // 方法引用而不是闭包，理由同 controls。
  Future<void> _enterWindowFullscreen() async {
    windowFullscreen.value = true;
    await defaultEnterNativeFullscreen();
  }

  Future<void> _exitWindowFullscreen() async {
    await defaultExitNativeFullscreen();
    windowFullscreen.value = false;
  }

  Widget _subtitlesOnly(VideoState state) =>
      VideoSubtitleOverlay(cues: _subtitles);

  Widget _pipSubtitles(VideoState state) =>
      VideoSubtitleOverlay(cues: _subtitles, compact: true);

  /// 小窗的控件；加载与出错也由它显示。
  Widget _pipControls() {
    final location = _location;
    VoidCallback? neighbor(int delta) {
      final at = location == null ? null : _playlist?.neighbor(location, delta);
      return at == null ? null : () => _openEpisode(at);
    }

    final error = _error;
    final verify =
        error is SourceException &&
        (error.code == SourceErrorCode.challenge ||
            error.code == SourceErrorCode.loginRequired);
    return FluentPipControls(
      playback: _playback,
      onPlayPause: _audioSession.cancelInterruptionResume,
      onRestore: _exitPip,
      onClose: _closePip,
      onDrag: () => WindowPip.drag().ignore(),
      onVolume: _player.setVolume,
      volume: _player.state.volume,
      volumeChanges: _player.stream.volume,
      onPrevious: neighbor(-1),
      onNext: neighbor(1),
      loading: _loading,
      notice: _missing
          ? (text: context.l10n.episodeMissing, onRetry: null)
          : verify
          ? (text: context.l10n.verificationRequired, onRetry: null)
          : error != null || _playerError != null
          ? (text: context.l10n.playbackError, onRetry: _load)
          : null,
    );
  }

  Widget _subtitlesAndDesktopControls(VideoState state) => Stack(
    children: [
      Positioned.fill(child: VideoSubtitleOverlay(cues: _subtitles)),
      Positioned.fill(child: AdaptiveVideoControls(state)),
    ],
  );

  Widget _buildPlayer(BuildContext context) {
    if (_pip && (_missing || _error != null)) {
      return ColoredBox(color: Colors.black, child: _pipControls());
    }
    if (_missing) return VideoPlayerNotice(context.l10n.episodeMissing);
    if (_error case final error?) {
      if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
        return FluentPlayerError(
          error: error,
          sourceId: widget.sourceId,
          onRetry: _load,
        );
      }
      return VideoPlayerError(
        error: error,
        sourceId: widget.sourceId,
        onRetry: _load,
      );
    }
    final touch = _touch;
    final style = AppPlatformStyle.of(context);
    final fluent = style == AppPlatformStyle.fluent;
    final material = style == AppPlatformStyle.material;
    final location = _location;
    VoidCallback? neighbor(int delta) {
      final at = location == null ? null : _playlist?.neighbor(location, delta);
      return at == null ? null : () => _openEpisode(at);
    }

    final content = Column(
      children: [
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 真正从起始位置开始播放之前不显示控件，用加载遮罩盖住画面与进度。
              // 常亮：Video 的 wakelock 随播放状态开关（architecture §5.2「屏幕常亮」）。
              // 字幕层放在控件构造器里：桌面的窗口全屏路由同样显示，位于控件之下。
              // media_kit 自带的 SubtitleView 不用（外挂字幕不经播放器，architecture §6.4.7）。
              if (_engine.controller case final controller?)
                Video(
                  controller: controller,
                  controls: _pip
                      ? _pipSubtitles
                      : touch || _loading
                      ? _subtitlesOnly
                      : fluent
                      ? _fluentControls
                      : _subtitlesAndDesktopControls,
                  subtitleViewConfiguration: const SubtitleViewConfiguration(
                    visible: false,
                  ),
                  // 移动端由 _background 处理（含加载期间切到后台）；桌面沿用 media_kit 的默认行为。
                  pauseUponEnteringBackgroundMode: !touch,
                  onEnterFullscreen: touch
                      ? defaultEnterNativeFullscreen
                      : _enterWindowFullscreen,
                  onExitFullscreen: touch
                      ? defaultExitNativeFullscreen
                      : _exitWindowFullscreen,
                ),
              if (_pip)
                Positioned.fill(child: _pipControls())
              else if (_loading)
                Positioned.fill(child: VideoPlayerLoading(note: _loadingNote)),
              if (touch)
                Positioned.fill(
                  child: VideoTouchControls(
                    playback: _playback,
                    onPlayPause: _audioSession.cancelInterruptionResume,
                    loading: _loading,
                    fullscreen: _fullscreen.isFullscreen,
                    levels: _VideoPlayerSession._levels,
                    onToggleFullscreen: _toggleFullscreen,
                    onBack: _exitFullscreen,
                    // 播放中途出错时按钮由外框加上，不重复。
                    onLeave: _playerError == null
                        ? () => leaveVideoPage(context)
                        : null,
                    inlineMenus: _barMenus(),
                    title: _workTitle,
                    subtitle: _unitTitle,
                    onPrevious: neighbor(-1),
                    onNext: neighbor(1),
                    subtitles: _subtitleChoices(),
                    // 安卓全屏时清晰度在「⋮」里（画板 A2-17）。
                    menus: material ? [_rateMenu()] : _streamAndRate(),
                    more: material
                        ? switch (_streamMenu()) {
                            final streams? => _moreMenu([streams]),
                            null => null,
                          }
                        : null,
                    onEpisodes: material && _playlist != null
                        ? _showEpisodes
                        : null,
                  ),
                ),
              if (_playerError case final message? when fluent && !_pip)
                Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  child: FluentPlaybackErrorBar(
                    message: message,
                    onRetry: _load,
                  ),
                ),
            ],
          ),
        ),
        if (_playerError case final message?
            when !fluent && nativeShellOf(context))
          SizedBox(
            height: 56,
            child: BloomNativeView(
              child: BloomNativeRow(
                children: [
                  BloomNativeSymbol(
                    'exclamationmark.circle.fill',
                    size: 17,
                    color: Colors.red,
                  ),
                  BloomNativeText(
                    context.l10n.playbackErrorReason(message),
                    style: BloomNativeTextStyle.subheadline,
                    maxLines: 2,
                  ),
                  BloomNativeSpacer(),
                  BloomNativeButton(
                    label: context.l10n.retry,
                    style: BloomNativeButtonStyle.bordered,
                    onPressed: _load,
                  ),
                ],
              ).padding(8).colorScheme(BloomNativeColorScheme.dark),
            ),
          )
        else if (_playerError case final message? when !fluent)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: AppListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(context.l10n.playbackErrorReason(message)),
              trailing: AppButton(
                variant: AppButtonVariant.text,
                onPressed: _load,
                child: Text(context.l10n.retry),
              ),
            ),
          ),
      ],
    );
    return fluent
        ? content
        : PlayerErrorCover(
            playback: _playback,
            message: _playerError,
            sourceId: widget.sourceId,
            onRetry: _load,
            child: content,
          );
  }
}

/// 画面位置只有一句说明：没有可播放的剧集。
class VideoPlayerNotice extends StatelessWidget {
  const VideoPlayerNotice(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => nativeShellOf(context)
      ? ColoredBox(
          color: Colors.black,
          child: Semantics(
            container: true,
            liveRegion: true,
            label: text,
            child: ExcludeSemantics(
              child: BloomNativeView(
                child: BloomNativeColumn(
                  alignment: BloomNativeAlignment.center,
                  children: [BloomNativeText(text)],
                ).padding(16).colorScheme(BloomNativeColorScheme.dark),
              ),
            ),
          ),
        )
      : _flutter();

  Widget _flutter() => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Semantics(
          liveRegion: true,
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              height: 22 / 15,
              color: Colors.white,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 画面位置的加载：黑底、中央的加载指示器（48）。
class VideoPlayerLoading extends StatelessWidget {
  const VideoPlayerLoading({super.key, this.note});

  /// 写在指示器下面的说明。
  final String? note;

  @override
  Widget build(BuildContext context) {
    if (nativeShellOf(context)) {
      return ColoredBox(
        color: Colors.black,
        child: IgnorePointer(
          child: BloomNativeView(
            child: BloomNativeColumn(
              alignment: BloomNativeAlignment.center,
              children: [
                BloomNativeProgress(),
                if (note case final note?)
                  BloomNativeText(
                    note,
                    style: BloomNativeTextStyle.footnote,
                    secondary: true,
                  ),
              ],
            ).colorScheme(BloomNativeColorScheme.dark),
          ),
        ),
      );
    }
    final indicator = switch (AppPlatformStyle.of(context)) {
      AppPlatformStyle.cupertino => const NativeSpinner(
        dark: true,
        child: CupertinoActivityIndicator(color: Colors.white, radius: 14),
      ),
      // 黑底上用深色主题的强调色。
      AppPlatformStyle.material => Theme(
        data: appThemeOf(context, Brightness.dark),
        child: const SizedBox.square(dimension: 48, child: AppProgressRing()),
      ),
      AppPlatformStyle.fluent => const FluentVideoDarkTheme(
        child: SizedBox.square(dimension: 48, child: AppProgressRing()),
      ),
    };
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: note == null
            ? indicator
            : Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  indicator,
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      note!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
