// 进程环境变量 http_proxy 不能让 libmpv（FFmpeg 的 http 协议）把播放请求发给别的代理
// （architecture §6.4.6 第 2 项：三个平台的自建 libmpv 都带补丁 ffmpeg-8.1.3-no-env-http-proxy.patch，#95）。
//
//   flutter test integration_test/libmpv_env_proxy_test.dart -d windows
//   flutter test integration_test/libmpv_env_proxy_test.dart -d <Android 设备> --dart-define=TSUMUGI_MOCK_SERVER=127.0.0.1:8081
//   （设备上先按 docs/architecture.md「设备与模拟器上的集成测试」启动 mock 服务器并 adb reverse。）
//   flutter test integration_test/libmpv_env_proxy_test.dart -d <iOS 模拟器> --dart-define=TSUMUGI_MOCK_SERVER=127.0.0.1:8081
//   （模拟器与宿主共用网络，不需要端口转发。）
//
// 环境变量要设在 libmpv 读取的那份环境里：Windows 用 UCRT 的 _wputenv_s（libmpv-2.dll 与 Dart 进程共用 ucrtbase 的环境副本），
// Android 用 bionic 的 setenv，iOS 用进程中 libSystem 的 setenv。不能在启动 flutter 前设置，
// 因为 flutter 工具自己连接测试进程时也会走 http_proxy。

import 'dart:ffi';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/media/media_proxy.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/shared/video/player_options.dart';

import 'test_mock.dart';

typedef _PutEnvNative = Int32 Function(Pointer<Uint16>, Pointer<Uint16>);
typedef _PutEnvDart = int Function(Pointer<Uint16>, Pointer<Uint16>);
typedef _MallocNative = Pointer<Void> Function(IntPtr);
typedef _MallocDart = Pointer<Void> Function(int);
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _FreeDart = void Function(Pointer<Void>);
typedef _SetEnvNative = Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Int32);
typedef _SetEnvDart = int Function(Pointer<Uint8>, Pointer<Uint8>, int);

typedef _UnsetEnvNative = Int32 Function(Pointer<Uint8>);
typedef _UnsetEnvDart = int Function(Pointer<Uint8>);

void _setEnv(String name, String value) =>
    Platform.isWindows ? _setCrtEnv(name, value) : _setLibcEnv(name, value);

/// Android 的 bionic（libc.so）；iOS 的 libSystem 已在进程中（setenv / malloc 等从进程符号表查找）。
DynamicLibrary _libc() => Platform.isAndroid
    ? DynamicLibrary.open('libc.so')
    : DynamicLibrary.process();

/// 删除环境变量（Windows 上 `_wputenv_s` 设为空即删除；Android / iOS 用 libc 的 unsetenv）。
void _unsetEnv(String name) {
  if (Platform.isWindows) return _setCrtEnv(name, '');
  final libc = _libc();
  final unsetenv = libc.lookupFunction<_UnsetEnvNative, _UnsetEnvDart>(
    'unsetenv',
  );
  final malloc = libc.lookupFunction<_MallocNative, _MallocDart>('malloc');
  final free = libc.lookupFunction<_FreeNative, _FreeDart>('free');
  final units = name.codeUnits;
  final p = malloc(units.length + 1).cast<Uint8>();
  for (var i = 0; i < units.length; i++) {
    p[i] = units[i];
  }
  p[units.length] = 0;
  try {
    expect(unsetenv(p), 0, reason: 'unsetenv($name)');
  } finally {
    free(p.cast());
  }
}

/// 把 [names] 恢复为进程启动时的值（原本没有的删除）。
void _restoreEnv(Map<String, String?> original) {
  for (final MapEntry(:key, :value) in original.entries) {
    value == null ? _unsetEnv(key) : _setEnv(key, value);
  }
}

