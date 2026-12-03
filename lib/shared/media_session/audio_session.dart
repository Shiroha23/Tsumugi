import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

sealed class AudioSessionEvent {
  const AudioSessionEvent();
}

class AudioInterruptionBegan extends AudioSessionEvent {
  const AudioInterruptionBegan();
}

class AudioInterruptionEnded extends AudioSessionEvent {
  const AudioInterruptionEnded({required this.shouldResume});

  final bool shouldResume;
}

class AudioBecomingNoisy extends AudioSessionEvent {
  const AudioBecomingNoisy();
}

/// 播放器的系统音频会话（iOS）或音频焦点（Android）。
abstract interface class AudioSessionController {
  Future<void> activate();
  Future<void> deactivate();
  Stream<AudioSessionEvent> get events;
}

class MethodChannelAudioSessionController implements AudioSessionController {
  MethodChannelAudioSessionController([
    this._channel = const MethodChannel(channelName),
  ]) {
    _channel.setMethodCallHandler(_handleCall);
  }

  static const channelName = 'io.github.tsumugi/media_session';

  final MethodChannel _channel;
  final _events = StreamController<AudioSessionEvent>.broadcast();

  @override
  Stream<AudioSessionEvent> get events => _events.stream;

  Future<void> _handleCall(MethodCall call) async {
    if (call.method != 'audio.event') return;
    final event = switch (call.arguments) {
      {'type': 'interruptionBegan'} => const AudioInterruptionBegan(),
      {'type': 'interruptionEnded', 'shouldResume': final bool shouldResume} =>
        AudioInterruptionEnded(shouldResume: shouldResume),
      {'type': 'interruptionEnded'} => const AudioInterruptionEnded(
        shouldResume: false,
      ),
      {'type': 'becomingNoisy'} => const AudioBecomingNoisy(),
      _ => null,
    };
    if (event != null) _events.add(event);
  }

  Future<void> _invoke(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } on PlatformException catch (e) {
      debugPrint('[audio_session] $method: $e');
    } on MissingPluginException {
      // 无原生通道的测试环境。
    }
  }

  @override
  Future<void> activate() => _invoke('audio.activate');

  @override
  Future<void> deactivate() => _invoke('audio.deactivate');

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_events.close());
  }
}

class NoopAudioSessionController implements AudioSessionController {
  const NoopAudioSessionController();

  @override
  Future<void> activate() async {}

  @override
  Future<void> deactivate() async {}

  @override
  Stream<AudioSessionEvent> get events => const Stream.empty();
}

final audioSessionControllerProvider = Provider<AudioSessionController>((ref) {
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
    return const NoopAudioSessionController();
  }
  final controller = MethodChannelAudioSessionController();
  ref.onDispose(controller.dispose);
  return controller;
});
