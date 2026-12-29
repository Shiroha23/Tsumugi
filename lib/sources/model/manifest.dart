import 'package:freezed_annotation/freezed_annotation.dart';

import '../../core/network/host_policy.dart';
import 'common.dart';
import 'cover_shape.dart';
import 'source_settings.dart';
import '../../core/text/app_text.dart';

part 'manifest.freezed.dart';
part 'manifest.g.dart';

/// 客户端当前支持的源规范版本。
const supportedApiVersions = {1};

@freezed
abstract class RateLimit with _$RateLimit {
  const factory RateLimit({required int requests, required int perSeconds}) =
      _RateLimit;

  factory RateLimit.fromJson(Map<String, dynamic> json) =>
      _$RateLimitFromJson(json);
}

@freezed
abstract class SourceSetting with _$SourceSetting {
  const factory SourceSetting({
    required String key,
    required String label,
    required String type, // select | switch | text（source-spec §1.1）
    @Default([]) List<String> options,
    @JsonKey(name: 'default') Object? defaultValue,
  }) = _SourceSetting;

  factory SourceSetting.fromJson(Map<String, dynamic> json) =>
      _$SourceSettingFromJson(json);
}

/// 源清单（docs/source-spec.md §1）。
@freezed
abstract class SourceManifest with _$SourceManifest {
  const SourceManifest._();

  const factory SourceManifest({
    required int apiVersion,
    required String id,
    required String name,
    required MediaType type,
    required String version,
    required String baseUrl,
    required SourceEngine engine,
    String? author,
    String? description,
    String? lang,
    @Default(false) bool nsfw,
    String? icon,
    String? loginUrl,
    @JsonKey(readValue: _readLoginStorageKeys)
    @Default([])
    List<String> loginStorageKeys,
    @Default([]) List<String> allowedHosts,
    @Default({}) Headers headers,
    RateLimit? rateLimit,
    @Default(15000) int timeoutMs,
    @Default([]) List<SourceSetting> settings,
    Map<String, dynamic>? rules,
    String? script,
    @JsonKey(readValue: _readApp, includeIfNull: false)
    Map<String, dynamic>? app,
    // 非对象值仍保留在清单原文中，单独记录形状错误以供预览诊断。
    @JsonKey(readValue: _readInvalidAppShape, includeToJson: false)
    @Default(false)
    bool hasInvalidAppShape,
    // 保留原始字符串；读取用 [coverShape]。
    @JsonKey(
      name: 'coverShape',
      readValue: _readCoverShape,
      includeIfNull: false,
    )
    String? rawCoverShape,
  }) = _SourceManifest;

  factory SourceManifest.fromJson(Map<String, dynamic> json) =>
      _$SourceManifestFromJson(json);

  /// 源声明的封面比例；没有声明或不认识时为竖版。
  CoverShape get coverShape =>
      CoverShape.tryParse(rawCoverShape) ?? CoverShape.portrait;

  static final _loginStorageKeyPattern = RegExp(r'^[A-Za-z0-9_.:@/-]{1,64}$');
  static final _idPattern = RegExp(r'^[a-z0-9._-]+$');

  /// 返回所有校验错误；为空表示通过。
  List<AppText> validate() {
    final errors = <AppText>[];
    if (!supportedApiVersions.contains(apiVersion)) {
      errors.add(AppText(AppTextId.errManifestApiVersion, [apiVersion]));
    }
    if (!_idPattern.hasMatch(id)) {
      errors.add(AppText(AppTextId.errManifestId, [id]));
    }
    if (name.trim().isEmpty) {
      errors.add(const AppText(AppTextId.errManifestName));
    }
    final base = Uri.tryParse(baseUrl);
    if (base == null ||
        !(base.isScheme('http') || base.isScheme('https')) ||
        base.host.isEmpty) {
      errors.add(AppText(AppTextId.errManifestBaseUrl, [baseUrl]));
    } else if (loginUrl != null) {
      final login = _resolveLoginUrl(base);
      if (login == null ||
          !HostPolicy(
            baseUrl: base,
            allowedHosts: allowedHosts,
          ).isAllowed(login)) {
        errors.add(AppText(AppTextId.errManifestLoginUrl, [loginUrl]));
      }
    }
    if (loginStorageKeys.length > 16) {
      errors.add(const AppText(AppTextId.errManifestKeysMax));
    }
    if (loginStorageKeys.toSet().length != loginStorageKeys.length) {
      errors.add(const AppText(AppTextId.errManifestKeysDuplicate));
    }
    if (loginStorageKeys.any(
      (key) => _loginStorageKeyPattern.firstMatch(key)?.end != key.length,
    )) {
      errors.add(const AppText(AppTextId.errManifestKeysFormat));
    }
    errors.addAll(validateSettingDefinitions(settings));
    switch (engine) {
      case SourceEngine.declarative when rules == null:
        errors.add(const AppText(AppTextId.errManifestRules));
      case SourceEngine.script when script == null || script!.trim().isEmpty:
        errors.add(const AppText(AppTextId.errManifestScript));
      default:
    }
    return errors;
  }

  /// 源菜单「登录 / 打开网页」打开的地址：`loginUrl` 基于 `baseUrl` 解析，缺省为 `baseUrl`。
  ///
  /// 解析失败或不是 http(s) 时返回 null；是否在白名单内由调用方（与 [validate]）检查。
  Uri? get loginUri {
    final base = Uri.tryParse(baseUrl);
    return base == null ? null : _resolveLoginUrl(base);
  }

  Uri? _resolveLoginUrl(Uri base) {
    final raw = loginUrl;
    if (raw == null) return base;
    final ref = Uri.tryParse(raw.trim());
    if (ref == null || raw.trim().isEmpty) return null;
    final Uri resolved;
    try {
      resolved = base.resolveUri(ref);
    } on FormatException {
      return null;
    }
    if (!(resolved.isScheme('http') || resolved.isScheme('https')) ||
        resolved.host.isEmpty) {
      return null;
    }
    return resolved;
  }
}

Object? _readLoginStorageKeys(Map<dynamic, dynamic> json, String key) {
  if (!json.containsKey(key)) return null;
  final value = json[key];
  if (value is! List || value.any((item) => item is! String)) {
    throw AppTextFormatException(const AppText(AppTextId.errManifestKeysArray));
  }
  return value;
}

Object? _readApp(Map<dynamic, dynamic> json, String key) {
  final value = json[key];
  return value is Map<String, dynamic> ? value : null;
}

Object? _readCoverShape(Map<dynamic, dynamic> json, String key) {
  final value = json[key];
  return value is String ? value : null;
}

Object? _readInvalidAppShape(Map<dynamic, dynamic> json, String _) {
  final value = json['app'];
  return value != null && value is! Map<String, dynamic>;
}
