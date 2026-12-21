import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:http2/http2.dart';

import 'source_connector.dart';

/// 直连 HTTPS 经 ALPN 协商，其余请求沿用 dart:io 的 HTTP/1.1 路径。
class NegotiatingHttpAdapter implements HttpClientAdapter {
  NegotiatingHttpAdapter({
    required this.connector,
    this.proxyEnvironment,
    DateTime Function()? clock,
    this.idleTimeout = const Duration(seconds: 15),
  }) : _clock = clock ?? DateTime.now;

  final SourceConnector connector;
  final Map<String, String>? proxyEnvironment;
  final DateTime Function() _clock;
  final Duration idleTimeout;
  final _origins = <String, _Origin>{};
  final _connections = <_H2Connection>{};
  final _probes = <_Probe>{};
  bool _closed = false;

  late final _io = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient()..connectionFactory = _connectHttp1;
      if (proxyEnvironment != null) client.findProxy = _findProxy;
      return client;
    },
  );

  static final String? _defaultUserAgent = _readDefaultUserAgent();

  static String? _readDefaultUserAgent() {
    final client = HttpClient();
    final value = client.userAgent;
    client.close();
    return value;
  }

  String _findProxy(Uri uri) =>
      HttpClient.findProxyFromEnvironment(uri, environment: proxyEnvironment);

  Future<ConnectionTask<Socket>> _connectHttp1(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null) {
      return connector.startConnect(proxyHost, proxyPort!, tls: false);
    }
    final handoff = _origins[uri.origin.toLowerCase()]?.takeHandoff();
    if (handoff != null) {
      return ConnectionTask.fromSocket(Future.value(handoff), handoff.destroy);
    }
    return connector.startConnect(
      uri.host,
      uri.port,
      tls: uri.isScheme('https'),
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    final cancellation = _RequestCancellation(options, cancelFuture);
    try {
      _checkOpen();
      if (!uri.isScheme('https') ||
          options.followRedirects ||
          _findProxy(uri) != 'DIRECT') {
        return await _io.fetch(options, requestStream, cancelFuture);
      }

      final origin = _origins.putIfAbsent(
        uri.origin.toLowerCase(),
        _Origin.new,
      );
      if (origin.http1Until?.isAfter(_clock()) ?? false) {
        return await _io.fetch(options, requestStream, cancelFuture);
      }

      final body = await _bufferBody(requestStream, cancellation);
      final headers = _requestHeaders(options);
      for (var retry = false; ; retry = true) {
        var connection = retry ? null : origin.available;
        if (connection == null) {
          do {
            cancellation.check();
            _checkOpen();
            final pending = origin.probe;
            final probe = pending == null || pending.cancelled
                ? _startProbe(origin, uri)
                : pending;
            connection = await probe.wait(cancellation);
            cancellation.check();
            _checkOpen();
            if (connection == null) {
              return await _io.fetch(
                options,
                body == null ? null : Stream.value(body),
                cancelFuture,
              );
            }
            // 其他等待者可能已经占满刚建好的连接。
          } while (!connection.available);
        }
        try {
          return await _H2Response(
            connection,
            options,
            cancellation,
          ).send(headers, body);
        } on _UnprocessedStream catch (e) {
          if (retry) throw e.cause;
        }
      }
    } on TransportException catch (e) {
      throw _connectionError(options, e);
    } on SocketException catch (e) {
      throw _connectionError(options, e);
    } on TlsException catch (e) {
      throw _connectionError(options, e);
    }
  }

  void _checkOpen() {
    if (_closed) throw const SocketException('HTTP adapter is closed');
  }

  _Probe _startProbe(_Origin origin, Uri uri) {
    final probe = _Probe();
    _probes.add(probe);
    origin.probe = probe;
    probe.result = _negotiate(origin, uri, probe).whenComplete(() {
      probe.finished = true;
      _probes.remove(probe);
      if (identical(origin.probe, probe)) origin.probe = null;
    });
    return probe;
  }

  Future<_H2Connection?> _negotiate(
    _Origin origin,
    Uri uri,
    _Probe probe,
  ) async {
    final task = await connector.startConnect(
      uri.host,
      uri.port,
      tls: true,
      protocols: const ['h2', 'http/1.1'],
    );
    probe.setCancel(task.cancel);
    final socket = await task.socket as SecureSocket;
    if (probe.cancelled || _closed) {
      socket.destroy();
      throw const SocketException('Connection cancelled');
    }
    if (socket.selectedProtocol != 'h2') {
      origin.takeHandoff()?.destroy();
      origin.handoff = socket;
      origin.handoffTimer = Timer(const Duration(seconds: 1), () {
        origin.takeHandoff()?.destroy();
      });
      origin.http1Until = _clock().add(const Duration(minutes: 30));
      return null;
    }

    final transport = ClientTransportConnection.viaSocket(
      socket,
      settings: const ClientSettings(
        allowServerPushes: false,
        streamWindowSize: 4 * 1024 * 1024,
        connectionWindowSize: 16 * 1024 * 1024,
      ),
    );
    // 初始 SETTINGS 到达后才能按对方的并发上限分配流。
    try {
      await transport.onInitialPeerSettingsReceived;
      if (probe.cancelled || _closed || !transport.isOpen) {
        throw const SocketException('HTTP/2 connection is unavailable');
      }
    } catch (_) {
      socket.destroy();
      transport.terminate().ignore();
      rethrow;
    }
    final connection = _H2Connection(transport, socket);
    origin.connections.add(connection);
    _connections.add(connection);
    void remove() {
      origin.connections.remove(connection);
      _connections.remove(connection);
    }

    void inspect() {
      if (!connection.available && !connection.atCapacity) {
        origin.connections.remove(connection);
      }
    }

    void activeChanged(bool active) {
      connection.idle?.cancel();
      inspect();
      if (!active) {
        connection.idle = Timer(idleTimeout, () {
          origin.connections.remove(connection);
          connection.close(force: false).whenComplete(remove).ignore();
        });
      }
    }

    transport.onActiveStateChanged = activeChanged;
    transport.onFrameReceived.listen((_) => inspect());
    socket.done.whenComplete(() {
      connection.idle?.cancel();
      remove();
    }).ignore();
    activeChanged(false);
    return connection;
  }

  @override
  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    for (final probe in _probes) {
      probe.cancel();
    }
    for (final origin in _origins.values) {
      origin.takeHandoff()?.destroy();
    }
    for (final connection in _connections) {
      connection.close(force: force).ignore();
    }
    _connections.clear();
    _origins.clear();
    _io.close(force: force);
  }
}

