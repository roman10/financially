import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PhoneChannel") {
      PhoneChannel.listen(registrar.messenger())
    }
  }
}

/// What `phone_device.dart` asks of the phone, and hears from it.
enum PhoneChannel {
  static func listen(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "pursefolk/phone", binaryMessenger: messenger)
    SharedFiles.onAdded = { channel.invokeMethod("shared", arguments: nil) }
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "folders":
        do {
          result(try folders())
        } catch {
          result(
            FlutterError(code: "folders", message: error.localizedDescription, details: nil))
        }
      case "deviceName":
        result(UIDevice.current.name)
      case "openSettings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        result(nil)
      case "takeShared":
        result(["paths": SharedFiles.take(), "failed": 0])
      case "saveFile":
        FileSaving.begin(call.arguments as? String, result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func folders() throws -> [String: String] {
    let files = FileManager.default
    let support = try files.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var unsaved = support.appendingPathComponent("this-device", isDirectory: true)
    try files.createDirectory(at: unsaved, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try unsaved.setResourceValues(values)
    return ["support": support.path, "unsaved": unsaved.path]
  }
}

/// Lets the person choose where a copy of a file goes, and says whether it is there.
final class FileSaving: NSObject, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  /// The page for choosing doesn't keep who waits for it.
  private static var current: FileSaving?

  private let result: FlutterResult
  private init(_ result: @escaping FlutterResult) { self.result = result }

  static func begin(_ path: String?, _ result: @escaping FlutterResult) {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard let path, current == nil,
      var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
    else {
      return result(FlutterError(code: "saveFile", message: "Nothing to show it over", details: nil))
    }
    while let above = top.presentedViewController { top = above }
    let picker = UIDocumentPickerViewController(
      forExporting: [URL(fileURLWithPath: path)], asCopy: true)
    let saving = FileSaving(result)
    current = saving
    picker.delegate = saving
    picker.presentationController?.delegate = saving
    top.present(picker, animated: true)
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    end(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    end(false)
  }

  /// It was swiped away.
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    end(false)
  }

  private func end(_ isSaved: Bool) {
    guard FileSaving.current === self else { return }
    FileSaving.current = nil
    result(isSaved)
  }
}
