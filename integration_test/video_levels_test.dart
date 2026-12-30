import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tsumugi/features/video/player/video_levels.dart';

/// 全屏时上下滑动用的亮度与音量通道（architecture §5.2「控件」）。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const levels = PlatformVideoLevels();

  testWidgets('亮度与音量可以读写，离开时亮度恢复', (tester) async {
    final brightness = await levels.read(VideoLevel.brightness);
    expect(brightness, inInclusiveRange(0, 1));
    await levels.write(VideoLevel.brightness, 0.3);
    if (Platform.isAndroid) {
      expect(await levels.read(VideoLevel.brightness), closeTo(0.3, 0.01));
    }
    await levels.reset();
    expect(
      await levels.read(VideoLevel.brightness),
      closeTo(brightness!, 0.02),
    );

    final volume = await levels.read(VideoLevel.volume);
    // iOS 模拟器不能调音量。
    if (!Platform.isAndroid) return;
    addTearDown(() => levels.write(VideoLevel.volume, volume!));
    for (final (value, matcher) in [
      (1.0, equals(1.0)),
      (0.5, closeTo(0.5, 0.05)),
      (0.01, greaterThan(0)),
      (0.0, equals(0)),
    ]) {
      await levels.write(VideoLevel.volume, value);
      expect(await levels.read(VideoLevel.volume), matcher);
    }
  });
}
