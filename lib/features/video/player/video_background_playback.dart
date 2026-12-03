import 'package:media_kit/media_kit.dart';

import '../../../shared/video/media_proxy_health.dart';

/// 每次进入后台只记一次轨道，换集后继续关闭视频输出。
class BackgroundVideoTrack {
  BackgroundVideoTrack({required this.currentTrack, required this.setTrack});

  final VideoTrack Function() currentTrack;
  final Future<void> Function(VideoTrack) setTrack;
  VideoTrack? _savedTrack;

  Future<void> disable({bool mediaChanged = false}) async {
    final track = currentTrack();
    if (mediaChanged) {
      // 新文件在 vid=no 下打开时，恢复后让播放器选择它的默认轨道。
      _savedTrack = track.id == 'no' ? VideoTrack.auto() : track;
    } else {
      _savedTrack ??= track;
    }
    await setTrack(VideoTrack.no());
  }

  Future<void> restore() async {
    final track = _savedTrack;
    _savedTrack = null;
    if (track != null) await setTrack(track);
  }
}

Future<void> recoverVideoProxy({
  required Uri origin,
  required Duration position,
  required bool isLocal,
  required bool Function() stillCurrent,
  required void Function() invalidate,
  required void Function(Duration, {required bool skipLocal}) reopen,
  Future<bool> Function(Uri) check = isMediaProxyHealthy,
}) async {
  if (await check(origin) || !stillCurrent()) return;
  invalidate();
  reopen(position, skipLocal: !isLocal);
}
