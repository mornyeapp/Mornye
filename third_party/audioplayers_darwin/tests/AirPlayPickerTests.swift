import AVKit
import FlutterMacOS

private final class Messenger: NSObject, FlutterBinaryMessenger {
  var presented = [Bool]()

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
  ) -> FlutterBinaryMessengerConnection { 1 }

  func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {}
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
    players.removeAll()
    factory.refresh()
    assert(view.isHidden && successor.isHidden && successor.player == nil)
    assert(!(factory.create(withViewIdentifier: 19, arguments: nil) is AVRoutePickerView))
    print("PASS macOS AirPlay picker, player handoff, appearance, popover and teardown")
  }
}
