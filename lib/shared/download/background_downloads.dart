import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'download_manager.dart';
import 'download_repository.dart';
import '../../l10n/l10n.dart';

/// 平台一侧的后台下载支持（architecture §4.5.1「后台下载」）。下载本身仍在 Dart 中执行
/// （同一个 isolate 与网络层），平台只负责让进程在后台继续运行：
///
/// - Android：前台服务（`foregroundServiceType="dataSync"`）与常驻通知（总进度、「暂停全部」）；
/// - iOS：`beginBackgroundTask` 的宽限时间（通常约 30 s）。
abstract interface class BackgroundDownloadPlatform {
  /// Android：启动或更新前台服务的通知。[progress] 为 0–1，未知时为 null。
  /// 返回 false 表示前台服务无法启动（从后台启动被拒、当日时限已用完等）。
  Future<bool> show({required String text, double? progress});

  /// Android：停止前台服务。
  Future<void> hide();

  /// Android 13+：请求通知权限（拒绝时仍可下载，只是没有通知）。
  Future<void> requestNotificationPermission();

  /// iOS：开始后台任务，返回剩余的宽限时间；不支持或失败时为 null。
  Future<Duration?> beginBackgroundTask();

  /// iOS：结束后台任务。
  Future<void> endBackgroundTask();

  /// 平台事件。
  Stream<BackgroundDownloadEvent> get events;

  /// iOS：收到系统的到期通知时调用并等待它完成（挂起队列），之后原生一侧才结束后台任务。
  set onExpiring(Future<void> Function()? handler);
}

enum BackgroundDownloadEvent {
  /// 通知中的「暂停全部」。
  pauseAll,

  /// Android 15+：`dataSync` 前台服务达到每日时限，被系统停止。
  timeout,

  /// iOS：后台宽限时间即将到期（系统的到期回调）。
  expiring,

  /// Android：前台服务启动后未能进入前台（`startForeground` 被拒）。
  unavailable,
}

