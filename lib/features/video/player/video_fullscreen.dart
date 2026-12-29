import 'dart:ui' show FlutterView;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 是否使用触控控件与页面内全屏（Android / iOS）；桌面沿用 media_kit 的桌面控件。
bool isTouchVideoPlatform(TargetPlatform platform) =>
    platform == TargetPlatform.android || platform == TargetPlatform.iOS;

/// 系统栏与屏幕方向（[SystemChrome]）；widget 测试中替换为假实现。
abstract interface class VideoSystemUi {
  Future<void> setSystemUiMode(SystemUiMode mode);
  Future<void> setOrientations(List<DeviceOrientation> orientations);

  /// 手机竖起来时调用一次 [onUpright]；返回的函数用来取消。
  VoidCallback watchUpright(VoidCallback onUpright);
}

class PlatformVideoSystemUi implements VideoSystemUi {
  const PlatformVideoSystemUi();

  @override
  Future<void> setSystemUiMode(SystemUiMode mode) =>
      SystemChrome.setEnabledSystemUIMode(mode);

  @override
  Future<void> setOrientations(List<DeviceOrientation> orientations) =>
      SystemChrome.setPreferredOrientations(orientations);

  @override
  VoidCallback watchUpright(VoidCallback onUpright) =>
      _UprightWatch(onUpright).cancel;
}

/// 由原生读加速度传感器（锁定方向时界面方向不会变），应用在后台时停止。
/// 没有原生实现或没有传感器时永远不会回调。
class _UprightWatch {
  _UprightWatch(this.onUpright) {
    _active?.cancel();
    _active = this;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'upright') return;
      cancel();
      onUpright();
    });
    _lifecycle = AppLifecycleListener(
      onHide: () => _invoke('stop'),
      onShow: () => _invoke('start'),
    );
    _invoke('start');
  }

  static const _channel = OptionalMethodChannel('io.github.tsumugi/posture');

  /// 原生只有一个监听；新的开始时旧的作废，旧的再取消不影响新的。
  static _UprightWatch? _active;

  final VoidCallback onUpright;
  late final AppLifecycleListener _lifecycle;

  static void _invoke(String method) =>
      _channel.invokeMethod<void>(method).ignore();

  void cancel() {
    if (_active != this) return;
    _active = null;
    _lifecycle.dispose();
    _channel.setMethodCallHandler(null);
    _invoke('stop');
  }
}

const landscapeOrientations = [
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];
const portraitOrientations = [DeviceOrientation.portraitUp];

/// 最短边小于此值（dp）视为手机：退出全屏时锁回竖屏。
const phoneShortestSide = 600.0;

/// 手机的窗口占满屏幕并且是横的：此时视频直接全屏。
///
/// 分屏时窗口也可能宽大于高，但手机并没有横过来，所以要和屏幕比大小。只比长边与短边，
/// 不看屏幕自己的方向：转屏时它可能比窗口晚更新。
bool isPhoneLandscape(FlutterView view) {
  final window = view.physicalSize;
  final display = view.display.size;
  return window.width > window.height &&
      window.shortestSide / view.devicePixelRatio < phoneShortestSide &&
      window.longestSide >= display.longestSide * .85 &&
      window.shortestSide >= display.shortestSide * .85;
}

/// 移动端页面内全屏（architecture §5.2「移动端全屏」）。
///
/// 进入：系统栏 `immersiveSticky`；宽 ≥ 高（或尺寸未知）时锁定横屏，否则锁定竖屏。
/// 退出：系统栏 `edgeToEdge`，手机锁回竖屏、竖起来一次后解除，平板不限制方向。
/// 手机转到横屏时（[enterByRotation]）不锁定方向，转回竖屏即退出。
/// [restore]（离开页面）：恢复系统栏并解除方向限制；从未进入过全屏时什么也不做。
class VideoFullscreenController extends ChangeNotifier {
  VideoFullscreenController({this.systemUi = const PlatformVideoSystemUi()});

  final VideoSystemUi systemUi;

