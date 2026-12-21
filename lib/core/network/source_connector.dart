import 'dart:async';
import 'dart:io';

/// 建连与协议选择分开，测试可将虚构主机名路由到本地服务器。
abstract interface class SourceConnector {
  Future<ConnectionTask<Socket>> startConnect(
    String host,
    int port, {
    required bool tls,
    List<String> protocols = const [],
  });
}

class DefaultSourceConnector implements SourceConnector {
  const DefaultSourceConnector();

  @override
  Future<ConnectionTask<Socket>> startConnect(
    String host,
    int port, {
    required bool tls,
    List<String> protocols = const [],
  }) async {
    final pending = tls
        ? SecureSocket.startConnect(host, port, supportedProtocols: protocols)
        : Socket.startConnect(host, port);
    ConnectionTask<Socket>? task;
    Socket? connected;
    var cancelled = false;
    void cancel() {
      cancelled = true;
      task?.cancel();
      connected?.destroy();
    }

    final socket = pending.then((result) async {
      task = result;
      if (cancelled) result.cancel();
      final socket = await result.socket;
      connected = socket;
      if (cancelled) socket.destroy();
      return socket;
    });
    return ConnectionTask.fromSocket(socket, cancel);
  }
}
