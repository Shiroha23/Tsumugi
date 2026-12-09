import 'dart:async';

import '../../sources/source.dart';
import '../../sources/source_call.dart';

/// 每个源应用共享两个调用名额。未显示的页面保留排队位置，恢复显示时继续。
final class SourceAppQueue {
  SourceAppQueue(this.acquire);

  final Future<Source> Function() acquire;
  final _pending = <_QueuedCall>[];
  final _running = <_QueuedCall>{};
  Object? _visible;
  bool Function()? _isCurrent;
  bool _scheduled = false;

  void show(Object? page, bool Function()? isCurrent) {
    _visible = page;
    _isCurrent = isCurrent;
    _schedule();
  }

  Future<T> call<T>(
    Object page,
    Object owner,
    Duration timeout,
    Future<T> Function(Source) run,
  ) {
    final result = Completer<T>();
    final ticket = SourceCallTicket();
    _pending.add(
      _QueuedCall(
        page: page,
        owner: owner,
        ticket: ticket,
        cancelPending: () =>
            result.completeError(const SourceCallCancelledException()),
        start: () async {
          try {
            result.complete(
              await runSourceCall(
                acquire: acquire,
                run: run,
                timeout: timeout,
                ticket: ticket,
              ),
            );
          } catch (error, stack) {
            result.completeError(error, stack);
          }
        },
      ),
    );
    _schedule();
    return result.future;
  }

  void cancel({Object? page, Object? owner}) {
    bool matches(_QueuedCall call) =>
        (page == null || page == call.page) &&
        (owner == null || owner == call.owner);
    _pending.removeWhere((call) {
      if (!matches(call)) return false;
      call.cancelPending();
      return true;
    });
    for (final call in _running.where(matches)) {
      call.ticket.cancel();
    }
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      while (_running.length < 2 &&
          _visible != null &&
          _isCurrent?.call() == true) {
        final index = _pending.indexWhere((call) => call.page == _visible);
        if (index < 0) break;
        final call = _pending.removeAt(index);
        _running.add(call);
        unawaited(
          call.start().whenComplete(() {
            _running.remove(call);
            _schedule();
          }),
        );
      }
    });
  }
}

final class _QueuedCall {
  const _QueuedCall({
    required this.page,
    required this.owner,
    required this.ticket,
    required this.cancelPending,
    required this.start,
  });

  final Object page;
  final Object owner;
  final SourceCallTicket ticket;
  final void Function() cancelPending;
  final Future<void> Function() start;
}
