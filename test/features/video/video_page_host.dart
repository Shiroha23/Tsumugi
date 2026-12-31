// 视频页测试共用：不碰 libmpv 的播放器、代理与下载，以及用真实路由打开视频页。
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart'
    show nativeShellProvider;
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/video/media_proxy_providers.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/shared/video/video_settings.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const videoSource = 'com.example.stories';
const videoItem = 'https://example.com/作品/7?q=%25';
const videoTitle = '砂糖城的纸船';

/// 地址里的特殊字符要原样还原。
String unitId(int line, int episode) => '线$line/集$episode?x=%';

Detail videoDetail({int lines = 2, int episodes = 12, bool rich = true}) =>
    Detail(
      id: videoItem,
      title: videoTitle,
      author: rich ? '白鹭工作室' : null,
      cover: rich ? 'https://example.com/cover.png' : null,
      description: rich
          ? '月光下的砂糖城每年只下一场雨。纸船从屋檐出发，绕过七扇门，把写给远方的信送到海边。' * 4
          : null,
      tags: rich ? const ['奇幻', '冒险', '日常', '原创'] : const [],
      status: rich ? SeriesStatus.ongoing : SeriesStatus.unknown,
      groups: [
        for (var l = 1; l <= lines; l++)
          UnitGroup(
            name: '线路 $l',
            units: [
              for (var i = 1; i <= episodes; i++)
                Unit(id: unitId(l, i), title: '第$i集'),
            ],
          ),
      ],
    );

const videoContent = VideoContent(
  streams: [
    StreamRef(url: 'https://example.com/paper.mp4', quality: '1080p'),
    StreamRef(url: 'https://example.com/paper-sd.mp4', quality: '720p'),
  ],
);

class FakeVideoPlayer extends PlatformPlayer {
  FakeVideoPlayer() : super(configuration: const PlayerConfiguration());

  final starts = <Duration>[];
  int pauses = 0;
  bool disposed = false;

  @override
  Future<void> dispose() {
    disposed = true;
    return super.dispose();
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final start = (playable as Media).start ?? Duration.zero;
    starts.add(start);
    state = state.copyWith(
      playing: play,
      duration: const Duration(minutes: 24, seconds: 10),
    );
    durationController.add(state.duration);
    playingController.add(play);
    setPosition(start + const Duration(milliseconds: 1));
  }

  void setPosition(Duration position) {
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true);
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    pauses++;
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {}

  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
    rateController.add(rate);
  }
}

class FakeVideoController extends Fake implements VideoController {
  FakeVideoController(this.player);

  @override
  final Player player;
  @override
  final id = ValueNotifier<int?>(1);
  @override
  final notifier = ValueNotifier<PlatformVideoController?>(null);

  void dispose() {
    id.dispose();
    notifier.dispose();
  }
}

class _Proxy implements ProxiedStream {
  @override
  Uri get url => Uri.parse('https://example.com/paper.mp4');
  @override
  List<HlsSubtitleRendition> get subtitleTracks => const [];
  @override
  bool get isLocal => false;
  @override
  Null get lastFailure => null;
  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// [lookup] 决定哪些剧集已下载；[snapshot] 为离线时可用的详情。
class FakeVideoDownloads implements DownloadLibrary {
  FakeVideoDownloads(this.lookup, {this.snapshot});

  final Future<DownloadedVideo?> Function(String unitId) lookup;
  final Detail? snapshot;

  @override
  Future<DownloadedVideo?> video(
    String sourceId,
    String itemId,
    String unitId,
  ) => lookup(unitId);

  @override
  Future<Detail?> detailSnapshot(String sourceId, String itemId) async =>
      snapshot;

  static final local = DownloadedVideo(
    dir: Directory('.'),
    manifest: const VideoManifest.file(
      sourceKey: 'paper',
      label: '高清',
      file: VideoFileState(),
    ),
    layout: const LocalVideoLayout(root: 'media.bin', playlists: {}, files: {}),
    subtitles: const [],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 启动应用并装好一个视频源；[progress] 非空时作品已收藏并看到这里，[shelved] 时只收藏、没看过。
Future<(AppHarness, List<FakeVideoPlayer>)> videoApp(
  WidgetTester tester, {
  required AppPlatformStyle style,
  Size size = const Size(390, 844),
  Future<Detail> Function(String)? onDetail,
  Future<MediaContent> Function(String)? onContent,
  ({String unit, int position})? progress,
  bool shelved = false,
  DownloadLibrary? downloads,
  List<DownloadUnit> downloaded = const [],
  bool videoControls = false,
  Widget? app,
  bool nativeShell = false,
}) async {
  final players = <FakeVideoPlayer>[];
  final harness = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(
        manifest,
        onDetail: onDetail ?? (_) async => videoDetail(),
        onContent: onContent ?? (_) async => videoContent,
      ),
    ),
    style: style,
    nativeControls: nativeShell,
    overrides: [
      if (nativeShell) nativeShellProvider.overrideWithValue(true),
      videoPlayerFactoryProvider.overrideWithValue(() {
        final platform = FakeVideoPlayer();
        players.add(platform);
        final player = Player(platformPlayer: platform);
        final controller = videoControls ? FakeVideoController(player) : null;
        if (controller != null) addTearDown(controller.dispose);
        return (player: player, controller: controller);
      }),
      subtitlePreferencesStoreProvider.overrideWithValue(
        MemorySubtitlePreferencesStore(),
      ),
      videoSettingsStoreProvider.overrideWithValue(MemoryVideoSettingsStore()),
      openProxiedStreamProvider.overrideWithValue((_, _) async => _Proxy()),
      openLocalVideoProvider.overrideWithValue((_) async => _Proxy()),
      if (downloads != null)
        downloadLibraryProvider.overrideWithValue(downloads),
      if (downloaded.isNotEmpty)
        downloadUnitsProvider(
          videoSource,
          videoItem,
        ).overrideWith((_) => Stream.value(downloaded)),
    ],
  );
  await harness.install(tester, [
    fakeManifestJson(videoSource, name: '示例影视', type: MediaType.video),
  ]);
  if (progress != null || shelved) {
    await tester.runAsync(() async {
      const item = LibraryItem(
        sourceId: videoSource,
        itemId: videoItem,
        title: videoTitle,
        mediaType: MediaType.video,
      );
      await harness.container.read(libraryRepositoryProvider).add(item);
      if (progress == null) return;
      await harness.container
          .read(historyRepositoryProvider)
          .recordProgress(
            item,
            unitId: progress.unit,
            unitTitle: '第3集',
            position: progress.position,
          );
    });
  }
  await harness.pump(tester, size: size, app: app);
  return (harness, players);
}

/// 播放中的进度圈、自动隐藏计时会让 pumpAndSettle 停不下来时使用。
Future<void> pumpFrames(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> closeVideoApp(WidgetTester tester, AppHarness app) async {
  await app.dispose(tester);
  // 播放器的诊断日志延迟一秒。
  await tester.pump(const Duration(seconds: 1));
}

DownloadUnit downloadedUnit(String id, String title) => DownloadUnit(
  sourceId: videoSource,
  itemId: videoItem,
  unitId: id,
  title: title,
  groupName: '线路 1',
  index: 0,
  status: DownloadStatus.done,
  completedFiles: 1,
  totalFiles: 1,
  bytes: 1,
  errorCode: null,
  queueOrder: 0,
  updatedAt: DateTime(2026),
);
