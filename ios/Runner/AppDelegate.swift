import AVFoundation
import CoreMotion
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// 后台下载（architecture §4.5.1，#74）：进入后台后用尽系统给的宽限时间（beginBackgroundTask），
  /// 到期前由 Dart 把进行中的任务记为 queued 并暂停。iOS 没有常驻通知。
  private var downloadTask = DownloadTaskSlot()
  private var downloadChannel: FlutterMethodChannel?
  private var audioChannel: FlutterMethodChannel?
  private var mediaSession: PlaybackMediaSession?
  private var uprightWatcher: UprightWatcher?
  private var audioObservers: [NSObjectProtocol] = []
  // AVAudioSession 没有 isActive 查询接口，记录本应用的激活状态。
  private var audioActive = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TsumugiBackgroundDownload")
    else { return }
    configureMediaSession(messenger: registrar.messenger())
    configureDisplay(messenger: registrar.messenger())
    configurePosture(messenger: registrar.messenger())
    let channel = FlutterMethodChannel(
      name: "io.github.tsumugi/background_download",
      binaryMessenger: registrar.messenger())
    downloadChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "beginBackgroundTask":
        guard let generation = call.arguments as? Int else {
          result(0.0)
          return
        }
        result(self.beginDownloadTask(generation: generation))
      case "endBackgroundTask":
        self.endDownloadTask()
        result(nil)
      case "show", "hide", "requestNotificationPermission":
        // Android 专用（前台服务与通知）。
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 底部表单与屏幕圆角同心（docs/design/ios.md §4.7）：返回距窗口边 inset 处的同心圆角，
  /// 取不到时为 nil。
  private func configureDisplay(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.github.tsumugi/display", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "concentricRadius" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let inset = (call.arguments as? NSNumber)?.doubleValue ?? 0
      guard #available(iOS 26.0, *),
        let window = UIApplication.shared.connectedScenes
          .compactMap({ $0 as? UIWindowScene })
          .flatMap({ $0.windows })
          .first(where: { $0.isKeyWindow })
      else {
        result(nil)
        return
      }
      // 没有直接读屏幕圆角的公开接口：放一个透明视图，让系统算出它的同心圆角。
      let probe = UIView(frame: window.bounds.insetBy(dx: inset, dy: inset))
      probe.isUserInteractionEnabled = false
      probe.cornerConfiguration = .corners(radius: .containerConcentric())
      window.addSubview(probe)
      probe.layoutIfNeeded()
      let radius = probe.effectiveRadius(corner: .bottomLeft)
      probe.removeFromSuperview()
      result(radius > 0 ? Double(radius) : nil)
    }
  }

  /// 退出全屏后等手机竖起来（architecture §5.2「移动端全屏」）。
  private func configurePosture(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.github.tsumugi/posture", binaryMessenger: messenger)
    uprightWatcher?.stop()
    let watcher = UprightWatcher { channel.invokeMethod("upright", arguments: nil) }
    uprightWatcher = watcher
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "start":
        watcher.start()
        result(nil)
      case "stop":
        watcher.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 视频播放的音频与媒体会话（architecture §6.4.8）。
  private func configureMediaSession(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.github.tsumugi/media_session", binaryMessenger: messenger)
    audioChannel = channel
    mediaSession?.deactivate()
    mediaSession = PlaybackMediaSession(channel: channel)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      let session = AVAudioSession.sharedInstance()
      switch call.method {
      case "audio.activate":
        do {
          try self.activateAudioSession(session)
          result(nil)
        } catch {
          result(FlutterError(code: "audio.activate", message: error.localizedDescription, details: nil))
        }
      case "audio.deactivate":
        self.deactivateAudioSession(session)
        result(nil)
      #if DEBUG
      // 只供设备测试读回状态，发布构建不提供（#118）。
      case "audio.debugState":
        result([
          "category": session.category.rawValue,
          "mode": session.mode.rawValue,
          "active": self.audioActive,
        ])
      #endif
      default:
        if let mediaSession = self.mediaSession {
          mediaSession.handle(call, result: result)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func activateAudioSession(_ session: AVAudioSession) throws {
    guard !audioActive else { return }
    try session.setCategory(.playback, mode: .moviePlayback)
    try session.setActive(true)
    audioActive = true
    guard audioObservers.isEmpty else { return }
    let center = NotificationCenter.default
    audioObservers = [
      center.addObserver(
        forName: AVAudioSession.interruptionNotification, object: session, queue: .main
      ) { [weak self] notification in
        self?.onAudioInterruption(notification)
      },
      center.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
      ) { [weak self] notification in
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
        else { return }
        self?.audioChannel?.invokeMethod("audio.event", arguments: ["type": "becomingNoisy"])
      },
    ]
  }

  private func onAudioInterruption(_ notification: Notification) {
    guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    switch type {
    case .began:
      audioActive = false
      audioChannel?.invokeMethod("audio.event", arguments: ["type": "interruptionBegan"])
    case .ended:
      let raw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
      let shouldResume = AVAudioSession.InterruptionOptions(rawValue: raw).contains(.shouldResume)
      audioChannel?.invokeMethod(
        "audio.event", arguments: ["type": "interruptionEnded", "shouldResume": shouldResume])
    @unknown default:
      break
    }
  }

  private func deactivateAudioSession(_ session: AVAudioSession) {
    guard !audioObservers.isEmpty else { return }
    for observer in audioObservers {
      NotificationCenter.default.removeObserver(observer)
    }
    audioObservers.removeAll()
    audioActive = false
    do {
      try session.setActive(false, options: .notifyOthersOnDeactivation)
    } catch {
      NSLog("[audio_session] audio.deactivate: %@", error.localizedDescription)
    }
  }

  /// 开始后台任务，返回剩余的宽限时间（秒）。
  private func beginDownloadTask(generation: Int) -> Double {
    if downloadTask.id == .invalid {
      let id = UIApplication.shared.beginBackgroundTask(withName: "downloads") { [weak self] in
        // 等 begin 返回并登记标识符后，再按本次的代号找到该任务。
        DispatchQueue.main.async { [weak self] in
          guard let self = self, let id = self.downloadTask.identifier(for: generation) else { return }
          // 先让 Dart 把进行中的任务记为 queued，收到回复时在主线程尝试结束该任务。
          self.downloadChannel?.invokeMethod("expiring", arguments: generation) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
              self?.endDownloadTask(id, generation: generation)
            }
          }
          // 约 1 s 后在主线程尝试结束该任务，作为兜底。
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.endDownloadTask(id, generation: generation)
          }
        }
      }
      downloadTask = DownloadTaskSlot(id: id, generation: generation)
    }
    if downloadTask.id == .invalid { return 0 }
    let remaining = UIApplication.shared.backgroundTimeRemaining
    // 刚进入后台时可能仍是“无限”（DBL_MAX）：按系统通常给的约 30 s 估计。
    return remaining > 600 ? 25 : remaining
  }

  private func endDownloadTask() {
    endDownloadTask(downloadTask.id, generation: downloadTask.generation)
  }

  private func endDownloadTask(_ id: UIBackgroundTaskIdentifier, generation: Int) {
    guard let current = downloadTask.take(id, generation: generation) else { return }
    UIApplication.shared.endBackgroundTask(current)
  }
}

