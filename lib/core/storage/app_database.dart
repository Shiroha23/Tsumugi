import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app_database.steps.dart';
import 'connection.dart';
import 'tables.dart';
import '../text/app_text.dart';

export 'tables.dart';

part 'app_database.g.dart';

/// 应用主数据库。
///
/// 迁移策略（docs/architecture.md §4.1）：
/// - 每次改表结构都要把 [schemaVersion] 加一，并运行
///   `dart run drift_dev make-migrations`，它会把新 schema 导出到 `drift_schemas/`，
///   生成 `app_database.steps.dart` 与 `test/core/storage/migrations/` 下的迁移测试；
///   然后在 [migration] 的 `onUpgrade` 中用 `stepByStep` 写出 from→to 的每一步。
/// - 已发布的 `drift_schemas/*.json` 不可修改。
/// - 不支持降级：数据库版本高于 [schemaVersion]（用户装回旧版客户端）时拒绝打开，避免损坏数据。
@DriftDatabase(
  tables: [
    InstalledSources,
    SourceStorageEntries,
    LibraryEntries,
    ItemProgressEntries,
    UnitProgressEntries,
    SourceRepositories,
    DownloadItems,
    DownloadUnits,
    SyncState,
    SyncRemoteSnapshots,
    SyncTombstones,
  ],
  include: {'sync_triggers.drift'},
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from > to) {
        throw AppTextStateError(
          AppText(AppTextId.errDatabaseNewer, [from, to]),
        );
      }
      await stepByStep(
        // v2：脚本源的按源 KV 存储（tsumugi.storage）。
        from1To2: (m, schema) async {
          await m.createTable(schema.sourceStorageEntries);
        },
        // v3：书架、条目进度（兼作历史）、按 unit 的进度与已读标记。
        from2To3: (m, schema) async {
          await m.createTable(schema.libraryEntries);
          await m.createTable(schema.itemProgressEntries);
          await m.createTable(schema.unitProgressEntries);
          await m.createIndex(schema.itemProgressUpdatedAt);
        },
        // v4：已安装源的用户设置（source-spec §1.1）。
        from3To4: (m, schema) async {
          await m.addColumn(
            schema.installedSources,
            schema.installedSources.settingsJson,
          );
        },
        // v5：规则仓库订阅与已安装源的所属仓库（architecture §4.4）。
        from4To5: (m, schema) async {
          await m.createTable(schema.sourceRepositories);
          await m.addColumn(
            schema.installedSources,
            schema.installedSources.repositoryUrl,
          );
        },
        // v6：下载管理（architecture §4.5）。
        from5To6: (m, schema) async {
          await m.createTable(schema.downloadItems);
          await m.createTable(schema.downloadUnits);
        },
        // v7：WebDAV 同步（architecture §4.6）——参与同步的表加 modified_at，同步状态与墓碑表，改动跟踪触发器。
        from6To7: (m, schema) async {
          await m.addColumn(
            schema.installedSources,
            schema.installedSources.modifiedAt,
          );
          await m.addColumn(
            schema.libraryEntries,
            schema.libraryEntries.modifiedAt,
          );
          await m.addColumn(
            schema.itemProgressEntries,
            schema.itemProgressEntries.modifiedAt,
          );
          await m.addColumn(
            schema.unitProgressEntries,
            schema.unitProgressEntries.modifiedAt,
          );
          await m.addColumn(
            schema.sourceRepositories,
            schema.sourceRepositories.modifiedAt,
          );
          await m.createTable(schema.syncState);
          await m.createTable(schema.syncTombstones);
          for (final trigger in [
            schema.libraryEntriesSyncInsert,
            schema.libraryEntriesSyncUpdate,
            schema.libraryEntriesSyncDelete,
            schema.itemProgressEntriesSyncInsert,
            schema.itemProgressEntriesSyncUpdate,
            schema.itemProgressEntriesSyncDelete,
            schema.unitProgressEntriesSyncInsert,
            schema.unitProgressEntriesSyncUpdate,
            schema.unitProgressEntriesSyncDelete,
            schema.installedSourcesSyncInsert,
            schema.installedSourcesSyncUpdate,
            schema.installedSourcesSyncDelete,
            schema.sourceRepositoriesSyncInsert,
            schema.sourceRepositoriesSyncUpdate,
            schema.sourceRepositoriesSyncDelete,
          ]) {
            await m.create(trigger);
          }
        },
        // v8：视频下载所选的清晰度（architecture §4.5.1）。
        from7To8: (m, schema) async {
          await m.addColumn(
            schema.downloadUnits,
            schema.downloadUnits.streamLabel,
          );
        },
        // v9：把远端文件的压缩快照移出同步状态行（architecture §4.6）。
        from8To9: (m, schema) => transaction(() async {
          await m.createTable(schema.syncRemoteSnapshots);
          await customStatement(
            'INSERT INTO sync_remote_snapshots (id, etag, bytes) '
            'SELECT 1, remote_etag, remote_snapshot FROM sync_state '
            'WHERE id = 1 AND remote_etag IS NOT NULL AND remote_snapshot IS NOT NULL',
          );

          // 改动跟踪触发器引用 sync_state。重建表期间暂时移除，避免 SQLite
          // 在把临时表重命名为 sync_state 时因这些引用而拒绝重命名。
          final triggers = schema.entities.whereType<Trigger>();
          for (final trigger in triggers) {
            await customStatement('DROP TRIGGER "${trigger.entityName}"');
          }
          await m.alterTable(TableMigration(schema.syncState));
          for (final trigger in triggers) {
            await m.create(trigger);
          }
        }),
      )(m, from, to);
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  final db = AppDatabase(openAppDatabaseConnection());
  ref.onDispose(db.close);
  return db;
}
