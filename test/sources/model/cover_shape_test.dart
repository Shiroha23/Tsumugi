import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/sources/model/cover_shape.dart';
import 'package:tsumugi/sources/registry/manifest_import.dart';

import '../../support/l10n.dart';

Map<String, dynamic> _fixture() => jsonDecode(
  File('test/fixtures/sources/cover_shape.json').readAsStringSync(),
) as Map<String, dynamic>;

void main() {
  test('封面分类包含方形的两个边界', () {
    expect(coverShapeForAspectRatio(0.899), CoverShape.portrait);
    expect(coverShapeForAspectRatio(0.9), CoverShape.square);
    expect(coverShapeForAspectRatio(1.1), CoverShape.square);
    expect(coverShapeForAspectRatio(1.101), CoverShape.landscape);
    expect(CoverShape.portrait.aspectRatio, 3 / 4);
    expect(CoverShape.square.aspectRatio, 1);
    expect(CoverShape.landscape.aspectRatio, 16 / 9);
  });

  test('清单、分区和 feed 各自读取封面比例', () {
    final raw = _fixture();
    final parsed = parseManifest(jsonEncode(raw));
    expect(parsed.manifest.coverShape, CoverShape.landscape);
    expect(parsed.unknownFields, isEmpty);
    expect(parsed.appParse.problems, isEmpty);
    expect(parsed.appParse.warnings, isEmpty);
    final pages = parsed.appParse.structure!.pages;
    expect(pages['home']!.sections.single.coverShape, CoverShape.square);
    expect(pages['feed']!.coverShape, CoverShape.portrait);
  });

  for (final value in [
    'portrait',
    'square',
    'landscape',
    'future',
    2,
    {'shape': 2},
    null,
  ]) {
    test('清单、分区和 feed 兼容 coverShape=$value', () {
      final raw = _fixture();
      final pages = raw['app']['pages'];
      raw['coverShape'] = value;
      pages['home']['sections'][0]['coverShape'] = value;
      pages['feed']['coverShape'] = value;
      final parsed = parseManifest(jsonEncode(raw));
      final shape = CoverShape.values
          .where((shape) => shape.name == value)
          .firstOrNull;
      expect(parsed.manifest.coverShape, shape ?? CoverShape.portrait);
      expect(parsed.manifest.validate(), isEmpty);
      if (value is String) {
        expect(parsed.manifest.toJson()['coverShape'], value);
      }
      expect(parsed.unknownFields, isEmpty);
      expect(parsed.appParse.problems, isEmpty);
      expect(parsed.appParse.warnings, hasLength(shape == null ? 2 : 0));
      final appPages = parsed.appParse.structure!.pages;
      expect(appPages['home']!.sections.single.coverShape, shape);
      expect(appPages['feed']!.coverShape, shape);
    });
  }

  test('字段缺省不产生警告', () {
    final raw = _fixture()..remove('coverShape');
    final pages = raw['app']['pages'];
    pages['home']['sections'][0].remove('coverShape');
    pages['feed'].remove('coverShape');
    final parsed = parseManifest(jsonEncode(raw));
    expect(parsed.manifest.coverShape, CoverShape.portrait);
    expect(parsed.appParse.warnings, isEmpty);
    expect(
      parsed.appParse.structure!.pages['home']!.sections.single.coverShape,
      isNull,
    );
    expect(parsed.appParse.structure!.pages['feed']!.coverShape, isNull);
  });

  test('app 封面比例警告超过 20 条时汇总', () {
    final raw = _fixture();
    final pages = raw['app']['pages'] as Map<String, dynamic>;
    for (var i = 0; i < 22; i++) {
      pages['feed$i'] = {
        'type': 'feed',
        'data': {'key': 'feed'},
        'coverShape': null,
      };
    }
    final result = parseManifest(jsonEncode(raw)).appParse;
    expect(result.structure, isNotNull);
    expect(result.problems, isEmpty);
    expect(result.warnings, hasLength(21));
    expect(result.warnings.last, saysZh('另有 2 处问题'));
  });
}
