// The benchmark screen in SwiftUI, with the SwiftUI app lifecycle (App + WindowGroup).
// Same layout, sizes, colors and data as the React Native, UIKit and NitroUI versions.
import SwiftUI

final class AppDelegate: NSObject, UIApplicationDelegate {
  override init() {
    BenchProbe.install()
    super.init()
  }
}

@main
struct SwiftUIBenchApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
  var body: some Scene {
    WindowGroup {
      ShopScreen()
    }
  }
}
