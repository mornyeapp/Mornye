#if os(macOS)
  import AVKit
  import FlutterMacOS

  /// One registry per engine. The platform view and the audio plugin can
  /// arrive in either order, including when returning from another output.
  final class AirPlayPickerFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger
    private let player: @MainActor (String) -> AVPlayer?
    private let pickers = NSHashTable<MusicRoutePicker>.weakObjects()

    init(messenger: FlutterBinaryMessenger, player: @escaping @MainActor (String) -> AVPlayer?) {
      self.messenger = messenger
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
        picker.playerId = playerId
        picker.appearance = NSAppearance(named: args["dark"] as? Bool == true ? .darkAqua : .aqua)
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.labelColor, for: .normal)
        picker.setRoutePickerButtonColor(.controlAccentColor, for: .active)
        picker.toolTip = "AirPlay"
        picker.channel = FlutterMethodChannel(
          name: "com.zarz.mornye/airplay/\(id)", binaryMessenger: messenger)
        picker.delegate = picker
        pickers.add(picker)
        picker.bind(player(playerId))
        return picker
      }
    }

    @MainActor func refresh() {
      for picker in pickers.allObjects {
        picker.bind(player(picker.playerId))
      }
    }
  }

  private final class MusicRoutePicker: AVRoutePickerView, AVRoutePickerViewDelegate {
    var playerId = ""
    var channel: FlutterMethodChannel?

    func bind(_ target: AVPlayer?) {
      // A picker without a player must never offer a system-wide switch.
      isHidden = target == nil
      if player !== target { player = target }
    }

    func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      channel?.invokeMethod("presenting", arguments: true)
    }

    func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      channel?.invokeMethod("presenting", arguments: false)
    }
  }
#endif
