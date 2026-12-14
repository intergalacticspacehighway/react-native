/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

import React
import ReactAppDependencyProvider
import React_RCTAppDelegate
import UIKit

/// Launch benchmark: milliseconds since the process started.
func benchMsSinceStart() -> Double {
  var info = kinfo_proc()
  var size = MemoryLayout<kinfo_proc>.stride
  var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
  sysctl(&mib, 4, &info, &size, nil, 0)
  let start = Double(info.kp_proc.p_starttime.tv_sec) * 1000 + Double(info.kp_proc.p_starttime.tv_usec) / 1000
  var now = timeval()
  gettimeofday(&now, nil)
  return Double(now.tv_sec) * 1000 + Double(now.tv_usec) / 1000 - start
}

let benchEnv = ProcessInfo.processInfo.environment

/// Startup marks from inside React Native (RN_STARTUP_MARK). Thread-safe.
@_cdecl("RNStartupValue")
public func RNStartupValue(_ name: UnsafePointer<CChar>, _ value: Double) {
  BenchProbe.value(String(cString: name), value)
}

@_cdecl("RNStartupAdd")
public func RNStartupAdd(_ name: UnsafePointer<CChar>, _ value: Double) {
  BenchProbe.add(String(cString: name), value)
}

@_cdecl("RNStartupMark")
public func RNStartupMark(_ name: UnsafePointer<CChar>) {
  BenchProbe.mark(String(cString: name))
}

/// The factory delegate, shared so that the app delegate can start React Native before the scene connects.
class BenchFactoryDelegate: RCTDefaultReactNativeFactoryDelegate {
  override func bundleURL() -> URL? {
    #if DEBUG
    RCTBundleURLProvider.sharedSettings().jsBundleURL(forBundleRoot: "index")
    #else
    Bundle.main.url(forResource: "main", withExtension: "jsbundle")
    #endif
  }
}

enum Bench {
  static var factoryDelegate: BenchFactoryDelegate?
  static var factory: RCTReactNativeFactory?
  /// "early" mode: the root view, created and started in didFinishLaunching.
  static var earlyRootView: UIView?

  /// Creates the root view (and the React Native host), and optionally starts the surface:
  /// the JavaScript thread then loads the bundle and renders while UIKit connects the scene.
  static func startEarly(startSurface: Bool) {
    let factory = makeFactory()
    BenchProbe.mark("factoryMade")
    let rootView = factory.rootViewFactory.view(withModuleName: "HelloWorld", initialProperties: nil)
    BenchProbe.mark("rootViewMade")
    earlyRootView = rootView
    if startSurface {
      surface(of: rootView)?.perform(NSSelectorFromString("start"))
    }
    BenchProbe.mark("rnEarlyStarted")
  }

  static func surface(of rootView: UIView?) -> NSObject? {
    (rootView as? RCTSurfaceHostingView)?.surface as? NSObject
  }

  /// Runs `block` once, on the main run loop, right before Core Animation commits the next frame.
  static func beforeNextCommit(_ block: @escaping () -> Void) {
    var observer: CFRunLoopObserver?
    // Order 1_999_000: before Core Animation's commit observer (2_000_000).
    observer = CFRunLoopObserverCreateWithHandler(
      kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, false, 1_999_000
    ) { _, _ in
      block()
      if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
  }

  static func makeFactory() -> RCTReactNativeFactory {
    if let factory { return factory }
    let delegate = BenchFactoryDelegate()
    delegate.dependencyProvider = RCTAppDependencyProvider()
    let factory = RCTReactNativeFactory(delegate: delegate)
    factoryDelegate = delegate
    Bench.factory = factory
    return factory
  }
}

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
  override init() {
    BenchProbe.install()
    if benchEnv["BENCH_TEXT_WARM"] == "1" {
      // Load the fonts and TextKit on another core while UIKit and React Native start.
      DispatchQueue.global(qos: .userInteractive).async {
        BenchProbe.mark("textWarmStart")
        for weight in [UIFont.Weight.regular, .semibold, .bold] {
          let storage = NSTextStorage(
            string: "Warm 🍔🍕 ★ ·", attributes: [.font: UIFont.systemFont(ofSize: 15, weight: weight)])
          let manager = NSLayoutManager()
          let container = NSTextContainer(size: CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
          container.lineFragmentPadding = 0
          manager.addTextContainer(container)
          storage.addLayoutManager(manager)
          manager.ensureLayout(for: container)
          _ = manager.usedRect(for: container)
        }
        BenchProbe.mark("textWarmEnd")
      }
    }
    super.init()
    if benchEnv["BENCH_RN_MODE"] == "earliest" || benchEnv["BENCH_RN_MODE"] == "earliestwait" {
      // Before UIKit's launch work: the JavaScript thread starts as soon as possible.
      Bench.startEarly(startSurface: true)
    }
  }

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    BenchProbe.mark("didFinishLaunching")
    let mode = benchEnv["BENCH_RN_MODE"] ?? ""
    if mode == "early" || mode == "earlymain" || mode == "earlywait" {
      // "earlymain" renders on the main thread later (startSynchronously); the others start now.
      Bench.startEarly(startSurface: mode != "earlymain")
    }
    if benchEnv["BENCH_PREWARM"] == "1" {
      // Start the React Native host now: the JavaScript thread loads the bundle
      // while UIKit connects the scene.
      let factory = Bench.makeFactory()
      // devMenuConfiguration is nil in Release, which the Swift signature does not allow,
      // so call the method like startReactNative does, through the Objective-C runtime.
      let selector = NSSelectorFromString("initializeReactHostWithLaunchOptions:bundleConfiguration:devMenuConfiguration:")
      typealias Initialize = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, AnyObject?) -> Void
      let initialize = unsafeBitCast(factory.rootViewFactory.method(for: selector), to: Initialize.self)
      initialize(factory.rootViewFactory, selector, nil, factory.bundleConfiguration, factory.devMenuConfiguration)
      NSLog("BENCH prewarm done at %.1f ms", benchMsSinceStart())
    }
    return true
  }
}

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

  private static func countAllWindows() -> Int {
    var n = 0
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows where !window.isHidden {
        n += countViews(window)
      }
    }
    return n
  }

  private static var values: [String: Double] = [:]
  /// Records a value (first one wins). Thread-safe.
  static func value(_ name: String, _ v: Double) {
    lock.lock()
    if values[name] == nil { values[name] = v }
    lock.unlock()
  }

  /// Adds to a value. Thread-safe.
  static func add(_ name: String, _ v: Double) {
    lock.lock()
    values[name, default: 0] += v
    lock.unlock()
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
      "values": { lock.lock(); defer { lock.unlock() }; return values }(),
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
