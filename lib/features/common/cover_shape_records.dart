import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../sources/model/cover_shape.dart';

/// 各个封面列表上次判断出的格子（architecture §4.8.4「封面比例」）。
typedef CoverShapeMap = Map<String, CoverShape>;

/// 记录的键；取摘要，文件里不留可读的浏览内容。
String coverShapeRecordKey(String sourceId, List<Object?> list) =>
    sha256.convert(utf8.encode(jsonEncode([sourceId, ...list]))).toString();

/// 源内搜索与搜索页的该源分组共用一条记录。
const coverShapeSearchList = ['search'];

abstract interface class CoverShapeStore {
  Future<CoverShapeMap> load();
  Future<void> save(CoverShapeMap shapes);
}

/// 内存实现（测试用）。
class MemoryCoverShapeStore implements CoverShapeStore {
  MemoryCoverShapeStore([this.value = const {}]);

  CoverShapeMap value;

  @override
  Future<CoverShapeMap> load() async => value;

  @override
  Future<void> save(CoverShapeMap shapes) async => value = shapes;
}

/// 应用支持目录下的 `cover_shapes.json`；读不出时当作没有记录。
class FileCoverShapeStore implements CoverShapeStore {
  FileCoverShapeStore([Future<File> Function()? file])
    : _file = file ?? _defaultFile;

  final Future<File> Function() _file;

  static Future<File> _defaultFile() async => File(
    '${(await getApplicationSupportDirectory()).path}'
    '${Platform.pathSeparator}cover_shapes.json',
  );

  @override
  Future<CoverShapeMap> load() async {
    try {
      final json = jsonDecode(await (await _file()).readAsString());
      if (json case {'version': 1, 'shapes': final Map<String, dynamic> map}) {
        return {
          for (final MapEntry(:key, :value) in map.entries)
            key: ?CoverShape.tryParse(value),
        };
      }
    } on Object {
      // 没有文件或内容损坏。
    }
    return const {};
  }

  @override
  Future<void> save(CoverShapeMap shapes) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'version': 1,
        'shapes': {
          for (final MapEntry(:key, :value) in shapes.entries) key: value.name,
        },
      }),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}

final coverShapeStoreProvider = Provider<CoverShapeStore>(
  (ref) => FileCoverShapeStore(),
);

final coverShapeRecordsProvider =
    AsyncNotifierProvider<CoverShapeRecords, CoverShapeMap>(
      CoverShapeRecords.new,
    );

class CoverShapeRecords extends AsyncNotifier<CoverShapeMap> {
  static const limit = 500;

  Future<void> _saving = Future.value();

  @override
  Future<CoverShapeMap> build() async {
    try {
      return await ref.watch(coverShapeStoreProvider).load();
    } on Object {
      return const {};
    }
  }

  /// 没有记录且与源的提示 [hint] 相同时不写。
  Future<void> remember(String key, CoverShape shape, CoverShape hint) async {
    final loaded = state.value ?? await future;
    if (!ref.mounted) return;
    final current = state.value ?? loaded;
    if ((current[key] ?? hint) == shape) return;
    // 重新插入，最近更新的排在最后。
    final next = {...current}
      ..remove(key)
      ..[key] = shape;
    while (next.length > limit) {
      next.remove(next.keys.first);
    }
    state = AsyncData(next);
    final store = ref.read(coverShapeStoreProvider);
    // 依次保存完整内容，避免较慢的旧写入覆盖新写入。
    await (_saving = _saving.then((_) async {
      try {
        await store.save(next);
      } on Object {
        // 写入失败只是下次要重新判断。
      }
    }));
  }
}