/// Android / iOS：libc 的 setenv（名称与值都是 ASCII）。
void _setLibcEnv(String name, String value) {
  final libc = _libc();
  final setenv = libc.lookupFunction<_SetEnvNative, _SetEnvDart>('setenv');
  final malloc = libc.lookupFunction<_MallocNative, _MallocDart>('malloc');
  final free = libc.lookupFunction<_FreeNative, _FreeDart>('free');
  Pointer<Uint8> cString(String s) {
    final units = s.codeUnits;
    final p = malloc(units.length + 1).cast<Uint8>();
    for (var i = 0; i < units.length; i++) {
      p[i] = units[i];
    }
    p[units.length] = 0;
    return p;
  }

  final n = cString(name);
  final v = cString(value);
  try {
    expect(setenv(n, v, 1), 0, reason: 'setenv($name)');
  } finally {
    free(n.cast());
    free(v.cast());
  }
}

void _setCrtEnv(String name, String value) {
  final crt = DynamicLibrary.open('ucrtbase.dll');
  final putenv = crt.lookupFunction<_PutEnvNative, _PutEnvDart>('_wputenv_s');
  final malloc = crt.lookupFunction<_MallocNative, _MallocDart>('malloc');
  final free = crt.lookupFunction<_FreeNative, _FreeDart>('free');
  Pointer<Uint16> wide(String s) {
    final units = s.codeUnits;
    final p = malloc((units.length + 1) * 2).cast<Uint16>();
    for (var i = 0; i < units.length; i++) {
      p[i] = units[i];
    }
    p[units.length] = 0;
    return p;
  }

  final n = wide(name);
  final v = wide(value);
  try {
    expect(putenv(n, v), 0, reason: '_wputenv_s($name)');
  } finally {
    free(n.cast());
    free(v.cast());
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  for (final (name, path) in [
    ('MP4', '/video/media/clip.mp4'),
    ('HLS（主 / 子播放列表、分片、字幕轨）', '/video/media/hls/master_sub.m3u8'),
  ]) {
    testWidgets('环境变量 http_proxy 不影响播放器：$name', (tester) async {
      final server = await TestMock.start();
      final client = DioSourceHttpClient(
        SourceNetworkConfig(
          sourceId: 'com.example.video',
          baseUrl: Uri.parse('http://video.example.com'),
          timeout: const Duration(seconds: 5),
        ),
        adapter: server.adapter(),
      );
      final proxy = await MediaProxy.start(log: (m) {});
      // 假的“环境代理”：只记录收到的连接。
      final fake = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var connections = 0;
      fake.listen((s) {
        connections++;
        s.destroy();
      });
      // no_proxy / NO_PROXY 可能已排除回环地址，那样未打补丁的 FFmpeg 也不会连假代理，测试就失去意义：先删除。
      // 结束时（含失败）恢复为进程启动时的值，原本没有的删除。
      final original = {
        for (final name in ['http_proxy', 'no_proxy', 'NO_PROXY'])
          name: Platform.environment[name],
      };
      addTearDown(() => _restoreEnv(original));
      _unsetEnv('no_proxy');
      _unsetEnv('NO_PROXY');
      _setEnv('http_proxy', 'http://127.0.0.1:${fake.port}');
      final player = createVideoPlayer();
      final controller = createVideoController(player);
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: Video(controller: controller)),
          ),
        );
        await hardenVideoPlayer(player);
        final session = proxy.open(
          client: client,
          url: Uri.parse('http://video.example.com$path'),
        );
        final completed = player.stream.completed.firstWhere((c) => c);
        await openVideo(player, controller, session.url.toString());
        await completed.timeout(const Duration(seconds: 20));
        expect(player.state.duration.inMilliseconds, closeTo(6000, 300));
        expect(connections, 0, reason: '播放器不应连接环境变量中的代理');
        session.close();
      } finally {
        _restoreEnv(original);
        await player.dispose();
        await tester.pumpWidget(const SizedBox());
        await fake.close();
        await proxy.close();
        client.close();
        await server.close();
      }
    }, skip: !(Platform.isWindows || Platform.isAndroid || Platform.isIOS));
  }
}
