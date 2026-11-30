import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var privacyOverlay: UIVisualEffectView?

  override func sceneWillResignActive(_ scene: UIScene) {
    if let window = self.window, privacyOverlay == nil {
      let blurEffect = UIBlurEffect(style: .systemMaterial)
      let blurView = UIVisualEffectView(effect: blurEffect)
      blurView.frame = window.bounds
      blurView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      window.addSubview(blurView)
      privacyOverlay = blurView
    }
    super.sceneWillResignActive(scene)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    privacyOverlay?.removeFromSuperview()
    privacyOverlay = nil
    super.sceneDidBecomeActive(scene)
  }
}
