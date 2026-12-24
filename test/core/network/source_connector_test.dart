import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/negotiating_http_adapter.dart';
import 'package:tsumugi/core/network/network_exception.dart';
import 'package:tsumugi/core/network/source_connector.dart';
import 'package:tsumugi/core/network/source_http_client.dart';

void main() {
  test('默认建连超过 30 秒时仍等待调用方的 45 秒时限', () {
    fakeAsync((clock) {
      final socket = Completer<Socket>();
      var started = false;
      var cancelled = false;
      IOOverrides.runZoned(
        () {
          final client = DioSourceHttpClient(
            SourceNetworkConfig(
              sourceId: 'com.example.slow',
              baseUrl: Uri.parse('http://slow.example.com'),
              maxRetries: 0,
            ),
            adapter: NegotiatingHttpAdapter(
              connector: const DefaultSourceConnector(),
              proxyEnvironment: const {},
            ),
          );
          try {
            var completed = false;
            Object? error;
            unawaited(
              client
                  .request(
                    const NetRequest('/', timeout: Duration(seconds: 45)),
                  )
                  .then<void>(
                    (_) => completed = true,
                    onError: (Object e) {
                      completed = true;
                      error = e;
                    },
                  ),
            );

            clock.elapse(Duration.zero);
            expect(started, isTrue);
            clock.elapse(const Duration(seconds: 31));
            expect(completed, isFalse);
            expect(cancelled, isFalse);

            clock.elapse(const Duration(seconds: 14));
            expect(completed, isTrue);
            expect(
              error,
              isA<NetworkException>().having(
                (e) => e.kind,
                'kind',
                NetworkErrorKind.timeout,
              ),
            );
          } finally {
            client.close();
            clock.flushMicrotasks();
          }
        },
        socketStartConnect:
            (host, port, {sourceAddress, sourcePort = 0}) async {
              expect(host, 'slow.example.com');
              started = true;
              return ConnectionTask.fromSocket(socket.future, () {
                cancelled = true;
                if (!socket.isCompleted) {
                  socket.completeError(const SocketException('Mock cancelled'));
                }
              });
            },
      );
    });
  });
}
