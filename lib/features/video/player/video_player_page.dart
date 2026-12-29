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
import 'fluent_player_error.dart';
import 'fluent_video_controls.dart';
import 'video_audio_session.dart';
import 'video_background_playback.dart';
import 'video_media_session.dart';
import 'video_player_detail.dart';
import 'material_video_controls.dart';
import 'video_episode_panel.dart';
import 'video_fullscreen.dart';
import 'cupertino_video_controls.dart';
import 'video_playback.dart';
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
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    return VideoPageFrame(
      data: _pageData(),
      unitTitle: _unitTitle,
      fullscreen: _fullscreen.isFullscreen,
      onExitFullscreen: _exitFullscreen,
      fullscreenBack: _missing || _error != null || _playerError != null,
      actions: cupertino ? const [] : _touchActions(),
      barItems: cupertino ? _barItems() : const [],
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

  /// iOS 顶栏右侧：字幕与「···」。
  List<AppBarItem> _barItems() => [
    if (_externalSubs.isNotEmpty || _embeddedSubs.isNotEmpty)
      AppBarItem(
        label: context.l10n.subtitles,
        icon: _subChoice is SubtitleChoiceOff
            ? Icons.subtitles_off_outlined
            : Icons.subtitles,
        menu: [
          for (final item in _subtitleItems())
            AppMenuItem(
              value: () => _chooseSubtitle(item.value),
              selected: item.selected,
              label: item.label,
            ),
        ],
      ),
    AppBarItem(
      label: context.l10n.more,
      icon: Icons.more_horiz,
      menu: _moreItems(),
    ),
  ];

  List<AppMenuItem<VoidCallback>> _moreItems({bool fullscreen = false}) => [
    if (!fullscreen)
      AppMenuItem(
        value: () => _chooseRate(context),
        label: context.l10n.speedLabel(_rate),
      ),
    if (_streams.length > 1)
      AppMenuItem(
        value: () => _chooseStream(context),
        label: _streamIndex < 0
            ? context.l10n.quality
            : context.l10n.qualityLabel(
                streamText(context.l10n, streamLabel(_streams, _streamIndex)),
              ),
      ),
  ];

  /// 安卓标题栏右侧的按钮；安卓全屏时倍速与选集单独列出（画板 A2-17）。
  List<Widget> _touchActions({bool fullscreen = false}) => [
    if (_externalSubs.isNotEmpty || _embeddedSubs.isNotEmpty) _subtitleMenu(),
    if (fullscreen) ...[
      Builder(
        builder: (context) =>
            VideoTextButton('$_rate×', onPressed: () => _chooseRate(context)),
      ),
      if (_playlist != null)
        Builder(
          builder: (context) => VideoTextButton(
            context.l10n.selectEpisode,
            onPressed: () => _showEpisodes(context),
          ),
        ),
    ],
    if (!fullscreen || _streams.length > 1)
      AppMenuButton<VoidCallback>(
        tooltip: context.l10n.more,
        onSelected: (open) => open(),
        items: _moreItems(fullscreen: fullscreen),
      ),
  ];

  /// iOS 全屏时顶部右侧的胶囊（ios.md §5.20）。
  List<Widget> _cupertinoFullscreenActions() => [
    if (_streams.length > 1)
      Builder(
        builder: (context) => CupertinoVideoPill(
          label: context.l10n.quality,
          text: _streamIndex < 0
              ? context.l10n.quality
              : streamText(context.l10n, streamLabel(_streams, _streamIndex)),
          onPressed: () => _chooseStream(context),
        ),
      ),
    Builder(
      builder: (context) => CupertinoVideoPill(
        label: context.l10n.speed,
        text: '$_rate×',
        onPressed: () => _chooseRate(context),
      ),
    ),
  ];

  Future<void> _showSubtitleChoices() async {
    final choice = await showVideoChoices<SubtitleChoice>(
      context,
      title: context.l10n.subtitles,
      items: _subtitleItems(),
    );
    if (choice != null && mounted) _chooseSubtitle(choice);
  }

  Future<void> _chooseRate(BuildContext context) async {
    final rate = await showVideoChoices<double>(
      context,
      title: context.l10n.speed,
      items: [
        for (final s in _speeds)
          AppMenuItem(value: s, selected: s == _rate, label: '$s×'),
      ],
    );
    if (rate != null && mounted) await _player.setRate(rate);
  }

  Future<void> _chooseStream(BuildContext context) async {
    final streams = _streams;
    final index = await showVideoChoices<int>(
      context,
      title: context.l10n.quality,
      items: [
        for (var i = 0; i < streams.length; i++)
          AppMenuItem(
            value: i,
            selected: i == _streamIndex,
            label: streamText(context.l10n, streamLabel(streams, i)),
          ),
      ],
    );
    // 面板打开期间可能已自动换到下一集，序号对不上了。
    if (index != null && mounted && identical(streams, _streams)) {
      _switchStream(index);
    }
  }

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

  /// Windows 按钮行右侧的菜单：字幕、清晰度、倍速。
  List<FluentVideoMenu> _fluentMenus() {
    final subtitles = _subtitleItems();
    return [
      if (_externalSubs.isNotEmpty || _embeddedSubs.isNotEmpty)
        FluentVideoMenu(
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
        ),
      if (_streams.length > 1)
        FluentVideoMenu(
          label: context.l10n.quality,
          text: _streamIndex >= 0
              ? streamText(context.l10n, streamLabel(_streams, _streamIndex))
              : context.l10n.quality,
          items: [
            for (var i = 0; i < _streams.length; i++)
              AppMenuItem(
                value: () => _switchStream(i),
                selected: i == _streamIndex,
                label: streamText(context.l10n, streamLabel(_streams, i)),
              ),
          ],
        ),
      FluentVideoMenu(
        label: context.l10n.speed,
        text: '$_rate×',
        items: [
          for (final s in _speeds)
            AppMenuItem(
              value: () => _player.setRate(s),
              selected: s == _rate,
              label: '$s×',
            ),
        ],
      ),
    ];
  }

  Widget _subtitleMenu() => AppMenuButton<SubtitleChoice>(
    tooltip: context.l10n.subtitles,
    onSelected: _chooseSubtitle,
    icon: Icon(
      _subChoice is SubtitleChoiceOff
          ? Icons.subtitles_off_outlined
          : Icons.subtitles,
    ),
    items: _subtitleItems(),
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

  Widget _subtitlesAndDesktopControls(VideoState state) => Stack(
    children: [
      Positioned.fill(child: VideoSubtitleOverlay(cues: _subtitles)),
      Positioned.fill(child: AdaptiveVideoControls(state)),
    ],
  );

  Widget _buildPlayer(BuildContext context) {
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
                  controls: touch || _loading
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
              if (_loading)
                Positioned.fill(child: VideoPlayerLoading(note: _loadingNote)),
              if (touch)
                Positioned.fill(
                  child: VideoTouchControls(
                    playback: _playback,
                    onPlayPause: _audioSession.cancelInterruptionResume,
                    loading: _loading,
                    fullscreen: _fullscreen.isFullscreen,
                    onToggleFullscreen: _toggleFullscreen,
                    onBack: _exitFullscreen,
                    title: _workTitle,
                    subtitle: _unitTitle,
                    onPrevious: neighbor(-1),
                    onNext: neighbor(1),
                    actions: material
                        ? _touchActions(fullscreen: true)
                        : _cupertinoFullscreenActions(),
                    onSubtitles:
                        material ||
                            _externalSubs.isEmpty && _embeddedSubs.isEmpty
                        ? null
                        : _showSubtitleChoices,
                  ),
                ),
              if (_playerError case final message? when fluent)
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
        if (_playerError case final message? when !fluent)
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
  Widget build(BuildContext context) => ColoredBox(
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
    final indicator = switch (AppPlatformStyle.of(context)) {
      AppPlatformStyle.cupertino => const CupertinoActivityIndicator(
        color: Colors.white,
        radius: 14,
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