/// 只取出仍属于该次申请的标识符，取出后立即清空。
struct DownloadTaskSlot {
  var id: UIBackgroundTaskIdentifier = .invalid
  var generation = 0

  func identifier(for generation: Int) -> UIBackgroundTaskIdentifier? {
    guard self.generation == generation, id != .invalid else { return nil }
    return id
  }

  mutating func take(
    _ expected: UIBackgroundTaskIdentifier, generation: Int
  ) -> UIBackgroundTaskIdentifier? {
    guard let current = identifier(for: generation), current == expected else { return nil }
    id = .invalid
    return current
  }
}

/// 判断手机是否竖着：偏离竖直不超过 30° 并保持 0.5 s，平放不算。
struct UprightDetector {
  private var since: TimeInterval?

  /// 加速度单位为 g，竖着时 y 为 -1；time 为单调时间（秒）。
  mutating func update(x: Double, y: Double, z: Double, time: TimeInterval) -> Bool {
    let inPlane = (x * x + y * y).squareRoot()
    guard inPlane > abs(z) / 2, abs(atan2(x, -y)) <= .pi / 6 else {
      since = nil
      return false
    }
    let start = since ?? time
    since = start
    return time - start >= 0.5
  }
}

/// 手机竖起来时回调一次。界面方向被锁定时系统不会报告转动，所以直接读加速度；
/// iOS 15 上强制转屏会改写 UIDevice.orientation，不能用它判断。
private final class UprightWatcher {
  private let motion = CMMotionManager()
  private let onUpright: () -> Void
  private var detector = UprightDetector()

  init(onUpright: @escaping () -> Void) {
    self.onUpright = onUpright
  }

  func start() {
    stop()
    guard motion.isAccelerometerAvailable else { return }
    motion.accelerometerUpdateInterval = 0.1
    motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
      // 停止后队列里可能还有一次回调。
      guard let self = self, self.motion.isAccelerometerActive, let data = data else { return }
      let a = data.acceleration
      guard self.detector.update(x: a.x, y: a.y, z: a.z, time: data.timestamp) else { return }
      self.stop()
      self.onUpright()
    }
  }

  func stop() {
    motion.stopAccelerometerUpdates()
    detector = UprightDetector()
  }
}

