import 'package:flutter/services.dart';

const mediaSessionChannelName = 'io.github.tsumugi/media_session';

typedef _ChannelKey = (BinaryMessenger, String);
typedef _Listeners = Map<String, Set<void Function(Object?)>>;

final _handlers = <_ChannelKey, _Listeners>{};

/// 同一个 messenger / 通道只注册一个原生消息处理器。
void Function() listenToMediaSessionChannel(
  MethodChannel channel,
  String method,
  void Function(Object?) listener,
) {
  final key = (channel.binaryMessenger, channel.name);
  final listeners = _handlers.putIfAbsent(key, () {
    final listeners = <String, Set<void Function(Object?)>>{};
    channel.setMethodCallHandler((call) async {
      for (final listener in listeners[call.method]?.toList() ?? const []) {
        listener(call.arguments);
      }
    });
    return listeners;
  });
  final callbacks = listeners.putIfAbsent(method, () => {});
  callbacks.add(listener);
  return () {
    if (!callbacks.remove(listener)) return;
    if (callbacks.isEmpty) listeners.remove(method);
    if (listeners.isEmpty) {
      _handlers.remove(key);
      channel.setMethodCallHandler(null);
    }
  };
}
