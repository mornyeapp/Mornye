import Cocoa
import FlutterMacOS

/// The app in the menu bar. Its menu opens with a card of the song and the
/// downloads on top, or as rows of text alone when there is no card.
final class TrayMenu: NSObject, NSMenuDelegate {
  /// Each row's text by its action (`desktopTrayMenu` in
  /// lib/widgets/desktop/desktop_tray.dart).
  var labels: [String: Any] {
    didSet { item.button?.image?.accessibilityDescription = labels["show"] as? String }
  }

  /// Asks for the card at a scale. Anything but a map means there is none.
  private let ask: (Double, @escaping (Any?) -> Void) -> Void
  private let run: (String, @escaping () -> Void) -> Void
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private var card: TrayCardView?
  private var refresh: Timer?
  private var opening = 0

  /// The menu does not wait longer for its card.
  private static let patience = 0.4
  private static let symbols = [
    "show": "macwindow", "recognize": "magnifyingglass", "downloads": "arrow.down.circle",
    "stop": "stop.circle", "quit": "power",
  ]

  init(
    labels: [String: Any], ask: @escaping (Double, @escaping (Any?) -> Void) -> Void,
    run: @escaping (String, @escaping () -> Void) -> Void
  ) {
    self.labels = labels
    self.ask = ask
    self.run = run
    super.init()
    guard let button = item.button else { return }
    button.image = MainFlutterWindow.makeMenuBarIcon(
      accessibilityDescription: labels["show"] as? String ?? "Mornye")
    button.toolTip = "Mornye"
    button.target = self
    button.action = #selector(open)
    button.sendAction(on: [.leftMouseDown, .rightMouseDown])
  }

  func remove() {
    opening += 1
    refresh?.invalidate()
    item.menu?.cancelTracking()
    NSStatusBar.system.removeStatusItem(item)
  }

  @objc func open() {
    opening += 1
    let request = opening
    let show: (Any?) -> Void = { [weak self] card in
      guard let self, self.opening == request else { return }
      self.opening += 1
      self.card = (card as? [String: Any]).flatMap { card in
        TrayCardView(card) { [weak self] in self?.press($0) }
      }
      // An open menu runs the loop until it closes: not inside the reply.
      self.perform(#selector(self.popUp), with: nil, afterDelay: 0, inModes: [.common])
    }
    // The rows of text are what a screen reader and the arrow keys can use.
    if NSWorkspace.shared.isVoiceOverEnabled { return show(nil) }
    ask(scale, show)
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { show(nil) }
  }

  private var scale: Double { Double(item.button?.window?.backingScaleFactor ?? 2) }

  @objc private func popUp() {
    item.menu = card.map(menu(under:)) ?? textMenu()
    item.menu?.delegate = self
    if card != nil {
      let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.update() }
      RunLoop.main.add(timer, forMode: .common)
      refresh = timer
    }
    item.button?.performClick(nil)
  }

  func menuDidClose(_ menu: NSMenu) {
    refresh?.invalidate()
    refresh = nil
    card = nil
    // The next press asks for a new card first.
    item.menu = nil
  }

  private func update() {
    ask(scale) { [weak self] next in
      if let next = next as? [String: Any] { self?.card?.show(next) }
    }
  }

  private func press(_ action: String) {
    if action == "downloads" || action == "show" { item.menu?.cancelTracking() }
    run(action) { [weak self] in self?.update() }
  }

  private func menu(under card: TrayCardView) -> NSMenu {
    let menu = NSMenu()
    let top = NSMenuItem()
    top.view = card
    menu.addItem(top)
    menu.addItem(.separator())
    for key in ["show", "recognize", "downloads", "stop", "quit"] {
      guard let label = labels[key] as? String, !card.has(key) else { continue }
      let row = row(key, label)
      row.image = NSImage(
        systemSymbolName: Self.symbols[key] ?? "", accessibilityDescription: nil)
      menu.addItem(row)
    }
    return menu
  }

