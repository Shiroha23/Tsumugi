// CI：读出 UIKit 系统动画的参数与每帧位置，作为 docs/design/ios.md §7 的数值来源。
// 只在模拟器上运行，不随应用分发。结果写到 Documents/<场景>.json。
import UIKit

final class Row: UITableViewController {
  var rows = Array(0..<30)
  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
  }
  override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { rows.count }
  override func tableView(_ t: UITableView, cellForRowAt i: IndexPath) -> UITableViewCell {
    let cell = t.dequeueReusableCell(withIdentifier: "c", for: i)
    cell.textLabel?.text = "Row \(rows[i.row])"
    return cell
  }
  override func tableView(_: UITableView, trailingSwipeActionsConfigurationForRowAt i: IndexPath)
    -> UISwipeActionsConfiguration? {
    UISwipeActionsConfiguration(actions: [
      UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
        self?.rows.remove(at: i.row)
        self?.tableView.deleteRows(at: [i], with: .automatic)
        done(true)
      }
    ])
  }
}

/// JSON 不能写无穷大与 NaN。
func finite(_ v: Double) -> Double { v.isFinite ? (v * 1000).rounded() / 1000 : -1 }

@MainActor
final class Sampler: NSObject {
  let window: UIWindow
  var link: CADisplayLink?
  var start = 0.0
  var frames: [[String: Any]] = []
  var animations: [String: [String: Any]] = [:]
  init(_ window: UIWindow) { self.window = window }

  func begin() {
    frames = []; animations = [:]; start = CACurrentMediaTime()
    link = CADisplayLink(target: self, selector: #selector(tick))
    link?.add(to: .main, forMode: .common)
  }

  @objc func tick(_ link: CADisplayLink) {
    var views: [String: [Double]] = [:]
    walk(window, path: "", depth: 0, into: &views)
    frames.append(["t": CACurrentMediaTime() - start, "views": views])
  }

  private func walk(_ view: UIView, path: String, depth: Int, into out: inout [String: [Double]]) {
    guard depth < 13, out.count < 260 else { return }
    let layer = view.layer
    let shown = layer.presentation() ?? layer
    // 逐层累加 presentation 的位置，得到画面上的真实坐标。
    let r = shown.convert(shown.bounds, to: window.layer.presentation() ?? window.layer)
    let color = shown.backgroundColor.map { Double($0.alpha) } ?? 0
    out[path] = [r.minX, r.minY, r.width, r.height, Double(shown.opacity), color,
                 Double(shown.cornerRadius), Double(shown.shadowOpacity)]
      .map(finite)
    for key in layer.animationKeys() ?? [] {
      guard let a = layer.animation(forKey: key), animations["\(path)#\(key)"] == nil else { continue }
      var d: [String: Any] = [
        "at": CACurrentMediaTime() - start, "type": String(describing: type(of: a)),
        "duration": finite(a.duration), "speed": finite(Double(a.speed)), "beginTime": finite(a.beginTime)]
      if let p = a as? CAPropertyAnimation { d["keyPath"] = p.keyPath ?? "" ; d["additive"] = p.isAdditive }
      if let b = a as? CABasicAnimation {
        d["from"] = String(describing: b.fromValue ?? "nil"); d["to"] = String(describing: b.toValue ?? "nil")
      }
      if let s = a as? CASpringAnimation {
        d["mass"] = Double(s.mass); d["stiffness"] = Double(s.stiffness)
        d["damping"] = Double(s.damping); d["velocity"] = Double(s.initialVelocity)
        d["settling"] = finite(s.settlingDuration)
      }
      if let f = a.timingFunction {
        var points: [Double] = []
        for i in 1...2 {
          var c: [Float] = [0, 0]
          f.getControlPoint(at: i, values: &c)
          points += c.map(Double.init)
        }
        d["curve"] = points
      }
      animations["\(path)#\(key)"] = d
    }
    for (i, child) in view.subviews.enumerated() {
      walk(child, path: "\(path)/\(i)\(String(describing: type(of: child)))", depth: depth + 1, into: &out)
    }
  }

  func end(_ name: String) {
    link?.invalidate(); link = nil
    let data: [String: Any] = [
      "name": name, "system": UIDevice.current.systemVersion,
      "reduceMotion": UIAccessibility.isReduceMotionEnabled,
      "window": [Double(window.bounds.width), Double(window.bounds.height)],
      "frames": frames, "animations": animations]
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let json = try! JSONSerialization.data(withJSONObject: data)
    try! json.write(to: dir.appendingPathComponent("\(name).json"))
  }
}

@main
final class App: UIResponder, UIApplicationDelegate {
  var window: UIWindow?
  var sampler: Sampler!
  let list = Row()
  var nav: UINavigationController!

