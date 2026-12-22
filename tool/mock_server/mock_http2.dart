part of 'mock_server.dart';

extension on MockServer {
  Future<void> _handleH2(ServerTransportStream stream, String protocol) async {
    // 测试通过同一连接的发送队列识别连接。
    final transportStream = stream as Http2StreamImpl;
    final queue = transportStream.outgoingQueue.connectionMessageQueue;
    var connectionId = _h2ConnectionIds[queue];
    if (connectionId == null) {
      _h2ConnectionIds[queue] = connectionId = ++h2Connections;
      activeH2Connections++;
      queue.done.whenComplete(() => activeH2Connections--).ignore();
    }
    try {
      final headers = <String, List<String>>{};
      final builder = BytesBuilder(copy: false);
      await for (final message in stream.incomingMessages) {
        switch (message) {
          case HeadersStreamMessage(headers: final fields):
            for (final field in fields) {
              final name = ascii.decode(field.name);
              (headers[name] ??= []).add(latin1.decode(field.value));
            }
          case DataStreamMessage(:final bytes):
            builder.add(bytes);
        }
        if (message.endStream) break;
      }
      if (offline) {
        queue.enqueueMessage(GoawayMessage(0, ErrorCode.INTERNAL_ERROR, []));
        stream.terminate();
        return;
      }
      final body = utf8.decode(builder.takeBytes(), allowMalformed: true);
      final uri = Uri.parse(headers[':path']!.first);
      final authority = headers[':authority']!.first;
      final method = headers[':method']!.first;
      final path = uri.path;
      final q = uri.queryParameters;
      final flattened = headers.map((k, v) => MapEntry(k, v.join(', ')));
      requests.add(
        RecordedRequest(
          protocol: protocol,
          method: method,
          host: Uri.parse('https://$authority').host,
          path: path,
          query: q,
          headers: flattened,
          body: body,
        ),
      );

      var reset = false;
      final resetSignal = Completer<void>();
      stream.onTerminated = (code) {
        reset = true;
        if (!resetSignal.isCompleted) resetSignal.complete();
        if (code == ErrorCode.CANCEL) {
          h2Cancellations.update(path, (count) => count + 1, ifAbsent: () => 1);
        }
      };

      void sendHeaders(
        int status,
        Map<String, List<String>> fields, {
        bool end = false,
      }) {
        if (reset) return;
        stream.sendHeaders([
          Header.ascii(':status', '$status'),
          for (final MapEntry(:key, :value) in fields.entries)
            for (final v in value) Header.ascii(key, v),
        ], endStream: end);
      }

      void sendBytes(
        List<int> bytes, {
        int status = 200,
        Map<String, List<String>> fields = const {},
      }) {
        if (reset) return;
        final noBody = method == 'HEAD' || bytes.isEmpty;
        sendHeaders(status, {
          'content-length': ['${bytes.length}'],
          ...fields,
        }, end: noBody);
        if (!noBody) stream.sendData(bytes, endStream: true);
      }

      void json(
        Object value, {
        int status = 200,
        Map<String, List<String>> fields = const {},
      }) {
        sendBytes(
          utf8.encode(jsonEncode(value)),
          status: status,
          fields: {
            'content-type': ['application/json; charset=utf-8'],
            ...fields,
          },
        );
      }

      switch (path) {
        case '/h2/info':
        case '/echo':
        case '/h2/refused':
        case '/h2/goaway':
        case '/h2/goaway-after-headers':
        case '/h2/interim':
          if (path == '/h2/refused' && _h2Faults.add('$path?${uri.query}')) {
            queue.enqueueMessage(
              ResetStreamMessage(stream.id, ErrorCode.REFUSED_STREAM),
            );
            // 关闭本地流。对端已先收到带 REFUSED_STREAM 的重置。
            stream.terminate();
            return;
          }
          if ((path == '/h2/goaway' || path == '/h2/goaway-after-headers') &&
              _h2Faults.add('$path?${uri.query}')) {
            if (path == '/h2/goaway-after-headers') {
              sendHeaders(200, {});
              await Future<void>.delayed(const Duration(milliseconds: 20));
              queue.enqueueMessage(
                GoawayMessage(stream.id, ErrorCode.NO_ERROR, []),
              );
              queue.enqueueMessage(
                ResetStreamMessage(stream.id, ErrorCode.INTERNAL_ERROR),
              );
            } else {
              queue.enqueueMessage(
                GoawayMessage(
                  stream.id - 2 < 0 ? 0 : stream.id - 2,
                  ErrorCode.NO_ERROR,
                  [],
                ),
              );
            }
            stream.terminate();
            return;
          }
          if (path == '/h2/interim') {
            sendHeaders(103, {
              'link': ['</echo>; rel=preload'],
            });
          }
          json({
            'protocol': protocol,
            'connection': connectionId,
            'method': method,
            'host': authority,
            'path': path,
            'query': q,
            'headers': flattened,
            'body': body,
          });
        case '/cookie/set':
          json(
            {'ok': true},
            fields: {
              'set-cookie': [
                (Cookie(
                  q['name'] ?? 'c',
                  q['value'] ?? '1',
                )..path = '/').toString(),
                if (q['second'] case final second?)
                  (Cookie(second, '2')..path = '/').toString(),
              ],
            },
          );
        case '/redirect' || '/redirect/chain' || '/redirect/outside':
          final n = int.tryParse(q['n'] ?? '') ?? 1;
          final location = switch (path) {
            '/redirect/outside' => 'https://outside.example.com/landing',
            '/redirect/chain' when n > 1 => '/redirect/chain?n=${n - 1}',
            _ => q['to'] ?? '/echo',
          };
          sendHeaders(int.tryParse(q['status'] ?? '') ?? 302, {
            'location': [location],
            'content-length': ['0'],
          }, end: true);
        case '/gzip':
          final size = int.tryParse(q['bytes'] ?? '');
          sendBytes(
            gzip.encode(
              size == null ? utf8.encode('gzip response') : Uint8List(size),
            ),
            fields: {
              'content-encoding': ['gzip'],
            },
          );
        case '/content-length/short':
          final status = int.tryParse(q['status'] ?? '') ?? 200;
          sendBytes(
            status == 200 ? ascii.encode('short') : const [],
            status: status,
            fields: {
              'content-length': ['8'],
            },
          );
        case '/content-length/long':
          sendHeaders(200, {
            'content-length': ['2'],
          });
          stream.sendData(ascii.encode('long'));
          // 确认客户端无需等待 END_STREAM 就会重置流。
          await resetSignal.future;
        case '/content-length/duplicate':
          sendBytes(
            ascii.encode('body'),
            fields: {
              'content-length': ['4', q['second'] ?? '4'],
            },
          );
        case '/gbk/search' ||
            '/gbk/book/1' ||
            '/gbk/book/1/chapter/1' ||
            '/gbk/book/1/chapter/2':
          final (file, type) = switch (path) {
            '/gbk/search' => ('search.html', 'text/html'),
            '/gbk/book/1' => ('book_1.html', 'text/html'),
            _ => (
              'chapter_${uri.pathSegments.last}.html',
              'text/html; charset=GBK',
            ),
          };
          sendBytes(
            await File('${fixturesDir.path}/encoding/gbk/$file').readAsBytes(),
            fields: {
              'content-type': [type],
            },
          );
        case '/challenge':
          sendBytes(
            await File('${fixturesDir.path}/pages/challenge.html')
                .readAsBytes(),
            status: 403,
            fields: {
              'content-type': ['text/html; charset=utf-8'],
              'cf-mitigated': ['challenge'],
            },
          );
        case '/flaky':
          final key = q['key'] ?? '';
          final fail = int.tryParse(q['fail'] ?? '1') ?? 1;
          final count = _flakyCounters.update(
            key,
            (n) => n + 1,
            ifAbsent: () => 1,
          );
          json(
            {'attempt': count, 'ok': count > fail},
            status: count > fail ? 200 : int.tryParse(q['status'] ?? '') ?? 503,
          );
        case '/slow':
          await Future.any([
            Future<void>.delayed(MockServer._ms(q['ms'], 1000)),
            resetSignal.future,
          ]);
          json({'slow': true});
        case '/slow-body':
          sendHeaders(200, {
            'content-type': ['text/plain'],
          });
          stream.sendData(ascii.encode('start;'));
          await Future.any([
            Future<void>.delayed(MockServer._ms(q['ms'], 1000)),
            resetSignal.future,
          ]);
          if (!reset) stream.sendData(ascii.encode('end'), endStream: true);
        case '/large' || '/chunked':
          final large = path == '/large';
          final n =
              int.tryParse(q['bytes'] ?? '') ??
              (large ? 21 * 1024 * 1024 : 4096);
          final k = math.max(
            1,
            int.tryParse(q['chunk'] ?? '') ?? (large ? 65536 : 1024),
          );
          final delay = MockServer._ms(q['ms'], large ? 0 : 20);
          sendHeaders(int.tryParse(q['status'] ?? '') ?? 200, {
            'content-type': ['application/octet-stream'],
            if (q['length'] != '0') 'content-length': ['$n'],
          }, end: method == 'HEAD' || n == 0);
          if (method == 'HEAD') return;
          for (var sent = 0; sent < n && !reset;) {
            final size = math.min(k, n - sent);
            stream.sendData(
              Uint8List(size)..fillRange(0, size, large ? 0x61 : 0x62),
              endStream: sent + size == n,
            );
            // 让消息入队，在上一块受流控阻塞期间停止继续发送。
            await Future<void>.delayed(Duration.zero);
            final buffer = transportStream.outgoingQueue.bufferIndicator;
            if (buffer.wouldBuffer) {
              await Future.any([
                buffer.bufferEmptyEvents.first,
                resetSignal.future,
              ]);
            }
            if (reset) return;
            sent += size;
            chunkedSent[q['key'] ?? ''] = sent;
            if (sent < n && delay > Duration.zero) {
              await Future.any([
                Future<void>.delayed(delay),
                resetSignal.future,
              ]);
            }
          }
        default:
          json({'error': 'not found'}, status: 404);
      }
    } on TransportException {
      // 连接关闭可使正在读取的请求中断。
      stream.terminate();
    } catch (error, trace) {
      stderr.writeln('mock HTTP/2: $error\n$trace');
      stream.terminate();
    }
  }
}

