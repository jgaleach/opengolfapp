// A bare iPhone app showing the glass controls, for a picture of them.
import UIKit

final class Page: UIViewController {
  let bar = OgaBar()
  let menu = OgaMenu()
  let key = UIVisualEffectView()
  let round = UIVisualEffectView()
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .white
    for i in 0..<30 {
      let l = UILabel(frame: CGRect(x: 20, y: 60 + i * 30, width: 360, height: 24))
      l.text = "Baberton Golf Club, 7\(i % 10)   +\(i % 4).\(i)"
      l.font = .systemFont(ofSize: 20, weight: .semibold)
      if i % 3 == 1 { l.backgroundColor = [.systemGreen, .systemOrange, .systemTeal][i / 3 % 3] }
      view.addSubview(l)
    }
    bar.overrideUserInterfaceStyle = .light
    bar.bar.tintColor = UIColor(red: 0.12, green: 0.48, blue: 0.24, alpha: 1)
    bar.set(labels: ["Home", "Rounds", "Insights", "Profile"], symbols: ["house.fill", "list.bullet", "chart.bar.fill", "person.fill"])
    bar.onPick = { print("PICKED \($0)") }
    menu.options = ["vs 5 handicap", "vs Scratch", "vs PGA Tour"]; menu.selected = 1; menu.refresh()
    for v in [bar, menu, key, round] { view.addSubview(v) }
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let b = view.bounds
    let h = 49 + view.safeAreaInsets.bottom
    bar.frame = CGRect(x: 0, y: b.height - h, width: b.width, height: h)
    menu.frame = CGRect(x: 20, y: 130, width: 140, height: 44)
    key.frame = CGRect(x: 20, y: 300, width: 124, height: 100)
    round.frame = CGRect(x: 300, y: 130, width: 44, height: 44)
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    setGlass(key, radius: 14, press: true, tint: nil)
    setGlass(round, radius: 22, press: true, tint: UIColor(red: 0.12, green: 0.48, blue: 0.24, alpha: 1))
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.report() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 9) { self.bar.selected = 2 }
  }
  func tree(_ v: UIView, _ d: Int) -> String {
    d > 5 ? "" : String(repeating: "  ", count: d) + "\(type(of: v)) \(v.frame.integral)\n" + v.subviews.map { tree($0, d + 1) }.joined()
  }
  func report() {
    let b = view.bounds
    var out = "screen \(b.size) safe \(view.safeAreaInsets)\nfits \(bar.bar.sizeThatFits(b.size)) insets \(bar.bar.safeAreaInsets)\n" + tree(bar, 0)
    for (n, x, y) in [("tab 1", 80.0, 60.0), ("tab 4", Double(b.width) - 60, 60.0), ("left edge", 4, 60), ("top edge", Double(b.width) / 2, 2)] {
      let p = CGPoint(x: x, y: Double(b.height) - y)
      let hit = view.hitTest(n == "top edge" ? CGPoint(x: x, y: Double(bar.frame.minY) + 2) : p, with: nil)
      out += "\(n): \(hit.map { String(describing: type(of: $0)) } ?? "nothing")\n"
    }
    try? out.write(toFile: NSHomeDirectory() + "/Documents/report.txt", atomically: true, encoding: .utf8)
  }
}

final class App: UIResponder, UIApplicationDelegate {
  var window: UIWindow?
  func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    window = UIWindow(frame: UIScreen.main.bounds)
    window?.rootViewController = Page()
    window?.makeKeyAndVisible()
    return true
  }
}
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(App.self))