  bool _fullscreen = false;
  bool _touched = false;
  bool _byRotation = false;
  bool? _landscape;
  VoidCallback? _cancelUpright;

  bool get isFullscreen => _fullscreen;

  /// 当前全屏是转动手机进入的：方向没有锁定，转回竖屏时应退出。
  bool get byRotation => _fullscreen && _byRotation;

  /// 当前全屏是否为横屏；未全屏时为 null。
  bool? get landscape => _fullscreen ? _landscape : null;

  /// [aspectRatio] 为视频宽 / 高，未知时为 null（按横屏处理）。
  Future<void> enter({double? aspectRatio}) async {
    if (_fullscreen) return;
    _stopUpright();
    final landscape = aspectRatio == null || aspectRatio >= 1;
    _fullscreen = true;
    _touched = true;
    _byRotation = false;
    _landscape = landscape;
    notifyListeners();
    await systemUi.setSystemUiMode(SystemUiMode.immersiveSticky);
    await systemUi.setOrientations(
      landscape ? landscapeOrientations : portraitOrientations,
    );
  }

  /// 手机转到横屏时进入：只隐藏系统栏，不锁定方向。
  Future<void> enterByRotation() async {
    if (_fullscreen) return;
    _stopUpright();
    _fullscreen = true;
    _touched = true;
    _byRotation = true;
    _landscape = true;
    notifyListeners();
    await systemUi.setSystemUiMode(SystemUiMode.immersiveSticky);
  }

  /// [phone] 为 true 时锁回竖屏，等手机竖起来再解除；否则不限制方向。
  Future<void> exit({required bool phone}) async {
    if (!_fullscreen) return;
    _fullscreen = false;
    notifyListeners();
    await systemUi.setSystemUiMode(SystemUiMode.edgeToEdge);
    await systemUi.setOrientations(phone ? portraitOrientations : const []);
    // 等待期间可能又进了全屏，或已离开页面。
    if (!phone || _fullscreen || !_touched) return;
    _stopUpright();
    _cancelUpright = systemUi.watchUpright(() {
      _cancelUpright = null;
      systemUi.setOrientations(const []).ignore();
    });
  }

  void _stopUpright() {
    _cancelUpright?.call();
    _cancelUpright = null;
  }

  /// 离开页面时调用（可在 dispose 中调用，不通知监听者）。
  Future<void> restore() async {
    if (!_touched) return;
    _stopUpright();
    _fullscreen = false;
    _touched = false;
    await systemUi.setSystemUiMode(SystemUiMode.edgeToEdge);
    await systemUi.setOrientations(const []);
  }
}

/// 应用切到后台时暂停（architecture §5.2「切到后台」）：`hidden` / `paused` / `detached` 时调用 [onBackground]；
/// 回到前台不自动播放。[inBackground] 供加载完成时判断是否应立即暂停。
class VideoBackgroundPause with WidgetsBindingObserver {
  VideoBackgroundPause({
    required this.enabled,
    required this.onBackground,
    this.continuePlayback,
    this.onBackgroundPlayback,
    this.onResume,
  });

  /// 返回 false 时（桌面）不处理。
  final bool Function() enabled;
  final VoidCallback onBackground;
  final bool Function()? continuePlayback;
  final VoidCallback? onBackgroundPlayback;
  final VoidCallback? onResume;

  bool _inBackground = false;

  bool get inBackground => _inBackground;
  bool get shouldPause => inBackground && !(continuePlayback?.call() ?? false);

  void attach() => WidgetsBinding.instance.addObserver(this);

  void detach() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!enabled()) return;
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (!_inBackground) {
          _inBackground = true;
          if (shouldPause) {
            onBackground();
          } else {
            onBackgroundPlayback?.call();
          }
        }
      case AppLifecycleState.resumed:
        final wasInBackground = _inBackground;
        _inBackground = false;
        if (wasInBackground) onResume?.call();
      case AppLifecycleState.inactive:
        break;
    }
  }
}
