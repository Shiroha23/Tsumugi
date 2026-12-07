import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/webview/origin_cleanup.dart';

void main() {
  final origins = {for (var i = 0; i < 20; i++) 'https://h$i.example.com'};

  test('CDP 清理同时进行的调用最多 8 个', () async {
    final release = Completer<void>();
    final started = <String>[];
    var active = 0;
    var peak = 0;
    final cleanup = OriginClearDeadline().clearOrigins(origins, (origin) async {
      started.add(origin);
      active++;
      if (active > peak) peak = active;
      await release.future;
      active--;
    });
    expect(started, hasLength(8));
    release.complete();
    await cleanup;
    expect(started, unorderedEquals(origins));
    expect(peak, 8);
  });

  test('离页和 CDP 共用总时限，超时后不再启动下一批', () async {
    final release = Completer<void>();
    final deadline = OriginClearDeadline(limit: const Duration(seconds: 1));
    await deadline.run(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    var started = 0;
    final cleanup = deadline.clearOrigins(origins, (_) {
      started++;
      return release.future;
    });
    await expectLater(
      cleanup.timeout(const Duration(seconds: 4)),
      throwsA(
        isA<TimeoutException>().having(
          (e) => e.duration,
          '剩余时限',
          allOf(isNotNull, lessThan(deadline.limit)),
        ),
      ),
    );
    release.complete();
    await pumpEventQueue();
    expect(started, 8);
  });
}