  private func textMenu() -> NSMenu {
    let menu = NSMenu()
    for key in [
      "show", "title", "previous", "playPause", "next", "stop", "downloads", "recognize", "quit",
    ] {
      guard let label = labels[key] as? String else { continue }
      if ["title", "downloads", "quit"].contains(key) { menu.addItem(.separator()) }
      menu.addItem(
        key == "title" ? NSMenuItem(title: label, action: nil, keyEquivalent: "") : row(key, label))
    }
    return menu
  }

  private func row(_ key: String, _ label: String) -> NSMenuItem {
    let row = NSMenuItem(
      title: label, action: #selector(choose(_:)), keyEquivalent: key == "quit" ? "q" : "")
    row.target = self
    row.representedObject = key
    return row
  }

  @objc private func choose(_ row: NSMenuItem) {
    if let action = row.representedObject as? String { run(action) {} }
  }
}

/// The card on top of the menu. The app draws it
/// (lib/widgets/desktop/desktop_tray_card.dart), the buttons lie over it.
final class TrayCardView: NSView {
  private let onPress: (String) -> Void
  private var picture: CGImage?
  private var buttons: [String: TrayCardButton] = [:]

  /// Nil when [card] is not one.
  init?(_ card: [String: Any], onPress: @escaping (String) -> Void) {
    self.onPress = onPress
    super.init(frame: .zero)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    if !show(card) { return nil }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() { layer?.contents = picture }

  func has(_ action: String) -> Bool { buttons[action] != nil }

  /// Beside the buttons the card is the song: it leads to the app.
  override func mouseUp(with event: NSEvent) { onPress("show") }

  @discardableResult
  func show(_ card: [String: Any]) -> Bool {
    guard let picture = Self.picture(of: card), let width = card["width"] as? Double,
      let height = card["height"] as? Double
    else { return false }
    self.picture = picture
    let size = NSSize(width: width, height: height)
    if frame.size != size { setFrameSize(size) }
    needsDisplay = true

    var gone = Set(buttons.keys)
    for area in card["areas"] as? [[String: Any]] ?? [] {
      guard let action = area["action"] as? String, let left = area["left"] as? Double,
        let top = area["top"] as? Double, let width = area["width"] as? Double,
        let height = area["height"] as? Double
      else { continue }
      gone.remove(action)
      let button = buttons[action] ?? add(action)
      button.frame = NSRect(x: left, y: top, width: width, height: height)
      let label = area["label"] as? String
      if button.toolTip != label, action != "downloads" { button.toolTip = label }
      button.setAccessibilityLabel(label)
    }
    for action in gone { buttons.removeValue(forKey: action)?.removeFromSuperview() }
    return true
  }

  private func add(_ action: String) -> TrayCardButton {
    let button = TrayCardButton(action)
    button.target = self
    button.action = #selector(press(_:))
    addSubview(button)
    buttons[action] = button
    return button
  }

  @objc private func press(_ button: TrayCardButton) { onPress(button.name) }

  private static func picture(of card: [String: Any]) -> CGImage? {
    guard let pixels = (card["pixels"] as? FlutterStandardTypedData)?.data,
      let width = card["pixelWidth"] as? Int, let height = card["pixelHeight"] as? Int,
      width > 0, height > 0, pixels.count == width * height * 4,
      let provider = CGDataProvider(data: pixels as CFData),
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: width * 4, space: space,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}

/// A place on the card that can be pressed. The picture shows the button
/// itself; this adds a faint light under the pointer.
private final class TrayCardButton: NSButton {
  let name: String
  private var hovered = false {
    didSet { needsDisplay = true }
  }

  init(_ name: String) {
    self.name = name
    super.init(frame: .zero)
    title = ""
    isBordered = false
    focusRingType = .none
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
        owner: self))
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func draw(_ dirtyRect: NSRect) {
    guard hovered || isHighlighted else { return }
    NSColor.white.withAlphaComponent(isHighlighted ? 0.22 : 0.1).setFill()
    let round = bounds.width < bounds.height * 1.5
    let corner = round ? bounds.height / 2 : 0
    NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner).fill()
  }
}
