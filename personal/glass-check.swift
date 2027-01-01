// A bare iPhone app showing the glass controls, for a picture of them.
import UIKit

final class Page: UIViewController {
  let bar = OgaBar()
  let menu = OgaMenu()
  let key = UIVisualEffectView()
  let round = UIVisualEffectView()
  let clubs = UIVisualEffectView()
  let index = UIVisualEffectView()
  let clubWheel = OgaWheel()
  let indexWheel = OgaWheel()
  let lies = OgaSegments()
  let bands = OgaSegments()
  let more = OgaMenu()
  let row = OgaMenu()
  let toggle = UISwitch()
  var said: [String] = []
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
    clubWheel.columns = [["Dr", "3w", "4i", "5i", "6i", "7i", "8i", "9i", "PW", "50\u{00B0}", "54\u{00B0}", "58\u{00B0}"]]
    clubWheel.notes = [255, 232, 205, 190, 178, 165, 152, 140, 128, 112, 98, 82].map { "\($0) yd" }
    clubWheel.selected = [5]; clubWheel.size = 25; clubWheel.job = "1:0"
    clubWheel.onPick = { self.said.append("club \($0) for \($1)") }
    clubWheel.refresh()
    indexWheel.columns = [(1...10).reversed().map { "+\($0)" } + ["+0"] + (0...54).map(String.init), (0...9).map { ".\($0)" }]
    indexWheel.selected = [15, 6]; indexWheel.size = 26; indexWheel.refresh()
    lies.options = ["Fairway", "Rough", "Sand", "Trees", "Green"]; lies.selected = 1; lies.refresh()
    bands.options = ["All", "<50", "50\u{2013}100", "100\u{2013}150", "150\u{2013}200", "200+"]; bands.selected = 0; bands.size = 12; bands.refresh()
    more.symbol = "ellipsis"; more.options = ["Weather", "End round early", "Delete round"]; more.marked = [0]; more.red = [2]; more.size = 17; more.refresh()
    row.plain = true; row.options = ["Yards", "Metres"]; row.refresh()
    row.backgroundColor = .white
    toggle.isOn = true
    clubs.contentView.addSubview(clubWheel)
    index.contentView.addSubview(indexWheel)
    for v in [bar, menu, key, round, clubs, index, lies, bands, more, row, toggle] { view.addSubview(v) }
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let b = view.bounds
    let h = 49 + view.safeAreaInsets.bottom
    bar.frame = CGRect(x: 0, y: b.height - h, width: b.width, height: h)
    menu.frame = CGRect(x: 20, y: 130, width: 140, height: 44)
    key.frame = CGRect(x: 20, y: 300, width: 124, height: 100)
    round.frame = CGRect(x: 300, y: 130, width: 44, height: 44)
    more.frame = CGRect(x: 348, y: 130, width: 44, height: 44)
    clubs.frame = CGRect(x: 20, y: 440, width: 152, height: 136)
    clubWheel.frame = CGRect(x: 0, y: 0, width: 152, height: 136)
    index.frame = CGRect(x: 205, y: 420, width: 180, height: 176)
    indexWheel.frame = CGRect(x: 0, y: 0, width: 180, height: 176)
    lies.frame = CGRect(x: 16, y: 620, width: b.width - 32, height: 44)
    bands.frame = CGRect(x: 16, y: 676, width: b.width - 32, height: 44)
    row.frame = CGRect(x: 240, y: 240, width: 140, height: 44)
    toggle.frame.origin = CGPoint(x: 160, y: 320)
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    setGlass(key, radius: 14, press: true, tint: nil)
    setGlass(round, radius: 22, press: true, tint: UIColor(red: 0.12, green: 0.48, blue: 0.24, alpha: 1))
    setGlass(clubs, radius: 22, press: false, tint: nil)
    setGlass(index, radius: 22, press: false, tint: nil)
    // What a settled spin does, then the app saying the same row back.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      self.clubWheel.picker.selectRow(8, inComponent: 0, animated: true)
      self.clubWheel.pickerView(self.clubWheel.picker, didSelectRow: 8, inComponent: 0)
      self.clubWheel.selected = [8]; self.clubWheel.refresh()
      // Spun for shot 1:1 as the map is tapped: its pick is 1:1's, and the wheel goes on to 1:2's club.
      self.clubWheel.job = "1:1"
      _ = self.clubWheel.hitTest(CGPoint(x: 60, y: 60), with: nil)
      self.clubWheel.job = "1:2"; self.clubWheel.selected = [4]; self.clubWheel.refresh()
      self.clubWheel.picker.selectRow(9, inComponent: 0, animated: false)
      self.clubWheel.pickerView(self.clubWheel.picker, didSelectRow: 9, inComponent: 0)
    }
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
    out += "wheel row \(clubWheel.picker.selectedRow(inComponent: 0)) said \(said)\nswitch \(toggle.frame.size) segments \(lies.control.frame) \(bands.control.frame)\n" + tree(clubWheel, 0)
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
