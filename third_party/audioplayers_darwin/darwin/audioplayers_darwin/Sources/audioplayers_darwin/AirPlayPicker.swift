#if os(macOS)
  import AVKit
  import FlutterMacOS

  /// One registry per engine. The platform view and the audio plugin can
  /// arrive in either order, including when returning from another output.
  final class AirPlayPickerFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger
    private let player: @MainActor (String) -> AVPlayer?
    private let presented: @MainActor (String) -> Void
    private let pickers = NSHashTable<MusicRoutePicker>.weakObjects()

    /// `presented` hears for which player the list of routes opened.
    init(
      messenger: FlutterBinaryMessenger, presented: @escaping @MainActor (String) -> Void,
      player: @escaping @MainActor (String) -> AVPlayer?
    ) {
      self.messenger = messenger
      self.presented = presented
      self.player = player
    }

    func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
      FlutterStandardMessageCodec.sharedInstance()
    }

    func create(withViewIdentifier id: Int64, arguments: Any?) -> NSView {
      MainActor.assumeIsolated {
        guard let args = arguments as? [String: Any],
          let playerId = args["playerId"] as? String, !playerId.isEmpty
        else { return NSView() }
        let picker = MusicRoutePicker(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        picker.isRoutePickerButtonBordered = false
        let channel = FlutterMethodChannel(
          name: "com.zarz.mornye/airplay/\(id)", binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self, weak picker] call, result in
          MainActor.assumeIsolated {
            switch call.method {
            case "update":
              if let picker, let args = call.arguments as? [String: Any] {
                self?.apply(args, to: picker)
              }
              result(nil)
            case "open": result(picker?.openMenu() ?? false)
            default: result(FlutterMethodNotImplemented)
            }
          }
        }
        picker.channel = channel
        picker.delegate = picker
        picker.presented = presented
        pickers.add(picker)
        apply(args, to: picker)
        return picker
      }
    }

    @MainActor private func apply(_ args: [String: Any], to picker: MusicRoutePicker) {
      picker.style(args)
      picker.bind(player(picker.playerId))
    }

    @MainActor func refresh() {
      for picker in pickers.allObjects {
        picker.bind(player(picker.playerId))
      }
    }
  }

  private final class MusicRoutePicker: AVRoutePickerView, AVRoutePickerViewDelegate {
    var playerId = ""
    var presented: (@MainActor (String) -> Void)?
    var channel: FlutterMethodChannel?

    /// The app draws a button of its own around the glyph and opens the menu
    /// through the channel, so the pointer belongs to that button.
    private var belongsToApp = false

    private var button: NSButton? { Self.button(in: self) }

    private static func button(in view: NSView) -> NSButton? {
      view as? NSButton ?? view.subviews.lazy.compactMap(button(in:)).first
    }

    deinit { channel?.setMethodCallHandler(nil) }

    func style(_ args: [String: Any]) {
      if let id = args["playerId"] as? String { playerId = id }
      appearance = NSAppearance(named: args["dark"] as? Bool == true ? .darkAqua : .aqua)
      let glyph = (args["color"] as? NSNumber).map(NSColor.init(argb:))
      let active = (args["active"] as? NSNumber).map(NSColor.init(argb:))
      setRoutePickerButtonColor(glyph ?? .labelColor, for: .normal)
      setRoutePickerButtonColor(active ?? .controlAccentColor, for: .active)
      belongsToApp = glyph != nil
      // Without a glyph it only marks where the menu opens.
      alphaValue = glyph?.alphaComponent == 0 ? 0 : 1
      toolTip = belongsToApp ? nil : "AirPlay"
      setAccessibilityHidden(belongsToApp)
    }

    func bind(_ target: AVPlayer?) {
      // A picker without a player must never offer a system-wide switch.
      isHidden = target == nil
      if player !== target { player = target }
    }

    func openMenu() -> Bool {
      guard player != nil, let button else { return false }
      button.performClick(nil)
      return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      belongsToApp && button != nil ? nil : super.hitTest(point)
    }

    func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      MainActor.assumeIsolated { presented?(playerId) }
      channel?.invokeMethod("presenting", arguments: true)
    }

    func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      channel?.invokeMethod("presenting", arguments: false)
    }
  }

  extension NSColor {
    fileprivate convenience init(argb: NSNumber) {
      let value = argb.uint32Value
      func channel(_ shift: UInt32) -> CGFloat { CGFloat((value >> shift) & 0xff) / 255 }
      self.init(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: channel(24))
    }
  }
#endif
