import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/video_audio_session.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/media_session/audio_session.dart';

import '../../tooltip_finder.dart';

class _Session implements AudioSessionController {
  final sent = StreamController<AudioSessionEvent>.broadcast();
  final calls = <String>[];
  Future<void>? activation;

  @override
  Stream<AudioSessionEvent> get events => sent.stream;

  @override
  Future<void> activate() {
    calls.add('activate');
    return activation ?? Future<void>.value();
  }

  @override
  Future<void> deactivate() async => calls.add('deactivate');
}

class _Playback extends ValueNotifier<VideoPlaybackState>
    implements VideoPlayback {
  _Playback()
    : super(const VideoPlaybackState(duration: Duration(minutes: 10)));

  VoidCallback? onPlay;

  @override
  Future<void> play() async {
    onPlay?.call();
    value = value.copyWith(playing: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(playing: false);
  }

  @override
  Future<void> seek(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setRate(double rate) async {
    value = value.copyWith(rate: rate);
  }
}

void main() {
  late _Session session;
  late _Playback playback;
  late VideoAudioSession audio;

  void createAudioSession() {
    session = _Session();
    playback = _Playback();
    audio = VideoAudioSession(session: session, playback: playback);
  }

  // 有待执行的假计时器时，在 widget 测试体内释放。
  void dispose() {
    audio.dispose();
    playback.dispose();
    unawaited(session.sent.close());
  }

  Future<void> send(WidgetTester tester, AudioSessionEvent event) async {
    session.sent.add(event);
    await tester.pump();
  }

  testWidgets('开始播放时激活会话，随播放页释放', (tester) async {
    createAudioSession();
    expect(session.calls, isEmpty);
    await playback.play();
    await playback.seek(const Duration(seconds: 1));
    expect(session.calls, ['activate']);
    dispose();
    expect(session.calls, ['activate', 'deactivate']);
  });

  testWidgets('只有因中断暂停且系统允许时才自动继续', (tester) async {
    createAudioSession();
    const began = AudioInterruptionBegan();
    const resume = AudioInterruptionEnded(shouldResume: true);
    await playback.play();
    await send(tester, began);
    expect(playback.value.playing, isFalse);
    await send(tester, resume);
    expect(playback.value.playing, isTrue);
    await send(tester, began);
    await send(tester, const AudioInterruptionEnded(shouldResume: false));
    expect(playback.value.playing, isFalse);
    await send(tester, began);
    await send(tester, resume);
    expect(playback.value.playing, isFalse);
    dispose();
  });

  testWidgets('中断结束后等待音频会话激活再继续播放', (tester) async {
    createAudioSession();
    await playback.play();
    await send(tester, const AudioInterruptionBegan());

    final activation = Completer<void>();
    session.calls.clear();
    session.activation = activation.future;
    playback.onPlay = () => session.calls.add('play');
    await send(tester, const AudioInterruptionEnded(shouldResume: true));
    expect(session.calls, ['activate']);
    expect(playback.value.playing, isFalse);

    activation.complete();
    await tester.pump();
    expect(session.calls.take(2), ['activate', 'play']);
    expect(playback.value.playing, isTrue);
    dispose();
  });

  testWidgets('中断后手动播放再暂停，不会自动继续', (tester) async {
    createAudioSession();
    await playback.play();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoTouchControls(
            playback: playback,
            onPlayPause: audio.cancelInterruptionResume,
            onToggleFullscreen: () {},
          ),
        ),
      ),
    );
    await send(tester, const AudioInterruptionBegan());
    expect(playback.value.playing, isFalse);
    await tester.tap(findTooltip('播放'));
    await tester.pump();
    expect(playback.value.playing, isTrue);
    await tester.tap(findTooltip('暂停'));
    await send(tester, const AudioInterruptionEnded(shouldResume: true));
    expect(playback.value.playing, isFalse);
    await tester.pumpWidget(const SizedBox());
    dispose();
  });

  testWidgets('换集清除旧中断的恢复记忆', (tester) async {
    createAudioSession();
    await playback.play();
    await send(tester, const AudioInterruptionBegan());
    audio.cancelInterruptionResume();
    await send(tester, const AudioInterruptionEnded(shouldResume: true));
    expect(playback.value.playing, isFalse);
    dispose();
  });

  testWidgets('耳机拔出时暂停，并取消因中断安排的恢复', (tester) async {
    createAudioSession();
    const noisy = AudioBecomingNoisy();
    const resume = AudioInterruptionEnded(shouldResume: true);
    await playback.play();
    await send(tester, noisy);
    expect(playback.value.playing, isFalse);
    await send(tester, resume);
    expect(playback.value.playing, isFalse);
    await playback.play();
    await send(tester, const AudioInterruptionBegan());
    await send(tester, noisy);
    await send(tester, resume);
    expect(playback.value.playing, isFalse);
    dispose();
  });

  testWidgets('暂停满 5 分钟释放会话，继续播放时重新激活', (tester) async {
    createAudioSession();
    await playback.play();
    await playback.pause();
    await tester.pump(const Duration(minutes: 4));
    await playback.play();
    await tester.pump(const Duration(minutes: 1));
    expect(session.calls, ['activate', 'activate']);

    await send(tester, const AudioInterruptionBegan());
    await tester.pump(const Duration(minutes: 4, seconds: 59));
    expect(session.calls, ['activate', 'activate']);
    await tester.pump(const Duration(seconds: 1));
    expect(session.calls, ['activate', 'activate', 'deactivate']);
    await send(tester, const AudioInterruptionEnded(shouldResume: true));
    expect(playback.value.playing, isFalse);
    await playback.play();
    expect(session.calls.last, 'activate');
    dispose();
    expect(session.calls.last, 'deactivate');
  });
}
