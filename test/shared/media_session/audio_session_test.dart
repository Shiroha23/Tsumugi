import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/media_session/audio_session.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const channel = MethodChannel(
    MethodChannelAudioSessionController.channelName,
  );

  test('空实现可激活、释放且无事件', () async {
    const controller = NoopAudioSessionController();
    await controller.activate();
    await controller.deactivate();
    expect(await controller.events.toList(), isEmpty);
  });

  test('音频会话方法与原生通道一致', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final controller = MethodChannelAudioSessionController(channel);
    addTearDown(controller.dispose);

    await controller.activate();
    await controller.deactivate();
    expect(methods, ['audio.activate', 'audio.deactivate']);
  });

  test('解析原生音频事件，忽略未知事件、方法和无效参数', () async {
    final controller = MethodChannelAudioSessionController(channel);
    addTearDown(controller.dispose);
    final events = <AudioSessionEvent>[];
    final subscription = controller.events.listen(events.add);
    addTearDown(subscription.cancel);

    Future<void> send(
      Object? arguments, {
      String method = 'audio.event',
    }) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        null,
      );
    }

    await send({'type': 'interruptionBegan'});
    await send({'type': 'unknown'});
    await send({'type': 'becomingNoisy'}, method: 'other.event');
    await send('interruptionBegan');
    await send({'type': 'interruptionEnded', 'shouldResume': true});
    await send({'type': 'interruptionEnded', 'shouldResume': false});
    await send({'type': 'interruptionEnded'});
    await send({'type': 'becomingNoisy'});

    expect(events, [
      isA<AudioInterruptionBegan>(),
      isA<AudioInterruptionEnded>().having(
        (e) => e.shouldResume,
        'shouldResume',
        isTrue,
      ),
      isA<AudioInterruptionEnded>().having(
        (e) => e.shouldResume,
        'shouldResume',
        isFalse,
      ),
      isA<AudioInterruptionEnded>().having(
        (e) => e.shouldResume,
        'shouldResume',
        isFalse,
      ),
      isA<AudioBecomingNoisy>(),
    ]);
  });
}
