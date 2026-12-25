import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/binding.dart';

/// 记下收到的消息，不回应。
class _Recorder implements BinaryMessenger {
  final sent = <(String, ByteData?)>[];

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    sent.add((channel, message));
    return null;
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const codec = StandardMethodCodec();
  final channel = SystemChannels.platform_views.name;

  test('只改系统标签栏的创建消息，其余原样转发', () {
    final recorder = _Recorder();
    final messenger = NativeTabBarTouchMessenger(recorder);
    ByteData create(String type) => codec.encodeMethodCall(
      MethodCall('create', {
        'id': 3,
        'viewType': type,
        'gestureBlockingPolicy': 'fallbackToPluginDefault',
        'params': Uint8List.fromList([1, 2, 3]),
      }),
    );
    messenger.send(channel, create('CupertinoNativeTabBar'));
    final call = codec.decodeMethodCall(recorder.sent.single.$2);
    expect(call.method, 'create');
    expect(call.arguments, {
      'id': 3,
      'viewType': 'CupertinoNativeTabBar',
      'gestureBlockingPolicy': 'doNotBlockGesture',
      'params': [1, 2, 3],
    });

    final others = [
      (channel, create('CupertinoNativeButton')),
      (channel, codec.encodeMethodCall(const MethodCall('dispose', 3))),
      ('example', create('CupertinoNativeTabBar')),
      (channel, null),
    ];
    for (final (name, message) in others) {
      recorder.sent.clear();
      messenger.send(name, message);
      expect(recorder.sent.single.$1, name);
      expect(recorder.sent.single.$2, same(message));
    }
  });

  test('控件包的标签栏仍用这个视图类型，也仍没有自己设置手势策略', () {
    final config = File('.dart_tool/package_config.json');
    final packages =
        (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
    final root = packages.cast<Map<Object?, Object?>>().firstWhere(
      (package) => package['name'] == 'cupertino_native_better',
    )['rootUri']!;
    final source = File.fromUri(
      config.absolute.uri.resolve('$root/lib/components/tab_bar.dart'),
    ).readAsStringSync();
    expect(source, contains("viewType = 'CupertinoNativeTabBar'"));
    expect(source, isNot(contains('gestureBlockingPolicy')));
  });
}
