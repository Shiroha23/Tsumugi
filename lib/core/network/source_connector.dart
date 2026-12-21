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

/// TCP 建连可取消，TLS 握手期间取消要等握手结束或对端断开才会关闭底层连接。
class DefaultSourceConnector implements SourceConnector {
  const DefaultSourceConnector({this.context});

  final SecurityContext? context;

  @override
  Future<ConnectionTask<Socket>> startConnect(
    String host,
    int port, {
    required bool tls,
    List<String> protocols = const [],
  }) async {
    final pending = tls
        ? SecureSocket.startConnect(
            host,
            port,
            context: context,
            supportedProtocols: protocols,
          )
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
      if (cancelled) {
        socket.destroy();
        throw const SocketException('Connection attempt cancelled');
      }
      return connected = socket;
    });
    return ConnectionTask.fromSocket(socket, cancel);
  }
}
