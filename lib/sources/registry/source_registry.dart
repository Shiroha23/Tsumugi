import 'package:drift/drift.dart';

import '../../core/storage/app_database.dart';
import '../model/common.dart';
import '../model/cover_shape.dart';
import '../model/manifest.dart';
import '../model/source_settings.dart';
import 'installed_source.dart';
import 'manifest_import.dart';
import 'version.dart';
import '../../core/text/app_text.dart';

/// 导入预览确认后要执行的操作。
enum ImportAction {
  /// 新安装。
  install,

  /// 同 id、更高版本。
  upgrade,

  /// 同 id、同版本但内容不同（覆盖）。
  reinstall,
}

/// 导入前展示给用户的信息；用户确认后交给 [SourceRegistry.install]。
final class ImportPreview {
  const ImportPreview({
    required this.parsed,
    required this.origin,
    this.existing,
  });

  final ParsedManifest parsed;
  final SourceOrigin origin;

  /// 同 id 的已安装源（若有）。
  final InstalledSource? existing;

  SourceManifest get manifest => parsed.manifest;

  /// 源会访问的主机：baseUrl 主机 + allowedHosts。
  List<String> get hosts => manifestHosts(parsed.manifest);

  List<String> get loginStorageKeys => manifest.loginStorageKeys;

  /// 新安装时为空；更新时旧清单不可用则视所有键为新增。
  List<String> get newLoginStorageKeys {
    if (existing == null) return const [];
    final oldKeys =
        existing?.manifest?.loginStorageKeys.toSet() ?? const <String>{};
    return loginStorageKeys.where((key) => !oldKeys.contains(key)).toList();
  }

  bool get needsPermissionConfirmation =>
      newHosts.isNotEmpty || newLoginStorageKeys.isNotEmpty;

  ImportAction get action {
    final old = existing;
    if (old == null) return ImportAction.install;
    return compareVersions(manifest.version, old.version) > 0
        ? ImportAction.upgrade
        : ImportAction.reinstall;
  }

  /// 相对已安装版本新增的主机（architecture §4.4）：新集合不是旧集合的子集时需要用户单独确认。
  /// 新安装时为空（全部主机照常列出）；旧清单不可用时视全部主机为新增。按字符串比较，不按通配符展开。
  List<String> get newHosts {
    final old = existing;
    if (old == null) return const [];
    final previous = old.manifest;
    final oldHosts = previous == null
        ? const <String>{}
        : manifestHosts(previous).toSet();
    return [
      for (final h in hosts)
        if (!oldHosts.contains(h)) h,
    ];
  }

  /// 给用户看的非致命警告。
  List<AppText> get warnings => [
    if (parsed.unknownFields.isNotEmpty)
      AppText(AppTextId.warnUnknownFields, [parsed.unknownFields]),
    // app.version 过高不是问题（source-spec §9.7）：只忽略 app，不提示。
    if (!parsed.appParse.versionTooHigh) ...parsed.appParse.problems,
    if (parsed.unknownCoverShape) unknownCoverShapeWarning('coverShape'),
    ...parsed.appParse.warnings,
    if (unknownTypeSettings(manifest) case final unknown
        when unknown.isNotEmpty)
      AppText(AppTextId.warnUnknownSettings, [
        [
          for (final s in unknown)
            AppText(AppTextId.warnSettingType, [s.key, s.type]),
        ],
      ]),
    if (action == ImportAction.reinstall)
      AppText(AppTextId.warnSameVersion, [manifest.version]),
  ];
}

