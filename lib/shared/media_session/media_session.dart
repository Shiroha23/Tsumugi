import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_session_channel.dart';

sealed class MediaCommand {
  const MediaCommand();
}

class MediaPlay extends MediaCommand {
  const MediaPlay();
}

class MediaPause extends MediaCommand {
  const MediaPause();
}

class MediaSeekTo extends MediaCommand {
  const MediaSeekTo(this.position);

  final Duration position;
}

class MediaSkipForward extends MediaCommand {
  const MediaSkipForward();
}

class MediaSkipBackward extends MediaCommand {
  const MediaSkipBackward();
}

class MediaNext extends MediaCommand {
  const MediaNext();
}

class MediaPrevious extends MediaCommand {
  const MediaPrevious();
}

enum MediaAction {
  play,
  pause,
  seekTo,
  skipForward,
  skipBackward,
  next,
  previous,
}

class MediaMetadata {
  const MediaMetadata({
    required this.title,
    required this.subtitle,
    required this.duration,
    this.artwork,
  });

  final String title;
  final String subtitle;
  final Duration duration;
  final Uint8List? artwork;
}

class MediaPlayback {
  const MediaPlayback({
    required this.playing,
    required this.position,
    required this.rate,
    required this.updatedAt,
    this.loading = false,
    this.error,
  });

  final bool playing;
  final Duration position;
  final double rate;
  final DateTime updatedAt;
  final bool loading;
  final String? error;
}

abstract interface class MediaSessionController {
  Future<void> activate();
  Future<void> updateMetadata(MediaMetadata metadata);
  Future<void> updatePlayback(MediaPlayback playback);
  Future<void> setAvailableActions(Set<MediaAction> actions);
  Stream<MediaCommand> get commands;
  Future<void> deactivate();
}

class MethodChannelMediaSessionController implements MediaSessionController {
  MethodChannelMediaSessionController([
    this._channel = const MethodChannel(mediaSessionChannelName),
  ]) {
    _unlisten = listenToMediaSessionChannel(
      _channel,
      'session.command',
      _onCommand,
    );
  }

  final MethodChannel _channel;
  final _commands = StreamController<MediaCommand>.broadcast();
  late final void Function() _unlisten;

  @override
  Stream<MediaCommand> get commands => _commands.stream;

  void _onCommand(Object? arguments) {
    final command = switch (arguments) {
      {'type': 'play'} => const MediaPlay(),
      {'type': 'pause'} => const MediaPause(),
      {'type': 'seekTo', 'positionMs': final int ms} => MediaSeekTo(
        Duration(milliseconds: ms),
      ),
      {'type': 'skipForward'} => const MediaSkipForward(),
      {'type': 'skipBackward'} => const MediaSkipBackward(),
      {'type': 'next'} => const MediaNext(),
      {'type': 'previous'} => const MediaPrevious(),
      _ => null,
    };
    if (command != null) _commands.add(command);
  }

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>('session.$method', arguments);
    } on MissingPluginException {
      // 原生侧尚未实现该方法。
    } on PlatformException catch (e) {
      if (e.code != 'notImplemented') debugPrint('[media_session] $method: $e');
    }
  }

  @override
  Future<void> activate() => _invoke('activate');

  @override
  Future<void> updateMetadata(MediaMetadata metadata) =>
      _invoke('updateMetadata', {
        'title': metadata.title,
        'subtitle': metadata.subtitle,
        'durationMs': metadata.duration.inMilliseconds,
        'artwork': metadata.artwork,
      });

  @override
  Future<void> updatePlayback(MediaPlayback playback) =>
      _invoke('updatePlayback', {
        'playing': playback.playing,
        'positionMs': playback.position.inMilliseconds,
        'rate': playback.rate,
        'updatedAtMs': playback.updatedAt.millisecondsSinceEpoch,
        'loading': playback.loading,
        'error': playback.error,
      });

  @override
  Future<void> setAvailableActions(Set<MediaAction> actions) => _invoke(
    'setAvailableActions',
    actions.map((action) => action.name).toList(),
  );

  @override
  Future<void> deactivate() => _invoke('deactivate');

  void dispose() {
    _unlisten();
    unawaited(_commands.close());
  }
}

class NoopMediaSessionController implements MediaSessionController {
  const NoopMediaSessionController();

  @override
  Future<void> activate() async {}

  @override
  Future<void> updateMetadata(MediaMetadata metadata) async {}

  @override
  Future<void> updatePlayback(MediaPlayback playback) async {}

  @override
  Future<void> setAvailableActions(Set<MediaAction> actions) async {}

  @override
  Stream<MediaCommand> get commands => const Stream.empty();

  @override
  Future<void> deactivate() async {}
}

final mediaSessionControllerProvider = Provider<MediaSessionController>((ref) {
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
    return const NoopMediaSessionController();
  }
  final controller = MethodChannelMediaSessionController();
  ref.onDispose(controller.dispose);
  return controller;
});
