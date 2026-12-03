import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/video/player/video_media_session.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/shared/media_session/media_session.dart';
import 'package:tsumugi/sources/source.dart';

class _Session extends NoopMediaSessionController {
  final sent = StreamController<MediaCommand>.broadcast();
  final metadata = <MediaMetadata>[];
  final states = <MediaPlayback>[];
  final actions = <Set<MediaAction>>[];
  final calls = <String>[];

  @override
  Stream<MediaCommand> get commands => sent.stream;

  @override
  Future<void> activate() async => calls.add('activate');

  @override
  Future<void> deactivate() async => calls.add('deactivate');

  @override
  Future<void> updateMetadata(MediaMetadata value) async => metadata.add(value);

  @override
  Future<void> updatePlayback(MediaPlayback value) async => states.add(value);

  @override
  Future<void> setAvailableActions(Set<MediaAction> value) async =>
      actions.add(value);
}

class _Playback extends ValueNotifier<VideoPlaybackState>
    implements VideoPlayback {
  _Playback()
    : super(const VideoPlaybackState(duration: Duration(seconds: 60)));

  void Function(Duration)? onSeek;

  @override
  Future<void> play() async => value = value.copyWith(playing: true);

  @override
  Future<void> pause() async => value = value.copyWith(playing: false);

  @override
  Future<void> seek(Duration position) async {
    value = value.copyWith(position: position);
    onSeek?.call(position);
  }

  @override
  Future<void> setRate(double rate) async => value = value.copyWith(rate: rate);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Session session;
  late _Playback playback;
  late VideoMediaSession media;
  late List<int> moves;

  setUp(() {
    session = _Session();
    playback = _Playback();
    moves = [];
    media = VideoMediaSession(
      session: session,
      playback: playback,
      moveEpisode: moves.add,
      cancelInterruptionResume: () {},
    );
    playback.onSeek = media.seeked;
    addTearDown(() async {
      media.dispose();
      playback.dispose();
      await session.sent.close();
    });
  });

  Future<void> describe(
    String title, {
    Future<Uint8List?>? artwork,
    bool next = true,
    bool previous = false,
  }) => media.describe(
    title: title,
    subtitle: '作品 · 源',
    duration: playback.value.duration,
    hasNext: next,
    hasPrevious: previous,
    artwork: artwork,
  );

  test('先描述剧集，首次播放激活会话后推送最新元数据与动作', () async {
    await describe('第 1 集');
    await describe('第 2 集', next: false, previous: true);
    media.opened();
    expect(session.calls, isEmpty);
    expect(session.metadata, isEmpty);
    expect(session.actions, isEmpty);

    await playback.play();

    expect(session.calls, ['activate']);
    expect(session.metadata.single.title, '第 2 集');
    expect(session.metadata.single.subtitle, '作品 · 源');
    expect(session.metadata.single.duration, const Duration(seconds: 60));
    expect(session.actions.single, contains(MediaAction.previous));
    expect(session.actions.single, isNot(contains(MediaAction.next)));
  });

  test('仅在播放、暂停、倍速、跳转与换集时推送状态，丢弃上一集封面', () async {
    expect(session.calls, isEmpty);
    await playback.play();
    media.opened();
    expect(session.calls, ['activate']);
    final cover = Completer<Uint8List?>();
    final oldDescription = describe('第 1 集', artwork: cover.future);

    playback.value = playback.value.copyWith(
      position: const Duration(seconds: 1),
    );
    playback.value = playback.value.copyWith(buffering: true);
    expect(session.states, hasLength(1));
    expect(session.metadata.map((m) => m.title), ['第 1 集']);
    await playback.setRate(1.5);
    expect(session.states.last.rate, 1.5);
    await playback.seek(const Duration(seconds: 12));
    expect(session.states.last.position.inSeconds, 12);
    await playback.pause();
    expect(session.states.last.playing, isFalse);
    media.loading();
    expect(session.states.last.loading, isTrue);
    await playback.play();
    expect(session.states, hasLength(5));
    media.opened();
    final artwork = Uint8List.fromList([1, 2, 3]);
    await describe(
      '第 2 集',
      artwork: Future.value(artwork),
      next: false,
      previous: true,
    );
    cover.complete(Uint8List(1));
    await oldDescription;
    expect(session.states, hasLength(6));
    expect(session.states.last.playing, isTrue);
    expect(session.metadata.map((m) => m.title), ['第 1 集', '第 2 集', '第 2 集']);
    expect(session.metadata.last.artwork, artwork);
    expect(session.actions.last, contains(MediaAction.previous));
    expect(session.actions.last, isNot(contains(MediaAction.next)));
  });

  testWidgets('媒体命令映射到播放、暂停、跳转和可用的换集动作', (tester) async {
    await playback.play();
    media.opened();
    await describe('第 2 集', previous: true);
    Future<void> send(MediaCommand command) async {
      session.sent.add(command);
      await tester.pump();
    }

    await send(const MediaPause());
    expect(playback.value.playing, isFalse);
    await send(const MediaPlay());
    expect(playback.value.playing, isTrue);
    await send(const MediaSeekTo(Duration(seconds: 55)));
    expect(playback.value.position.inSeconds, 55);
    await send(const MediaSkipForward());
    expect(playback.value.position.inSeconds, 60);
    await send(const MediaSkipBackward());
    expect(playback.value.position.inSeconds, 50);
    await send(const MediaPrevious());
    await send(const MediaNext());
    expect(moves, [-1, 1]);

    media.loading();
    await playback.pause();
    media.failed(
      backgroundPlaybackError(const SourceException(SourceErrorCode.challenge)),
    );
    expect(session.states.last.playing, isFalse);
    expect(session.states.last.error, '需要验证，请回到应用');
    await send(const MediaPlay());
    await send(const MediaNext());
    expect(playback.value.playing, isFalse);
    expect(moves, [-1, 1]);
  });

  test('封面按比例缩到最长边 512 并输出 PNG，坏图返回 null', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF334466), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(1024, 256);
    addTearDown(picture.dispose);
    addTearDown(image.dispose);
    final input = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final output = await mediaSessionArtwork(
      Future.value(input.buffer.asUint8List()),
    );
    final png = ByteData.sublistView(output!);
    expect(png.getUint32(0), 0x89504e47);
    expect(png.getUint32(16), 512);
    expect(png.getUint32(20), 128);
    expect(await mediaSessionArtwork(Future.value(Uint8List(4))), isNull);
  });
}
