import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/storage/app_database.dart';

import 'migrations/app/generated/schema.dart';
import 'migrations/app/generated/schema_v8.dart' as v8;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final verifier = SchemaVerifier(GeneratedHelper());

  Future<AppDatabase> migrate({required Uint8List? snapshot}) async {
    final schema = await verifier.schemaAt(8);
    final old = v8.DatabaseAtV8(schema.newConnection());
    try {
      await old
          .into(old.syncState)
          .insert(
            v8.SyncStateData(
              id: 1,
              deviceId: 'device',
              applying: 0,
              enabled: 1,
              remoteEtag: '"v1"',
              remoteSnapshot: snapshot,
              conditionalUnsupported: 0,
              lastSyncAt: 42,
            ),
          );
    } finally {
      await old.close();
    }

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 9);
    return db;
  }

  test('v8 → v9 preserves the snapshot and removes the old column', () async {
    final bytes = Uint8List.fromList([0x1f, 0x8b, 0x00, 0xff]);
    final db = await migrate(snapshot: bytes);

    final snapshot = await db.select(db.syncRemoteSnapshots).getSingle();
    expect(snapshot.id, 1);
    expect(snapshot.etag, '"v1"');
    expect(snapshot.bytes, bytes);
    final state = await db.select(db.syncState).getSingle();
    expect(state.remoteEtag, snapshot.etag);
    expect(state.lastSyncAt, 42);
    final columns = await db
        .customSelect('PRAGMA table_info(sync_state)')
        .get();
    expect(
      columns.map((column) => column.read<String>('name')),
      isNot(contains('remote_snapshot')),
    );
  });

  test(
    'v8 → v9 leaves the snapshot table empty without cached bytes',
    () async {
      final db = await migrate(snapshot: null);

      expect(await db.select(db.syncRemoteSnapshots).get(), isEmpty);
      expect((await db.select(db.syncState).getSingle()).remoteEtag, '"v1"');
    },
  );
}
