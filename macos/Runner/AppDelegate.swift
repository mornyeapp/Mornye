import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var audioOpenChannel: FlutterMethodChannel?
  private var pendingAudio: [[String]] = []
  private var audioOpenReady = false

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
      running.activate()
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
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
