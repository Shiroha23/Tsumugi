import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/webview/pending_origins.dart';

class _DelayedStore implements PendingOriginStore {
  final writes = <String>[];
  final flushed = Completer<void>();

  @override
  Future<void> record(String origin) {
    writes.add(origin);
    return flushed.future;
  }

  @override
  Future<Set<String>> read() async => writes.toSet();

  @override
  Future<void> remove(Set<String> origins) async =>
      writes.removeWhere(origins.contains);
}

void main() {
  late File file;
  late List<String> log;
  late FilePendingOriginStore store;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('webview_origins_');
    addTearDown(() => dir.delete(recursive: true));
    file = File('${dir.path}/pending.json');
    log = [];
    store = FilePendingOriginStore(() async => file, log: log.add);
  });

  test('记录仅保存 origin，串行写入、重启读取并移除已清理项', () async {
    const first = 'https://a.example.com';
    const second = 'http://b.example.com:8080';
    expect(await store.read(), isEmpty);
    await Future.wait([store.record(first), store.record(second)]);
    expect(jsonDecode(await file.readAsString()), [first, second]);
    expect(await File('${file.path}.tmp').exists(), isFalse);
    final reopened = FilePendingOriginStore(() async => file, log: log.add);
    expect(await reopened.read(), {first, second});
    await reopened.remove({first});
    expect(await store.read(), {second});
  });

  test('超过条数上限时丢弃最旧记录并记日志，拒绝超长或非 origin 项', () async {
    final origins = List.generate(
      FilePendingOriginStore.maxOrigins,
      (i) => 'https://h$i.example.com',
    );
    await file.writeAsString(jsonEncode(origins));
    const newest = 'https://new.example.com';
    await store.record(newest);
    expect((await store.read()).toList(), [...origins.skip(1), newest]);
    expect(log.single, contains('丢弃最旧'));
    for (final bad in ['https://${'a' * 2048}.example.com', '$newest/path']) {
      await expectLater(store.record(bad), throwsFormatException);
    }
    expect((await store.read()).last, newest);
  });

  test('损坏的记录视为空并原子重建', () async {
    await file.writeAsString('[{"broken":');
    expect(await store.read(), isEmpty);
    expect(jsonDecode(await file.readAsString()), isEmpty);
    expect(log.single, contains('损坏'));
    await store.record('https://example.com');
    expect(await store.read(), {'https://example.com'});
  });

  test('主框架导航等记录写完才放行，加载开始补记复用同一写入', () async {
    final delayed = _DelayedStore();
    final origins = MainFrameOrigins(delayed);
    final url = Uri.parse('https://child.example.com:8443/login');
    var allowed = false;
    final navigation = origins.allowNavigation(url, () => true).then((result) {
      allowed = result;
    });
    final loadStart = origins.record(url);
    await pumpEventQueue();
    expect(delayed.writes, ['https://child.example.com:8443']);
    expect(allowed, isFalse);
    delayed.flushed.complete();
    await Future.wait([navigation, loadStart]);
    expect(allowed, isTrue);
  });

  test('记录写入失败或等待中关闭页面时不放行导航', () async {
    final url = Uri.parse('https://example.com/login');
    final failed = _DelayedStore();
    final rejected = expectLater(
      MainFrameOrigins(failed).allowNavigation(url, () => true),
      throwsStateError,
    );
    failed.flushed.completeError(StateError('write failed'));
    await rejected;

    final delayed = _DelayedStore();
    var open = true;
    final navigation = MainFrameOrigins(delayed)
        .allowNavigation(url, () => open);
    open = false;
    delayed.flushed.complete();
    expect(await navigation, isFalse);
  });
}
