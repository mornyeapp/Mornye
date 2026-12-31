import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var audioOpenChannel: FlutterMethodChannel?
  private var pendingAudio: [[String]] = []
  private var audioOpenReady = false

  /// Ids of `AppAction` (lib/services/app_actions.dart), as the Dock menu
  /// lists them.
  private static let appActions = ["shuffle", "loved", "recognize", "search"]
  private var appActionChannel: FlutterMethodChannel?
  private var appActionTitles: [String: String] = [:]
  private var appActionsReady = false
  private var pendingAppAction: String?

  func installAppActionChannel(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.zarz.mornye/app_actions", binaryMessenger: messenger)
    appActionChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "ready":
        result(nil)
        self.appActionsReady = true
        if let action = self.pendingAppAction {
          self.pendingAppAction = nil
          self.runAppAction(action)
        }
      case "titles":
        self.appActionTitles = call.arguments as? [String: String] ?? [:]
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    mainWindow?.addDockPlayback(to: menu)
    let actions = Self.appActions.filter { appActionTitles[$0] != nil }
    if menu.numberOfItems > 0, !actions.isEmpty { menu.addItem(.separator()) }
    for action in actions {
      let item = NSMenuItem(
        title: appActionTitles[action] ?? "", action: #selector(chooseAppAction(_:)),
        keyEquivalent: "")
      item.target = self
      item.representedObject = action
      menu.addItem(item)
    }
    return menu
  }

  @objc private func chooseAppAction(_ item: NSMenuItem) {
    if let action = item.representedObject as? String { runAppAction(action) }
  }

  /// Search and Identify open a page, so they bring the window back. The
  /// others play behind it, unless there was nothing to play.
  private func runAppAction(_ action: String) {
    guard Self.appActions.contains(action) else { return }
    if action == "search" || action == "recognize" { mainWindow?.restoreFromMenuBar() }
    guard appActionsReady else {
      pendingAppAction = action
      return
    }
    appActionChannel?.invokeMethod("run", arguments: action) { [weak self] ran in
      if ran as? Bool == false { self?.mainWindow?.restoreFromMenuBar() }
    }
  }

  private var mainWindow: MainFlutterWindow? {
    NSApp.windows.lazy.compactMap { $0 as? MainFlutterWindow }.first
  }

  func installAudioOpenChannel(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.zarz.mornye/open_audio", binaryMessenger: messenger)
    audioOpenChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      guard call.method == "takePending" else { result(FlutterMethodNotImplemented); return }
      self.audioOpenReady = true
      result(self.pendingAudio)
      self.pendingAudio.removeAll()
    }
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    let files = urls.filter(\.isFileURL).map(\.path)
    if !files.isEmpty {
      if audioOpenReady {
        audioOpenChannel?.invokeMethod("open", arguments: files)
      } else {
        if pendingAudio.count >= 32 { pendingAudio.removeFirst() }
        pendingAudio.append(files)
      }
      if let window = hiddenMainWindow {
        window.restoreFromMenuBar()
      } else {
        application.activate(ignoringOtherApps: true)
        application.windows.first?.makeKeyAndOrderFront(nil)
      }
    }
    let links = urls.filter { !$0.isFileURL }
    if !links.isEmpty {
      if links.contains(where: { $0.scheme == "mornye" }) {
        hiddenMainWindow?.restoreFromMenuBar()
      }
      super.application(application, open: links)
    }
  }

  private var hiddenMainWindow: MainFlutterWindow? {
    NSApp.windows.compactMap { $0 as? MainFlutterWindow }.first { $0.hiddenInMenuBar }
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    if let window = hiddenMainWindow {
      window.restoreFromMenuBar()
      return false
    }
    return true
  }

  override func applicationWillFinishLaunching(_ notification: Notification) {
    // macOS only keeps one instance per app copy. With a second copy (an
    // old download next to /Applications, a mounted dmg, a debug build next
    // to a release one), a notification or URL can start it too, and both
    // would share one set of databases; hand over to the running instance
    // instead, as Windows and Linux do.
    if let bundleId = Bundle.main.bundleIdentifier,
      let running = NSRunningApplication.runningApplications(
        withBundleIdentifier: bundleId
      ).first(where: { $0 != NSRunningApplication.current })
    {
      FileHandle.standardError.write(
        Data(
          "Mornye is already running (pid \(running.processIdentifier)); quit it first.\n"
            .utf8))
      if #available(macOS 14.0, *) {
        running.activate()
      } else {
        running.activate(options: [.activateIgnoringOtherApps])
      }
      exit(0)
    }
    super.applicationWillFinishLaunching(notification)
    // Listen to menu and lifecycle events instead of didUpdateNotification,
    // which fires on every single AppKit event-loop pass.
    for name in [
      NSApplication.didFinishLaunchingNotification,
      NSApplication.didBecomeActiveNotification,
      NSMenu.didAddItemNotification,
    ] {
      NotificationCenter.default.addObserver(
        forName: name, object: nil, queue: nil
      ) { [weak self] _ in
        self?.adoptWindowsMenuSoon()
      }
    }
  }

  private var windowsMenuAdoptionPending = false

  /// Flutter fills a new menu before it makes it the main menu, so the
  /// adoption waits for the next turn of the main loop.
  private func adoptWindowsMenuSoon() {
    if windowsMenuAdoptionPending { return }
    windowsMenuAdoptionPending = true
    DispatchQueue.main.async { [weak self] in
      self?.windowsMenuAdoptionPending = false
      self?.adoptWindowsMenu()
    }
  }

  /// Flutter's menu bar replaces the main menu, and its Window menu is not
  /// the app's windows menu, so macOS leaves out the window tiling items
  /// (Fill, Center, Move & Resize) and their shortcuts. The Window menu is
  /// the one holding Bring All to Front, whatever its localized title.
  private func adoptWindowsMenu() {
    guard let mainMenu = NSApp.mainMenu else { return }
    if let current = NSApp.windowsMenu {
      if current.supermenu === mainMenu { return }
      for item in mainMenu.items where item.submenu === current {
        return
      }
    }
    let arrange = #selector(NSApplication.arrangeInFront(_:))
    for item in mainMenu.items {
      guard let menu = item.submenu else { continue }
      if menu.items.contains(where: { $0.action == arrange }) {
        NSApp.windowsMenu = menu
        return
      }
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
