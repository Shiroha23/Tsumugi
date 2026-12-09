import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;

import '../../sources/runtime/source_runtime.dart';
import '../../sources/source.dart';
import '../../sources/source_call.dart';

final sourceAppQueueProvider = Provider.autoDispose
    .family<SourceAppQueue, String>(
      (ref, sourceId) => SourceAppQueue(
        () => ref.read(sourceRuntimeProvider).get(sourceId),
        ref.keepAlive,
      ),
    );

/// 每个源应用共享两个调用名额。未显示的页面保留排队位置，恢复显示时继续。
final class SourceAppQueue {
  SourceAppQueue(this.acquire, this._keepAlive);

  final Future<Source> Function() acquire;
  final KeepAliveLink Function() _keepAlive;
  final _pending = <_QueuedCall>[];
  final _running = <_QueuedCall>{};
  KeepAliveLink? _runningLink;
  Object? _visibleSession;
  Object? _visible;
  bool Function()? _isCurrent;
  bool _scheduled = false;

  void show(Object session, Object page, bool Function() isCurrent) {
    if (!isCurrent()) return;
    _visibleSession = session;
    _visible = page;
    _isCurrent = isCurrent;
    _schedule();
  }

  void hide(Object session) {
    if (!identical(_visibleSession, session)) return;
    _visibleSession = null;
    _visible = null;
    _isCurrent = null;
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
        start: (onSettled) async {
          try {
            result.complete(
              await runSourceCall(
                acquire: acquire,
                run: run,
                timeout: timeout,
                ticket: ticket,
                onSettled: onSettled,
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

  void cancel(Object page, {Object? owner}) {
    bool matches(_QueuedCall call) =>
        identical(page, call.page) &&
        (owner == null || identical(owner, call.owner));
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
        final index = _pending.indexWhere(
          (call) => identical(call.page, _visible),
        );
        if (index < 0) break;
        final call = _pending.removeAt(index);
        // 最后一个会话关闭后，重开同一源也要等仍在执行的调用。
        _runningLink ??= _keepAlive();
        _running.add(call);
        unawaited(
          call.start(() {
            _running.remove(call);
            if (_running.isEmpty) {
              _runningLink?.close();
              _runningLink = null;
            }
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
  final Future<void> Function(void Function() onSettled) start;
}