class _Origin {
  final connections = <_H2Connection>{};
  DateTime? http1Until;
  _Probe? probe;
  Socket? handoff;
  Timer? handoffTimer;

  _H2Connection? get available =>
      connections.where((connection) => connection.available).firstOrNull;

  Socket? takeHandoff() {
    handoffTimer?.cancel();
    handoffTimer = null;
    final socket = handoff;
    handoff = null;
    return socket;
  }
}

class _Probe {
  late final Future<_H2Connection?> result;
  void Function()? _cancel;
  int _waiters = 0;
  bool cancelled = false;
  bool finished = false;

  void setCancel(void Function() callback) {
    _cancel = callback;
    if (cancelled) callback();
  }

  void cancel() {
    if (cancelled || finished) return;
    cancelled = true;
    _cancel?.call();
  }

  Future<_H2Connection?> wait(_RequestCancellation cancellation) async {
    _waiters++;
    try {
      return await cancellation.race(result);
    } finally {
      if (--_waiters == 0) cancel();
    }
  }
}

class _H2Connection {
  _H2Connection(this.transport, this.socket);

  final ClientTransportConnection transport;
  final Socket socket;
  int activeStreams = 0;
  Timer? idle;

  bool get atCapacity =>
      activeStreams >= (transport.peerMaxConcurrentStreams ?? (1 << 31));
  bool get available => transport.isOpen && !atCapacity;

  Future<void> close({required bool force}) async {
    idle?.cancel();
    if (force) {
      final ending = transport.terminate();
      socket.destroy();
      await ending;
    } else {
      await transport.finish();
    }
  }
}

class _RequestCancellation {
  _RequestCancellation(this.options, Future<void>? cancelFuture) {
    cancelFuture?.then((_) {
      cancelled = true;
      onCancel?.call();
      onCancel = null;
    });
  }

  final RequestOptions options;
  bool cancelled = false;
  void Function()? onCancel;

