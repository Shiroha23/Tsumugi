import 'dart:async';
import 'dart:math';

const windowsOriginClearTimeout = Duration(seconds: 10);
const windowsOriginClearConcurrency = 8;
const _originOperationTimeout = Duration(seconds: 5);

/// 离页、清理及更新记录共用同一时限，单个 CDP 调用仍保留原有的 5 s 上限。
class OriginClearDeadline {
  OriginClearDeadline({this.limit = windowsOriginClearTimeout});

  final Duration limit;
  final _elapsed = Stopwatch()..start();

  Future<T> run<T>(Future<T> Function() operation, {Duration? operationLimit}) {
    final remaining = limit - _elapsed.elapsed;
    if (remaining <= Duration.zero) {
      throw TimeoutException('清理网页存储超时');
    }
    return operation().timeout(
      operationLimit != null && operationLimit < remaining
          ? operationLimit
          : remaining,
    );
  }

  Future<void> clearOrigins(
    Set<String> origins,
    Future<void> Function(String origin) clear,
  ) async {
    final remaining = origins.iterator;
    var failed = false;
    Future<void> worker() async {
      try {
        while (!failed && remaining.moveNext()) {
          final origin = remaining.current;
          await run(
            () => clear(origin),
            operationLimit: _originOperationTimeout,
          );
        }
      } on Object {
        failed = true;
        rethrow;
      }
    }

    await Future.wait([
      for (
        var i = 0;
        i < min(origins.length, windowsOriginClearConcurrency);
        i++
      )
        worker(),
    ]);
  }
}
