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

  test('自检失败先使代理失效，再从保存的位置重新打开', () async {
    final origin = Uri.parse('http://127.0.0.1:8080');
    const position = Duration(seconds: 42);
    final calls = <Object>[];
    for (final (healthy, current) in [
      (true, true),
      (false, false),
      (false, true),
    ]) {
      calls.clear();
      await recoverVideoProxy(
        origin: origin,
        position: position,
        stillCurrent: () => current,
        invalidate: () => calls.add('invalidate'),
        reopen: calls.add,
        check: (uri) async {
          calls.add(uri);
          return healthy;
        },
      );
      expect(calls, [
        origin,
        if (!healthy && current) ...['invalidate', position],
      ]);
    }
  });
}