  func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    let window = UIWindow(frame: UIScreen.main.bounds)
    list.title = "List"
    list.navigationItem.largeTitleDisplayMode = .always
    nav = UINavigationController(rootViewController: list)
    nav.navigationBar.prefersLargeTitles = true
    nav.tabBarItem = UITabBarItem(title: "A", image: UIImage(systemName: "bookmark"), tag: 0)
    let other = UIViewController()
    other.view.backgroundColor = .systemBackground
    other.tabBarItem = UITabBarItem(title: "B", image: UIImage(systemName: "person"), tag: 1)
    let tabs = UITabBarController()
    tabs.viewControllers = [nav, other]
    window.rootViewController = tabs
    window.makeKeyAndVisible()
    self.window = window
    sampler = Sampler(window)
    let mode = ProcessInfo.processInfo.environment["MODE"] ?? "auto"
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
      Task { @MainActor in
        if mode == "auto" { await self.auto() } else { await self.wait(mode) }
        print("MOTION-DONE"); fflush(stdout)
        exit(0)
      }
    }
    return true
  }

  func detail(hidesBar: Bool) -> UIViewController {
    let vc = UIViewController()
    vc.title = "Detail"
    vc.view.backgroundColor = .systemGroupedBackground
    vc.navigationItem.largeTitleDisplayMode = .never
    vc.hidesBottomBarWhenPushed = hidesBar
    return vc
  }

  @MainActor func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

  @MainActor func record(_ name: String, _ seconds: Double = 1.6, _ action: () -> Void) async {
    sampler.begin()
    await pause(0.1)
    action()
    await pause(seconds)
    sampler.end(name)
    await pause(0.4)
  }

  @MainActor func auto() async {
    let suffix = UIAccessibility.isReduceMotionEnabled ? "-reduced" : ""
    for hides in [false, true] {
      let tag = (hides ? "-hides-bar" : "") + suffix
      await record("push" + tag) { nav.pushViewController(detail(hidesBar: hides), animated: true) }
      await record("pop" + tag) { nav.popViewController(animated: true) }
    }
    for (label, style) in [("full", UIModalPresentationStyle.fullScreen), ("sheet", .pageSheet)] {
      let vc = detail(hidesBar: false)
      vc.modalPresentationStyle = style
      await record("present-\(label)" + suffix) { nav.present(vc, animated: true) }
      await record("dismiss-\(label)" + suffix) { nav.dismiss(animated: true) }
    }
    await record("scroll" + suffix) {
      list.tableView.setContentOffset(CGPoint(x: 0, y: list.tableView.contentOffset.y + 400), animated: true)
    }
    list.tableView.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: false)
    await pause(0.5)
    let row = IndexPath(row: 2, section: 0)
    list.tableView.selectRow(at: row, animated: false, scrollPosition: .none)
    await pause(0.3)
    await record("deselect" + suffix) { list.tableView.deselectRow(at: row, animated: true) }
    for (label, animation) in [("left", UITableView.RowAnimation.left), ("automatic", .automatic)] {
      await record("delete-\(label)" + suffix) {
        list.rows.remove(at: 2)
        list.tableView.deleteRows(at: [row], with: animation)
      }
    }
    let paging = UIScrollView(frame: window!.bounds)
    paging.isPagingEnabled = true
    paging.contentSize = CGSize(width: window!.bounds.width * 3, height: 10)
    nav.view.addSubview(paging)
    await pause(0.3)
    await record("page" + suffix) {
      paging.setContentOffset(CGPoint(x: window!.bounds.width, y: 0), animated: true)
    }
  }

  /// 等外部手势：back 已推入一页，delete 停在列表。
  @MainActor func wait(_ mode: String) async {
    if mode.hasPrefix("back") { nav.pushViewController(detail(hidesBar: false), animated: false) }
    await pause(1.5)
    print("MOTION-READY"); fflush(stdout)
    sampler.begin()
    await pause(14)
    sampler.end(mode)
  }
}
