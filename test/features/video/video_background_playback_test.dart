import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:tsumugi/features/video/player/video_background_playback.dart';
import 'package:tsumugi/features/video/player/video_fullscreen.dart';

void main() {
  for (final enabled in [false, true]) {
    testWidgets('后台播放开关为 $enabled 时的暂停与轨道切换', (tester) async {
      final original = VideoTrack('2', '视频轨', null);
      var current = original;
      var pauses = 0;
      final track = BackgroundVideoTrack(
        currentTrack: () => current,
        setTrack: (value) async => current = value,
      );
      final lifecycle = VideoBackgroundPause(
        enabled: () => true,
        continuePlayback: () => enabled,
        onBackground: () => pauses++,
        onBackgroundPlayback: () => track.disable(),
        onResume: () => track.restore(),
      );
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.hidden);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(lifecycle.shouldPause, !enabled);
      expect(pauses, enabled ? 0 : 1);
      expect(current.id, enabled ? 'no' : original.id);
      lifecycle.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(current, original);
      expect(lifecycle.shouldPause, isFalse);
      expect(pauses, enabled ? 0 : 1);
    });
  }

  test('后台换集后恢复新媒体的视频轨', () async {
    var current = VideoTrack.auto();
    final track = BackgroundVideoTrack(
      currentTrack: () => current,
      setTrack: (value) async => current = value,
    );
    await track.disable();
    final next = VideoTrack('3', null, null);
    current = next;
    await track.disable(mediaChanged: true);
    expect(current.id, 'no');
    await track.restore();
    expect(current, next);
  });

  test('自检通过或播放已变更时保留代理', () async {
    final origin = Uri.parse('http://127.0.0.1:8080');
    for (final isLocal in [false, true]) {
      for (final healthy in [false, true]) {
        await recoverVideoProxy(
          origin: origin,
          position: Duration.zero,
          isLocal: isLocal,
          stillCurrent: () => healthy,
          invalidate: () => fail('不应使代理失效'),
          reopen: (_, {required skipLocal}) => fail('不应重新打开'),
          check: (uri) async {
            expect(uri, origin);
            return healthy;
          },
        );
      }
    }
  });

  for (final (label, isLocal) in [('在线', false), ('离线', true)]) {
    test('$label 会话自检失败后重建代理，从原位置按原播放方式重新打开', () async {
      final origin = Uri.parse('http://127.0.0.1:8080');
      const position = Duration(seconds: 42);
      final calls = <Object>[];
      await recoverVideoProxy(
        origin: origin,
        position: position,
        isLocal: isLocal,
        stillCurrent: () => true,
        invalidate: () => calls.add('invalidate'),
        reopen: (from, {required skipLocal}) =>
            calls.add((from, skipLocal ? '在线' : '离线')),
        check: (uri) async {
          calls.add(uri);
          return false;
        },
      );
      expect(calls, [origin, 'invalidate', (position, label)]);
    });
  }
}
