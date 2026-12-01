import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var pendingResult: FlutterResult?
  private var pendingPicker: UIDocumentPickerViewController?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "wordterm_gui/ios_documents",
      binaryMessenger: engineBridge.pluginRegistry.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickProjectFolder":
      pickProjectFolder(result)
    case "listFiles":
      result(listFiles(call))
    case "readFile":
      result(readFile(call))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func pickProjectFolder(_ result: @escaping FlutterResult) {
    guard pendingResult == nil else {
      result(FlutterError(code: "picker_busy", message: "A folder picker is already open.", details: nil))
      return
    }
    guard let window = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }).first(where: { $0.isKeyWindow })
    else {
      result(FlutterError(code: "no_window", message: "No window is available.", details: nil))
      return
    }
    pendingResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.allowsMultipleSelection = false
    picker.delegate = self
    pendingPicker = picker
    let nav = UINavigationController(rootViewController: picker)
    nav.modalPresentationStyle = .formSheet
    window.rootViewController?.present(nav, animated: true)
  }

  private func resolveURL(_ call: FlutterMethodCall, requireFile: Bool) throws -> URL {
    guard let args = call.arguments as? [String: Any],
          let text = args["bookmark"] as? String,
          let data = Data(base64Encoded: text),
          let segments = args["segments"] as? [String] else {
      throw DocumentError.invalid
    }
    var isStale = false
    let root = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
    guard root.startAccessingSecurityScopedResource() else {
      throw DocumentError.permission
    }
    var url = root
    for (index, segment) in segments.enumerated() {
      url = url.appendingPathComponent(segment, isDirectory: !requireFile || index < segments.count - 1)
    }
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw DocumentError.notFound(segments.last ?? url.lastPathComponent)
    }
    return url
  }

  private func listFiles(_ call: FlutterMethodCall) -> Any {
    do {
      let url = try resolveURL(call, requireFile: false)
      return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
        .filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile ?? false }
        .map { $0.lastPathComponent }
    } catch let error as DocumentError {
      return error.flutterError
    } catch {
      return FlutterError(code: "list_error", message: error.localizedDescription, details: nil)
    }
  }

  private func readFile(_ call: FlutterMethodCall) -> Any {
    do {
      let url = try resolveURL(call, requireFile: true)
      return try Data(contentsOf: url)
    } catch let error as DocumentError {
      return error.flutterError
    } catch {
      return FlutterError(code: "read_error", message: error.localizedDescription, details: nil)
    }
  }
}

extension AppDelegate: UIDocumentPickerDelegate {
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else {
      pendingResult?(nil)
      pendingResult = nil
      pendingPicker = nil
      return
    }
    let result = pendingResult
    pendingResult = nil
    pendingPicker = nil
    do {
      let bookmark = try url.bookmarkData(
        options: [.withSecurityScope, .secureUID],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      result?("bookmark:\(Data(bookmark).base64EncodedString())")
    } catch {
      result?(FlutterError(code: "bookmark_error", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingResult?(nil)
    pendingResult = nil
    pendingPicker = nil
  }
}

private enum DocumentError: Error {
  case invalid
  case permission
  case notFound(String)

  var flutterError: FlutterError {
    switch self {
    case .invalid:
      return FlutterError(code: "invalid_args", message: "Invalid document location.", details: nil)
    case .permission:
      return FlutterError(code: "permission_denied", message: "Could not access security-scoped resource.", details: nil)
    case .notFound(let name):
      return FlutterError(code: "not_found", message: name, details: nil)
    }
  }
}