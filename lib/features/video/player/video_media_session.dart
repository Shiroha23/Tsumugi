import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../../shared/media_session/media_session.dart';
import '../../../shared/source_error_text.dart';
import 'video_playback.dart';
import '../../../l10n/l10n.dart';

/// 播放页是系统媒体控件的状态来源。位置流只供页面使用。
class VideoMediaSession {
  VideoMediaSession({
    required this.session,
    required this.playback,
    required this.moveEpisode,
    required this.cancelInterruptionResume,
    required this.onUnavailable,
  }) {
    _commands = session.commands.listen(
      (command) => _onCommand(command).ignore(),
    );
    _unavailable = session.unavailable.listen((_) => _markUnavailable());
    playback.addListener(_onPlaybackChanged);
  }

  final MediaSessionController session;
  final VideoPlayback playback;
  final void Function(int offset) moveEpisode;
  final void Function() cancelInterruptionResume;
  final void Function() onUnavailable;
  late final StreamSubscription<MediaCommand> _commands;
  late final StreamSubscription<void> _unavailable;
  Timer? _releaseTimer;
  bool _active = false;
  bool _activating = false;
  bool _available = true;
  bool _hasActivated = false;
  bool _disposed = false;
  bool _loading = true;
  String? _error;
  bool _playing = false;
  double _rate = 1;
  Set<MediaAction> _actions = const {};
  ({
    MediaMetadata metadata,
    Set<MediaAction> actions,
    Future<Uint8List?>? artwork,
  })?
  _description;
  bool _descriptionPublished = false;
  int _revision = 0;

  // 闲置释放后仍允许继续播放，直到重新激活的结果表明原生侧不可用。
  bool get canContinueInBackground => _available && _hasActivated;

  void loading() {
    _revision++;
    _description = null;
    _descriptionPublished = false;
    _loading = true;
    _error = null;
    _publish();
  }

  void opened() {
    _loading = false;
    _publish();
  }

  void failed(String error) {
    _revision++;
    _description = null;
    _descriptionPublished = false;
    _loading = false;
    _error = error;
    _publish();
  }

  void _onPlaybackChanged() {
    final state = playback.value;
    if (_loading || _error != null) return;
    if (_playing != state.playing || _rate != state.rate) _publish();
  }

  void _publish({Duration? position}) {
    final state = playback.value;
    _playing = !_loading && _error == null && state.playing;
    _rate = state.rate;
    if (_playing || _loading) {
      _releaseTimer?.cancel();
      _releaseTimer = null;
    } else if (_active) {
      _releaseTimer ??= Timer(const Duration(minutes: 5), _release);
    }
    if (!_active && !_activating && _available && _playing) {
      _activate().ignore();
    }
    if (!_active) return;
    _publishDescription().ignore();
    session
        .updatePlayback(
          MediaPlayback(
            playing: _playing,
            position: position ?? (_loading ? Duration.zero : state.position),
            rate: state.rate,
            updatedAt: DateTime.now(),
            loading: _loading,
            error: _error,
          ),
        )
        .ignore();
  }

  Future<void> _activate() async {
    _activating = true;
    final active = await session.activate();
    _activating = false;
    if (_disposed || !_available) return;
    if (!active) {
      _markUnavailable();
      return;
    }
    _active = true;
    _hasActivated = true;
    _publish();
  }

  void _markUnavailable() {
    if (_disposed || !_available) return;
    _available = false;
    _active = false;
    _revision++;
    _releaseTimer?.cancel();
    _releaseTimer = null;
    onUnavailable();
  }

  void _release() {
    _releaseTimer?.cancel();
    _releaseTimer = null;
    _revision++;
    _descriptionPublished = false;
    if (_active || _activating) session.deactivate().ignore();
    _active = false;
  }

  void seeked(Duration position) {
    if (!_loading && _error == null) _publish(position: position);
  }

  Future<void> describe({
    required String title,
    required String subtitle,
    required Duration duration,
    required bool hasNext,
    required bool hasPrevious,
    Future<Uint8List?>? artwork,
  }) {
    // 描述可能早于首次播放，等会话激活后再发出最新一份。
    _descriptionPublished = false;
    _description = (
      metadata: MediaMetadata(
        title: title,
        subtitle: subtitle,
        duration: duration,
      ),
      actions: {
        MediaAction.play,
        MediaAction.pause,
        MediaAction.seekTo,
        MediaAction.skipForward,
        MediaAction.skipBackward,
        if (hasNext) MediaAction.next,
        if (hasPrevious) MediaAction.previous,
      },
      artwork: artwork,
    );
    return _publishDescription();
  }

  Future<void> _publishDescription() async {
    final description = _description;
    if (description == null ||
        _descriptionPublished ||
        !_active ||
        _loading ||
        _error != null) {
      return;
    }
    _descriptionPublished = true;
    final revision = ++_revision;
    final metadata = description.metadata;
    _actions = description.actions;
    session.setAvailableActions(_actions).ignore();
    session.updateMetadata(metadata).ignore();
    final cover = await description.artwork;
    if (revision == _revision && cover != null) {
      await session.updateMetadata(
        MediaMetadata(
          title: metadata.title,
          subtitle: metadata.subtitle,
          duration: metadata.duration,
          artwork: cover,
        ),
      );
    }
  }

  Future<void> _onCommand(MediaCommand command) async {
    if (!_active || _loading || _error != null) return;
    cancelInterruptionResume();
    const step = Duration(seconds: 10);
    switch (command) {
      case MediaPlay():
        await playback.play();
      case MediaPause():
        await playback.pause();
      case MediaSeekTo(:final position):
        await _seek(position);
      case MediaSkipForward():
        await _seek(playback.value.position + step);
      case MediaSkipBackward():
        await _seek(playback.value.position - step);
      case MediaNext():
        if (_actions.contains(MediaAction.next)) moveEpisode(1);
      case MediaPrevious():
        if (_actions.contains(MediaAction.previous)) moveEpisode(-1);
    }
  }

  Future<void> _seek(Duration position) {
    final duration = playback.value.duration;
    if (position < Duration.zero) position = Duration.zero;
    if (duration > Duration.zero && position > duration) position = duration;
    return playback.seek(position);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _description = null;
    playback.removeListener(_onPlaybackChanged);
    _commands.cancel().ignore();
    _unavailable.cancel().ignore();
    _release();
  }
}

String backgroundPlaybackError(Object error, AppLocalizations l10n) {
  final info = describeSourceError(error, l10n);
  return info.needsVerification ? l10n.verifyInApp : info.title;
}

/// 按原始比例缩小封面，系统会话只接收 PNG 字节。
Future<Uint8List?> mediaSessionArtwork(Future<Uint8List> bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(await bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final longest = math.max(descriptor.width, descriptor.height);
        final scale = math.min(1.0, 512 / longest);
        final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * scale).round()),
          targetHeight: math.max(1, (descriptor.height * scale).round()),
        );
        try {
          final image = (await codec.getNextFrame()).image;
          try {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            if (png == null) return null;
            return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  } on Object {
    return null;
  }
}
