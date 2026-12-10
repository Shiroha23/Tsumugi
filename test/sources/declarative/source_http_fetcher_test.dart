import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/engine/declarative/fetcher.dart';
import 'package:tsumugi/core/network/network_exception.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/sources/declarative/declarative_source.dart';
import 'package:tsumugi/sources/declarative/declarative_source_factory.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/source_call.dart';

class _PendingHttpClient implements SourceHttpClient {
  final started = Completer<NetRequest>();
  final _released = Completer<void>();
  bool cancelledAtStart = false;

  void respond() => _released.complete();

  @override
  Future<NetResponse> request(NetRequest request) async {
    final uri = Uri.parse(request.url);
    final cancellation = request.cancellation;
    final error = NetworkException(NetworkErrorKind.cancelled, uri: uri);
    cancelledAtStart = cancellation?.isCancelled ?? false;
    started.complete(request);
    if (cancelledAtStart) throw error;
    await Future.any<void>([
      _released.future,
      if (cancellation != null)
        cancellation.whenCancelled.then<void>((_) => throw error),
    ]);
    return NetResponse(
      status: 200,
      url: uri,
      headersAll: const {
        'content-type': ['text/html; charset=utf-8'],
      },
      bytes: utf8.encode('<html></html>'),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final request = FetchRequest(url: Uri.parse('https://example.com/search'));
  final throwsCancelled = throwsA(isA<SourceCallCancelledException>());

  test('请求进行中取消票据会中止请求', () async {
    final http = _PendingHttpClient();
    final fetcher = SourceHttpFetcher(http);
    final ticket = SourceCallTicket();
    final result = ticket.run(() => fetcher.fetch(request));
    final cancellation = (await http.started.future).cancellation;
    expect(cancellation?.isCancelled, isFalse);

    final failure = expectLater(result, throwsCancelled);
    ticket.cancel();

    expect(cancellation?.isCancelled, isTrue);
    await failure;
  });

  test('票据已取消时，网络请求从一开始就处于取消状态', () async {
    final http = _PendingHttpClient();
    final fetcher = SourceHttpFetcher(http);
    final ticket = SourceCallTicket()..cancel();

    final result = ticket.run(() => fetcher.fetch(request));
    final failure = expectLater(result, throwsCancelled);
    await http.started.future;

    expect(http.cancelledAtStart, isTrue);
    await failure;
  });

  test('没有票据时照常返回响应且请求没有取消令牌', () async {
    final http = _PendingHttpClient();
    final fetcher = SourceHttpFetcher(http);
    final result = fetcher.fetch(request);
    expect((await http.started.future).cancellation, isNull);

    http.respond();

    final response = await result;
    expect(response.status, 200);
    expect(response.body, '<html></html>');
  });

  test('同一票据下完成的请求均注销取消监听', () async {
    final ticket = SourceCallTicket();
    final tokens = <NetCancellation>[];
    for (var i = 0; i < 2; i++) {
      final http = _PendingHttpClient();
      final fetcher = SourceHttpFetcher(http);
      final result = ticket.run(() => fetcher.fetch(request));
      tokens.add((await http.started.future).cancellation!);
      http.respond();
      await result;
    }

    ticket.cancel();

    expect(tokens.map((token) => token.isCancelled), [false, false]);
  });

  group('声明式源', () {
    late _PendingHttpClient http;
    late DeclarativeSource source;

    setUp(() {
      http = _PendingHttpClient();
      final json = jsonDecode(
        File('test/fixtures/declarative/comic/source.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      source = DeclarativeSource(
        manifest: SourceManifest.fromJson(json).copyWith(
          baseUrl: 'https://example.com',
          allowedHosts: const [],
          headers: const {},
        ),
        fetcher: SourceHttpFetcher(http),
      );
      addTearDown(source.dispose);
    });

    test('搜索进行中取消会以调用取消失败', () async {
      final ticket = SourceCallTicket();
      final result = ticket.run(() => source.search('测试', 1));
      final failure = expectLater(result, throwsCancelled);
      final cancellation = (await http.started.future).cancellation;

      ticket.cancel();

      expect(cancellation?.isCancelled, isTrue);
      await failure;
    });

    test('取消后不返回已算出的发现分类', () async {
      final ticket = SourceCallTicket();
      final result = ticket.run(source.explore);
      final failure = expectLater(result, throwsCancelled);

      ticket.cancel();

      await failure;
    });
  });
}
