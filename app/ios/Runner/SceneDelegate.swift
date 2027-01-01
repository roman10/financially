import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var cover: AppCover?

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // The app can be opened with a file, whose copy is there already.
    let shared = connectionOptions.urlContexts.map(\.url)
    Copies.deleteOld(except: shared)
    SharedFiles.add(shared)
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    cover = AppCover(scene)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    SharedFiles.add(URLContexts.map(\.url))
  }
}

/// An empty page over the app while it isn't in front, because the iPhone shows a picture of it among the
/// open apps and keeps that on disk. Flutter draws nothing any more by then.
final class AppCover: UIView {
  init(_ scene: UIScene) {
    super.init(frame: .zero)
    backgroundColor = .systemBackground
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(show(_:)), name: UIScene.willDeactivateNotification, object: scene)
    center.addObserver(
      self, selector: #selector(hide(_:)), name: UIScene.didActivateNotification, object: scene)
  }

  required init?(coder: NSCoder) {
    fatalError("It is only made in code.")
  }

  @objc private func show(_ note: Notification) {
    guard let windows = (note.object as? UIWindowScene)?.windows,
      let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    else { return }
    frame = window.bounds
    window.addSubview(self)
  }

  @objc private func hide(_ note: Notification) {
    removeFromSuperview()
  }
}