/// 明文端口在保留已读字节的前提下，把连接交给 HTTP/1.1 或 h2c。
class _CleartextProtocols {
  _CleartextProtocols(this._server, this._settings) {
    http = HttpServer.listenOn(_Http1Sockets(_server, _http1.stream));
  }

  static Future<_CleartextProtocols> bind(
    InternetAddress address,
    int port,
    ServerSettings? settings,
  ) async =>
      _CleartextProtocols(await ServerSocket.bind(address, port), settings);

  final ServerSocket _server;
  final ServerSettings? _settings;
  late final HttpServer http;
  static final _http2Preface = ascii.encode('PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n');
  final _sockets = <Socket>{};
  // 先建流，再与 HttpServer 共用原监听端口。
  final _http1 = StreamController<Socket>();

  void serve(void Function(ServerTransportStream) onH2) {
    _server.listen((socket) {
      _sockets.add(socket);
      socket.done.whenComplete(() => _sockets.remove(socket)).ignore();
      _dispatch(socket, onH2).ignore();
    });
  }

  Future<void> _dispatch(
    Socket socket,
    void Function(ServerTransportStream) onH2,
  ) async {
    final iterator = StreamIterator(socket);
    final prefix = BytesBuilder(copy: false);
    var matches = true;
    try {
      while (matches && prefix.length < _http2Preface.length) {
        if (!await iterator.moveNext()) {
          socket.destroy();
          return;
        }
        final data = iterator.current;
        final offset = prefix.length;
        prefix.add(data);
        final length = math.min(data.length, _http2Preface.length - offset);
        for (var i = 0; i < length; i++) {
          if (data[i] != _http2Preface[offset + i]) {
            matches = false;
            break;
          }
        }
      }
    } on SocketException {
      socket.destroy();
      return;
    }

    final initial = prefix.takeBytes();
    Stream<Uint8List> replay() async* {
      try {
        yield initial;
        while (await iterator.moveNext()) {
          yield iterator.current;
        }
      } finally {
        await iterator.cancel();
      }
    }

    if (matches) {
      ServerTransportConnection.viaStreams(
        replay(),
        socket,
        settings: _settings,
      ).incomingStreams.listen(onH2, onError: (Object _) {});
    } else {
      _http1.add(_PrefixedSocket(socket, replay()));
    }
  }

