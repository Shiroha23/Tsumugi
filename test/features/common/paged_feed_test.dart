import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/common/paged_feed.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source_call.dart';

import '../../sources/runtime/runtime_support.dart';

void main() {
  test('换代取消正在执行的调用，并丢弃迟到的结果', () async {
    final calls = PagedFeedCalls();
    final started = Completer<SourceCallTicket>();
    final pending = Completer<PageResult<SearchItem>>();
    final source = FakeSource(
      SourceManifest.fromJson({
        'id': 'com.example.test',
        'name': '测试源',
        'type': 'comic',
        'version': '1.0.0',
        'apiVersion': 1,
        'baseUrl': 'https://example.com',
        'engine': 'declarative',
      }),
    );
    final oldGeneration = calls.generation;
    final old = calls.loadPage(
      oldGeneration,
      const PagedFeed(),
      1,
      () => calls.call(
        acquire: () async => source,
        run: (_) {
          started.complete(SourceCallTicket.current!);
          return pending.future;
        },
        timeout: const Duration(seconds: 30),
      ),
    );

    final ticket = await started.future;
    final generation = calls.nextGeneration();
    expect(ticket.cancelled, isTrue);
    expect(calls.isCurrent(oldGeneration), isFalse);
    expect(calls.isCurrent(generation), isTrue);

    const item = SearchItem(id: '1', title: '新条目');
    const page = PageResult(items: [item], hasMore: true);
    final current = await calls.loadPage(
      generation,
      const PagedFeed(),
      1,
      () async => page,
    );
    pending.complete(page);

    expect(await old, isNull);
    expect(current?.items, [item]);
    expect(current?.page, 1);
    expect(current?.hasMore, isTrue);
  });
}
