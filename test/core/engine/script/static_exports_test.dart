import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/engine/script/static_exports.dart';

void main() {
  test('静态识别函数、简单变量绑定和导出列表', () {
    final source = File('test/fixtures/scripts/export_forms.js')
        .readAsStringSync();
    expect(staticScriptExports(source), {
      'plain',
      'asynchronous',
      'generator',
      'asyncGenerator',
      'first',
      'second',
      'third',
      'afterString',
      r'$value',
      '_next',
      'trailing',
      'afterDestructuring',
      'original',
      'alias',
      'afterComment',
      'afterRegex',
      'afterRegexStatement',
      'ratio',
      'regexBinding',
      'afterRegexBinding',
      'continuedRegex',
      'afterContinuedRegex',
    });
  });

  test('忽略 default 函数和未导出的名称', () {
    expect(staticScriptExports('export default function search() {}'), isEmpty);
  });

  test('扫描器被未闭合的模板字面量带偏时，行首的导出仍被识别', () {
    const source =
        'const broken = `unterminated\n'
        'export async function search() {}\n'
        '  export const explore = 1;\n'
        'x; export function inline() {}\n';
    expect(staticScriptExports(source), containsAll(['search', 'explore']));
  });

  test('块注释中位于行首的导出写法按兜底规则计入（已知误报）', () {
    const source = '/*\nexport async function search() {}\n*/\n';
    expect(staticScriptExports(source), {'search'});
  });

  const expected = {
    'comic': ['search', 'explore', 'exploreList', 'detail', 'content'],
    'login': ['search', 'detail', 'content'],
    'novel': ['search', 'detail', 'content'],
    'video': ['search', 'detail', 'content'],
  };
  for (final MapEntry(:key, :value) in expected.entries) {
    test('识别 $key 脚本源已有的导出函数', () {
      final source = File('test/fixtures/script/$key/source.js')
          .readAsStringSync();
      expect(staticScriptExports(source), containsAll(value));
    });
  }
}