  Future<void> close() async {
    await _server.close();
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    await _http1.close();
  }
}

class _Http1Sockets extends StreamView<Socket> implements ServerSocket {
  _Http1Sockets(this._server, super.stream);

  final ServerSocket _server;

  @override
  InternetAddress get address => _server.address;

  @override
  int get port => _server.port;

  @override
  Future<ServerSocket> close() => _server.close();
}

class _PrefixedSocket extends StreamView<Uint8List> implements Socket {
  _PrefixedSocket(this._socket, super.stream);

  final Socket _socket;

  @override
  InternetAddress get address => _socket.address;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
  @override
  int get port => _socket.port;
  @override
  int get remotePort => _socket.remotePort;
  @override
  Encoding get encoding => _socket.encoding;
  @override
  set encoding(Encoding value) => _socket.encoding = value;
  @override
  Future<void> get done => _socket.done;
  @override
  void add(List<int> data) => _socket.add(data);
  @override
  void addError(Object error, [StackTrace? trace]) =>
      _socket.addError(error, trace);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _socket.addStream(stream);
  @override
  Future<void> flush() => _socket.flush();
  @override
  Future<void> close() => _socket.close();
  @override
  void destroy() => _socket.destroy();
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);
  @override
  void write(Object? value) => _socket.write(value);
  @override
  void writeAll(Iterable objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);
  @override
  void writeln([Object? value = '']) => _socket.writeln(value);
}