/// 经 `MethodChannel` 与 `MainActivity` / `AppDelegate` 中的原生实现通信（不引入第三方插件）。
class MethodChannelBackgroundDownloadPlatform
    implements BackgroundDownloadPlatform {
  MethodChannelBackgroundDownloadPlatform(this._l10n, [MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler((call) async {
      final event = switch (call.method) {
        'pauseAll' => BackgroundDownloadEvent.pauseAll,
        'timeout' => BackgroundDownloadEvent.timeout,
        'expiring' => BackgroundDownloadEvent.expiring,
        'unavailable' => BackgroundDownloadEvent.unavailable,
        _ => null,
      };
      if (event == BackgroundDownloadEvent.expiring) {
        // 等挂起写完再回复：原生在回复后结束后台任务（另有约 1 s 后的兜底）。
        final generation = _activeGeneration;
        if (generation != null && call.arguments == generation) {
          await _onExpiring?.call();
        }
        return null;
      }
      if (event != null) _events.add(event);
      return null;
    });
  }

  /// 通道上的到期通知可能在下一次 begin 后才到达。
  static int _nextGeneration = 0;
  int? _activeGeneration;
  Future<void> Function()? _onExpiring;

  @override
  set onExpiring(Future<void> Function()? handler) => _onExpiring = handler;

  static const channelName = 'io.github.tsumugi/background_download';

  final MethodChannel _channel;

  /// 通知文字用的当前语言。
  final AppLocalizations Function() _l10n;
  final _events = StreamController<BackgroundDownloadEvent>.broadcast();

  @override
  Stream<BackgroundDownloadEvent> get events => _events.stream;

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      debugPrint('[background_download] $method: $e');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> show({required String text, double? progress}) async =>
      await _call<bool>('show', {
        'text': text,
        // 千分比；-1 表示进度未知。
        'progress': progress == null ? -1 : (progress * 1000).round(),
        'title': _l10n().notificationTitle,
        'pauseAll': _l10n().notificationPauseAll,
        'channelName': _l10n().notificationChannelDownloads,
        'channelDescription': _l10n().notificationChannelDownloadsHint,
      }) ??
      false;

  @override
  Future<void> hide() => _call<void>('hide');

  @override
  Future<void> requestNotificationPermission() =>
      _call<void>('requestNotificationPermission');

  @override
  Future<Duration?> beginBackgroundTask() async {
    final generation = _activeGeneration = ++_nextGeneration;
    final seconds = await _call<double>('beginBackgroundTask', generation);
    if (seconds == null || !seconds.isFinite || seconds < 0) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  @override
  Future<void> endBackgroundTask() {
    _activeGeneration = null;
    return _call<void>('endBackgroundTask');
  }
}

/// 不需要后台支持的平台（Windows：桌面应用不会被挂起）。
class NoopBackgroundDownloadPlatform implements BackgroundDownloadPlatform {
  const NoopBackgroundDownloadPlatform();

  @override
  Future<bool> show({required String text, double? progress}) async => true;

  @override
  Future<void> hide() async {}

  @override
  Future<void> requestNotificationPermission() async {}

  @override
  Future<Duration?> beginBackgroundTask() async => null;

  @override
  Future<void> endBackgroundTask() async {}

  @override
  Stream<BackgroundDownloadEvent> get events => const Stream.empty();

  @override
  set onExpiring(Future<void> Function()? handler) {}
}

/// 当前平台的实现：Android / iOS 用原生通道，其余为空实现。
BackgroundDownloadPlatform defaultBackgroundDownloadPlatform(
  AppLocalizations Function() l10n,
) => !kIsWeb && (Platform.isAndroid || Platform.isIOS)
    ? MethodChannelBackgroundDownloadPlatform(l10n)
    : const NoopBackgroundDownloadPlatform();

/// 把下载队列接到平台的后台支持上（漫画 / 小说 / 视频共用同一队列，#74）。
///
/// - Android：队列中有可进行的任务（`queued` / `running`）时显示前台服务通知，清空或全部暂停时停止；
///   第一次显示前请求通知权限（Android 13+）。「暂停全部」→ [DownloadManager.pauseAll]。
///   Android 15 的 `dataSync` 时限到、服务被系统停止 → 在后台时挂起队列（[DownloadManager.suspend]），回到前台继续。
/// - iOS：进入后台时开始后台任务，宽限时间到期前 [safetyMargin] 挂起队列（进行中的记为 `queued`）并结束任务；
///   系统提前发出到期通知时同样处理；回到前台继续。
class BackgroundDownloadController with WidgetsBindingObserver {
  BackgroundDownloadController({
    required this.manager,
    required this.repository,
    required this.platform,
    required this.usesBackgroundTask,
    required this.l10n,
    this.safetyMargin = const Duration(seconds: 5),
    this.updateInterval = const Duration(seconds: 1),
  });

  final DownloadManager manager;
  final DownloadRepository repository;
  final BackgroundDownloadPlatform platform;

  /// iOS：没有常驻通知，只在进入后台时申请宽限时间。
  final bool usesBackgroundTask;

  /// 通知文字用的当前语言。
  final AppLocalizations Function() l10n;
  final Duration safetyMargin;

  /// 通知更新的最小间隔。
  final Duration updateInterval;

  StreamSubscription<List<DownloadUnit>>? _units;
  StreamSubscription<BackgroundDownloadEvent>? _events;
  List<DownloadUnit> _latest = const [];
  bool _shown = false;
  bool _askedPermission = false;
  bool _inBackground = false;
  bool _taskActive = false;
  Timer? _expiry;
  Future<void>? _backgroundSuspension;
  DateTime? _lastUpdate;
  Timer? _pendingUpdate;
  bool _disposed = false;

  /// 本次进程内前台服务不可用（Android 15 时限已到、启动被拒）：不再尝试启动，
  /// 进入后台时与 iOS 一样挂起队列。
  bool _serviceUnavailable = false;

  /// [_beginBackgroundTask] 的代号：前后台快速切换时丢弃过期的续体。
  int _taskGeneration = 0;

  void attach() {
    WidgetsBinding.instance.addObserver(this);
    platform.onExpiring = () => _suspendForBackground(endTask: false);
    _units = repository.watchAllUnits().listen(_onUnits);
    _events = platform.events.listen(_onEvent);
  }

  Future<void> dispose() async {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    platform.onExpiring = null;
    _expiry?.cancel();
    _pendingUpdate?.cancel();
    await _units?.cancel();
    await _events?.cancel();
    if (_shown) await platform.hide();
    if (_taskActive) await platform.endBackgroundTask();
  }

  /// 可进行的任务（排队或下载中）。
  static List<DownloadUnit> activeOf(List<DownloadUnit> units) => [
    for (final u in units)
      if (u.status == DownloadStatus.queued ||
          u.status == DownloadStatus.running)
        u,
  ];

  /// 通知文字与总进度（下载中的 unit 已完成文件数之和 / 总数之和）。
  static (String, double?) describe(
    List<DownloadUnit> active,
    AppLocalizations l10n,
  ) {
    final running = [
      for (final u in active)
        if (u.status == DownloadStatus.running) u,
    ];
    final total = running.fold(0, (n, u) => n + u.totalFiles);
    final done = running.fold(0, (n, u) => n + u.completedFiles);
    final text = running.isEmpty
        ? l10n.notificationQueued(active.length)
        : l10n.notificationDownloading(running.length, active.length);
    return (text, total > 0 ? (done / total).clamp(0.0, 1.0) : null);
  }

  void _onUnits(List<DownloadUnit> units) {
    _latest = units;
    _update();
    // 已在后台时队列才有任务（异步加入、首次数据晚到）：补上后台保护。
    if (_inBackground && !manager.suspended && activeOf(units).isNotEmpty) {
      if (usesBackgroundTask) {
        _beginBackgroundTask().ignore();
      } else if (_serviceUnavailable) {
        manager.suspend().ignore();
      }
    }
  }

  void _update() {
    if (_disposed || usesBackgroundTask || _serviceUnavailable) return;
    final active = activeOf(_latest);
    if (active.isEmpty || manager.suspended) {
      _pendingUpdate?.cancel();
      _pendingUpdate = null;
      if (_shown) {
        _shown = false;
        platform.hide().ignore();
      }
      return;
    }
    final now = DateTime.now();
    final last = _lastUpdate;
    if (_shown && last != null && now.difference(last) < updateInterval) {
      _pendingUpdate ??= Timer(updateInterval - now.difference(last), () {
        _pendingUpdate = null;
        _update();
      });
      return;
    }
    _lastUpdate = now;
    // 在后台时系统不会弹出权限对话框：等回到前台再问。
    if (!_askedPermission && !_inBackground) {
      _askedPermission = true;
      platform.requestNotificationPermission().ignore();
    }
    _shown = true;
    final (text, progress) = describe(active, l10n());
    platform.show(text: text, progress: progress).then((ok) {
      if (!ok) _markServiceUnavailable();
    }).ignore();
  }

  void _markServiceUnavailable() {
    _serviceUnavailable = true;
    _shown = false;
    _pendingUpdate?.cancel();
    _pendingUpdate = null;
    if (_inBackground && activeOf(_latest).isNotEmpty) {
      manager.suspend().ignore();
    }
  }

  void _onEvent(BackgroundDownloadEvent e) {
    switch (e) {
      case BackgroundDownloadEvent.pauseAll:
        manager.pauseAll().ignore();
      case BackgroundDownloadEvent.timeout ||
          BackgroundDownloadEvent.unavailable:
        // 前台服务已被系统停止 / 无法启动：本次进程内不再尝试；在后台时挂起队列，回到前台继续。
        _markServiceUnavailable();
      case BackgroundDownloadEvent.expiring:
        _suspendForBackground().ignore();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        if (_inBackground) return;
        _inBackground = true;
        if (usesBackgroundTask) {
          _beginBackgroundTask().ignore();
        } else if (_serviceUnavailable && activeOf(_latest).isNotEmpty) {
          // 没有前台服务保护：与 iOS 一样先挂起，回到前台继续。
          manager.suspend().ignore();
        }
      case AppLifecycleState.resumed:
        _inBackground = false;
        _taskGeneration++;
        _expiry?.cancel();
        _expiry = null;
        _backgroundSuspension = null;
        if (_taskActive) {
          _taskActive = false;
          platform.endBackgroundTask().ignore();
        }
        manager.resumeQueue();
        // 兜底：系统在挂起写完前冻结了进程时，可能留下没有任务在跑的 running。
        manager.recoverStale().ignore();
        _update();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _beginBackgroundTask() async {
    if (activeOf(_latest).isEmpty || _taskActive) return;
    _taskActive = true;
    final generation = ++_taskGeneration;
    final remaining = await platform.beginBackgroundTask();
    if (generation != _taskGeneration ||
        !_inBackground ||
        _disposed ||
        _backgroundSuspension != null) {
      return;
    }
    if (remaining == null) {
      // 拿不到宽限时间：立即挂起，避免被系统挂起时请求半途中断。
      await _suspendForBackground();
      return;
    }
    final wait = remaining - safetyMargin;
    _expiry?.cancel();
    _expiry = Timer(
      wait.isNegative ? Duration.zero : wait,
      () => _suspendForBackground().ignore(),
    );
  }

  Future<void> _suspendForBackground({bool endTask = true}) async {
    if (!_inBackground || _disposed) return;
    _expiry?.cancel();
    _expiry = null;
    final generation = _taskGeneration;
    // 系统通知和 Dart 定时器同时触发时，共用同一次挂起写入。
    final suspension = _backgroundSuspension ??= manager.suspend();
    try {
      await suspension;
    } finally {
      // 期间回到前台又进入后台：新的后台任务不由这次结束。
      if (endTask &&
          !_disposed &&
          generation == _taskGeneration &&
          _taskActive) {
        _taskActive = false;
        platform.endBackgroundTask().ignore();
      }
    }
  }
}