/// 已安装源的管理：导入、校验、升级、启用 / 禁用、删除、排序、按类型查询。
///
/// 只管理清单；可运行的 `Source` 实例由 `SourceFactory` 按引擎类型构造（见 source_factory.dart）。
class SourceRegistry {
  SourceRegistry(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  $InstalledSourcesTable get _t => _db.installedSources;

  SimpleSelectStatement<$InstalledSourcesTable, InstalledSourceRow> _query({
    MediaType? type,
    bool? enabled,
  }) {
    final q = _db.select(_t);
    if (type != null) q.where((t) => t.type.equals(type.name));
    if (enabled != null) q.where((t) => t.enabled.equals(enabled));
    return q..orderBy([
      (t) => OrderingTerm.asc(t.sortOrder),
      (t) => OrderingTerm.asc(t.id),
    ]);
  }

  /// 按排序返回已安装源；可按类型 / 启用状态过滤。
  Future<List<InstalledSource>> getAll({
    MediaType? type,
    bool? enabled,
  }) async => (await _query(
    type: type,
    enabled: enabled,
  ).get()).map(InstalledSource.fromRow).toList();

  Stream<List<InstalledSource>> watchAll({MediaType? type, bool? enabled}) =>
      _query(
        type: type,
        enabled: enabled,
      ).watch().map((rows) => rows.map(InstalledSource.fromRow).toList());

  /// 已启用且清单可用的源，供搜索等功能使用。
  Future<List<InstalledSource>> enabled({MediaType? type}) async =>
      (await getAll(
        type: type,
        enabled: true,
      )).where((s) => s.isUsable).toList();

  Future<InstalledSource?> get(String id) async {
    final row = await (_db.select(
      _t,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : InstalledSource.fromRow(row);
  }

  /// 解析并校验清单文本，返回预览；不写数据库。
  ///
  /// 失败时抛出 [SourceImportException]：JSON / 字段错误、apiVersion 不支持、
  /// 已安装更高版本（拒绝降级）、已安装完全相同的清单。
  Future<ImportPreview> prepareImport(
    String text, {
    SourceOrigin origin = const SourceOrigin.local(),
  }) => _prepare(parseManifest(text), origin);

  /// 同 [prepareImport]，输入为文件原始字节（sha256 按原始字节计算）。
  Future<ImportPreview> prepareImportBytes(
    List<int> bytes, {
    SourceOrigin origin = const SourceOrigin.local(),
  }) => _prepare(
    parseManifest(decodeManifestBytes(bytes), rawBytes: bytes),
    origin,
  );

  Future<ImportPreview> _prepare(
    ParsedManifest parsed,
    SourceOrigin origin,
  ) async {
    final existing = await get(parsed.manifest.id);
    _checkAgainstExisting(parsed, existing, origin);
    return ImportPreview(parsed: parsed, origin: origin, existing: existing);
  }

  void _checkAgainstExisting(
    ParsedManifest parsed,
    InstalledSource? existing,
    SourceOrigin origin,
  ) {
    if (existing == null) return;
    // 仓库只能安装 / 更新来自它自己的源（architecture §4.4）。
    if (origin.kind == SourceOriginKind.repository &&
        (existing.origin.kind != SourceOriginKind.repository ||
            existing.origin.repositoryUrl != origin.repositoryUrl)) {
      throw SourceImportException.single(
        SourceImportError.otherOrigin,
        AppText(
          existing.origin.kind == SourceOriginKind.local
              ? AppTextId.errOriginLocalUpdate
              : AppTextId.errOriginOtherUpdate,
          [existing.name],
        ),
      );
    }
    final cmp = compareVersions(parsed.manifest.version, existing.version);
    if (cmp < 0) {
      throw SourceImportException.single(
        SourceImportError.downgrade,
        AppText(AppTextId.errDowngrade, [
          existing.name,
          existing.version,
          parsed.manifest.version,
        ]),
      );
    }
    if (cmp == 0 && parsed.sha256 == existing.manifestSha256) {
      throw SourceImportException.single(
        SourceImportError.alreadyInstalled,
        AppText(AppTextId.errAlreadyInstalled, [
          existing.name,
          existing.version,
        ]),
      );
    }
  }

  /// 安装或更新。更新时保留启用状态、排序与安装时间，以及对新清单仍然有效的设置值
  /// （source-spec §1.1）。
  Future<InstalledSource> install(ImportPreview preview) {
    final parsed = preview.parsed;
    final m = parsed.manifest;
    return _db.transaction(() async {
      // 预览之后数据库可能已变化，重新检查。
      final existing = await get(m.id);
      _checkAgainstExisting(parsed, existing, preview.origin);
      final now = _clock();
      final common = InstalledSourcesCompanion(
        name: Value(m.name),
        type: Value(m.type.name),
        version: Value(m.version),
        apiVersion: Value(m.apiVersion),
        updatedAt: Value(now),
        originKind: Value(preview.origin.kind),
        originUrl: Value(preview.origin.label),
        repositoryUrl: Value(preview.origin.repositoryUrl),
        manifestSha256: Value(parsed.sha256),
        manifestJson: Value(parsed.manifestJson),
      );
      if (existing == null) {
        await _db
            .into(_t)
            .insert(
              common.copyWith(
                id: Value(m.id),
                enabled: const Value(true),
                sortOrder: Value(await _nextSortOrder()),
                installedAt: Value(now),
              ),
            );
      } else {
        final kept = sanitizeSettingValues(
          m,
          existing.storedSettings,
          // 旧清单不可用时无法比较类型：不保留任何旧值。
          previous: existing.manifest ?? m.copyWith(settings: const []),
        );
        await (_db.update(_t)..where((t) => t.id.equals(m.id))).write(
          common.copyWith(settingsJson: Value(encodeStoredSettings(kept))),
        );
      }
      return (await get(m.id))!;
    });
  }

  /// [prepareImport] + [install]，不经过用户确认。
  Future<InstalledSource> importText(
    String text, {
    SourceOrigin origin = const SourceOrigin.local(),
  }) async => install(await prepareImport(text, origin: origin));

  Future<int> _nextSortOrder() async {
    final max = _t.sortOrder.max();
    final row = await (_db.selectOnly(_t)..addColumns([max])).getSingle();
    return (row.read(max) ?? -1) + 1;
  }

  Future<void> setEnabled(String id, bool enabled) async {
    await (_db.update(_t)..where((t) => t.id.equals(id))).write(
      InstalledSourcesCompanion(enabled: Value(enabled)),
    );
  }

  /// 保存 [id] 的用户设置（source-spec §1.1）。只写入对当前清单有效、且不等于默认值的项，
  /// 其余丢弃；源不存在或清单不可用时什么也不做，返回 false。
  ///
  /// 写入后注册表推送变化，`SourceRuntime` 据此释放并重建该源的实例。
  Future<bool> setSettings(String id, Map<String, Object?> values) =>
      _db.transaction(() async {
        final installed = await get(id);
        final m = installed?.manifest;
        if (installed == null || m == null) return false;
        final defaults = {
          for (final s in m.settings) s.key: s.effectiveDefault,
        };
        final kept = {
          for (final MapEntry(:key, :value) in sanitizeSettingValues(
            m,
            values,
          ).entries)
            if (value != defaults[key]) key: value,
        };
        await (_db.update(_t)..where((t) => t.id.equals(id))).write(
          InstalledSourcesCompanion(
            settingsJson: Value(encodeStoredSettings(kept)),
          ),
        );
        return true;
      });

  /// 删除，同时清除该源的脚本存储（`tsumugi.storage`）；返回是否确有删除。
  Future<bool> remove(String id) => _db.transaction(() async {
    await (_db.delete(
      _db.sourceStorageEntries,
    )..where((t) => t.sourceId.equals(id))).go();
    return await (_db.delete(_t)..where((t) => t.id.equals(id))).go() > 0;
  });

  /// 按 [ids] 的顺序重排这些源。
  ///
  /// 只在这些源原有的排序值之间重新分配，不影响其它源（例如其它类型分组）的相对位置。
  /// 不存在的 id 会被忽略。
  Future<void> reorder(List<String> ids) => _db.transaction(() async {
    final rows = await (_db.select(_t)..where((t) => t.id.isIn(ids))).get();
    final present = {for (final r in rows) r.id};
    final ordered = [
      for (final id in ids)
        if (present.contains(id)) id,
    ];
    final slots = rows.map((r) => r.sortOrder).toList()..sort();
    for (var i = 0; i < ordered.length; i++) {
      await (_db.update(_t)..where((t) => t.id.equals(ordered[i]))).write(
        InstalledSourcesCompanion(sortOrder: Value(slots[i])),
      );
    }
  });
}
