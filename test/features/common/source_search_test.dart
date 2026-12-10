import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/common/source_search.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';

void main() {
  test('脚本的 search 导出决定是否提供搜索入口', () {
    const manifest = SourceManifest(
      id: 'com.example.search',
      name: '搜索示例',
      type: MediaType.comic,
      version: '1.0.0',
      apiVersion: 1,
      baseUrl: 'https://example.com',
      engine: SourceEngine.script,
      script:
          '// export async function search() {}\n'
          'const query = location.search;',
    );
    expect(supportsSourceSearch(manifest), isFalse);
    expect(
      supportsSourceSearch(
        manifest.copyWith(
          script: 'const query = () => []; export { query as search };',
        ),
      ),
      isTrue,
    );
  });
}
