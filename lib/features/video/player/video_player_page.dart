import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/bold_text.dart';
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
import '../../../sources/model/content.dart';
import '../../../sources/network_error_mapping.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/runtime/source_runtime.dart';
import '../../../sources/source.dart';
import '../../common/detail/media_detail_provider.dart';
import '../../common/open_detail.dart';
import '../video_routes.dart';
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
import 'video_player_layout.dart';
import 'video_playlist.dart';
import 'video_progress.dart';
import 'video_subtitles.dart';
import 'video_touch_controls.dart';

part 'video_player_session.dart';

/// 视频播放页（architecture §5.2「视频播放」、§6.4）：取 `content(unitId)` 的流，经本地媒体代理交给
/// media_kit（libmpv）播放。桌面用 media_kit 的桌面控件（快捷键、窗口全屏）；Android / iOS 用
/// [VideoTouchControls] 与页面内全屏（[VideoFullscreenController]）。清晰度与倍速在标题栏菜单
/// （移动端全屏时在顶栏）；选集与线路在画面下方（宽屏时在右侧）。字幕菜单同在标题栏，字幕由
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
    this.start,
    this.resume = false,
  });

  final String sourceId;
  final String itemId;
  final String unitId;
  final String? title;

  /// 起始位置；为 null 时使用该剧集记录的进度。
  final Duration? start;
  final bool resume;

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
    final playlist = _playlist;
    final readUnits =
        ref.watch(readUnitIdsProvider(widget.sourceId, widget.itemId)).value ??
        const <String>{};
    final panel = playlist == null
        ? const Center(child: AppProgressRing())
        : VideoEpisodePanel(
            playlist: playlist,
            current: _location,
            readUnitIds: readUnits,
            onOpen: _openEpisode,
            onSwitchLine: _switchLine,
          );

    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    if (fluent) {
      _checkResume();
    } else {
      _resumePending = false;
    }
    final title = [_item?.title, _unitTitle].whereType<String>().join(' · ');
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final layout = VideoPlayerLayout(
      fullscreen: _fullscreen.isFullscreen,
      onExitFullscreen: _exitFullscreen,
      appBar: AppBar(
        centerTitle: cupertino ? true : null,
        automaticallyImplyLeading:
            !(WindowCaptionScope.maybeOf(context)?.hasBack ?? false),
        titleSpacing: fluent ? null : 0,
        title: fluent
            ? Text(title.isNotEmpty ? title : _unitTitle ?? '播放')
            : cupertino
            ? _CupertinoTitle(_item?.title ?? '', _unitTitle ?? '播放')
            : AppPageTitle(_item?.title ?? '', _unitTitle ?? '播放'),
        actions: fluent
            ? [
                if (MediaQuery.sizeOf(context).width >= windowDetailMinWidth)
                  WindowCaptionButton(label: '详情', onPressed: _openDetail),
              ]
            : _touchActions(),
      ),
      player: KeyedSubtree(key: _playerKey, child: _buildPlayer(context)),
      panel: panel,
    );
    return fluent
        ? WindowCaptionContent(
            title: title.isEmpty ? '播放' : title,
            onDetail: _openDetail,
            child: ExcludeFocus(
              excluding: _leaving,
              child: AbsorbPointer(absorbing: _leaving, child: layout),
            ),
          )
        : layout;
  }

  /// 安卓与 iOS 标题栏右侧的按钮；安卓全屏时倍速与选集单独列出（画板 A2-17）。
  List<Widget> _touchActions({bool fullscreen = false}) => [
    if (_externalSubs.isNotEmpty || _embeddedSubs.isNotEmpty) _subtitleMenu(),
    if (fullscreen) ...[
      Builder(
        builder: (context) =>
            VideoTextButton('$_rate×', onPressed: () => _chooseRate(context)),
      ),
      if (_playlist != null)
        Builder(
          builder: (context) =>
              VideoTextButton('选集', onPressed: () => _showEpisodes(context)),
        ),
    ],
    if (!fullscreen || _streams.length > 1)
      Builder(
        builder: (context) => AppMenuButton<VoidCallback>(
          tooltip: '更多',
          icon: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
              ? const Icon(Icons.more_horiz)
              : null,
          onSelected: (open) => open(),
          items: [
            if (!fullscreen)
              AppMenuItem(
                value: () => _chooseRate(context),
                label: '倍速 · $_rate×',
              ),
            if (_streams.length > 1)
              AppMenuItem(
                value: () => _chooseStream(context),
                label: _streamIndex < 0
                    ? '清晰度'
                    : '清晰度 · ${streamLabel(_streams, _streamIndex)}',
              ),
          ],
        ),
      ),
  ];

  /// iOS 全屏时顶部右侧的胶囊（ios.md §5.20）。
  List<Widget> _cupertinoFullscreenActions() => [
    if (_streams.length > 1)
      Builder(
        builder: (context) => CupertinoVideoPill(
          label: '清晰度',
          text: _streamIndex < 0 ? '清晰度' : streamLabel(_streams, _streamIndex),
          onPressed: () => _chooseStream(context),
        ),
      ),
    Builder(
      builder: (context) => CupertinoVideoPill(
        label: '倍速',
        text: '$_rate×',
        onPressed: () => _chooseRate(context),
      ),
    ),
  ];

  Future<void> _showSubtitleChoices() async {
    final choice = await showVideoChoices<SubtitleChoice>(
      context,
      title: '字幕',
      items: _subtitleItems(),
    );
    if (choice != null && mounted) _chooseSubtitle(choice);
  }

  Future<void> _chooseRate(BuildContext context) async {
    final rate = await showVideoChoices<double>(
      context,
      title: '倍速',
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
      title: '清晰度',
      items: [
        for (var i = 0; i < streams.length; i++)
          AppMenuItem(
            value: i,
            selected: i == _streamIndex,
            label: streamLabel(streams, i),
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
          shrinkWrap: true,
          onOpen: (at) => close(() => _openEpisode(at)),
          onSwitchLine: (line) => close(() => _switchLine(line)),
        ),
      );
    },
  );

  /// 清晰度与倍速菜单（标题栏；移动端全屏时在顶栏）。
  List<Widget> _menus({
    bool includeSubtitles = true,
    ValueChanged<bool>? onMenuOpenChanged,
  }) => [
    if (_streams.length > 1)
      AppMenuButton<int>(
        tooltip: '清晰度',
        onOpenChanged: onMenuOpenChanged,
        onSelected: _switchStream,
        items: [
          for (var i = 0; i < _streams.length; i++)
            AppMenuItem(
              value: i,
              selected: i == _streamIndex,
              label: streamLabel(_streams, i),
            ),
        ],
        child: Text(
          _streamIndex >= 0 ? streamLabel(_streams, _streamIndex) : '',
        ),
      ),
    if (includeSubtitles &&
        (_externalSubs.isNotEmpty || _embeddedSubs.isNotEmpty))
      _subtitleMenu(onMenuOpenChanged: onMenuOpenChanged),
    AppMenuButton<double>(
      tooltip: '倍速',
      onOpenChanged: onMenuOpenChanged,
      onSelected: _player.setRate,
      items: [
        for (final s in _speeds)
          AppMenuItem(value: s, selected: s == _rate, label: '$s×'),
      ],
      child: Text('$_rate×'),
    ),
  ];

  Widget _subtitleMenu({
    bool label = false,
    ValueChanged<bool>? onMenuOpenChanged,
  }) => AppMenuButton<SubtitleChoice>(
    tooltip: '字幕',
    onOpenChanged: onMenuOpenChanged,
    onSelected: _chooseSubtitle,
    icon: Icon(
      _subChoice is SubtitleChoiceOff
          ? Icons.subtitles_off_outlined
          : Icons.subtitles,
    ),
    items: _subtitleItems(),
    child: label ? const Text('字幕') : null,
  );

  List<AppMenuItem<SubtitleChoice>> _subtitleItems() => [
    AppMenuItem(
      value: const SubtitleChoiceOff(),
      selected: _subChoice is SubtitleChoiceOff,
      label: '关闭',
    ),
    for (var i = 0; i < _externalSubs.length; i++)
      AppMenuItem(
        value: SubtitleChoiceExternal(i),
        selected: _subChoice == SubtitleChoiceExternal(i),
        label: externalSubtitleLabel(_externalSubs, i),
      ),
    for (var i = 0; i < _embeddedSubs.length; i++)
      AppMenuItem(
        value: SubtitleChoiceEmbedded(embeddedSubtitleLabel(_embeddedSubs, i)),
        selected:
            _subChoice ==
            SubtitleChoiceEmbedded(embeddedSubtitleLabel(_embeddedSubs, i)),
        label: '${embeddedSubtitleLabel(_embeddedSubs, i)}（内嵌）',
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
        VideoSubtitleOverlay(cues: _subtitles),
        FluentVideoControls(
          playback: _playback,
          onPlayPause: _audioSession.cancelInterruptionResume,
          onFullscreen: state.toggleFullscreen,
          onVolume: _player.setVolume,
          volume: _player.state.volume,
          volumeChanges: _player.stream.volume,
          onPrevious: previous == null ? null : () => _openEpisode(previous),
          onNext: next == null ? null : () => _openEpisode(next),
          subtitleBuilder: _externalSubs.isEmpty && _embeddedSubs.isEmpty
              ? null
              : (onMenuOpenChanged) => _subtitleMenu(
                  label: true,
                  onMenuOpenChanged: onMenuOpenChanged,
                ),
          optionsBuilder: (onMenuOpenChanged) => _menus(
            includeSubtitles: false,
            onMenuOpenChanged: onMenuOpenChanged,
          ),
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
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: _loadingNote == null
                          ? const AppProgressRing()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 12,
                              children: [
                                const AppProgressRing(),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    _loadingNote!,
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
                  ),
                ),
              if (touch)
                Positioned.fill(
                  child: VideoTouchControls(
                    playback: _playback,
                    onPlayPause: _audioSession.cancelInterruptionResume,
                    loading: _loading,
                    fullscreen: _fullscreen.isFullscreen,
                    onToggleFullscreen: _toggleFullscreen,
                    onBack: _exitFullscreen,
                    title: _item?.title,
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
              title: Text('播放出错：$message'),
              trailing: AppButton(
                variant: AppButtonVariant.text,
                onPressed: _load,
                child: const Text('重试'),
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

/// iOS 的行内标题：作品名在上，集数在下，居中。
class _CupertinoTitle extends StatelessWidget {
  const _CupertinoTitle(this.title, this.subtitle);

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (title.isNotEmpty)
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            height: 22 / 17,
            letterSpacing: 0,
            fontWeight: systemWeight(context, FontWeight.w600),
          ),
        ),
      Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.of(context).supporting
            .copyWith(fontSize: 12, height: 16 / 12),
      ),
    ],
  );
}
