import 'dart:async';

import '../../../shared/media_session/audio_session.dart';
import 'video_playback.dart';

/// 将系统音频事件与播放状态关联，随播放页释放。
class VideoAudioSession {
  VideoAudioSession({
    required this.session,
    required this.playback,
    this.canResume,
  }) {
    _events = session.events.listen(_onEvent);
    playback.addListener(_onPlaybackChanged);
    _onPlaybackChanged();
  }

  final AudioSessionController session;
  final VideoPlayback playback;
  final bool Function()? canResume;
  late final StreamSubscription<AudioSessionEvent> _events;
  Timer? _releaseTimer;
  bool _playing = false;
  bool _engaged = false;
  bool _resumeAfterInterruption = false;
  int _resumeGeneration = 0;

  /// 手动播放 / 暂停、换集或切到后台后，不再根据旧中断恢复。
  void cancelInterruptionResume() {
    _resumeAfterInterruption = false;
    _resumeGeneration++;
  }

  void _onPlaybackChanged() {
    final playing = playback.value.playing;
    if (_playing == playing) return;
    _playing = playing;
    if (playing) {
      _releaseTimer?.cancel();
      _engaged = true;
      // 永久失去焦点后，原生端也在这里重新请求焦点。
      session.activate().ignore();
    } else {
      _releaseTimer = Timer(const Duration(minutes: 5), _release);
    }
  }

  void _release() {
    cancelInterruptionResume();
    if (!_engaged) return;
    _engaged = false;
    session.deactivate().ignore();
  }

  void _onEvent(AudioSessionEvent event) {
    if (!_engaged) return;
    switch (event) {
      case AudioInterruptionBegan():
        _resumeGeneration++;
        if (!_playing) return;
        _resumeAfterInterruption = true;
        playback.pause().ignore();
      case AudioInterruptionEnded(:final shouldResume):
        final resume = _resumeAfterInterruption && shouldResume;
        _resumeAfterInterruption = false;
        if (resume && (canResume?.call() ?? true)) _resumePlayback().ignore();
      case AudioBecomingNoisy():
        cancelInterruptionResume();
        if (_playing) playback.pause().ignore();
    }
  }

  Future<void> _resumePlayback() async {
    final generation = _resumeGeneration;
    // iOS 会在中断开始时停用会话，音频输出需要等会话重新激活。
    await session.activate();
    if (generation != _resumeGeneration || !(canResume?.call() ?? true)) return;
    await playback.play();
  }

  void dispose() {
    playback.removeListener(_onPlaybackChanged);
    _events.cancel().ignore();
    _releaseTimer?.cancel();
    _release();
  }
}
