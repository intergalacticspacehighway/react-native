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

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene else {
      return
    }
    let tEnter = benchMsSinceStart()
    BenchProbe.mark("rnSceneDelegateStart")

    let factory = Bench.makeFactory()
    window = UIWindow(windowScene: windowScene)

    if let rootView = Bench.earlyRootView {
      BenchProbe.mark("windowMade")
      let rootViewController = UIViewController()
      rootViewController.view = rootView
      window?.rootViewController = rootViewController
      BenchProbe.mark("rootVCSet")
      window?.makeKeyAndVisible()
      BenchProbe.mark("keyAndVisible")
    } else {
      factory.startReactNative(
        withModuleName: "HelloWorld",
        in: window,
        connectionOptions: connectionOptions
      )
    }
    let tStarted = benchMsSinceStart()
    BenchProbe.mark("rnStartReactNativeDone")

    // Launch benchmark: how the first frame is produced.
    //   async (default): React Native renders later on the JavaScript thread.
    //   wait: start the surface now and block until the JavaScript thread has committed.
    //   main: render and mount the first frame on this (main) thread.
    let mode = benchEnv["BENCH_RN_MODE"] ?? "async"
    // RCTFabricSurface is not visible from Swift, so call it through the Objective-C runtime.
    if let surface = (window?.rootViewController?.view as? RCTSurfaceHostingView)?.surface as? NSObject {
      switch mode {
      case "wait":
        surface.perform(NSSelectorFromString("start"))
        let selector = NSSelectorFromString("synchronouslyWaitFor:")
        typealias WaitFor = @convention(c) (AnyObject, Selector, Double) -> Bool
        let waitFor = unsafeBitCast(surface.method(for: selector), to: WaitFor.self)
        let ok = waitFor(surface, selector, Double(benchEnv["BENCH_WAIT_TIMEOUT"] ?? "5") ?? 5)
        NSLog("BENCH wait returned %d", ok ? 1 : 0)
      case "main", "earlymain":
        surface.perform(NSSelectorFromString("startSynchronously"))
      case "earlywait", "earliestwait":
        // Started in didFinishLaunching: wait for the JavaScript thread's first render and mount it now,
        // before UIKit's first commit (which runs right after the scene connects).
        surface.perform(NSSelectorFromString("mountFirstRenderSynchronously"))
        BenchProbe.mark("rnFirstMountDone")
      case "overlap", "early", "earliest":
        // The JavaScript thread renders while UIKit finishes connecting the scene.
        // Right before the first frame is committed, wait for that render and mount it.
        if mode == "overlap" { surface.perform(NSSelectorFromString("start")) }
        Bench.beforeNextCommit {
          surface.perform(NSSelectorFromString("mountFirstRenderSynchronously"))
          BenchProbe.mark("rnFirstMountDone")
        }
      default:
        break
      }
    }
    BenchProbe.mark("rnSceneDelegateEnd")
    NSLog(
      "BENCH mode=%@ willConnect=%.1f startReactNative=%.1f firstRenderDone=%.1f",
      mode, tEnter, tStarted, benchMsSinceStart())
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    RCTLinkingManager.scene(scene, openURLContexts: URLContexts)
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    RCTLinkingManager.scene(scene, continue: userActivity)
  }
}
