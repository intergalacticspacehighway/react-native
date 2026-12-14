import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
  override init() {
    BenchProbe.install()
    super.init()
  }

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    true
  }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    guard let windowScene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: windowScene)
    let controller = UIViewController()
    // BENCH_UIKIT_LAYOUT=frames: manual frames; otherwise UIStackView + Auto Layout.
    if ProcessInfo.processInfo.environment["BENCH_UIKIT_LAYOUT"] == "frames" {
      controller.view = ShopScreenFrames.make(bounds: windowScene.coordinateSpace.bounds)
    } else {
      controller.view = ShopScreen.make()
    }
    window.rootViewController = controller
    window.makeKeyAndVisible()
    self.window = window
  }
}
