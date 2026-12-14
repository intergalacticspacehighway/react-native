import UIKit

// MARK: - Launch benchmark probe v3 (identical copy in every app)
// Records each Core Animation commit during launch, with its time (ms from process start) and the visible
// view count right after it:
// - the app's first commit: UIKit runs it inside the block from -[UIApplication _firstCommitBlock];
// - every later commit in UIKit's update sequence: a passive UIUpdateLink, .afterCATransactionCommit.
// No other work while the app launches. After 4 s it appends one JSON line to Documents/bench.jsonl.
// Check runs only (BENCH_SNAPSHOT=1, not timed): an image of the windows after each recorded commit.
enum BenchProbe {
  private static var startWallMs = 0.0
  private static var anchorWallMs = 0.0
  private static var anchorMonoMs = 0.0
  private static var marks: [String: Double] = [:]
  /// [ms from process start, visible views, source (0 = first commit, 1 = update link)]
  private static var commits: [[Double]] = []
  private static let lock = NSLock()
  private static var updateLink: AnyObject?
  private static let snapshots = ProcessInfo.processInfo.environment["BENCH_SNAPSHOT"] == "1"
  private static let label = ProcessInfo.processInfo.environment["BENCH_LABEL"] ?? "run"
  private static let window = 1000.0  // ms after the first commit to stop recording commits
  private static var firstCommitMs = Double.infinity

  private static func wallMs() -> Double {
    var now = timeval()
    gettimeofday(&now, nil)
    return Double(now.tv_sec) * 1000 + Double(now.tv_usec) / 1000
  }

  /// Monotonic time, as ms from process start.
  static func sinceStart() -> Double { CACurrentMediaTime() * 1000 - anchorMonoMs + (anchorWallMs - startWallMs) }

  private static func countViews(_ view: UIView) -> Int {
    var n = 1
    for sub in view.subviews where !sub.isHidden && sub.alpha > 0.01 {
      n += countViews(sub)
    }
    return n
  }

  private static func countLayers(_ layer: CALayer) -> Int {
    var n = 1
    for sub in layer.sublayers ?? [] where !sub.isHidden && sub.opacity > 0.01 {
      n += countLayers(sub)
    }
    return n
  }

  static var layerDump: [String] = []
  static func dumpLayers() {
    func walk(_ l: CALayer, _ d: Int) {
      layerDump.append("\(d) \(type(of: l)) \(l.bounds.size) contents=\(l.contents != nil) bg=\(l.backgroundColor != nil) delegate=\(l.delegate.map { String(describing: type(of: $0)) } ?? "-")")
      for s in l.sublayers ?? [] { walk(s, d + 1) }
    }
    for scene in UIApplication.shared.connectedScenes {
      guard let ws = scene as? UIWindowScene else { continue }
      for w in ws.windows { walk(w.layer, 0) }
    }
  }

  private static func countAllWindows() -> Int {
    var n = 0
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows where !window.isHidden {
        // SwiftUI draws most content into CALayers, not UIViews: count layers.
        n += countLayers(window.layer)
      }
    }
    return n
  }

  /// Records the first time `name` happens. Thread-safe.
  static func mark(_ name: String) {
    let t = sinceStart()
    lock.lock()
    if marks[name] == nil { marks[name] = t }
    lock.unlock()
  }

  private static func recordCommit(source: Double) {
    let t = sinceStart()
    let n = countAllWindows()
    commits.append([(t * 100).rounded() / 100, Double(n), source])
    if snapshots { snapshot("commit\(commits.count)") }
  }

  static func install() {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    sysctl(&mib, 4, &info, &size, nil, 0)
    startWallMs = Double(info.kp_proc.p_starttime.tv_sec) * 1000 + Double(info.kp_proc.p_starttime.tv_usec) / 1000
    // Anchor the monotonic clock to the wall clock once, bracketed.
    let mono1 = CACurrentMediaTime() * 1000
    anchorWallMs = wallMs()
    let mono2 = CACurrentMediaTime() * 1000
    anchorMonoMs = (mono1 + mono2) / 2
    mark("probeLoaded")
    hookFirstCommit()
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { flush() }
  }

  private static func startUpdateLink() {
    guard #available(iOS 18.0, *) else { return }
    guard updateLink == nil,
      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
    else { return }
    let link = UIUpdateLink(windowScene: scene)
    link.addAction(to: .afterCATransactionCommit) { link, _ in
      if sinceStart() > firstCommitMs + window {
        link.isEnabled = false
        return
      }
      recordCommit(source: 1)
    }
    link.isEnabled = true
    updateLink = link
  }

  /// Wraps the block from `-[UIApplication _firstCommitBlock]`: the app's first commit happens inside it.
  private static func hookFirstCommit() {
    let selector = NSSelectorFromString("_firstCommitBlock")
    guard let method = class_getInstanceMethod(UIApplication.self, selector) else {
      mark("noFirstCommitHook")
      return
    }
    typealias Getter = @convention(c) (AnyObject, Selector) -> AnyObject?
    typealias VoidBlock = @convention(block) () -> Void
    let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
    let replacement: @convention(block) (AnyObject) -> AnyObject? = { app in
      guard let block = original(app, selector) else { return nil }
      let firstCommit = unsafeBitCast(block, to: VoidBlock.self)
      let wrapped: VoidBlock = {
        startUpdateLink()
        firstCommit()
        firstCommitMs = sinceStart()
        recordCommit(source: 0)
        if ProcessInfo.processInfo.environment["BENCH_LAYER_DUMP"] == "1" { dumpLayers() }
      }
      return wrapped as AnyObject
    }
    method_setImplementation(method, imp_implementationWithBlock(replacement))
  }

  /// Check runs only: renders the app's windows, in window-level order, to Documents/<label>-<name>.png.
  private static func snapshot(_ name: String) {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .filter { !$0.isHidden }
      .sorted { $0.windowLevel < $1.windowLevel }
    let image = UIGraphicsImageRenderer(bounds: UIScreen.main.bounds).image { context in
      for window in windows {
        if ProcessInfo.processInfo.environment["BENCH_SNAP_HIER"] == "1" {
          // What the render server has from the last commit, not a fresh render of the model tree.
          window.drawHierarchy(in: window.frame, afterScreenUpdates: false)
          continue
        }
        context.cgContext.saveGState()
        context.cgContext.translateBy(x: window.frame.origin.x, y: window.frame.origin.y)
        window.layer.render(in: context.cgContext)
        context.cgContext.restoreGState()
      }
    }
    if let data = image.pngData(), let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
      try? data.write(to: dir.appendingPathComponent("\(label)-\(name).png"))
    }
  }

  private static func flush() {
    if snapshots { snapshot("final") }
    let line: [String: Any] = [
      "label": label,
      "pid": Int(getpid()),
      "final": countAllWindows(),
      "thermal": ProcessInfo.processInfo.thermalState.rawValue,
      "marks": { lock.lock(); defer { lock.unlock() }; return marks }(),
      "commits": commits,
      "layers": layerDump,
    ]
    guard let json = try? JSONSerialization.data(withJSONObject: line),
      let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    else { return }
    let url = dir.appendingPathComponent("bench.jsonl")
    if !FileManager.default.fileExists(atPath: url.path) {
      FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    if let handle = try? FileHandle(forWritingTo: url) {
      handle.seekToEndOfFile()
      handle.write(json)
      handle.write(Data("\n".utf8))
      try? handle.close()
    }
  }
}
