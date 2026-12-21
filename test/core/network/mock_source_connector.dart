import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:tsumugi/core/network/source_connector.dart';

/// TLS 证书校验与 SNI 使用请求的虚构主机名，TCP 只连接到 mock。
class MockSourceConnector implements SourceConnector {
  MockSourceConnector(
    this.address,
    this.port, {
    required this.tlsPort,
    required String caPem,
    this.tlsH1Port,
  }) : _context = SecurityContext()
         ..setTrustedCertificatesBytes(
           Platform.isIOS
               ? base64.decode(
                   const LineSplitter()
                       .convert(caPem)
                       .where((line) => !line.startsWith('-----'))
                       .join(),
                 )
               : ascii.encode(caPem),
         );

  final InternetAddress address;
  final int port;
  final int tlsPort;
  final int? tlsH1Port;
  final SecurityContext _context;
  final connections =
      <({String host, int port, bool tls, List<String> protocols})>[];
  int closedConnections = 0;

  @override
  Future<ConnectionTask<Socket>> startConnect(
    String host,
    int port, {
    required bool tls,
    List<String> protocols = const [],
  }) async {
    connections.add((host: host, port: port, tls: tls, protocols: protocols));
    final target = tls ? (port == tlsH1Port ? tlsH1Port! : tlsPort) : this.port;
    final task = await Socket.startConnect(address, target);
    Socket? tcp;
    Socket? secured;
    var cancelled = false;
    void cancel() {
      cancelled = true;
      task.cancel();
      tcp?.destroy();
      secured?.destroy();
    }

    final socket = task.socket
        .then((raw) async {
          tcp = raw;
          if (cancelled) {
            raw.destroy();
            throw const SocketException('Mock connection cancelled');
          }
          if (!tls) return raw;
          final secure = await SecureSocket.secure(
            raw,
            host: host,
            context: _context,
            supportedProtocols: protocols,
          );
          secured = secure;
          if (cancelled) secure.destroy();
          secure.done.whenComplete(() => closedConnections++).ignore();
          return secure;
        })
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () {
            cancel();
            throw const SocketException('Mock connection exceeded 30 seconds');
          },
        );
    return ConnectionTask.fromSocket(socket, cancel);
  }
}
