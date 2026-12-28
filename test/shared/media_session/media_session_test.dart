import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/media_session/audio_session.dart';
import 'package:tsumugi/shared/media_session/media_session.dart';

import '../../support/l10n.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel(
    MethodChannelAudioSessionController.channelName,
  );

  test('音频事件与媒体命令共享通道，未知方法被忽略', () async {
    final audio = MethodChannelAudioSessionController(channel);
    final media = MethodChannelMediaSessionController(zhL10n, channel);
    final events = <AudioSessionEvent>[];
    final commands = <MediaCommand>[];
    var unavailable = 0;
    final audioSubscription = audio.events.listen(events.add);
    final mediaSubscription = media.commands.listen(commands.add);
    final unavailableSubscription = media.unavailable.listen(
      (_) => unavailable++,
    );
    addTearDown(audioSubscription.cancel);
    addTearDown(mediaSubscription.cancel);
    addTearDown(unavailableSubscription.cancel);
    addTearDown(audio.dispose);
    addTearDown(media.dispose);

    Future<void> send(String method, Object? args) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, args)),
          null,
        );
    await send('audio.event', {'type': 'becomingNoisy'});
    await send('other', {'type': 'next'});
    await send('session.command', {'type': 'seekTo', 'positionMs': '123'});
    await send('session.command', {'type': 'seekTo', 'positionMs': 123});
    await send('session.unavailable', null);
    expect(unavailable, 1);
    expect(events, [isA<AudioBecomingNoisy>()]);
    expect(commands, [
      isA<MediaSeekTo>().having(
        (c) => c.position.inMilliseconds,
        'positionMs',
        123,
      ),
    ]);

    media.dispose();
    await send('audio.event', {'type': 'interruptionBegan'});
    expect(events.last, isA<AudioInterruptionBegan>());
  });

  test('媒体方法与载荷使用 session 前缀，原生未实现时可继续', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final media = MethodChannelMediaSessionController(zhL10n, channel);
    addTearDown(media.dispose);
    expect(await media.activate(), isFalse);
    await media.updateMetadata(
      const MediaMetadata(
        title: '第 1 集',
        subtitle: '作品 · 源',
        duration: Duration(seconds: 60),
      ),
    );
    await media.updatePlayback(
      MediaPlayback(
        playing: true,
        position: const Duration(seconds: 2),
        rate: 1.5,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(3000),
      ),
    );
    await media.setAvailableActions({MediaAction.play, MediaAction.next});
    await media.requestNotificationPermission();
    await media.deactivate();
    expect(calls.map((c) => c.method), [
      'session.activate',
      'session.updateMetadata',
      'session.updatePlayback',
      'session.setAvailableActions',
      'session.requestNotificationPermission',
      'session.deactivate',
    ]);
    expect(calls[1].arguments, {
      'title': '第 1 集',
      'subtitle': '作品 · 源',
      'durationMs': 60000,
      'artwork': null,
    });
    expect(calls[2].arguments, {
      'playing': true,
      'positionMs': 2000,
      'rate': 1.5,
      'updatedAtMs': 3000,
      'loading': false,
      'error': null,
    });
    expect(calls[3].arguments, ['play', 'next']);
    expect(calls[4].arguments, isNull);
    expect(await const NoopMediaSessionController().activate(), isFalse);
    expect(await const NoopMediaSessionController().commands.toList(), isEmpty);
  });

  test('仅在原生返回 true 时确认媒体会话可用', () async {
    final media = MethodChannelMediaSessionController(zhL10n, channel);
    addTearDown(media.dispose);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final answer in [true, false, null, 'true']) {
      messenger.setMockMethodCallHandler(channel, (_) async => answer);
      expect(await media.activate(), answer == true);
    }
    for (final code in ['notImplemented', 'foregroundServiceFailed']) {
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(code: code);
      });
      expect(await media.activate(), isFalse);
    }
  });
}
