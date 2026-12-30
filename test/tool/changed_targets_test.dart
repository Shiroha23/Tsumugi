// tool/ci/changed_targets.sh（CI 按改动的文件决定构建哪些平台，architecture §5.4「CI 检查范围」）的分类。
//
// 需要 bash：在 Windows 上跳过（CI 的检查任务在 Linux 上运行）。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final skip = Platform.isWindows ? '需要 bash（在 Linux / macOS 上运行）' : null;

  Future<Set<String>> targets(List<String> files) async {
    final process = await Process.start('bash', ['tool/ci/changed_targets.sh']);
    process.stdin.write(files.map((f) => '$f\n').join());
    await process.stdin.close();
    final (out, _) = await (
      process.stdout.transform(utf8.decoder).join(),
      process.stderr.drain<void>(),
    ).wait;
    expect(await process.exitCode, 0);
    final lines = const LineSplitter().convert(out);
    expect(lines.map((l) => l.split('=').first), [
      'code',
      'android',
      'windows',
      'ios',
    ]);
    return {
      for (final line in lines)
        if (line.endsWith('=true')) line.split('=').first,
    };
  }

  const all = {'code', 'android', 'windows', 'ios'};
  final cases = <String, (List<String>, Set<String>)>{
    '只改文档': (['docs/architecture.md', 'README.md', 'LICENSE'], {}),
    '只改测试': (
      ['test/app/a_test.dart', 'integration_test/b_test.dart'],
      {'code'},
    ),
    '安卓目录': (['android/app/build.gradle.kts'], {'code', 'android'}),
    'Windows 目录': (['windows/runner/main.cpp'], {'code', 'windows'}),
    'iOS 目录': (['ios/Runner/AppDelegate.swift'], {'code', 'ios'}),
    '安卓界面': (['lib/shared/ui/material_layout.dart'], {'code', 'android'}),
    'Windows 界面': (
      ['lib/features/video/player/fluent_pip_controls.dart'],
      {'code', 'windows'},
    ),
    'iOS 界面': (['lib/app/cupertino_pad_frame.dart'], {'code', 'ios'}),
    '两个平台的界面加文档': (
      [
        'docs/a.md',
        'lib/shared/ui/fluent_layout.dart',
        'lib/shared/ui/cupertino_layout.dart',
      ],
      {'code', 'windows', 'ios'},
    ),
    '共用代码': (['lib/core/engine/engine.dart'], all),
    '共用代码与平台界面混合': (['lib/shared/ui/fluent_layout.dart', 'lib/main.dart'], all),
    '版本号': (['pubspec.yaml'], all),
    '依赖锁文件': (['pubspec.lock'], all),
    '第三方副本': (['third_party/fluent_ui/lib/fluent_ui.dart'], all),
    '名字相近但不在 lib 下': (['assets/fluent_icons.dart'], all),
    '流程文件': (['.github/workflows/ci.yml'], all),
    '没有文件': ([], all),
  };
  for (final MapEntry(key: name, value: (files, expected)) in cases.entries) {
    test(name, () async {
      expect(await targets(files), expected);
    }, skip: skip);
  }
}
