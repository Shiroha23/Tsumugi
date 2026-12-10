import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/explore/explore_controller.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/registry/installed_source.dart';

import '../../sources/runtime/runtime_support.dart';

SourceManifest _manifest(String json) =>
    SourceManifest.fromJson(jsonDecode(json) as Map<String, dynamic>);

InstalledSource _source(String id) => InstalledSource(
  id: id,
  name: id,
  type: MediaType.comic,
  version: '1.0.0',
  apiVersion: 1,
  enabled: true,
  sortOrder: 0,
  installedAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
  origin: const SourceOrigin.local(),
  manifestSha256: '',
  manifestJson: '',
  manifest: null,
);

void main() {
  group('supportsExplore', () {
    test('声明式检查 rules.explore，脚本检查 explore 导出', () {
      expect(supportsExplore(_manifest(mockSourceJson('declarative'))), isTrue);
      expect(supportsExplore(_manifest(mockSourceJson('script'))), isTrue);
      expect(supportsExplore(_manifest(fakeManifestJson('x'))), isFalse);
      expect(
        supportsExplore(
          _manifest(mockSourceJson('script')).copyWith(
            script:
                'export async function search() { return {}; }\n'
                'export async function exploreList() {}',
          ),
        ),
        isFalse,
      );
      expect(
        supportsExplore(
          _manifest(mockSourceJson('declarative'))
              .copyWith(rules: {'explore': <Object?>[]}),
        ),
        isFalse,
      );
    });

    test('脚本只在注释中提到 explore 时不提供发现入口', () {
      final manifest = _manifest(mockSourceJson('script')).copyWith(
        script:
            '// export async function explore() {}\n'
            'export const detail = 1;',
      );
      expect(supportsExplore(manifest), isFalse);
    });
  });

  test('最近打开按时间倒序，时间相同按记录顺序，其余保留注册表顺序', () {
    final sources = [
      _source('com.example.c'),
      _source('com.example.a'),
      _source('com.example.e'),
      _source('com.example.d'),
      _source('com.example.b'),
    ];
    const recent = [
      ExploreRecent(sourceId: 'com.example.gone', openedAt: 50),
      ExploreRecent(sourceId: 'com.example.a', openedAt: 5),
      ExploreRecent(sourceId: 'com.example.b', openedAt: 10),
      ExploreRecent(sourceId: 'com.example.d', openedAt: 10),
    ];
    expect(orderExploreSources(sources, recent), [
      sources[4],
      sources[3],
      sources[1],
      sources[0],
      sources[2],
    ]);
    expect(sources.map((source) => source.id), [
      'com.example.c',
      'com.example.a',
      'com.example.e',
      'com.example.d',
      'com.example.b',
    ]);
  });
}