/// Now Playing 和远程命令随播放页的媒体会话启停。播放器仍由 Dart 控制。
private final class PlaybackMediaSession {
  private let channel: FlutterMethodChannel
  private var targets: [String: (command: MPRemoteCommand, token: Any)] = [:]
  private var metadata: [String: Any] = [:]
  private var position = 0.0
  private var updatedAt = 0.0
  private var rate = 0.0
  private var playing = false
  private var loading = true
  /// 「正在加载」，由 Dart 按应用当前的语言给出。
  private var loadingText: String?
  private var error: String?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  func handle(_ call: FlutterMethodCall, result: FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "session.activate":
      loadingText = args["loading"] as? String
      activate()
      result(true)
    case "session.deactivate":
      deactivate()
      result(nil)
    case "session.updateMetadata":
      updateMetadata(args)
      result(nil)
    case "session.updatePlayback":
      guard !targets.isEmpty else {
        result(nil)
        return
      }
      playing = args["playing"] as? Bool ?? false
      position = (args["positionMs"] as? NSNumber)?.doubleValue ?? 0
      updatedAt = (args["updatedAtMs"] as? NSNumber)?.doubleValue ?? 0
      rate = (args["rate"] as? NSNumber)?.doubleValue ?? 1
      loading = args["loading"] as? Bool ?? false
      error = args["error"] as? String
      publish()
      result(nil)
    case "session.setAvailableActions":
      let actions = Set(call.arguments as? [String] ?? [])
      for (type, target) in targets {
        target.command.isEnabled = type == "togglePlayPause"
          ? actions.contains("play") || actions.contains("pause")
          : actions.contains(type)
      }
      result(nil)
    case "session.requestNotificationPermission":
      result(nil)
    #if DEBUG
    case "session.debugState":
      let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
      var state: [String: Any] = [
        "active": !targets.isEmpty,
        "playing": playing,
        "actions": targets.keys.filter { targets[$0]?.command.isEnabled == true }.sorted(),
      ]
      state["title"] = info?[MPMediaItemPropertyTitle]
      state["durationMs"] = (info?[MPMediaItemPropertyPlaybackDuration] as? Double).map {
        Int64(($0 * 1000).rounded())
      }
      state["rate"] = info?[MPNowPlayingInfoPropertyPlaybackRate]
      result(state)
    case "session.debugCommand":
      let type = args["type"] as? String ?? ""
      let positionMs = (args["positionMs"] as? NSNumber)?.int64Value
      result(dispatch(type, positionMs: positionMs) == .success)
    #endif
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func activate() {
    guard targets.isEmpty else { return }
    let center = MPRemoteCommandCenter.shared()
    center.skipForwardCommand.preferredIntervals = [10]
    center.skipBackwardCommand.preferredIntervals = [10]
    let commands: [(String, MPRemoteCommand)] = [
      ("play", center.playCommand),
      ("pause", center.pauseCommand),
      ("togglePlayPause", center.togglePlayPauseCommand),
      ("seekTo", center.changePlaybackPositionCommand),
      ("skipForward", center.skipForwardCommand),
      ("skipBackward", center.skipBackwardCommand),
      ("next", center.nextTrackCommand),
      ("previous", center.previousTrackCommand),
    ]
    for (type, command) in commands {
      command.isEnabled = false
      let token = command.addTarget { [weak self] event in
        let positionMs = (event as? MPChangePlaybackPositionCommandEvent).map {
          Int64(($0.positionTime * 1000).rounded())
        }
        if Thread.isMainThread {
          return self?.dispatch(type, positionMs: positionMs) ?? .commandFailed
        }
        DispatchQueue.main.async { [weak self] in
          _ = self?.dispatch(type, positionMs: positionMs)
        }
        return .success
      }
      targets[type] = (command, token)
    }
  }

  private func dispatch(_ type: String, positionMs: Int64?) -> MPRemoteCommandHandlerStatus {
    let action = type == "togglePlayPause" ? (playing ? "pause" : "play") : type
    guard targets[action]?.command.isEnabled == true else { return .commandFailed }
    var args: [String: Any] = ["type": action]
    if action == "seekTo" {
      guard let positionMs = positionMs else { return .commandFailed }
      args["positionMs"] = positionMs
    }
    channel.invokeMethod("session.command", arguments: args)
    return .success
  }

  private func updateMetadata(_ args: [String: Any]) {
    guard !targets.isEmpty else { return }
    metadata = [
      MPMediaItemPropertyTitle: args["title"] as? String ?? "",
      MPMediaItemPropertyArtist: args["subtitle"] as? String ?? "",
      MPMediaItemPropertyPlaybackDuration: ((args["durationMs"] as? NSNumber)?.doubleValue ?? 0) / 1000,
    ]
    if let bytes = args["artwork"] as? FlutterStandardTypedData,
      let image = UIImage(data: bytes.data)
    {
      metadata[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
    publish()
  }

  private func publish() {
    var info = metadata
    if let error = error, !error.isEmpty {
      info[MPMediaItemPropertyArtist] = error
    } else if loading {
      info[MPMediaItemPropertyArtist] = loadingText
    }
    let now = Date().timeIntervalSince1970 * 1000
    let elapsed = playing && updatedAt > 0 ? max(0, now - updatedAt) * rate : 0
    let seconds = (position + elapsed) / 1000
    let duration = metadata[MPMediaItemPropertyPlaybackDuration] as? Double ?? 0
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = duration > 0 ? min(seconds, duration) : seconds
    info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? rate : 0
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  func deactivate() {
    for target in targets.values {
      target.command.removeTarget(target.token)
      target.command.isEnabled = false
    }
    targets.removeAll()
    metadata.removeAll()
    position = 0
    updatedAt = 0
    rate = 0
    playing = false
    loading = true
    error = nil
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
  }
}
