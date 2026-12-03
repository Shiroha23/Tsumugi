import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/video/video_settings.dart';

void main() {
  late File file;
  late FileVideoSettingsStore store;
  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('video_settings_');
    addTearDown(() => directory.delete(recursive: true));
    file = File('${directory.path}/video_settings.json');
    store = FileVideoSettingsStore(() async => file);
  });

  test('文件不存在、损坏或字段类型不正确时默认关闭', () async {
    expect((await store.load()).backgroundPlayback, isFalse);
    for (final json in ['{', '[]', '{}', '{"backgroundPlayback":"true"}']) {
      await file.writeAsString(json);
      expect((await store.load()).backgroundPlayback, isFalse);
    }
  });

  test('读写后台播放设置，快速保存按顺序生效', () async {
    await store.save(const VideoSettings(backgroundPlayback: true));
    expect(await file.readAsString(), '{"backgroundPlayback":true}');
    expect((await store.load()).backgroundPlayback, isTrue);
    await Future.wait([
      store.save(const VideoSettings(backgroundPlayback: true)),
      store.save(const VideoSettings()),
    ]);
    expect((await store.load()).backgroundPlayback, isFalse);
    expect(await File('${file.path}.tmp').exists(), isFalse);
  });
}
