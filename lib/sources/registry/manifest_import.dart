import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../model/app_structure.dart';
import '../model/common.dart';
import '../model/cover_shape.dart';
import '../model/manifest.dart';
import '../../core/text/app_text.dart';

/// 导入失败的原因。
enum SourceImportError {
  /// 不是合法的 JSON 对象。
  invalidJson,

  /// 缺字段、类型错误或未通过 [SourceManifest.validate]。
  invalidManifest,

  /// `apiVersion` 不被当前客户端支持。
  unsupportedApiVersion,

  /// 已安装的版本更高。
  downgrade,

  /// 已安装完全相同的清单。
  alreadyInstalled,

  /// 从仓库安装 / 更新时，同 id 的已装源来自本地导入或其他仓库（architecture §4.4）。
  otherOrigin,
}

class SourceImportException implements Exception {
  SourceImportException(this.error, List<AppText> messages)
    : messages = List.unmodifiable(messages);

  SourceImportException.single(SourceImportError error, AppText message)
    : this(error, [message]);

  final SourceImportError error;

  /// 面向用户的说明，至少一条。
  final List<AppText> messages;

  AppText get message => AppText.lines(messages);

  @override
  String toString() => 'SourceImportException(${error.name}: $message)';
}

/// 解析成功的清单原文。
final class ParsedManifest {
  const ParsedManifest({
    required this.manifest,
    required this.manifestJson,
    required this.sha256,
    required this.unknownFields,
    this.unknownCoverShape = false,
  });

  final SourceManifest manifest;

  /// 原文（不做任何规范化）。
  final String manifestJson;

  /// 清单原始字节的 sha256，小写十六进制（与仓库 index.json 中的 sha256 同口径）。
  final String sha256;

  /// 顶层未知字段（docs/source-spec.md §1：忽略但给出警告）。
  final List<String> unknownFields;

  /// 声明了 `coverShape`，但值不认识（忽略但给出警告）。
  final bool unknownCoverShape;

  /// 应用结构不可用时的诊断，不影响清单的安装。
  AppStructureParse get appParse => cachedAppStructure(manifest);
}

/// docs/source-spec.md §1 定义的顶层字段。
const knownManifestFields = {
  'apiVersion',
  'id',
  'name',
  'type',
  'version',
  'author',
  'description',
  'lang',
  'nsfw',
  'icon',
  'baseUrl',
  'loginUrl',
  'loginStorageKeys',
  'allowedHosts',
  'headers',
  'rateLimit',
  'timeoutMs',
  'settings',
  'engine',
  'rules',
  'script',
  'app',
  'coverShape',
};

/// 把文件字节解码为文本（UTF-8，去掉 BOM）。
String decodeManifestBytes(List<int> bytes) {
  try {
    final text = utf8.decode(bytes);
    return text.startsWith('﻿') ? text.substring(1) : text;
  } on FormatException {
    throw SourceImportException.single(
      SourceImportError.invalidJson,
      const AppText(AppTextId.errManifestUtf8),
    );
  }
}

/// 解析并校验清单原文，失败时抛出 [SourceImportException]。
///
/// [rawBytes] 为文件原始字节（若有），sha256 按它计算；否则按 [text] 的 UTF-8 编码计算。
ParsedManifest parseManifest(String text, {List<int>? rawBytes}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (e) {
    throw SourceImportException.single(
      SourceImportError.invalidJson,
      AppText(AppTextId.errManifestJson, [AppTextFormatException.of(e)]),
    );
  }
  if (decoded is! Map<String, dynamic>) {
    throw SourceImportException.single(
      SourceImportError.invalidJson,
      const AppText(AppTextId.errManifestObject),
    );
  }

  // 先看 apiVersion：更高版本的清单结构可能完全不同，不应再报字段错误。
  final api = decoded['apiVersion'];
  if (api is! int) {
    throw SourceImportException.single(
      SourceImportError.invalidManifest,
      api == null
          ? const AppText(AppTextId.errManifestNoApiVersion)
          : const AppText(AppTextId.errManifestApiVersionInt),
    );
  }
  if (!supportedApiVersions.contains(api)) {
    final supported = (supportedApiVersions.toList()..sort());
    final newest = supportedApiVersions.reduce((a, b) => a > b ? a : b);
    throw SourceImportException.single(
      SourceImportError.unsupportedApiVersion,
      api > newest
          ? AppText(AppTextId.errManifestNeedsNewerApp, [api, supported])
          : AppText(AppTextId.errManifestTooOld, [api, supported]),
    );
  }

  final errors = <AppText>[
    for (final (key, check, hint) in _requiredFields)
      if (decoded[key] == null)
        AppText(AppTextId.errManifestFieldMissing, [key])
      else if (!check(decoded[key]))
        hint(key),
  ];
  if (errors.isNotEmpty) {
    throw SourceImportException(SourceImportError.invalidManifest, errors);
  }

  final SourceManifest manifest;
  try {
    manifest = SourceManifest.fromJson(decoded);
  } catch (e) {
    throw SourceImportException.single(
      SourceImportError.invalidManifest,
      AppText(AppTextId.errManifestFieldType, [e]),
    );
  }
  final validation = manifest.validate();
  if (validation.isNotEmpty) {
    throw SourceImportException(SourceImportError.invalidManifest, validation);
  }

  return ParsedManifest(
    manifest: manifest,
    manifestJson: text,
    sha256: sha256.convert(rawBytes ?? utf8.encode(text)).toString(),
    unknownFields: [
      for (final k in decoded.keys)
        if (!knownManifestFields.contains(k)) k,
    ],
    unknownCoverShape:
        decoded.containsKey('coverShape') &&
        CoverShape.tryParse(decoded['coverShape']) == null,
  );
}

bool _isString(Object? v) => v is String;
bool Function(Object?) _isEnum(List<Enum> values) =>
    (v) => v is String && values.any((e) => e.name == v);

AppText _notString(String key) =>
    AppText(AppTextId.errManifestFieldString, [key]);
AppText Function(String key) _notOneOf(List<Enum> values) =>
    (key) => AppText(AppTextId.errManifestFieldOneOf, [
      key,
      values.map((e) => e.name).join(' / '),
    ]);

final _requiredFields =
    <(String, bool Function(Object?), AppText Function(String))>[
      ('id', _isString, _notString),
      ('name', _isString, _notString),
      ('type', _isEnum(MediaType.values), _notOneOf(MediaType.values)),
      ('version', _isString, _notString),
      ('baseUrl', _isString, _notString),
      ('engine', _isEnum(SourceEngine.values), _notOneOf(SourceEngine.values)),
    ];
