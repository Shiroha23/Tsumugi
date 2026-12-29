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
import '../../../l10n/l10n.dart';
import '../../../core/text/app_text.dart';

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

class _VideoPlayerPageState extends ConsumerState<VideoPlayerPage> {
  late final _engine = ref.read(videoPlayerFactoryProvider)();
  Player get _player => _engine.player;
  late final PlayerVideoPlayback _playback = PlayerVideoPlayback(
    _player,
    onSeek: (position) => _mediaSession?.seeked(position),
  );
  late final VideoAudioSession _audioSession;
  VideoMediaSession? _mediaSession;
  bool get _continuesInBackground =>
      _mediaSession?.canContinueInBackground ?? false;
  late final _backgroundTrack = BackgroundVideoTrack(
    currentTrack: () => _player.state.track.video,
    setTrack: _player.setVideoTrack,
  );
  int _lifecycleGeneration = 0;
  final _fullscreen = VideoFullscreenController();
  late final _background = VideoBackgroundPause(
    enabled: () => mounted && _touch,
    continuePlayback: () => _continuesInBackground,
    onBackground: _pauseForBackground,
    onBackgroundPlayback: () {
      _lifecycleGeneration++;
      if (_loading) _backgroundLoad = true;
      if (_stream != null) _backgroundTrack.disable().ignore();
    },
    onResume: () => _onResume().ignore(),
  );

  /// 播放器子树：全屏切换布局时保留状态。
  final _playerKey = GlobalKey();
  final _subscriptions = <StreamSubscription<Object?>>[];

  late String _unitId = widget.unitId;

  /// 当前所在线路（同一 id 出现在多条线路时用于定位）。
  int? _line;
  late Duration? _initialStart = widget.start;

  ProxiedStream? _stream;

  /// 当前剧集已下载：经本地来源会话播放，不调用 `content()`（architecture §4.5.1「离线回放」）。
  DownloadedVideo? _local;
  List<StreamRef> _streams = const [];
  int _streamIndex = -1;

  /// 用户选过的清晰度标签，换集时优先沿用。
  String? _quality;

  /// 写入历史的条目快照（详情加载后得到）。
  LibraryItem? _item;
  VideoPlaylist? _playlist;
  MediaDetailData? _detail;
  String? _sourceName;
  Future<Uint8List?>? _sessionArtwork;

  Object? _error;
  String? _playerError;

  /// 真正从起始位置开始播放之前为 true：用加载遮罩盖住画面并隐藏控件，不记录进度。
  bool _loading = true;

  /// iOS：写在加载图标下面的说明（ios.md §4.6）。
  String? _loadingNote;
  bool _hardened = false;
  bool _autoNextHandled = false;
  double _rate = 1;
  int _generation = 0;
  final _detailNavigation = DetailNavigation();
  bool _leaving = false;
  late bool _resumePending = widget.resume;
  bool _resumeCheckStarted = false;

  /// 在 initState 中取得：dispose 时不能再使用 ref。
  late final VideoProgressRecorder _recorder;
  late final SubtitlePreferencesStore _subtitleStore;

  // 字幕（architecture §5.2「字幕」）。
  late final _subtitles = VideoSubtitleController(
    playback: _playback,
    embeddedText: _player.stream.subtitle,
  );

  /// 当前剧集的外挂字幕（`content.subtitles`）。
  List<SubtitleRef> _externalSubs = const [];

  /// 当前流的内嵌字幕轨：HLS 字幕轨（[_hlsSubs]，编号 `hls:<n>`）在前，libmpv 报告的容器内字幕流（[_playerSubs]）在后。
  List<EmbeddedSubtitle> _embeddedSubs = const [];

  /// 当前流的 HLS 字幕轨（代理会话登记，不交给播放器，architecture §6.4.7），开始播放后读取。
  List<HlsSubtitleRendition> _hlsSubs = const [];

  /// libmpv 报告的字幕轨（单文件容器内的字幕流）。
  List<EmbeddedSubtitle> _playerSubs = const [];

  /// 当前流的 `demuxer-start-time`：HLS 字幕轨的时间换算用。
  Duration _presentationStart = Duration.zero;

  /// 当前流已取得的 HLS 字幕轨（按地址，最近用过的在后）；换流时清空，最多 [_maxHlsCache] 条
  /// （每条轨道最多 8 MB 原文，审查意见：不能让反复切轨把所有轨道都留在内存里）。
  final _hlsCache = <String, SubtitleDocument>{};
  static const _maxHlsCache = 2;

  /// 正在取的 HLS 字幕轨地址；换流、改选其他字幕时取消（[_hlsCancel]）。
  String? _hlsLoading;
  NetCancellation _hlsCancel = NetCancellation();
  int _hlsGeneration = 0;
  SubtitleChoice _subChoice = const SubtitleChoiceOff();

  /// 按记住的选择自动选字幕；用户在本集手动选择后为 false。
  bool _subAuto = true;
  SubtitlePreference? _subPref;
  bool _subPrefLoaded = false;

  /// 本集已取得的外挂字幕、正在取的与取失败的（下标）；换集时清空。
  final _subCache = <int, SubtitleDocument>{};
  final _subPending = <int>{};
  final _subFailed = <int>{};
  int _subGeneration = 0;