  DioException get error => DioException.requestCancelled(
    requestOptions: options,
    reason: 'cancelled',
  );

  void check() {
    if (cancelled) throw error;
  }

  Future<T> race<T>(Future<T> work) async {
    check();
    final abort = Completer<T>();
    onCancel = () => abort.completeError(error);
    try {
      return await Future.any([work, abort.future]);
    } finally {
      onCancel = null;
    }
  }
}

Future<Uint8List?> _bufferBody(
  Stream<Uint8List>? source,
  _RequestCancellation cancellation,
) async {
  if (source == null) return null;
  final bytes = BytesBuilder(copy: false);
  final iterator = StreamIterator(source);
  try {
    while (await cancellation.race(iterator.moveNext())) {
      bytes.add(iterator.current);
    }
    return bytes.takeBytes();
  } finally {
    await iterator.cancel();
  }
}

final _headerName = RegExp(r"^[!#$%&'*+.^_\x60|~0-9a-z-]+$");

List<Header> _requestHeaders(RequestOptions options) {
  final uri = options.uri;
  final fields = <String, List<String>>{};
  for (final MapEntry(key: original, :value) in options.headers.entries) {
    if (value == null) continue;
    final name = original.toLowerCase();
    if (!_headerName.hasMatch(name)) {
      throw FormatException('Invalid HTTP header field name', original);
    }
    final values = value is Iterable ? value : [value];
    for (final entry in values) {
      final text = entry is DateTime
          ? HttpDate.format(entry)
          : entry.toString();
      // dart:io 用单字节 ASCII 写头，仅允许 HT 和 0x20–0x7f。
      if (text.codeUnits.any((c) => c != 9 && (c < 32 || c > 127))) {
        throw FormatException('Invalid HTTP header field value', text);
      }
      (fields[name] ??= []).add(text);
    }
  }

  fields.putIfAbsent('accept-encoding', () => ['gzip']);
  final userAgent = NegotiatingHttpAdapter._defaultUserAgent;
  if (userAgent != null) fields.putIfAbsent('user-agent', () => [userAgent]);
  final authority =
      fields.remove('host')?.join(', ') ??
      Uri(scheme: uri.scheme, host: uri.host, port: uri.port).authority;
  final path =
      '${uri.path.isEmpty ? '/' : uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
  const connectionFields = {
    'connection',
    'keep-alive',
    'proxy-connection',
    'transfer-encoding',
    'upgrade',
  };
  final namedByConnection = fields['connection']
      ?.expand(
        (value) => value.toLowerCase().split(',').map((name) => name.trim()),
      )
      .toSet();
  return [
    Header.ascii(':method', options.method),
    Header.ascii(':scheme', uri.scheme),
    Header.ascii(':authority', authority),
    Header.ascii(':path', path),
    for (final MapEntry(:key, :value) in fields.entries)
      if (!connectionFields.contains(key) &&
          !(namedByConnection?.contains(key) ?? false) &&
          (key != 'te' || value.join(', ').trim().toLowerCase() == 'trailers'))
        Header.ascii(key, value.join(key == 'cookie' ? '; ' : ', ')),
  ];
}

DioException _connectionError(RequestOptions options, Object error) =>
    DioException.connectionError(
      requestOptions: options,
      reason: error.toString(),
      error: error,
    );

class _UnprocessedStream implements Exception {
  _UnprocessedStream(this.cause);

  final TransportException cause;
}

class _H2Response {
  _H2Response(this.connection, this.options, this.cancellation);

  final _H2Connection connection;
  final RequestOptions options;
  final _RequestCancellation cancellation;
  final _headers = Completer<ResponseBody>();
  late final ClientTransportStream _stream;
  late final StreamSubscription<StreamMessage> _incoming;
  late final StreamController<Uint8List> _body;
  int? _remainingBytes;
  bool _finished = false;
  bool _refused = false;

