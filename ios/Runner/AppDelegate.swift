import Flutter
import UIKit
import UniformTypeIdentifiers

/// Storage bridge for iOS/iPadOS. It offers the same few calls as the Android
/// bridge (pickProjectFolder, list, read, write, mkdir, delete, displayName)
/// on a folder the user picked in the Files app. The Dart side copies the
/// whole project into app storage and syncs it back on Save, so nothing more
/// is needed. The folder is remembered as a bookmark.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var pickResult: FlutterResult?

  // File Provider folders (iCloud, Nextcloud, ...) can be slow: never block the UI thread.
  private let queue = DispatchQueue(label: "wordterm.folder-store", qos: .userInitiated)
  private var roots: [String: URL] = [:] // only used on `queue`

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "WordtermFolderStore") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "wordterm_gui/folder_store",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  // MARK: - Channel

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "pickProjectFolder" {
      pickProjectFolder(result)
      return
    }
    queue.async { [weak self] in
      guard let self = self else { return }
      let outcome: Any?
      do {
        outcome = try self.perform(call)
      } catch let error as StoreError {
        DispatchQueue.main.async { result(error.flutterError) }
        return
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "saf_error", message: error.localizedDescription, details: nil))
        }
        return
      }
      DispatchQueue.main.async { result(outcome) }
    }
  }

  private func perform(_ call: FlutterMethodCall) throws -> Any? {
    guard let args = call.arguments as? [String: Any], let tree = args["treeUri"] as? String else {
      throw StoreError.invalid("Missing folder.")
    }
    let parts = try segments((args["path"] as? String) ?? "")
    let root = try rootURL(tree)
    switch call.method {
    case "list":
      return try list(root, parts)
    case "displayName":
      return parts.last ?? root.lastPathComponent
    case "read":
      return FlutterStandardTypedData(bytes: try read(root, parts))
    case "write":
      guard let data = (args["data"] as? FlutterStandardTypedData)?.data else {
        throw StoreError.invalid("Missing data.")
      }
      try write(root, parts, data)
      return true
    case "mkdir":
      try mkdir(root, parts)
      return true
    case "delete":
      try remove(root, parts)
      return true
    default:
      return FlutterMethodNotImplemented
    }
  }

  // MARK: - Folder picker

  private func pickProjectFolder(_ result: @escaping FlutterResult) {
    guard pickResult == nil else {
      result(FlutterError(code: "picker_busy", message: "A folder picker is already open.", details: nil))
      return
    }
    guard let window = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow }),
      let presenter = window.rootViewController
    else {
      result(FlutterError(code: "no_window", message: "No window is available.", details: nil))
      return
    }
    pickResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.allowsMultipleSelection = false
    picker.delegate = self
    var top = presenter
    while let next = top.presentedViewController { top = next }
    top.present(picker, animated: true)
  }

  // MARK: - Locations

  private func segments(_ path: String) throws -> [String] {
    let parts = path.split(separator: "/").map(String.init)
    if parts.contains("..") || parts.contains(".") {
      throw StoreError.invalid("Invalid path.")
    }
    return parts
  }

  private func rootURL(_ tree: String) throws -> URL {
    if let url = roots[tree] { return url }
    let encoded = tree.hasPrefix("bookmark:") ? String(tree.dropFirst("bookmark:".count)) : tree
    guard let data = Data(base64Encoded: encoded) else {
      throw StoreError.invalid("Invalid folder reference.")
    }
    var stale = false
    let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    _ = url.startAccessingSecurityScopedResource() // kept open while the app runs
    roots[tree] = url
    return url
  }

  private func location(_ root: URL, _ parts: [String]) -> URL {
    return parts.reduce(root) { $0.appendingPathComponent($1) }
  }

  // MARK: - Coordinated file operations (needed for iCloud / Nextcloud folders)

  private func coordinatedRead<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
    var coordinationError: NSError?
    var outcome: Result<T, Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { u in
      outcome = Result { try body(u) }
    }
    if let error = coordinationError { throw error }
    guard let done = outcome else { throw StoreError.failed("The file could not be accessed.") }
    return try done.get()
  }

  private func coordinatedWrite<T>(
    _ url: URL,
    _ options: NSFileCoordinator.WritingOptions,
    _ body: (URL) throws -> T
  ) throws -> T {
    var coordinationError: NSError?
    var outcome: Result<T, Error>?
    NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { u in
      outcome = Result { try body(u) }
    }
    if let error = coordinationError { throw error }
    guard let done = outcome else { throw StoreError.failed("The file could not be accessed.") }
    return try done.get()
  }

  // MARK: - Operations

  private func list(_ root: URL, _ parts: [String]) throws -> [[String: Any]] {
    let base = location(root, parts)
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: base.path, isDirectory: &isDir), isDir.boolValue else {
      throw StoreError.notFound(parts.last ?? base.lastPathComponent)
    }
    var out: [[String: Any]] = []
    func walk(_ dir: URL, _ prefix: String) throws {
      let items = try fm.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [])
      for item in items {
        let name = item.lastPathComponent
        let rel = prefix.isEmpty ? name : "\(prefix)/\(name)"
        let directory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        out.append(["path": rel, "isDir": directory])
        if directory { try walk(item, rel) }
      }
    }
    try coordinatedRead(base) { try walk($0, "") }
    return out
  }

  private func read(_ root: URL, _ parts: [String]) throws -> Data {
    guard !parts.isEmpty else { throw StoreError.invalid("A file name is required.") }
    let url = location(root, parts)
    return try coordinatedRead(url) { u in
      var isDir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir) else {
        throw StoreError.notFound(parts.joined(separator: "/"))
      }
      if isDir.boolValue { throw StoreError.notFound("\(parts.joined(separator: "/")) is a folder") }
      return try Data(contentsOf: u)
    }
  }

  /// Creates or replaces a file; the parent folder must exist.
  private func write(_ root: URL, _ parts: [String], _ data: Data) throws {
    guard !parts.isEmpty else { throw StoreError.invalid("A file name is required.") }
    let url = location(root, parts)
    try coordinatedWrite(url, .forReplacing) { u in
      try data.write(to: u, options: .atomic)
    }
  }

  private func mkdir(_ root: URL, _ parts: [String]) throws {
    let url = location(root, parts)
    try coordinatedWrite(url, []) { u in
      try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    }
  }

  /// Deletes a file or an empty folder.
  private func remove(_ root: URL, _ parts: [String]) throws {
    guard !parts.isEmpty else { throw StoreError.invalid("A name is required.") }
    let url = location(root, parts)
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
      throw StoreError.notFound(parts.joined(separator: "/"))
    }
    if isDir.boolValue, !((try? fm.contentsOfDirectory(atPath: url.path)) ?? []).isEmpty {
      throw StoreError.failed("\(parts.joined(separator: "/")) is not empty")
    }
    try coordinatedWrite(url, .forDeleting) { u in
      try FileManager.default.removeItem(at: u)
    }
  }
}

// MARK: - Picker delegate

extension AppDelegate: UIDocumentPickerDelegate {
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let result = pickResult
    pickResult = nil
    guard let url = urls.first else {
      result?(nil)
      return
    }
    let accessing = url.startAccessingSecurityScopedResource()
    defer {
      if accessing { url.stopAccessingSecurityScopedResource() }
    }
    do {
      let bookmark = try url.bookmarkData(
        options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
      result?("bookmark:\(bookmark.base64EncodedString())")
    } catch {
      result?(FlutterError(code: "bookmark_error", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pickResult?(nil)
    pickResult = nil
  }
}

private enum StoreError: Error {
  case invalid(String)
  case notFound(String)
  case failed(String)

  var flutterError: FlutterError {
    switch self {
    case .invalid(let message):
      return FlutterError(code: "saf_error", message: message, details: nil)
    case .notFound(let name):
      return FlutterError(code: "not_found", message: name, details: nil)
    case .failed(let message):
      return FlutterError(code: "saf_error", message: message, details: nil)
    }
  }
}
