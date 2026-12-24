import AVFoundation
import Flutter
import UIKit

/// Reads one QR code with the camera, on a page of this app. Answers its
/// text, or nil when the person closed the page.
final class CodeScannerPlugin {
    private let channel: FlutterMethodChannel
    private let window: () -> UIWindow?
    private var scanning = false

    init(messenger: FlutterBinaryMessenger, window: @escaping () -> UIWindow?) {
        channel = FlutterMethodChannel(name: "com.zarz.mornye/scanner", binaryMessenger: messenger)
        self.window = window
        channel.setMethodCallHandler { [weak self] call, result in
            switch call.method {
            case "available":
                result(AVCaptureDevice.default(for: .video) != nil)
            case "scan":
                let labels = call.arguments as? [String: Any]
                self?.scan(
                    hint: labels?["hint"] as? String ?? "",
                    close: labels?["close"] as? String ?? "",
                    result: result
                )
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private func scan(hint: String, close: String, result: @escaping FlutterResult) {
        guard !scanning else {
            result(FlutterError(code: "failed", message: "Already scanning", details: nil))
            return
        }
        scanning = true
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else {
                    self.scanning = false
                    result(FlutterError(code: "permission", message: nil, details: nil))
                    return
                }
                self.present(hint: hint, close: close, result: result)
            }
        }
    }

    private func present(hint: String, close: String, result: @escaping FlutterResult) {
        guard var top = window()?.rootViewController, let page = CodeScannerPage(hint: hint, close: close) else {
            scanning = false
            result(FlutterError(code: "failed", message: "The camera cannot open", details: nil))
            return
        }
        while let presented = top.presentedViewController {
            top = presented
        }
        page.onEnd = { [weak self] text in
            self?.scanning = false
            result(text)
        }
        page.modalPresentationStyle = .fullScreen
        top.present(page, animated: true)
    }
}

private final class CodeScannerPage: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    /// Called once, after the page is gone.
    var onEnd: ((String?) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.zarz.mornye.scanner")
    private let preview: AVCaptureVideoPreviewLayer
    private let hint: String
    private let close: String

    /// Nil when the camera cannot read QR codes.
    init?(hint: String, close: String) {
        self.hint = hint
        self.close = close
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(nibName: nil, bundle: nil)
        let output = AVCaptureMetadataOutput()
        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input), session.canAddOutput(output)
        else { return nil }
        session.addInput(input)
        session.addOutput(output)
        guard output.availableMetadataObjectTypes.contains(.qr) else { return nil }
        output.metadataObjectTypes = [.qr]
        output.setMetadataObjectsDelegate(self, queue: .main)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)

        let closeButton = UIButton(type: .system)
        closeButton.setImage(
            UIImage(
                systemName: "xmark.circle.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 30)
            ),
            for: .normal
        )
        closeButton.tintColor = .white
        closeButton.accessibilityLabel = close
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        let label = UILabel()
        label.text = hint
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 0
        let plate = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
        plate.layer.cornerRadius = 16
        plate.layer.cornerCurve = .continuous
        plate.clipsToBounds = true

        for child in [closeButton, plate] as [UIView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        label.translatesAutoresizingMaskIntoConstraints = false
        plate.contentView.addSubview(label)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            closeButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),
            plate.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            plate.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -24),
            plate.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 24),
            plate.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            label.topAnchor.constraint(equalTo: plate.contentView.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: plate.contentView.bottomAnchor, constant: -12),
            label.leadingAnchor.constraint(equalTo: plate.contentView.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: plate.contentView.trailingAnchor, constant: -16),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview.frame = view.bounds
        turnPreview()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sessionQueue.async { [session] in session.startRunning() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        sessionQueue.async { [session] in session.stopRunning() }
        // Taken away by something else than the page itself.
        guard isBeingDismissed, let onEnd else { return }
        self.onEnd = nil
        onEnd(nil)
    }

    /// The camera's picture does not turn with the page by itself.
    private func turnPreview() {
        guard let connection = preview.connection, let scene = view.window?.windowScene else { return }
        let orientation = scene.interfaceOrientation
        if #available(iOS 17.0, *) {
            let angle: CGFloat
            switch orientation {
            case .landscapeRight: angle = 0
            case .landscapeLeft: angle = 180
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation = AVCaptureVideoOrientation(rawValue: orientation.rawValue) ?? .portrait
        }
    }

    @objc private func closeTapped() {
        leave(with: nil)
    }

    override func accessibilityPerformEscape() -> Bool {
        leave(with: nil)
        return true
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let text = metadataObjects.lazy
            .compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first
        else { return }
        leave(with: text)
    }

    private func leave(with text: String?) {
        guard let onEnd else { return }
        self.onEnd = nil
        dismiss(animated: true) { onEnd(text) }
    }
}
