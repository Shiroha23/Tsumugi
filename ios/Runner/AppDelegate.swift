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
  private var videoLevels: VideoLevels?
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
    registrar.register(
      SheetGlassFactory(messenger: registrar.messenger()),
      withId: SheetGlassFactory.viewType)
    configureMediaSession(messenger: registrar.messenger())
    configureDisplay(messenger: registrar.messenger())
    configurePosture(messenger: registrar.messenger())
    configureSymbols(messenger: registrar.messenger())
    configureVideoLevels(messenger: registrar.messenger())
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

  /// Flutter 绘制的界面用的 SF Symbols（docs/design/ios.md §1.5）：返回名称到 PNG 的表，
  /// 字号 36、3 倍；这个系统版本没有的符号不返回。
  private func configureSymbols(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.github.tsumugi/symbols", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "render", let args = call.arguments as? [String: Any],
        let names = args["names"] as? [String]
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      let weight: UIImage.SymbolWeight = args["bold"] as? Bool == true ? .bold : .medium
      DispatchQueue.global(qos: .userInitiated).async {
        let config = UIImage.SymbolConfiguration(pointSize: 36, weight: weight, scale: .medium)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        var images: [String: FlutterStandardTypedData] = [:]
        for name in names {
          guard
            let symbol = UIImage(systemName: name, withConfiguration: config)?
              .withTintColor(.black, renderingMode: .alwaysOriginal)
          else { continue }
          let data = UIGraphicsImageRenderer(size: symbol.size, format: format).pngData { _ in
            symbol.draw(at: .zero)
          }
          images[name] = FlutterStandardTypedData(bytes: data)
        }
        DispatchQueue.main.async { result(images) }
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

  /// 全屏播放时上下滑动调亮度与音量（architecture §5.2「控件」），数值都是 0–1。
  private func configureVideoLevels(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "io.github.tsumugi/video_levels", binaryMessenger: messenger)
    videoLevels?.resetBrightness()
    let levels = VideoLevels()
    videoLevels = levels
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        switch call.arguments as? String {
        case "brightness": result(levels.brightness)
        case "volume": result(levels.readVolume())
        default: result(nil)
        }
      case "write":
        if let args = call.arguments as? [String: Any],
          let value = (args["value"] as? NSNumber)?.doubleValue
        {
          let clamped = min(max(value, 0), 1)
          switch args["level"] as? String {
          case "brightness": levels.setBrightness(clamped)
          case "volume": levels.setVolume(clamped)
          default: break
          }
        }
        result(nil)
      case "reset":
        levels.resetBrightness()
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

/// iOS 的屏幕亮度是整个系统共用的，改过之后要还回去；期间用户或系统又改过时不覆盖。
struct BrightnessOverride {
  private var original: Double?
  private(set) var applied: Double?

  mutating func apply(_ value: Double, current: Double) {
    if original == nil || !isOurs(current) { original = current }
    applied = value
  }

  /// 应该恢复成的亮度；没有改过或已被别人改过时为 nil。
  func restoreValue(current: Double) -> Double? {
    isOurs(current) ? original : nil
  }

  private func isOurs(_ current: Double) -> Bool {
    guard let applied = applied else { return false }
    return abs(current - applied) < 0.01
  }
}

private final class VideoLevels {
  private var changed = BrightnessOverride()
  private var resumeValue: Double?
  private var observers: [NSObjectProtocol] = []
  private var volumeView: MPVolumeView?
  private var removal: DispatchWorkItem?

  init() {
    let center = NotificationCenter.default
    // 切到后台时还原，回来再用上次调的亮度。
    observers = [
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.suspend() },
      center.addObserver(
        forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.resume() },
    ]
  }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  private var window: UIWindow? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
  }

  private var screen: UIScreen { window?.windowScene?.screen ?? UIScreen.main }

  var brightness: Double { Double(screen.brightness) }

  func setBrightness(_ value: Double) {
    changed.apply(value, current: brightness)
    screen.brightness = CGFloat(value)
  }

  func resetBrightness() {
    restore()
    changed = BrightnessOverride()
    resumeValue = nil
  }

  private func restore() {
    if let value = changed.restoreValue(current: brightness) {
      screen.brightness = CGFloat(value)
    }
  }

  private func suspend() {
    // 已被用户或系统改过时，回来也不再改。
    resumeValue = changed.restoreValue(current: brightness) == nil ? nil : changed.applied
    restore()
    changed = BrightnessOverride()
  }

  private func resume() {
    guard let value = resumeValue else { return }
    resumeValue = nil
    setBrightness(value)
  }

  /// 系统没有直接设置音量的公开接口：用系统音量控件 MPVolumeView 里的滑块来调。
  /// 找不到滑块时（如模拟器、不能调音量的外接设备）返回 nil，手势不起作用。
  /// 控件在窗口里时系统不再弹出自己的音量提示，所以手势结束后要移走。
  func readVolume() -> Double? {
    attachVolumeView()
    guard slider != nil else { return nil }
    return Double(AVAudioSession.sharedInstance().outputVolume)
  }

  func setVolume(_ value: Double) {
    attachVolumeView()
    slider?.setValue(Float(value), animated: false)
    // 用代码改数值不会触发事件，补发一次，让控件把它应用到系统音量。
    slider?.sendActions(for: .valueChanged)
  }

  private func attachVolumeView() {
    if volumeView == nil, let window = window {
      let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 200, height: 40))
      view.isUserInteractionEnabled = false
      view.accessibilityElementsHidden = true
      window.addSubview(view)
      view.layoutIfNeeded()
      volumeView = view
    }
    scheduleRemoval()
  }

  private var slider: UISlider? {
    volumeView?.subviews.lazy.compactMap { $0 as? UISlider }.first
  }

  /// 最后一次调用 2 秒后移走；手指停久了再滑会重新放上。
  private func scheduleRemoval() {
    removal?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.volumeView?.removeFromSuperview()
      self?.volumeView = nil
    }
    removal = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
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

