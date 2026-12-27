import AVKit
import FlutterMacOS

private final class Messenger: NSObject, FlutterBinaryMessenger {
  var presented = [Bool]()
  var handlers = [String: FlutterBinaryMessageHandler]()

  func send(onChannel channel: String, message: Data?) {
    send(onChannel: channel, message: message, binaryReply: nil)
  }

  func send(onChannel channel: String, message: Data?, binaryReply callback: FlutterBinaryReply?) {
    assert(channel == "com.zarz.mornye/airplay/17")
    let call = FlutterStandardMethodCodec.sharedInstance().decodeMethodCall(message!)
    assert(call.method == "presenting")
    presented.append(call.arguments as! Bool)
  }

  func setMessageHandlerOnChannel(
    _ channel: String, binaryMessageHandler handler: FlutterBinaryMessageHandler?
  ) -> FlutterBinaryMessengerConnection {
    handlers[channel] = handler
    return 1
  }

  func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {}

  func call(_ method: String, _ arguments: Any? = nil, view: Int = 17) -> Any? {
    let codec = FlutterStandardMethodCodec.sharedInstance()
    var answer: Any?
    handlers["com.zarz.mornye/airplay/\(view)"]!(
      codec.encode(FlutterMethodCall(methodName: method, arguments: arguments))
    ) { reply in
      answer = reply.map { codec.decodeEnvelope($0) } ?? nil
    }
    return answer
  }
}

@main struct AirPlayPickerTests {
  @MainActor static func main() {
    _ = NSApplication.shared
    let messenger = Messenger()
    var players = ["preview": AVPlayer()]
    let factory = AirPlayPickerFactory(messenger: messenger) { players[$0] }
    let view = factory.create(
      withViewIdentifier: 17, arguments: ["playerId": "current", "dark": true]
    ) as! AVRoutePickerView
    assert(view.isHidden && view.player == nil)
    assert(!view.isRoutePickerButtonBordered && view.appearance?.name == .darkAqua)
    assert(messenger.call("open") as? Bool == false, "No player, no system-wide list")
    let current = AVPlayer()
    players["current"] = current
    factory.refresh()
    assert(!view.isHidden && view.player === current)
    let next = AVPlayer()
    players["next"] = next
    factory.refresh()
    assert(view.player === current, "Preroll must not take the picker")
    let successor = factory.create(
      withViewIdentifier: 18, arguments: ["playerId": "next", "dark": false]
    ) as! AVRoutePickerView
    assert(successor.player === next && successor.appearance?.name == .aqua)
    view.delegate?.routePickerViewWillBeginPresentingRoutes?(view)
    view.delegate?.routePickerViewDidEndPresentingRoutes?(view)
    assert(messenger.presented == [true, false])
    players["current"] = nil
    factory.refresh()
    assert(view.player == nil && view.isHidden && successor.player === next)
    players["current"] = AVPlayer()
    factory.refresh()
    assert(view.player === players["current"] && view.player !== current)
    drawnByApp(view, messenger: messenger, next: next)
    opens(view, messenger: messenger)
    players.removeAll()
    factory.refresh()
    assert(view.isHidden && successor.isHidden && successor.player == nil)
    assert(!(factory.create(withViewIdentifier: 19, arguments: nil) is AVRoutePickerView))
    print("PASS macOS AirPlay picker, player handoff, appearance, popover and teardown")
  }

  /// The app can take the button over and give it back, and move it to the
  /// next player, without a new view.
  @MainActor private static func drawnByApp(
    _ view: AVRoutePickerView, messenger: Messenger, next: AVPlayer
  ) {
    let middle = NSPoint(x: view.frame.midX, y: view.frame.midY)
    assert(view.hitTest(middle) != nil && view.toolTip == "AirPlay")
    let own = view.player
    _ = messenger.call(
      "update",
      ["playerId": "next", "dark": false, "color": 0xff4f_4346, "active": 0xff87_4b5e])
    assert(view.player === next && view.appearance?.name == .aqua)
    let glyph = view.routePickerButtonColor(for: .normal).usingColorSpace(.sRGB)!
    assert(abs(glyph.redComponent - 79.0 / 255) < 0.01 && glyph.alphaComponent == 1)
    assert(view.hitTest(middle) == nil && view.toolTip == nil && view.isAccessibilityHidden())
    assert(view.alphaValue == 1)
    _ = messenger.call("update", ["playerId": "next", "dark": false, "color": 0, "active": 0])
    assert(view.alphaValue == 0 && !view.isHidden)
    _ = messenger.call("update", ["playerId": "current", "dark": true])
    assert(view.player === own && view.alphaValue == 1 && view.hitTest(middle) != nil)
    assert(!view.isAccessibilityHidden())
  }

  /// The list opens from the app's button, also where the glyph is hidden.
  @MainActor private static func opens(_ view: AVRoutePickerView, messenger: Messenger) {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 80, height: 60), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView!.addSubview(view)
    window.orderBack(nil)
    for glyph in [0xff4f_4346, 0] {
      messenger.presented = []
      _ = messenger.call(
        "update", ["playerId": "current", "dark": false, "color": glyph, "active": glyph])
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))
      assert(messenger.call("open") as? Bool == true)
      RunLoop.main.run(until: Date().addingTimeInterval(0.5))
      assert(messenger.presented == [true])
      let lists = NSApplication.shared.windows.filter { $0 !== window && $0.isVisible }
      assert(!lists.isEmpty)
      lists.forEach { $0.close() }
      RunLoop.main.run(until: Date().addingTimeInterval(0.5))
      assert(messenger.presented == [true, false])
    }
    view.removeFromSuperview()
    window.close()
  }
}
