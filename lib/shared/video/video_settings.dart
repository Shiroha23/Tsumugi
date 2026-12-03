import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

class VideoSettings {
  const VideoSettings({this.backgroundPlayback = false});

  final bool backgroundPlayback;
}

abstract interface class VideoSettingsStore {
  Future<VideoSettings> load();
  Future<void> save(VideoSettings settings);
}

class MemoryVideoSettingsStore implements VideoSettingsStore {
  MemoryVideoSettingsStore([this.settings = const VideoSettings()]);

  VideoSettings settings;

  @override
  Future<VideoSettings> load() async => settings;

  @override
  Future<void> save(VideoSettings settings) async => this.settings = settings;
}

class FileVideoSettingsStore implements VideoSettingsStore {
  FileVideoSettingsStore([Future<File> Function()? file])
    : _file = file ?? _defaultFile;

  final Future<File> Function() _file;
  Future<void> _last = Future.value();

  static Future<File> _defaultFile() async => File(
    '${(await getApplicationSupportDirectory()).path}'
    '${Platform.pathSeparator}video_settings.json',
  );

  @override
  Future<VideoSettings> load() async {
    await _last;
    try {
      final file = await _file();
      return switch (jsonDecode(await file.readAsString())) {
        {'backgroundPlayback': final bool enabled} => VideoSettings(
          backgroundPlayback: enabled,
        ),
        _ => const VideoSettings(),
      };
    } on Object {
      return const VideoSettings();
    }
  }

  // 串行写入，临时文件写完后再替换旧文件。
  @override
  Future<void> save(VideoSettings settings) {
    final next = _last.then((_) async {
      final file = await _file();
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({'backgroundPlayback': settings.backgroundPlayback}),
        flush: true,
      );
      await tmp.rename(file.path);
    });
    _last = next.catchError((Object _) {});
    return next;
  }
}

final videoSettingsStoreProvider = Provider<VideoSettingsStore>(
  (ref) => FileVideoSettingsStore(),
);