  /// 换集或离开页面时取消仍在取的外挂字幕。
  NetCancellation _subCancel = NetCancellation();

  /// 当前流已开始播放、轨道列表已确定（之前找不到记住的内嵌轨不代表它不存在）。
  bool _embeddedKnown = false;

  /// 用户选了尚未取得的外挂字幕 / HLS 字幕轨：取得成功后才记住（失败时不记住）。
  SubtitleChoice? _subRememberPending;

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(videoProgressRecorderProvider);
    _subtitleStore = ref.read(subtitlePreferencesStoreProvider);
    _subtitleStore
        .load(widget.sourceId)
        .then(
          (p) {
            if (!mounted) return;
            _subPref = p;
            _subPrefLoaded = true;
            _autoPickSubtitle();
          },
          onError: (Object e) {
            debugPrint('[subtitle] preference: $e');
            if (!mounted) return;
            _subPrefLoaded = true;
            _autoPickSubtitle();
          },
        );
    _audioSession = VideoAudioSession(
      session: ref.read(audioSessionControllerProvider),
      playback: _playback,
      canResume: () => !_leaving && !_background.shouldPause,
    );
    _fullscreen.addListener(_onFullscreenChanged);
    _background.attach();
    _subscriptions
      ..add(_player.stream.error.listen(_onPlayerError))
      ..add(_player.stream.position.listen((_) => _report()))
      ..add(
        _player.stream.playing.listen((playing) {
          if (!playing) _report(immediate: true);
        }),
      )
      ..add(_player.stream.completed.listen(_onCompleted))
      ..add(_player.stream.duration.listen((_) => _updateSessionMetadata()))
      ..add(_player.stream.tracks.listen(_onTracks))
      ..add(
        _player.stream.rate.listen((r) {
          if (mounted) setState(() => _rate = r);
        }),
      );
    // 诊断日志（debugPrint：release 构建在 Android 上同样进入 logcat）。
    // libmpv 的警告 / 错误总是输出（播放器只上报这两级）；状态变化只在详细日志开启时输出。
    void log(String m) => debugPrint('[player] $m');
    _subscriptions.add(
      _player.stream.log.listen(
        (l) => log('mpv ${l.level} ${l.prefix}: ${l.text}'),
      ),
    );
    if (videoVerboseLogs) {
      _subscriptions
        ..add(_player.stream.duration.listen((d) => log('duration $d')))
        ..add(_player.stream.buffering.listen((b) => log('buffering $b')))
        ..add(_player.stream.completed.listen((c) => log('completed $c')))
        ..add(
          _player.stream.track.listen(
            (t) => log('subtitle track ${t.subtitle.id}'),
          ),
        )
        ..add(
          _player.stream.subtitle.listen((t) => log('sub-text ${t.first}')),
        );
    }
    ref.listenManual(
      videoPlayerDetailProvider((widget.sourceId, widget.itemId)),
      (_, next) => _onDetail(next),
      fireImmediately: true,
    );
    _loadSettingsAndPlay();
  }

  Future<void> _loadSettingsAndPlay() async {
    // 设置在打开播放页时读取一次，播放中修改下次打开生效。
    final store = ref.read(videoSettingsStoreProvider);
    final settings = await store.load();
    if (!mounted) return;
    if (settings.backgroundPlayback && _touch) {
      _mediaSession = VideoMediaSession(
        session: ref.read(mediaSessionControllerProvider),
        playback: _playback,
        moveEpisode: (offset) {
          final at = _location;
          final target = at == null ? null : _playlist?.neighbor(at, offset);
          if (target != null) _openEpisode(target);
        },
        cancelInterruptionResume: _audioSession.cancelInterruptionResume,
        onUnavailable: () {
          if (_background.inBackground) _pauseForBackground();
        },
      );
      ref.read(sourceRegistryProvider).get(widget.sourceId).then((source) {
        if (!mounted) return;
        _sourceName = source?.name;
        _updateSessionMetadata();
      }).ignore();
    }
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null) _background.didChangeAppLifecycleState(state);
    if (_generation == 0) await _load();
  }

  // ---------------------------------------------------------------------------
  // 移动端：全屏、切到后台

  /// Android / iOS：触控控件、页面内全屏、切到后台时暂停。
  bool get _touch => isTouchVideoPlatform(Theme.of(context).platform);

  void _pauseForBackground() {
    _lifecycleGeneration++;
    _audioSession.cancelInterruptionResume();
    if (_player.state.playing) _player.pause().ignore();
  }

  Future<void> _onResume() async {
    _backgroundTrack.restore().ignore();
    final stream = _stream;
    if (_loading || stream == null) return;
    final generation = _generation;
    final lifecycle = ++_lifecycleGeneration;
    final state = _player.state;
    await recoverVideoProxy(
      origin: Uri.parse(stream.url.origin),
      position: state.position,
      isLocal: stream.isLocal,
      stillCurrent: () =>
          _current(generation) &&
          lifecycle == _lifecycleGeneration &&
          !_background.inBackground,
      invalidate: () => ref.invalidate(mediaProxyProvider),
      reopen: (position, {required skipLocal}) => _load(
        start: position,
        skipLocal: skipLocal,
        pauseAfterOpen: !state.playing,
      ).ignore(),
    );
  }

  void _onFullscreenChanged() {
    if (mounted) setState(() {});
  }

  void _toggleFullscreen() {
    if (_fullscreen.isFullscreen) {
      _exitFullscreen();
      return;
    }
    final width = _player.state.width;
    final height = _player.state.height;
    _fullscreen
        .enter(
          aspectRatio:
              width != null && height != null && width > 0 && height > 0
              ? width / height
              : null,
        )
        .ignore();
  }

  void _exitFullscreen() {
    if (!mounted) return;
    final phone = MediaQuery.sizeOf(context).shortestSide < phoneShortestSide;
    _fullscreen.exit(phone: phone).ignore();
  }

  // ---------------------------------------------------------------------------
  // 详情、剧集与进度

  void _onDetail(AsyncValue<MediaDetailData> value) {
    final data = value.value;
    if (data == null) return;
    if (_detail != data) {
      _detail = data;
      _sessionArtwork = null;
      _sessionDescription = null;
    }
    final playlist = VideoPlaylist(data.detail);
    setState(() {
      _playlist = playlist;
      _line = playlist.locate(_unitId, preferLine: _line)?.line ?? _line;
    });
    _updateSessionMetadata();
    videoItemSnapshot(
      library: ref.read(libraryRepositoryProvider),
      history: ref.read(historyRepositoryProvider),
      sourceId: widget.sourceId,
      itemId: widget.itemId,
      detail: data.detail,
      sourceHeaders: data.sourceHeaders,
    ).then((item) {
      if (!mounted) return;
      _item = item;
      _report();
    }, onError: (Object e) => debugPrint('[player] item snapshot: $e'));
  }

  EpisodeLocation? get _location =>
      _playlist?.locate(_unitId, preferLine: _line);

  String? get _unitTitle {
    final at = _location;
    return (at == null ? null : _playlist?.unitAt(at)?.title) ?? widget.title;
  }

  (int, String, String, Duration, bool, bool)? _sessionDescription;

  void _updateSessionMetadata() {
    final session = _mediaSession;
    if (session == null || _loading || _error != null || _playerError != null) {
      return;
    }
    final detail = _detail;
    final title = _unitTitle ?? context.l10n.video;
    final subtitle = [?detail?.detail.title, ?_sourceName].join(' · ');
    final duration = _player.state.duration;
    final at = _location;
    final hasNext = at != null && _playlist?.neighbor(at, 1) != null;
    final hasPrevious = at != null && _playlist?.neighbor(at, -1) != null;
    final description = (
      _generation,
      title,
      subtitle,
      duration,
      hasNext,
      hasPrevious,
    );
    if (_sessionDescription == description) return;
    _sessionDescription = description;
    if (detail?.detail.cover case final cover? when cover.isNotEmpty) {
      _sessionArtwork ??= mediaSessionArtwork(
        ref
            .read(sourceImageLoaderProvider)
            .load(
              widget.sourceId,
              ImageRef(url: cover, headers: detail!.sourceHeaders),
            ),
      );
    }
    session
        .describe(
          title: title,
          subtitle: subtitle,
          duration: duration,
          hasNext: hasNext,
          hasPrevious: hasPrevious,
          artwork: _sessionArtwork,
        )
        .ignore();
  }

  /// 报告当前进度（加载中、详情未到时不报告）。
  Future<void>? _report({bool immediate = false}) {
    final item = _item;
    final title = _unitTitle;
    if (_leaving ||
        _resumePending ||
        _loading ||
        _error != null ||
        item == null ||
        title == null) {
      return null;
    }
    final state = _player.state;
    return _recorder.report(
      VideoPlaybackProgress(
        item: item,
        unitId: _unitId,
        unitTitle: title,
        position: state.position,
        finished: isFinished(
          state.position,
          state.duration,
          completed: state.completed,
        ),
      ),
      immediate: immediate,
    );
  }

  void _onCompleted(bool completed) {
    if (!completed || _leaving || _loading || _autoNextHandled || !mounted) {
      return;
    }
    _report(immediate: true);
    final at = _location;
    final next = at == null ? null : _playlist?.neighbor(at, 1);
    if (next == null) return; // 最后一集：停在结尾
    _autoNextHandled = true;
    _openEpisode(next);
  }

  void _onPlayerError(String e) {
    if (!mounted || _leaving) return;
    // 已下载的文件缺失 / 损坏：标为未下载并改用网络（architecture §4.5.1）。
    if (_stream case final s? when s.isLocal && s.localFileError) {
      _fallBackToNetwork();
      return;
    }
    // 代理记录的上游失败（白名单、人机验证、超时……）比播放器的错误文字更有用：
    // 人机验证 / 登录时显示「打开验证页」，完成后重新加载。
    final failure = _stream?.lastFailure;
    final error = failure?.toSourceException();
    if (_continuesInBackground &&
        (_background.inBackground || _backgroundLoad)) {
      _audioSession.cancelInterruptionResume();
      _player.pause().ignore();
      _mediaSession?.failed(
        error == null
            ? context.l10n.playbackFailed
            : backgroundPlaybackError(error, context.l10n),
      );
    }
    _exitFullscreen();
    setState(() {
      if (error != null) {
        _error = error;
      } else {
        _playerError = e;
      }
    });
  }

  /// 换到 [at]；[start] 为 null 时使用该剧集记录的进度。
  void _openEpisode(EpisodeLocation at, {Duration? start}) {
    if (_leaving) return;
    final unit = _playlist?.unitAt(at);
    if (unit == null) return;
    _report(immediate: true);
    if (unit.id != widget.unitId) _resumePending = false;
    setState(() {
      _unitId = unit.id;
      _line = at.line;
    });
    _load(start: start);
  }

  void _switchLine(int line) {
    final at = _location;
    if (at == null) return;
    final target = _playlist?.switchLine(at, line);
    if (target == null) return;
    // 同一集的另一条线路：保持当前位置。
    _openEpisode(target, start: _loading ? null : _player.state.position);
  }

  void _switchStream(int index) {
    if (_leaving ||
        index == _streamIndex ||
        index < 0 ||
        index >= _streams.length) {
      return;
    }
    final start = _loading ? _initialStart : _player.state.position;
    _report(immediate: true);
    _quality = streamLabel(_streams, index);
    _play(index, start: start ?? Duration.zero);
  }

  /// 起始位置：显式给出的 → 该剧集记录的进度 → 0。
  Future<Duration> _resolveStart(Duration? start) async {
    if (start != null) return start;
    final initial = _initialStart;
    if (initial != null && _unitId == widget.unitId) {
      _initialStart = null;
      return initial;
    }
    final saved = await ref
        .read(historyRepositoryProvider)
        .unitProgress(widget.sourceId, widget.itemId, _unitId);
    final ms = saved?.position;
    return ms != null && ms > 0 ? Duration(milliseconds: ms) : Duration.zero;
  }

  void _checkResume() {
    // 浮出菜单也是路由；这里建立依赖，菜单关闭后会重新构建并再次检查。
    final current = ModalRoute.isCurrentOf(context) == true;
    if (!_resumePending || _resumeCheckStarted || _leaving) return;
    final value = ref.watch(
      mediaDetailProvider(widget.sourceId, widget.itemId),
    );
    if (value is AsyncError) {
      // 详情请求出错时仍允许离线快照提供播放进度。
      _resumePending = false;
      return;
    }
    if (value is! AsyncData<MediaDetailData>) return;
    final exists =
        VideoPlaylist(value.value.detail).locate(widget.unitId) != null;
    // 只有改开详情页时才要求播放页在最前面。
    if (!exists && !current) return;
    _resumeCheckStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_resumePending || _leaving) return;
      if (!exists) {
        final local = await ref
            .read(downloadLibraryProvider)
            .video(widget.sourceId, widget.itemId, widget.unitId);
        if (!mounted || !_resumePending || _leaving) return;
        if (local == null) {
          if (ModalRoute.isCurrentOf(context) == true) {
            await _openDetail(replace: true);
          } else {
            _resumeCheckStarted = false;
          }
          return;
        }
      }
      _resumePending = false;
      _report();
    });
  }

  Future<void> _openDetail({bool replace = false}) async {
    var started = false;
    Duration? position;
    final left = await _detailNavigation.open(
      context,
      location: VideoRoutes.detail(widget.sourceId, widget.itemId),
      pattern: VideoRoutes.detailPattern,
      sourceId: widget.sourceId,
      itemId: widget.itemId,
      replace: replace,
      prepare: () async {
        final saved = replace ? null : _report(immediate: true);
        started = true;
        position = _loading ? _initialStart : _player.state.position;
        setState(() => _leaving = true);
        _generation++;
        _audioSession.cancelInterruptionResume();
        // 暂停或写入失败时照样离开，不把页面留在不可操作的状态。
        try {
          await _player.pause();
        } on Object catch (e) {
          debugPrint('[player] pause before detail: $e');
        }
        _stream?.close();
        _stream = null;
        try {
          await saved;
        } on Object catch (e) {
          debugPrint('[player] save progress: $e');
        }
      },
    );
    if (left || !started || !mounted) return;
    // 离开途中被弹层等打断：恢复页面，停在原位置。
    setState(() {
      _leaving = false;
      _resumeCheckStarted = false;
    });
    _load(start: position, pauseAfterOpen: true);
  }

  // ---------------------------------------------------------------------------
  // 加载与播放

  /// 这次加载仍是最新的（没有被重试、换集或页面销毁取代）。
  bool _current(int generation) => mounted && generation == _generation;

  /// 本地文件不可用：标为未下载，从当前位置改用网络播放。
  void _fallBackToNetwork() {
    final local = _local;
    final position = _loading ? null : _player.state.position;
    _local = null;
    if (local != null) {
      ref
          .read(downloadLibraryProvider)
          .markBroken(
            widget.sourceId,
            widget.itemId,
            _unitId,
            context.l10n.playbackFileUnavailable,
          )
          .ignore();
    }
    final text = context.l10n.downloadedUnavailableOnline;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      _loadingNote = text;
    } else {
      showAppMessage(context, content: Text(text));
    }
    _load(start: position, skipLocal: true).whenComplete(() {
      if (mounted && _loadingNote != null) setState(() => _loadingNote = null);
    });
  }

  /// 取当前剧集的 content 并播放；已下载的剧集从本地播放（[skipLocal] 时跳过）。
  Future<void> _load({
    Duration? start,
    bool skipLocal = false,
    bool pauseAfterOpen = false,
  }) async {
    if (_leaving) return;
    // 上一集的流在新一集的 content 到达前不可再选（否则会以旧流播放、进度记到新一集）。
    _streams = const [];
    _streamIndex = -1;
    _local = null;
    final generation = _begin();
    _setExternalSubtitles(const []);
    try {
      if (!skipLocal) {
        final local = await ref
            .read(downloadLibraryProvider)
            .video(widget.sourceId, widget.itemId, _unitId);
        if (!_current(generation)) return;
        if (local != null) {
          final from = await _resolveStart(start);
          if (!_current(generation)) return;
          _local = local;
          // 清晰度菜单只列已下载的那一个。
          _streams = [StreamRef(url: '', quality: local.label)];
          _setExternalSubtitles([
            for (final (s, _) in local.subtitles)
              SubtitleRef(
                url: '',
                lang: s.lang,
                format: s.format,
                charset: s.charset,
              ),
          ]);
          await _open(generation, 0, from, pauseAfterOpen: pauseAfterOpen);
          return;
        }
      }
      final source = await ref.read(
        sourceInstanceProvider(widget.sourceId).future,
      );
      if (_leaving) return;
      final unitId = _unitId;
      final content = await source.content(unitId);
      if (!_current(generation)) return;
      if (content is! VideoContent) {
        throw const SourceException(
          SourceErrorCode.parse,
          AppText(AppTextId.errNotVideo),
        );
      }
      final streams = playableStreams(content);
      if (streams.isEmpty) {
        throw SourceException(
          SourceErrorCode.unsupported,
          content.streams.isEmpty
              ? const AppText(AppTextId.errNoPlayableStream)
              : const AppText(AppTextId.errDashUnsupported),
        );
      }
      final from = await _resolveStart(start);
      if (!_current(generation)) return;
      _streams = streams;
      _setExternalSubtitles(content.subtitles);
      await _open(
        generation,
        pickStream(streams, _quality),
        from,
        pauseAfterOpen: pauseAfterOpen,
      );
    } on Object catch (e) {
      _fail(generation, e);
    }
  }

  /// 换清晰度：沿用已取得的流列表。
  Future<void> _play(int index, {required Duration start}) async {
    final generation = _begin();
    // 内嵌轨属于具体的流：按记住的标签在新流中重新自动选择（新流没有该轨道时按默认规则）。
    if (_subChoice is SubtitleChoiceEmbedded) _subAuto = true;
    try {
      await _open(generation, index, start);
    } on Object catch (e) {
      _fail(generation, e);
    }
  }

  bool _backgroundLoad = false;

  int _begin() {
    _audioSession.cancelInterruptionResume();
    _backgroundLoad = _background.inBackground;
    _mediaSession?.loading();
    final generation = ++_generation;
    // 内嵌字幕轨属于具体的流：新流的轨道列表到达后按所选标签重新匹配，
    // 开始播放后（轨道列表已确定）才认定某条内嵌轨不存在。
    _embeddedSubs = const [];
    _hlsSubs = const [];
    _playerSubs = const [];
    _embeddedKnown = false;
    _cancelHlsSubtitle();
    _hlsCache.clear();
    if (_subChoice is SubtitleChoiceEmbedded) _subtitles.hide();
    _stream?.close();
    _stream = null;
    _autoNextHandled = false;
    setState(() {
      _loading = true;
      _error = null;
      _playerError = null;
    });
    return generation;
  }

  Future<void> _open(
    int generation,
    int index,
    Duration start, {
    bool pauseAfterOpen = false,
  }) async {
    setState(() => _streamIndex = index);
    final local = _local;
    final proxied = local != null
        ? await ref.read(openLocalVideoProvider)(local)
        : await ref.read(openProxiedStreamProvider)(
            widget.sourceId,
            _streams[index],
          );
    if (!_current(generation)) {
      proxied.close();
      return;
    }
    _stream = proxied;
    if (!_hardened) {
      await hardenVideoPlayer(_player);
      _hardened = true;
      if (!_current(generation)) return;
    }
    if (_continuesInBackground && _background.inBackground) {
      await _backgroundTrack.disable();
      if (!_current(generation)) return;
    }
    final opened = DateTime.now();
    await openVideo(
      _player,
      _engine.controller,
      proxied.url.toString(),
      start: start,
      stillCurrent: () => _current(generation),
    );
    if (!_current(generation)) return;
    // 关闭后台播放时保留原来的暂停行为；代理恢复时保留此前的暂停状态。
    if (_background.shouldPause || pauseAfterOpen) {
      _audioSession.cancelInterruptionResume();
      await _player.pause();
    } else if (_continuesInBackground && _background.inBackground) {
      await _backgroundTrack.disable(mediaChanged: true);
    }
    if (!_current(generation)) return;
    debugPrint(
      '[player] started: ${DateTime.now().difference(opened).inMilliseconds} ms '
      'start=$start position=${_player.state.position} '
      'duration=${_player.state.duration} completed=${_player.state.completed}',
    );
    setState(() => _loading = false);
    _backgroundLoad = false;
    if (_error == null && _playerError == null) {
      _updateSessionMetadata();
      _mediaSession?.opened();
    }
    _report(immediate: true);
    // HLS 字幕轨：播放器此时已取过主播放列表，会话中已登记。
    _presentationStart = await presentationStartOf(_player);
    if (!_current(generation)) return;
    _hlsSubs = proxied.subtitleTracks;
    if (videoVerboseLogs) {
      debugPrint(
        '[subtitle] hls tracks: ${_hlsSubs.length} '
        'start=$_presentationStart',
      );
    }
    _rebuildEmbedded();
    _embeddedKnown = true;
    if (_subAuto) _autoPickSubtitle();
    _applyPlayerSubtitleTrack(force: true);
    // 诊断：实际使用的解码路径（真机比较 hwdec 时看 logcat）。
    if (videoVerboseLogs) {
      Future<void>.delayed(const Duration(seconds: 1), () async {
        if (!_current(generation)) return;
        debugPrint('[player] decoder ${await describeVideoDecoder(_player)}');
      });
    }
  }

  void _fail(int generation, Object e) {
    if (!_current(generation)) return;
    if (_continuesInBackground &&
        (_backgroundLoad || _background.inBackground)) {
      _audioSession.cancelInterruptionResume();
      _player.pause().ignore();
    }
    _backgroundLoad = false;
    _mediaSession?.failed(backgroundPlaybackError(e, context.l10n));
    _exitFullscreen();
    setState(() {
      _error = e;
      _loading = false;
    });
  }

  // ---------------------------------------------------------------------------
  // 字幕

  /// 换集：换上新一集的外挂字幕，并按记录重新选择。
  void _setExternalSubtitles(List<SubtitleRef> subtitles) {
    _subGeneration++;
    _subCancel.cancel(); // 上一集仍在取的字幕
    _subCancel = NetCancellation();
    _subRememberPending = null;
    _subCache.clear();
    _subPending.clear();
    _subFailed.clear();
    _subAuto = true;
    setState(() => _externalSubs = subtitles);
    _autoPickSubtitle();
  }

  void _onTracks(Tracks tracks) {
    if (!mounted) return;
    final embedded = [
      for (final t in tracks.subtitle)
        if (t.id != 'auto' && t.id != 'no')
          EmbeddedSubtitle(t.id, title: t.title, language: t.language),
    ];
    if (listEquals(embedded, _playerSubs)) return;
    _playerSubs = embedded;
    if (!_rebuildEmbedded()) return;
    if (_subAuto) {
      _autoPickSubtitle();
    } else {
      _setSubtitle(_subChoice);
    }
  }

  /// 合并 HLS 字幕轨与 libmpv 报告的字幕轨；列表有变化时返回 true。
  bool _rebuildEmbedded() {
    final embedded = [
      for (final (i, t) in _hlsSubs.indexed)
        EmbeddedSubtitle('hls:$i', title: t.name, language: t.language),
      ..._playerSubs,
    ];
    if (listEquals(embedded, _embeddedSubs)) return false;
    if (videoVerboseLogs) {
      debugPrint(
        '[subtitle] tracks: '
        '${[for (final t in embedded) '${t.id}:${t.title}/${t.language}']}',
      );
    }
    setState(() => _embeddedSubs = embedded);
    return true;
  }

  /// 内嵌轨 [track] 对应的 HLS 字幕轨；是 libmpv 的轨道时为 null。
  HlsSubtitleRendition? _hlsTrackOf(EmbeddedSubtitle track) {
    if (!track.id.startsWith('hls:')) return null;
    final i = int.tryParse(track.id.substring(4));
    return i == null || i < 0 || i >= _hlsSubs.length ? null : _hlsSubs[i];
  }

  /// 标签为 [label] 的内嵌轨对应的 HLS 字幕轨（见 [_hlsTrackOf]）。
  HlsSubtitleRendition? _hlsTrackFor(String label) {
    final i = matchEmbeddedSubtitle(_embeddedSubs, label);
    return i < 0 ? null : _hlsTrackOf(_embeddedSubs[i]);
  }

  void _autoPickSubtitle() {
    if (!_subAuto || !_subPrefLoaded) return;
    _setSubtitle(
      pickSubtitle(
        preference: _subPref,
        external: _externalSubs,
        embedded: _embeddedSubs,
        embeddedKnown: _embeddedKnown,
        failed: _subFailed,
      ),
    );
  }

  /// 用户在菜单中选择：之后本集不再自动选择，并按源记住（外挂字幕在取得成功后才记住）。
  void _chooseSubtitle(SubtitleChoice choice) {
    _subAuto = false;
    _subRememberPending = null;
    switch (choice) {
      case SubtitleChoiceExternal(:final index):
        _subFailed.remove(index); // 手动选择时重试
        if (!_subCache.containsKey(index)) _subRememberPending = choice;
      case SubtitleChoiceEmbedded(:final label):
        if (_hlsTrackFor(label) case final t?
            when !_hlsCache.containsKey(t.url)) {
          _subRememberPending = choice;
        }
      case SubtitleChoiceOff():
    }
    _setSubtitle(choice);
    if (_subRememberPending == null) _rememberSubtitle(choice);
  }

  void _rememberSubtitle(SubtitleChoice choice) {
    final preference = subtitlePreferenceFor(choice, _externalSubs);
    _subPref = preference;
    _subtitleStore.save(widget.sourceId, preference).catchError((Object e) {
      debugPrint('[subtitle] save preference: $e');
    });
  }

  void _setSubtitle(SubtitleChoice choice) {
    final changed = choice != _subChoice;
    if (changed) setState(() => _subChoice = choice);
    final hls = switch (choice) {
      SubtitleChoiceEmbedded(:final label) => _hlsTrackFor(label),
      _ => null,
    };
    if (hls?.url != _hlsLoading) _cancelHlsSubtitle();
    switch (choice) {
      case SubtitleChoiceOff():
        _subtitles.hide();
      case SubtitleChoiceExternal(:final index):
        if (_subCache[index] case final document?) {
          _subtitles.showDocument(document);
        } else {
          _subtitles.hide();
          _loadExternalSubtitle(index);
        }
      case SubtitleChoiceEmbedded(:final label):
        if (hls != null) {
          if (_hlsCache.remove(hls.url) case final document?) {
            _hlsCache[hls.url] = document; // 移到最近用过
            _subtitles.showDocument(document);
          } else if (_hlsLoading != hls.url) {
            _subtitles.hide();
            _loadHlsSubtitle(hls, label);
          }
        } else if (matchEmbeddedSubtitle(_embeddedSubs, label) >= 0) {
          _subtitles.showEmbedded();
        } else {
          _subtitles.hide(); // 轨道列表尚未到达
        }
    }
    _applyPlayerSubtitleTrack();
  }

  /// 让播放器选中与 [_subChoice] 相符的内嵌轨；未选内嵌轨时不选任何字幕轨（`sid=no`，不多取字幕分片）。
  ///
  /// [force]：即使 media_kit 记录的当前轨道已相同也再设置一次。打开新流期间轨道列表会经历
  /// “有 → 空 → 有”，media_kit 的 `state.track` 可能与 libmpv 实际的 `sid` 不一致（Android 真机上
  /// 自动选择内嵌轨后没有字幕），新流开始播放时强制设置一次。
  void _applyPlayerSubtitleTrack({bool force = false}) {
    final current = _player.state.track.subtitle;
    SubtitleTrack target = SubtitleTrack.no();
    if (_subChoice case SubtitleChoiceEmbedded(:final label)) {
      final i = matchEmbeddedSubtitle(_embeddedSubs, label);
      if (i < 0) return; // 轨道列表尚未到达
      final id = _embeddedSubs[i].id;
      target = _player.state.tracks.subtitle.firstWhere(
        (t) => t.id == id,
        orElse: SubtitleTrack.no,
      );
    }
    if (force || current.id != target.id) {
      if (videoVerboseLogs) {
        debugPrint('[subtitle] set track ${current.id} → ${target.id}');
      }
      _player.setSubtitleTrack(target).catchError((Object e) {
        debugPrint('[subtitle] set track: $e');
      });
    }
  }

  Future<void> _loadExternalSubtitle(int index) async {
    if (!_subPending.add(index)) return;
    final generation = _subGeneration;
    try {
      final local = _local;
      final document = local != null
          ? await loadDownloadedSubtitle(
              local.subtitles[index].$2,
              local.subtitles[index].$1,
            )
          : await ref.read(loadSubtitleProvider)(
              widget.sourceId,
              _externalSubs[index],
              cancellation: _subCancel,
            );
      if (!mounted || generation != _subGeneration) return;
      _subCache[index] = document;
      if (_subChoice == SubtitleChoiceExternal(index)) {
        _subtitles.showDocument(document);
        if (_subRememberPending == SubtitleChoiceExternal(index)) {
          _subRememberPending = null;
          _rememberSubtitle(_subChoice);
        }
      }
    } on Object catch (e) {
      if (!mounted || generation != _subGeneration) return;
      debugPrint('[subtitle] load failed: $e');
      _subFailed.add(index);
      if (_subRememberPending == SubtitleChoiceExternal(index)) {
        _subRememberPending = null;
      }
      if (_subChoice != SubtitleChoiceExternal(index)) return;
      // 退回关闭（不记住），本集不再自动选择其他字幕；播放不受影响。
      _subAuto = false;
      _setSubtitle(const SubtitleChoiceOff());
      _subtitleFailed(
        context.l10n.subtitleLoadFailed(
          subtitleText(
            context.l10n,
            externalSubtitleLabel(_externalSubs, index),
          ),
          subtitleErrorMessage(e, context.l10n),
        ),
      );
    } finally {
      if (generation == _subGeneration) _subPending.remove(index);
    }
  }

  void _subtitleFailed(String text) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      _subtitles.showNotice(text);
    } else {
      showAppMessage(context, content: Text(text));
    }
  }

  void _cancelHlsSubtitle() {
    if (_hlsLoading == null) return;
    _hlsLoading = null;
    _hlsGeneration++;
    _hlsCancel.cancel();
    _hlsCancel = NetCancellation();
  }

  /// 取当前流的 HLS 字幕轨 [track]（标签 [label]），边取边显示；失败时与外挂字幕相同：提示并退回关闭。
  Future<void> _loadHlsSubtitle(
    HlsSubtitleRendition track,
    String label,
  ) async {
    final stream = _stream;
    if (stream == null) return;
    _cancelHlsSubtitle();
    final generation = ++_hlsGeneration;
    _hlsLoading = track.url;
    bool current() => mounted && generation == _hlsGeneration;
    bool chosen() => _subChoice == SubtitleChoiceEmbedded(label);
    try {
      final document = await loadStreamSubtitleTrack(
        track,
        presentationStart: _presentationStart,
        position: _player.state.position,
        cancellation: _hlsCancel,
        onProgress: (d) {
          if (current() && chosen()) _subtitles.showDocument(d);
        },
      );
      if (!current()) return;
      _hlsLoading = null;
      _hlsCache[track.url] = document;
      while (_hlsCache.length > _maxHlsCache) {
        _hlsCache.remove(_hlsCache.keys.first);
      }
      if (!chosen()) return;
      _subtitles.showDocument(document);
      if (_subRememberPending == SubtitleChoiceEmbedded(label)) {
        _subRememberPending = null;
        _rememberSubtitle(_subChoice);
      }
    } on Object catch (e) {
      if (!current()) return;
      _hlsLoading = null;
      debugPrint('[subtitle] hls load failed: $e');
      if (_subRememberPending == SubtitleChoiceEmbedded(label)) {
        _subRememberPending = null;
      }
      if (!chosen() || !mounted) return;
      _subAuto = false;
      _setSubtitle(const SubtitleChoiceOff());
      _subtitleFailed(
        context.l10n.subtitleLoadFailed(
          subtitleText(context.l10n, label),
          subtitleErrorMessage(e, context.l10n),
        ),
      );
    }
  }

  @override
  void dispose() {
    windowFullscreen.value = false;
    _report(immediate: true);
    _generation++; // 进行中的加载不再操作播放器
    _background.detach();
    _fullscreen
      ..removeListener(_onFullscreenChanged)
      ..restore().ignore()
      ..dispose();
    _subCancel.cancel();
    _hlsCancel.cancel();
    _subtitles.dispose();
    _audioSession.dispose();
    _mediaSession?.dispose();
    _playback.dispose();
    for (final s in _subscriptions) {
      s.cancel().ignore();
    }
    _player.dispose().ignore();
    _stream?.close();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 界面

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
            ? Text(
                title.isNotEmpty ? title : _unitTitle ?? context.l10n.playback,
              )
            : cupertino
            ? _CupertinoTitle(
                _item?.title ?? '',
                _unitTitle ?? context.l10n.playback,
              )
            : AppPageTitle(
                _item?.title ?? '',
                _unitTitle ?? context.l10n.playback,
              ),
        actions: fluent
            ? [
                if (MediaQuery.sizeOf(context).width >= windowDetailMinWidth)
                  WindowCaptionButton(
                    label: context.l10n.details,
                    onPressed: _openDetail,
                  ),
              ]
            : _touchActions(),
      ),
      player: KeyedSubtree(key: _playerKey, child: _buildPlayer(context)),
      panel: panel,
    );
    return fluent
        ? WindowCaptionContent(
            title: title.isEmpty ? context.l10n.play : title,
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
          builder: (context) => VideoTextButton(
            context.l10n.selectEpisode,
            onPressed: () => _showEpisodes(context),
          ),
        ),
    ],
    if (!fullscreen || _streams.length > 1)
      Builder(
        builder: (context) => AppMenuButton<VoidCallback>(
          tooltip: context.l10n.more,
          icon: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
              ? const Icon(Icons.more_horiz)
              : null,
          onSelected: (open) => open(),
          items: [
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
                        streamText(
                          context.l10n,
                          streamLabel(_streams, _streamIndex),
                        ),
                      ),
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
        tooltip: context.l10n.quality,
        onOpenChanged: onMenuOpenChanged,
        onSelected: _switchStream,
        items: [
          for (var i = 0; i < _streams.length; i++)
            AppMenuItem(
              value: i,
              selected: i == _streamIndex,
              label: streamText(context.l10n, streamLabel(_streams, i)),
            ),
        ],
        child: Text(
          _streamIndex >= 0
              ? streamText(context.l10n, streamLabel(_streams, _streamIndex))
              : '',
        ),
      ),
    if (includeSubtitles &&
        (_externalSubs.isNotEmpty || _embeddedSubs.isNotEmpty))
      _subtitleMenu(onMenuOpenChanged: onMenuOpenChanged),
    AppMenuButton<double>(
      tooltip: context.l10n.speed,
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
    tooltip: context.l10n.subtitles,
    onOpenChanged: onMenuOpenChanged,
    onSelected: _chooseSubtitle,
    icon: Icon(
      _subChoice is SubtitleChoiceOff
          ? Icons.subtitles_off_outlined
          : Icons.subtitles,
    ),
    items: _subtitleItems(),
    child: label ? Text(context.l10n.subtitles) : null,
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
