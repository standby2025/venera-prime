import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  var flutterResult: FlutterResult?
  var directoryPath: URL!
  private var localStorageAccess: [String: URL] = [:]
  private let localStorageBookmarksKey = "localStorageBookmarks"

  override func applicationDidFinishLaunching(_ notification: Notification) {
      let controller: FlutterViewController = mainFlutterWindow?.contentViewController as! FlutterViewController
      let methodChannel = FlutterMethodChannel(name: "venera/method_channel", binaryMessenger: controller.engine.binaryMessenger)

      methodChannel.setMethodCallHandler { (call, result) in
        switch call.method {
        case "getProxy":
            if let proxySettings = CFNetworkCopySystemProxySettings()?.takeUnretainedValue() as NSDictionary? {
                if let httpProxy = proxySettings[kCFNetworkProxiesHTTPProxy] as? String,
                   let httpPort = proxySettings[kCFNetworkProxiesHTTPPort] as? Int {
                    let proxyConfig = "\(httpProxy):\(httpPort)"
                    result(proxyConfig)
                } else if let socksProxy = proxySettings[kCFNetworkProxiesSOCKSProxy] as? String,
                          let socksPort = proxySettings[kCFNetworkProxiesSOCKSPort] as? Int {
                    let proxyConfig = "\(socksProxy):\(socksPort)"
                    result(proxyConfig)
                } else {
                    result("")
                }
            } else {
                result("")
            }
        case "getDirectoryPath":
          self.flutterResult = result
          self.getDirectoryPath()
        case "selectLocalStorageDirectory":
          self.selectLocalStorageDirectory(result)
        case "restoreLocalStorageDirectory":
          guard let path = call.arguments as? String else {
            result(FlutterError(code: "INVALID_ARGUMENTS", message: "Expected a directory path", details: nil))
            return
          }
          result(self.restoreLocalStorageDirectory(path))
        case "stopAccessingSecurityScopedResource":
          self.directoryPath?.stopAccessingSecurityScopedResource()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      let clipboardChannel = FlutterMethodChannel(name: "venera/clipboard", binaryMessenger: controller.engine.binaryMessenger)

      clipboardChannel.setMethodCallHandler { (call, result) in
        switch call.method {
        case "writeImageToClipboard":
          guard let arguments = call.arguments as? [String: Any],
            let data = arguments["data"] as? FlutterStandardTypedData else {
            result(FlutterError(code: "INVALID_ARGUMENTS", message: "Invalid arguments", details: nil))
            return
          }

          guard let image = NSImage(data: data.data) else {
            result(FlutterError(code: "INVALID_IMAGE", message: "Could not create image from data", details: nil))
            return
          }

          let pasteboard = NSPasteboard.general
          pasteboard.clearContents()
          pasteboard.writeObjects([image])
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

  func getDirectoryPath() {
      let openPanel = NSOpenPanel()
      openPanel.canChooseDirectories = true
      openPanel.canChooseFiles = false
      openPanel.allowsMultipleSelection = false

      openPanel.begin { (result) in
          if result == .OK {
              self.directoryPath = openPanel.urls.first
              if let directoryPath = self.directoryPath, !directoryPath.startAccessingSecurityScopedResource() {
                  self.flutterResult?(nil)
                  return
              }
              self.flutterResult?(self.directoryPath?.path)
          } else {
              self.flutterResult?(nil)
          }
      }
  }

  private func selectLocalStorageDirectory(_ reply: @escaping FlutterResult) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.begin { response in
      guard response == .OK, let url = panel.url else {
        reply(nil)
        return
      }
      do {
        let bookmark = try url.bookmarkData(options: .withSecurityScope)
        guard self.activateLocalStorageBookmark(bookmark, path: url.path) else {
          reply(FlutterError(code: "DIRECTORY_ACCESS", message: "Could not authorize the selected directory", details: nil))
          return
        }
        reply(url.path)
      } catch {
        reply(FlutterError(code: "DIRECTORY_ACCESS", message: error.localizedDescription, details: nil))
      }
    }
  }

  private func restoreLocalStorageDirectory(_ path: String) -> Bool {
    if localStorageAccess[path] != nil { return true }
    let bookmarks = UserDefaults.standard.dictionary(forKey: localStorageBookmarksKey)
    guard let bookmark = bookmarks?[path] as? Data else { return false }
    return activateLocalStorageBookmark(bookmark, path: path)
  }

  private func activateLocalStorageBookmark(_ bookmark: Data, path: String) -> Bool {
    if localStorageAccess[path] != nil { return true }
    var stale = false
    do {
      let url = try URL(resolvingBookmarkData: bookmark,
                        options: [.withSecurityScope, .withoutUI],
                        relativeTo: nil,
                        bookmarkDataIsStale: &stale)
      guard url.path == path, url.startAccessingSecurityScopedResource() else { return false }

      let currentBookmark = stale ? ((try? url.bookmarkData(options: .withSecurityScope)) ?? bookmark) : bookmark
      var bookmarks = UserDefaults.standard.dictionary(forKey: localStorageBookmarksKey) ?? [:]
      bookmarks[path] = currentBookmark
      UserDefaults.standard.set(bookmarks, forKey: localStorageBookmarksKey)
      localStorageAccess[path] = url
      return true
    } catch {
      return false
    }
  }

  override func applicationWillTerminate(_ notification: Notification) {
    for url in localStorageAccess.values {
      url.stopAccessingSecurityScopedResource()
    }
    super.applicationWillTerminate(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }
}