  Future<ResponseBody> send(List<Header> headers, Uint8List? bytes) {
    _stream = connection.transport.makeRequest(
      headers,
      endStream: bytes == null,
    );
    connection.activeStreams++;
    _stream.onTerminated = (code) =>
        _refused = code == ErrorCode.REFUSED_STREAM;
    _body = StreamController(
      onListen: () => _incoming.resume(),
      onPause: () => _incoming.pause(),
      onResume: () => _incoming.resume(),
      onCancel: _reset,
    );
    _incoming = _stream.incomingMessages.listen(
      _receive,
      onError: (Object e, StackTrace trace) => _fail(e, trace),
      onDone: () {
        if (!_headers.isCompleted) {
          _fail(
            TransportException('HTTP/2 stream ended before response headers'),
          );
        } else if (_remainingBytes case final remaining? when remaining != 0) {
          _fail(const HttpException('Connection closed while receiving data'));
        } else {
          _finish();
        }
      },
    );
    cancellation.onCancel = () {
      _fail(cancellation.error);
      _stream.terminate();
      unawaited(_incoming.cancel());
    };
    if (bytes != null) _stream.sendData(bytes, endStream: true);
    return _headers.future;
  }

  void _receive(StreamMessage event) {
    if (_finished) return;
    try {
      if (!_headers.isCompleted) {
        if (event is! HeadersStreamMessage) {
          throw TransportException('Expected HTTP/2 response headers');
        }
        final fields = <String, List<String>>{};
        for (final header in event.headers) {
          (fields.putIfAbsent(
            ascii.decode(header.name),
            () => [],
          )).add(latin1.decode(header.value));
        }
        final code = int.tryParse(fields.remove(':status')?.singleOrNull ?? '');
        if (code == null || code < 100 || code > 599) {
          throw TransportException('Invalid HTTP/2 status');
        }
        if (code < 200) return;
        final gzipEncoded = fields['content-encoding']?.singleOrNull == 'gzip';
        final hasBody =
            options.method.toUpperCase() != 'HEAD' &&
            code != 204 &&
            code != 304;
        final length = fields['content-length']?.firstOrNull;
        final declaredLength = length == null ? null : int.tryParse(length);
        if (length != null && (declaredLength ?? -1) < 0) {
          throw TransportException('Invalid HTTP/2 content-length');
        }
        if (hasBody) _remainingBytes = declaredLength;
        _incoming.pause();
        final bytes = gzipEncoded && hasBody
            ? gzip.decoder.bind(_body.stream).map(Uint8List.fromList)
            : _body.stream;
        _headers.complete(
          _H2ResponseBody(bytes, code, fields, _reset, gzipEncoded)
            ..extra[HttpClientAdapter.extraKeyHttpVersion] = '2.0',
        );
      } else if (event is DataStreamMessage && event.bytes.isNotEmpty) {
        final data = event.bytes;
        // Content-Length 描述解压前的 DATA 字节数。
        if (_remainingBytes case final remaining?) {
          if (data.length > remaining) {
            throw const HttpException('HTTP/2 response exceeds content-length');
          }
          _remainingBytes = remaining - data.length;
        }
        _body.add(data is Uint8List ? data : Uint8List.fromList(data));
      }
    } catch (e, trace) {
      _fail(e, trace);
      _stream.terminate();
      unawaited(_incoming.cancel());
    }
  }

  void _fail(Object error, [StackTrace? trace]) {
    if (_finished) return;
    final mapped = error is DioException
        ? error
        : _connectionError(options, error);
    if (!_headers.isCompleted) {
      // http2 3.2 没有公开 GOAWAY 专用的异常类型，仅以固定消息标记。
      final unprocessed =
          error is TransportException &&
          (_refused ||
              error.message.contains(
                'This stream was not processed and can therefore be retried (on a new connection).',
              ));
      _headers.completeError(
        unprocessed ? _UnprocessedStream(error) : mapped,
        trace,
      );
    } else {
      _body.addError(mapped, trace);
    }
    _finish();
  }

  void _reset() {
    if (_finished) return;
    _stream.terminate();
    unawaited(_incoming.cancel());
    _finish();
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    connection.activeStreams--;
    cancellation.onCancel = null;
    unawaited(_body.close());
  }
}

class _H2ResponseBody extends ResponseBody {
  _H2ResponseBody(
    super.stream,
    super.statusCode,
    Map<String, List<String>> headers,
    void Function() close,
    this._gzipEncoded,
  ) : super(headers: headers, onClose: close);

  final bool _gzipEncoded;

  // dart:io 保留原始的压缩响应头，长度只用于表示线上压缩后的数据。
  @override
  int get contentLength => _gzipEncoded ? -1 : super.contentLength;
}
