import 'dart:convert';

import '../../core/storage/app_database.dart';
import '../model/app_structure.dart';
import '../model/common.dart';
import '../model/manifest.dart';
import '../model/source_settings.dart';

/// 源的安装来源。
final class SourceOrigin {
  /// 本地导入；[label] 可选，例如文件名。
  const SourceOrigin.local([this.label])
    : kind = SourceOriginKind.local,
      repositoryUrl = null;

  /// 从规则仓库安装（M6，architecture §4.4）：[url] 为清单的绝对地址，
  /// [repositoryUrl] 为所属仓库 index.json 的规范化地址。
  const SourceOrigin.repository(
    String url, {
    required String this.repositoryUrl,
  }) : kind = SourceOriginKind.repository,
       label = url;

  const SourceOrigin._(this.kind, this.label, this.repositoryUrl);

  final SourceOriginKind kind;
  final String? label;

  /// 所属仓库（仅 [SourceOriginKind.repository]）。
  final String? repositoryUrl;

  @override
  bool operator ==(Object other) =>
      other is SourceOrigin &&
      other.kind == kind &&
      other.label == label &&
      other.repositoryUrl == repositoryUrl;

  @override
  int get hashCode => Object.hash(kind, label, repositoryUrl);

  @override
  String toString() => 'SourceOrigin(${kind.name}, $label, $repositoryUrl)';
}

/// 一个已安装的源（只是清单与管理状态，不是可运行的 [Source] 实例）。
final class InstalledSource {
  const InstalledSource({
    required this.id,
    required this.name,
    required this.type,
    required this.version,
    required this.apiVersion,
    required this.enabled,
    required this.sortOrder,
    required this.installedAt,
    required this.updatedAt,
    required this.origin,
    required this.manifestSha256,
    required this.manifestJson,
    required this.manifest,
    this.storedSettings = const {},
    this.loadError,
  });

  /// 从数据库行还原。清单无法解析（例如客户端被降级）时 [manifest] 为 null，
  /// 原因写入 [loadError]，其余字段仍可用于列表展示与删除。
  factory InstalledSource.fromRow(InstalledSourceRow row) {
    SourceManifest? manifest;
    String? error;
    try {
      manifest = SourceManifest.fromJson(
        jsonDecode(row.manifestJson) as Map<String, dynamic>,
      );
      final errors = manifest.validate();
      if (errors.isNotEmpty) {
        manifest = null;
        error = errors.join('\n');
      }
    } catch (e) {
      error = '清单无法解析：$e';
    }
    return InstalledSource(
      id: row.id,
      name: row.name,
      type: MediaType.values.asNameMap()[row.type] ?? MediaType.comic,
      version: row.version,
      apiVersion: row.apiVersion,
      enabled: row.enabled,
      sortOrder: row.sortOrder,
      installedAt: row.installedAt,
      updatedAt: row.updatedAt,
      origin: SourceOrigin._(row.originKind, row.originUrl, row.repositoryUrl),
      manifestSha256: row.manifestSha256,
      manifestJson: row.manifestJson,
      manifest: manifest,
      storedSettings: decodeStoredSettings(row.settingsJson),
      loadError: error,
    );
  }

  final String id;
  final String name;
  final MediaType type;
  final String version;
  final int apiVersion;
  final bool enabled;
  final int sortOrder;
  final DateTime installedAt;
  final DateTime updatedAt;
  final SourceOrigin origin;
  final String manifestSha256;
  final String manifestJson;
  final SourceManifest? manifest;

  /// 后续源应用可读取结构及其诊断；旧版清单没有应用结构。
  AppStructureParse? get appParse {
    final current = manifest;
    if (current == null) return null;
    // 解析与校验较重，界面会频繁读取：按清单对象缓存（清单不可变，升级时是新对象）。
    return _appParseCache[current] ??= parseAppStructure(current);
  }

  static final _appParseCache = Expando<AppStructureParse>('appParse');

  AppStructure? get appStructure => appParse?.structure;

  /// 数据库中保存的用户设置原值（未按清单过滤）。读取请用 [settings]。
  final Map<String, Object?> storedSettings;
  final String? loadError;

  /// 每个设置项的有效值（docs/source-spec.md §1.1）；清单不可用时为空。
  Map<String, Object?> get settings {
    final m = manifest;
    return m == null ? const {} : effectiveSettings(m, storedSettings);
  }

  /// 清单可用且已启用。
  bool get isUsable => enabled && manifest != null;

  @override
  String toString() => 'InstalledSource($id $version, enabled: $enabled)';
}

/// 源会访问的主机：`baseUrl` 的主机 + `allowedHosts`（去重，保持顺序）。
List<String> manifestHosts(SourceManifest manifest) {
  final base = Uri.tryParse(manifest.baseUrl)?.host;
  return {
    if (base != null && base.isNotEmpty) base.toLowerCase(),
    for (final h in manifest.allowedHosts) h.toLowerCase(),
  }.toList();
}

/// 解析 `installed_sources.settings_json`；null 或损坏时为空（全部取默认）。
Map<String, Object?> decodeStoredSettings(String? json) {
  if (json == null) return const {};
  try {
    final decoded = jsonDecode(json);
    if (decoded is Map<String, dynamic>) return decoded;
  } on FormatException {
    // 损坏的设置不影响源本身，按未设置处理。
  }
  return const {};
}

/// 编码要保存的设置值；为空时存 null。
String? encodeStoredSettings(Map<String, Object?> values) =>
    values.isEmpty ? null : jsonEncode(values);
