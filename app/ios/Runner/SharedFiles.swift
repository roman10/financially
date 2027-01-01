import Foundation

/// The iPhone makes copies of files for the app, which nothing encrypts. The app deletes them as soon as
/// it has read them, but not if it was closed before that.
enum Copies {
  private static var isClean = false

  /// Once for each start of the app, because what is copied after that is still wanted.
  static func deleteOld(except wanted: [URL]) {
    if isClean { return }
    isClean = true
    let files = FileManager.default
    let kept = Set(wanted.map { $0.resolvingSymlinksInPath().path })
    for inbox in inboxes(files) {
      let copies = try? files.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)
      for copy in copies ?? [] where !kept.contains(copy.resolvingSymlinksInPath().path) {
        try? files.removeItem(at: copy)
      }
    }
  }

  /// Files that were chosen are in one, and files from other apps in any of them.
  private static func inboxes(_ files: FileManager) -> [URL] {
    let own = files.urls(for: .documentDirectory, in: .userDomainMask)
      .map { $0.appendingPathComponent("Inbox", isDirectory: true) }
    let temporary = try? files.contentsOfDirectory(
      at: files.temporaryDirectory, includingPropertiesForKeys: nil)
    return own + (temporary ?? []).filter { $0.lastPathComponent.hasSuffix("-Inbox") }
  }
}

/// What was shared and not yet taken by the app, which may still be starting. Only for the main thread.
enum SharedFiles {
  private static var waiting: [String] = []

  /// Called when there is something to take.
  static var onAdded: (() -> Void)?

  static func add(_ urls: [URL]) {
    let paths = urls.filter(\.isFileURL).map(\.path)
    if paths.isEmpty { return }
    waiting += paths
    onAdded?()
  }

  static func take() -> [String] {
    defer { waiting = [] }
    return waiting
  }
}