/// 底部表单的液态玻璃底板（docs/design/ios.md §4.7），上下两边的圆角可以不同。
final class SheetGlassFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "io.github.tsumugi/sheet_glass"

  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    SheetGlassView(
      frame: frame,
      channel: FlutterMethodChannel(
        name: "\(Self.viewType)/\(viewId)", binaryMessenger: messenger),
      arguments: args)
  }
}

final class SheetGlassView: NSObject, FlutterPlatformView {
  private let glass: UIVisualEffectView
  private let channel: FlutterMethodChannel

  init(frame: CGRect, channel: FlutterMethodChannel, arguments: Any?) {
    glass = UIVisualEffectView(frame: frame)
    self.channel = channel
    super.init()
    glass.isUserInteractionEnabled = false
    apply(arguments)
    if #available(iOS 26.0, *) {
      glass.effect = UIGlassEffect(style: .regular)
    }
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.apply(call.arguments)
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { glass }

  private func apply(_ arguments: Any?) {
    guard let config = arguments as? [String: Any] else { return }
    glass.overrideUserInterfaceStyle = config["dark"] as? Bool == true ? .dark : .light
    guard #available(iOS 26.0, *),
      let top = (config["top"] as? NSNumber)?.doubleValue,
      let bottom = (config["bottom"] as? NSNumber)?.doubleValue
    else { return }
    glass.cornerConfiguration = .corners(
      topLeftRadius: .fixed(top), topRightRadius: .fixed(top),
      bottomLeftRadius: .fixed(bottom), bottomRightRadius: .fixed(bottom))
  }
}

/// 滚动边缘效果（docs/design/ios.md §3.4）的视图比导航栏多伸出 48，自己不接触摸，
/// 但 Flutter 包在它外面的两层视图会接住，下面的系统控件（分段控件、开关）就点不到。
/// 这里把这两层也设为不接触摸。加入视图后系统会重新布局，早于下一次触摸。
@objc(MainViewController)
final class MainViewController: FlutterViewController {
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    for clip in view.subviews where Self.isClass(clip, "ChildClippingView") {
      for touch in clip.subviews
      where touch.subviews.contains(where: { Self.isClass($0, "CNScrollEdgeEffectHost") }) {
        touch.isUserInteractionEnabled = false
        clip.isUserInteractionEnabled = false
      }
    }
  }

  private static func isClass(_ view: UIView, _ name: String) -> Bool {
    NSStringFromClass(type(of: view)).hasSuffix(name)
  }
}
