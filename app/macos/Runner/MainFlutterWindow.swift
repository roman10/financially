import Cocoa
import FlutterMacOS

/// The window without a bar of its own: the app draws up to the top, and the three buttons are over
/// its sidebar.
class MainFlutterWindow: NSWindow {
  // `Sizes` in the app has these too.
  private static let firstSize = NSSize(width: 1336, height: 846)
  private static let leastSize = NSSize(width: 1000, height: 680)

  /// Where the first of the three buttons is, from the top left, and from one to the next.
  private static let buttons = (x: CGFloat(15), y: CGFloat(15), step: CGFloat(20))

  /// How the person arranged what is in the window. The Mac itself keeps where the window is.
  private static let layoutKey = "Layout"

  override func awakeFromNib() {
    removeCopies()
    let flutterViewController = FlutterViewController()
    contentViewController = flutterViewController
    RegisterGeneratedPlugins(registry: flutterViewController)

    title = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as! String
    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    contentMinSize = Self.leastSize
    setContentSize(Self.firstSize)
    center()
    // After this it opens where the person left it.
    setFrameAutosaveName("Main")
    // The Mac would keep a picture of the window on disk to show it again after a restart.
    isRestorable = false

    let channel = FlutterMethodChannel(
      name: "pursefolk/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    answer(channel)
    tellWhenLocked(channel)
    super.awakeFromNib()
  }

  /// Mail and browsers drop copies of files, which `desktop_drop` puts here. The app removes them
  /// after an import, but not if it was killed.
  private func removeCopies() {
    let copies = FileManager.default.temporaryDirectory.appendingPathComponent("Drops")
    try? FileManager.default.removeItem(at: copies)
  }

  /// What the app asks of the Mac that no plugin does.
  private func answer(_ channel: FlutterMethodChannel) {
    channel.setMethodCallHandler { [unowned self] call, result in
      switch call.method {
      case "drag":
        if let event = NSApp.currentEvent { performDrag(with: event) }
        result(nil)
      case "zoom":
        doubleClickedBar()
        result(nil)
      case "close":
        performClose(nil)
        result(nil)
      case "chooseFiles":
        chooseFiles { result($0.map(\.path)) }
      case "leaveOutOfBackups":
        result(Result { try Self.leaveOutOfBackups(call.arguments as! String) }.map { "" }.orFlutterError)
      case "stayResponsive":
        stayResponsive(call.arguments as! Bool)
        result(nil)
      case "computerName":
        result(Host.current().localizedName)
      case "supportFolder":
        result(Result { try Self.supportFolder() }.map(\.path).orFlutterError)
      case "layout":
        // Only numbers and switches, because the app could get nothing at all if there was a date.
        result(UserDefaults.standard.dictionary(forKey: Self.layoutKey)?.filter { $0.value is NSNumber })
      case "keepLayout":
        UserDefaults.standard.set(call.arguments as! [String: Any], forKey: Self.layoutKey)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Says when nobody can see the screen any more, so that the app can lock itself.
  private func tellWhenLocked(_ channel: FlutterMethodChannel) {
    toLock = channel
    let workspace = NSWorkspace.shared.notificationCenter, lock = #selector(screenLocked(_:))
    workspace.addObserver(
      self, selector: lock, name: NSWorkspace.screensDidSleepNotification, object: nil)
    workspace.addObserver(
      self, selector: lock, name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    // Apple doesn't document this one. Without it, the two above still come soon after.
    DistributedNotificationCenter.default().addObserver(
      self, selector: lock, name: Notification.Name("com.apple.screenIsLocked"), object: nil,
      suspensionBehavior: .deliverImmediately)
  }

  private var toLock: FlutterMethodChannel?

  @objc private func screenLocked(_ note: Notification) {
    toLock?.invokeMethod("screenLocked", arguments: nil)
  }

  private static func leaveOutOfBackups(_ path: String) throws {
    var folder = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
  }

  /// What keeps App Nap away while other devices can connect.
  private var hosting: NSObjectProtocol?

  private func stayResponsive(_ isOn: Bool) {
    if isOn, hosting == nil {
      hosting = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Syncing with paired devices")
    } else if !isOn, let hosting {
      ProcessInfo.processInfo.endActivity(hosting)
      self.hosting = nil
    }
  }

  /// Asks for files and folders to import. Without any if the person cancels.
  private func chooseFiles(then take: @escaping ([URL]) -> Void) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    panel.prompt = "Import"
    panel.message = "Choose files or whole folders"
    panel.beginSheetModal(for: self) { take($0 == .OK ? panel.urls : []) }
  }

  /// Does what the person set in System Settings for a double click on a window's title bar.
  private func doubleClickedBar() {
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "Minimize": performMiniaturize(nil)
    case "None": break
    default: performZoom(nil)
    }
  }

  /// The app's own folder, which it can always write to.
  private static func supportFolder() throws -> URL {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appendingPathComponent(Bundle.main.bundleIdentifier!)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  // The Mac puts the buttons back whenever it lays out the window.
  override func layoutIfNeeded() {
    super.layoutIfNeeded()
    placeButtons()
  }

  private func placeButtons() {
    if styleMask.contains(.fullScreen) { return }
    for (i, type) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
      guard let button = standardWindowButton(type), let bar = button.superview else { continue }
      let place = NSPoint(
        x: Self.buttons.x + CGFloat(i) * Self.buttons.step,
        y: bar.bounds.height - Self.buttons.y - button.frame.height)
      if button.frame.origin != place { button.setFrameOrigin(place) }
    }
  }
}

extension Result where Success == String {
  fileprivate var orFlutterError: Any {
    switch self {
    case .success(let value): return value
    case .failure(let error):
      return FlutterError(code: "failed", message: error.localizedDescription, details: nil)
    }
  }
}
