import Cocoa
import Carbon.HIToolbox
import CoreAudio
import FlutterMacOS
import QuartzCore

/// The app's current icon with a thin bar near its lower edge. The Dock takes
/// a view in place of the icon, so it draws the icon too.
private final class DockProgressView: NSView {
  var fraction: CGFloat = 0
  var color = NSColor.white

  override func draw(_ dirtyRect: NSRect) {
    NSApp.applicationIconImage?.draw(in: bounds)
    let height = bounds.height * 0.055
    let track = NSRect(
      x: bounds.width * 0.2, y: bounds.height * 0.16,
      width: bounds.width * 0.6, height: height)
    NSColor.black.withAlphaComponent(0.6).setFill()
    NSBezierPath(roundedRect: track, xRadius: height / 2, yRadius: height / 2).fill()
    var bar = track.insetBy(dx: height * 0.18, dy: height * 0.18)
    bar.size.width = max(bar.height, bar.width * fraction)
    color.setFill()
    NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
  }
}

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  /// Height of the title bar row the Flutter content leaves for the window
  /// controls. Keep in sync with `desktopTitleBarHeight` in
  /// lib/widgets/desktop/desktop_window.dart.
  private static let titleBarHeight: CGFloat = 52

  /// Distance from the leading window edge to the close button.
  private static let windowControlsInset: CGFloat = 20

  private var windowChannel: FlutterMethodChannel?
  private var tray: TrayMenu?
  private var hideOnClose = false
  private(set) var hiddenInMenuBar = false
  private var hideAfterFullScreen = false
  private var hotKeys: [UInt32: EventHotKeyRef] = [:]
  private var hotKeyHandler: EventHandlerRef?

  deinit {
    for key in hotKeys.values { UnregisterEventHotKey(key) }
    if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
  }

  // AppKit's traffic light and performClose (including Cmd-W and the
  // borderless Flutter button) both consult the window delegate.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    saveWindowFrame()
    guard hideOnClose, tray != nil, attachedSheet == nil else { return true }
    stopWindowResize()
    if styleMask.contains(.fullScreen) {
      // A window hidden in full screen leaves its empty Space behind.
      hideAfterFullScreen = true
      toggleFullScreen(nil)
    } else {
      hideInMenuBar()
    }
    return false
  }

  private func hideInMenuBar() {
    hiddenInMenuBar = true
    orderOut(nil)
  }

  func restoreFromMenuBar() {
    hiddenInMenuBar = false
    hideAfterFullScreen = false
    if isMiniaturized { deminiaturize(nil) }
    makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func setTrayMenu(_ args: [String: Any]) {
    hideOnClose = args["hide"] as? Bool == true
    guard args["show"] is String else {
      if hiddenInMenuBar { restoreFromMenuBar() }
      tray?.remove()
      tray = nil
      if delegate === self { delegate = nil }
      return
    }
    if let tray {
      tray.labels = args
      return
    }
    delegate = self
    tray = TrayMenu(
      labels: args,
      ask: { [weak self] scale, reply in
        guard let channel = self?.windowChannel else { return reply(nil) }
        channel.invokeMethod("trayCard", arguments: scale, result: reply)
      },
      run: { [weak self] in self?.runTrayAction($0, then: $1) })
  }

  /// Renders `logo.svg` as a monochrome macOS template image so the menu bar
  /// automatically adapts it to Light and Dark Mode.
  static func makeMenuBarIcon(accessibilityDescription: String) -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: true) { rect in
      // logo.svg scales the paths by four, then translates by (-124, -92).
      let srcW: CGFloat = 152
      let srcH: CGFloat = 200
      let scale = min(rect.width / srcW, rect.height / srcH) * 0.8
      let offsetX = rect.midX - srcW * scale / 2
      let offsetY = rect.midY - srcH * scale / 2

      let transform = NSAffineTransform()
      transform.translateX(by: offsetX - 124 * scale, yBy: offsetY - 92 * scale)
      transform.scale(by: scale * 4)

      let path = NSBezierPath()
      path.move(to: NSPoint(x: 50, y: 27))
      path.line(to: NSPoint(x: 50, y: 68))

      path.move(to: NSPoint(x: 38, y: 57))
      path.line(to: NSPoint(x: 50, y: 69))
      path.line(to: NSPoint(x: 62, y: 57))

      path.move(to: NSPoint(x: 35, y: 36))
      path.line(to: NSPoint(x: 35, y: 46))

      path.move(to: NSPoint(x: 65, y: 36))
      path.line(to: NSPoint(x: 65, y: 46))

      path.transform(using: transform as AffineTransform)
      path.lineWidth = 8.2 * scale * 4
      path.lineCapStyle = .round
      path.lineJoinStyle = .round
      NSColor.black.setStroke()
      path.stroke()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = accessibilityDescription
    return image
  }

  private var dockProgress: DockProgressView?

  /// Draws the download run on the Dock icon, or gives the plain icon back.
  private func setDownloadProgress(_ args: [String: Any]) {
    let tile = NSApp.dockTile
    let color: NSColor
    switch args["state"] as? String {
    case "running": color = .white
    case "paused": color = .systemGray
    case "failing": color = .systemRed
    default:
      if dockProgress == nil { return }
      dockProgress = nil
      tile.contentView = nil
      tile.display()
      return
    }
    let view = dockProgress ?? DockProgressView(frame: NSRect(origin: .zero, size: tile.size))
    let percent = (args["percent"] as? NSNumber)?.doubleValue ?? 0
    view.fraction = CGFloat(min(max(percent / 100, 0), 1))
    view.color = color
    if dockProgress == nil {
      dockProgress = view
      tile.contentView = view
    }
    tile.display()
  }

  /// Labels of the player's controls in the Dock menu, by action. Empty
  /// while nothing is loaded.
  private var dockPlayback: [String: String] = [:]

  func addDockPlayback(to menu: NSMenu) {
    for key in ["previous", "playPause", "next"] {
      guard let label = dockPlayback[key] else { continue }
      let item = NSMenuItem(
        title: label, action: #selector(handleTrayAction(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = key
      menu.addItem(item)
    }
  }

  @objc private func handleTrayAction(_ item: NSMenuItem) {
    if let action = item.representedObject as? String { runTrayAction(action) {} }
  }

  private func runTrayAction(_ action: String, then done: @escaping () -> Void) {
    if action == "quit" {
      NSApp.terminate(nil)
      return
    }
    if ["show", "downloads", "recognize"].contains(action) { restoreFromMenuBar() }
    if action != "show" {
      windowChannel?.invokeMethod("trayAction", arguments: action) { _ in done() }
    }
  }

  private func setHotKey(_ arguments: Any?) -> Bool {
    guard let args = arguments as? [String: Int], let number = args["id"],
      let id = UInt32(exactly: number), let code = args["code"],
      let mask = args["modifiers"] else { return false }
    if let old = hotKeys.removeValue(forKey: id) { UnregisterEventHotKey(old) }
    if code < 0 { return true }
    let target = GetApplicationEventTarget()
    if hotKeyHandler == nil {
      var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
        eventKind: UInt32(kEventHotKeyPressed))
      let status = InstallEventHandler(target, { _, event, data in
        guard let data, let event else { return OSStatus(eventNotHandledErr) }
        var key = EventHotKeyID()
        guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
          EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size,
          nil, &key) == noErr, key.signature == 0x4D4F524E else {
          return OSStatus(eventNotHandledErr)
        }
        let window = Unmanaged<MainFlutterWindow>.fromOpaque(data).takeUnretainedValue()
        if window.hotKeys[key.id] != nil {
          window.windowChannel?.invokeMethod("hotKey", arguments: Int(key.id))
        }
        return noErr
      }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
      guard status == noErr else { return false }
    }
    var modifiers = 0
    if mask & 1 != 0 { modifiers |= optionKey }
    if mask & 2 != 0 { modifiers |= controlKey }
    if mask & 4 != 0 { modifiers |= shiftKey }
    if mask & 8 != 0 { modifiers |= cmdKey }
    var ref: EventHotKeyRef?
    let key = EventHotKeyID(signature: 0x4D4F524E, id: id)
    guard RegisterEventHotKey(UInt32(code), UInt32(modifiers), key, target, 0, &ref) == noErr,
      let ref else { return false }
    hotKeys[id] = ref
    return true
  }
  private var borderless = false
  private var windowedStyle: NSWindow.StyleMask?
  private var fullScreenReturnMode = "windowed"
  private var modeAfterFullScreen: String?
  private var requestedFullScreen = false
  private var fullScreenRestoreFrame: NSRect?
  private var resizeMonitor: Any?
  private var pendingResizeFrame: NSRect?
  private var resizeFrameScheduled = false

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  private static func outputDeviceName() -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout.size(ofValue: device))
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
      0, nil, &size, &device) == noErr, device != kAudioObjectUnknown else { return nil }
    address.mSelector = kAudioObjectPropertyName
    var name: Unmanaged<CFString>?
    size = UInt32(MemoryLayout.size(ofValue: name))
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr
      else { return nil }
    return name?.takeRetainedValue() as String?
  }

  private var miniPlayerRestore: (frame: NSRect, minSize: NSSize)?

  private static let miniPlayerOriginKey = "MornyeMiniPlayerTopLeft"

  private static let windowFrameKey = "MornyeWindowFrame"

  /// Keeps the full window's frame for the next launch, also while the mini
  /// player or full screen shows.
  private func saveWindowFrame() {
    let full = miniPlayerRestore?.frame ?? fullScreenRestoreFrame ?? frame
    UserDefaults.standard.set(NSStringFromRect(full), forKey: Self.windowFrameKey)
  }

  /// The frame of the last launch, or nil when its title bar would be out of
  /// reach, for example on a screen that is gone.
  private static func savedWindowFrame(minSize: NSSize) -> NSRect? {
    guard let saved = UserDefaults.standard.string(forKey: windowFrameKey) else { return nil }
    let frame = NSRectFromString(saved)
    guard frame.width >= minSize.width, frame.height >= minSize.height else { return nil }
    let titleBar = NSRect(
      x: frame.minX, y: frame.maxY - titleBarHeight,
      width: frame.width, height: titleBarHeight)
    let reachable = NSScreen.screens.contains { screen in
      let shown = screen.visibleFrame.intersection(titleBar)
      return shown.width >= 160 && shown.height >= titleBarHeight / 2
    }
    return reachable ? frame : nil
  }

  override func awakeFromNib() {
    SongPartsLibrary.register()
    let flutterViewController = MornyeFlutterViewController()
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 1280, height: 800))
    // A phone's width, and the height of the player alone.
    self.contentMinSize = NSSize(width: 360, height: 180)
    self.center()

    // Extend the sidebar under the traffic lights and align content controls
    // with their row. Flutter supplies drag areas (DesktopWindowDragArea).
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    if let saved = Self.savedWindowFrame(minSize: contentMinSize) {
      setFrame(saved, display: false)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)
    FlutterMethodChannel(
      name: "com.zarz.mornye/audio_route",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { call, reply in
      guard call.method == "read" else { return reply(FlutterMethodNotImplemented) }
      var route: [String: Any] = ["platform": "macos"]
      if let name = Self.outputDeviceName() {
        route["device"] = ["type": "other", "name": name]
      }
      reply(route)
    }
    registerWindowChannel(flutterViewController.engine.binaryMessenger)
    (NSApp.delegate as? AppDelegate)?.installAudioOpenChannel(flutterViewController.engine.binaryMessenger)
    (NSApp.delegate as? AppDelegate)?.installAppActionChannel(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()

    // AppKit puts the title bar controls back after resizing, full screen
    // and key changes, so center them in the taller row again each time.
    for name in [
      NSWindow.didResizeNotification,
      NSWindow.didEndLiveResizeNotification,
      NSWindow.didExitFullScreenNotification,
      NSWindow.didBecomeKeyNotification,
      NSWindow.didResignKeyNotification,
      NSWindow.didChangeBackingPropertiesNotification,
    ] {
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(windowControlsNeedLayout),
        name: name,
        object: self
      )
    }
    layoutWindowControls()

    // Music swaps its lyrics panel for a full-window player in full screen,
    // so the Flutter side follows the window in and out of it.
    for name in [
      NSWindow.willEnterFullScreenNotification,
      NSWindow.didEnterFullScreenNotification,
      NSWindow.didExitFullScreenNotification,
    ] {
      NotificationCenter.default.addObserver(
        forName: name,
        object: self,
        queue: .main
      ) { [weak self] _ in
        guard let self else { return }
        if name == NSWindow.willEnterFullScreenNotification {
          if !self.requestedFullScreen {
            self.fullScreenReturnMode = self.borderless ? "borderless" : "windowed"
            self.fullScreenRestoreFrame = self.frame
          }
          return
        }
        self.requestedFullScreen = false
        if name == NSWindow.didExitFullScreenNotification {
          self.applyBorderless(
            (self.modeAfterFullScreen ?? self.fullScreenReturnMode) == "borderless")
          self.modeAfterFullScreen = nil
          if let restore = self.fullScreenRestoreFrame {
            self.setFrame(self.constrainFrameRect(restore, to: self.screen), display: true)
          }
          self.fullScreenRestoreFrame = nil
          if self.hideAfterFullScreen {
            self.hideAfterFullScreen = false
            self.hideInMenuBar()
          }
        }
        self.notifyWindowMode()
      }
    }

    // Quitting from the mini player leaves the full window for the next
    // launch to restore.
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.saveWindowFrame()
      self?.closeMiniPlayer(animate: false)
    }

    // The page can pause the song first (lib/services/desktop_sleep.dart).
    // Sleep is announced on the workspace's own center only.
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.willSleepNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.windowChannel?.invokeMethod("systemSleep", arguments: nil)
    }
  }

  /// Shrinks the window into a small floating panel of [size], or resizes
  /// the panel when it already shows. It stays above other windows and on
  /// every Space, keeps its top-left corner when it resizes, and opens
  /// where it last sat (first at the top right of the screen).
  private func openMiniPlayer(size: NSSize, completion: @escaping (Bool) -> Void) {
    if styleMask.contains(.fullScreen) {
      completion(false)
      return
    }
    let opening = miniPlayerRestore == nil
    if opening {
      miniPlayerRestore = (frame, contentMinSize)
      styleMask.remove(.resizable)
      level = .floating
      collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
      for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
        standardWindowButton(button)?.isHidden = true
      }
    }
    contentMinSize = size
    var target = frameRect(forContentRect: NSRect(origin: .zero, size: size))
    let visible = (screen ?? NSScreen.main)?.visibleFrame ?? frame
    var topLeft: NSPoint
    if !opening {
      topLeft = NSPoint(x: frame.minX, y: frame.maxY)
    } else if let saved = UserDefaults.standard.string(forKey: Self.miniPlayerOriginKey) {
      topLeft = NSPointFromString(saved)
    } else {
      topLeft = NSPoint(x: visible.maxX - target.width - 16, y: visible.maxY - 16)
    }
    // Keep the whole panel on the screen it opens on.
    topLeft.x = min(max(topLeft.x, visible.minX), visible.maxX - target.width)
    topLeft.y = min(max(topLeft.y, visible.minY + target.height), visible.maxY)
    target.origin = NSPoint(x: topLeft.x, y: topLeft.y - target.height)
    animateMiniPlayerFrame(to: target, animate: true) {
      completion(true)
    }
  }

  /// Returns the window to the size, place and behavior it had before the
  /// mini player.
  private func closeMiniPlayer(animate: Bool, completion: @escaping () -> Void = {}) {
    guard let restore = miniPlayerRestore else {
      completion()
      return
    }
    UserDefaults.standard.set(
      NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)),
      forKey: Self.miniPlayerOriginKey
    )
    animateMiniPlayerFrame(to: restore.frame, animate: animate) { [self] in
      miniPlayerRestore = nil
      level = .normal
      collectionBehavior.remove([.canJoinAllSpaces, .fullScreenAuxiliary])
      styleMask.insert(.resizable)
      // Raising the minimum before the animation forces an immediate jump
      // from the panel size to the full window's minimum size.
      contentMinSize = restore.minSize
      for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
        standardWindowButton(button)?.isHidden = false
      }
      layoutWindowControls()
      completion()
    }
  }

  private func animateMiniPlayerFrame(
    to target: NSRect,
    animate: Bool,
    completion: @escaping () -> Void
  ) {
    guard animate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      setFrame(target, display: true)
      completion()
      return
    }
    NSAnimationContext.runAnimationGroup({ context in
      context.duration = 0.36
      context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      animator().setFrame(target, display: true)
    }, completionHandler: completion)
  }

  @objc private func windowControlsNeedLayout(_ notification: Notification) {
    if notification.name == NSWindow.didResignKeyNotification {
      stopWindowResize()
      saveWindowFrame()
    }
    layoutWindowControls()
  }

  /// Centers the traffic lights vertically in a [titleBarHeight] row.
  private func layoutWindowControls() {
    guard !styleMask.contains(.fullScreen),
      let close = standardWindowButton(.closeButton),
      let miniaturize = standardWindowButton(.miniaturizeButton),
      let zoom = standardWindowButton(.zoomButton),
      let titleBar = close.superview,
      let container = titleBar.superview
    else { return }
    let height = Self.titleBarHeight
    var containerFrame = container.frame
    containerFrame.size.height = height
    containerFrame.origin.y = frame.height - height
    if container.frame != containerFrame {
      container.frame = containerFrame
    }
    if titleBar.frame != container.bounds {
      titleBar.frame = container.bounds
    }
    let spacing = miniaturize.frame.minX - close.frame.minX
    for (index, button) in [close, miniaturize, zoom].enumerated() {
      let origin = NSPoint(
        x: Self.windowControlsInset + CGFloat(index) * spacing,
        y: ((height - button.frame.height) / 2).rounded()
      )
      if button.frame.origin != origin {
        button.setFrameOrigin(origin)
      }
    }
  }

  /// Window actions for the Flutter drag areas in the title bar row.
  private func registerWindowChannel(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.zarz.mornye/window",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      switch call.method {
      case "setTrayMenu":
        self.setTrayMenu(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "setDockMenu":
        self.dockPlayback = call.arguments as? [String: String] ?? [:]
        result(nil)
      case "setHotKey":
        result(self.setHotKey(call.arguments))
      case "setHolidayIcon":
        // The Dock shows it while the app runs; nil brings the app's own back.
        NSApp.applicationIconImage =
          call.arguments as? Bool == true ? NSImage(named: "HolidayIcon") : nil
        if self.dockProgress != nil { NSApp.dockTile.display() }
        result(nil)
      case "setDark":
        // The window buttons are drawn for the page they stand on. AppKit
        // puts them back in its own row here too.
        self.appearance = NSAppearance(
          named: call.arguments as? Bool == true ? .darkAqua : .aqua)
        self.layoutWindowControls()
        result(nil)
      case "setDownloadProgress":
        self.setDownloadProgress(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "startDrag":
        if let event = self.currentEvent ?? NSApp.currentEvent {
          self.performDrag(with: event)
        }
        result(nil)
      case "setWindowDragsEnabled":
        // Off while the pointer is on a toolbar field in the title bar row:
        // AppKit would move the window for a drag that starts there.
        self.isMovable = call.arguments as? Bool ?? true
        result(nil)
      case "titleBarDoubleClick":
        self.performTitleBarDoubleClick()
        result(nil)
      case "isFullScreen":
        result(self.styleMask.contains(.fullScreen))
      case "conservePower":
        let info = ProcessInfo.processInfo
        result(info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical)
      case "getWindowMode":
        result(self.windowMode)
      case "setWindowMode":
        let args = call.arguments as? [String: Any]
        result(self.setWindowMode(args?["mode"] as? String ?? ""))
      case "showWindow":
        self.restoreFromMenuBar()
        result(nil)
      case "minimizeWindow":
        self.miniaturize(nil)
        result(nil)
      case "zoomWindow":
        self.zoom(nil)
        result(nil)
      case "closeWindow":
        result(nil)
        self.stopWindowResize()
        self.performClose(nil)
      case "startResize":
        let args = call.arguments as? [String: Any]
        self.startWindowResize(fromLeft: args?["edge"] as? String == "bottomLeft")
        result(nil)
      case "openMiniPlayer":
        let args = call.arguments as? [String: Any]
        let width = (args?["width"] as? NSNumber)?.doubleValue ?? 360
        let height = (args?["height"] as? NSNumber)?.doubleValue ?? 140
        self.openMiniPlayer(size: NSSize(width: width, height: height)) { opened in
          result(opened)
        }
      case "closeMiniPlayer":
        self.closeMiniPlayer(animate: true) {
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    windowChannel = channel
  }

  private var windowMode: String {
    if styleMask.contains(.fullScreen) { return "fullscreen" }
    return borderless ? "borderless" : "windowed"
  }

  private func stopWindowResize() {
    if let monitor = resizeMonitor { NSEvent.removeMonitor(monitor) }
    resizeMonitor = nil
    if let finalFrame = pendingResizeFrame {
      pendingResizeFrame = nil
      if frame != finalFrame {
        setFrame(finalFrame, display: true)
      }
    }
    resizeFrameScheduled = false
  }

  private func flushPendingResizeFrame() {
    resizeFrameScheduled = false
    guard resizeMonitor != nil, let nextFrame = pendingResizeFrame else { return }
    pendingResizeFrame = nil
    if frame != nextFrame {
      setFrame(nextFrame, display: true)
    }
  }

  private func startWindowResize(fromLeft: Bool) {
    guard borderless, miniPlayerRestore == nil, !styleMask.contains(.fullScreen) else { return }
    stopWindowResize()
    let origin = NSEvent.mouseLocation
    let bounds = frame
    let minimum = frameRect(forContentRect: NSRect(origin: .zero, size: contentMinSize)).size
    resizeMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) {
      [weak self] event in
      guard let self else { return event }
      if event.type == .leftMouseUp {
        self.stopWindowResize()
      } else {
        let pointer = NSEvent.mouseLocation
        let delta = NSPoint(x: pointer.x - origin.x, y: pointer.y - origin.y)
        let width = max(minimum.width, bounds.width + (fromLeft ? -delta.x : delta.x))
        let height = max(minimum.height, bounds.height - delta.y)
        let x = fromLeft ? bounds.maxX - width : bounds.minX
        self.pendingResizeFrame = NSRect(
          x: x, y: bounds.maxY - height, width: width, height: height)
        if !self.resizeFrameScheduled {
          self.resizeFrameScheduled = true
          DispatchQueue.main.async { [weak self] in
            self?.flushPendingResizeFrame()
          }
        }
      }
      return event
    }
  }

  private func notifyWindowMode() {
    windowChannel?.invokeMethod("windowModeChanged", arguments: windowMode)
  }

  private func applyBorderless(_ enabled: Bool) {
    guard borderless != enabled else { return }
    let bounds = frame
    if enabled {
      windowedStyle = styleMask
      styleMask = [.borderless, .resizable, .closable, .miniaturizable]
    } else if let restore = windowedStyle {
      styleMask = restore
    }
    borderless = enabled
    setFrame(bounds, display: true)
    layoutWindowControls()
    makeKeyAndOrderFront(nil)
  }

  private func setWindowMode(_ mode: String) -> Bool {
    guard miniPlayerRestore == nil,
      ["windowed", "fullscreen", "borderless"].contains(mode)
    else { return false }
    if mode == windowMode {
      notifyWindowMode()
      return true
    }
    if styleMask.contains(.fullScreen) {
      modeAfterFullScreen = mode
      toggleFullScreen(nil)
    } else if mode == "fullscreen" {
      fullScreenReturnMode = borderless ? "borderless" : "windowed"
      fullScreenRestoreFrame = frame
      // AppKit's native fullscreen transition requires a titled window.
      applyBorderless(false)
      requestedFullScreen = true
      toggleFullScreen(nil)
    } else {
      applyBorderless(mode == "borderless")
      notifyWindowMode()
    }
    return true
  }

  /// Follows the Desktop & Dock setting for double-clicking a title bar.
  private func performTitleBarDoubleClick() {
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "Minimize":
      performMiniaturize(nil)
    case "None":
      break
    default:
      if borderless {
        zoom(nil)
      } else {
        performZoom(nil)
      }
    }
  }
}
