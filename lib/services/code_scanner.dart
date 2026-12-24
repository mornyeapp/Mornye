import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum CodeScannerError {
  /// The person did not allow the camera.
  permission,
  failed,
}

class CodeScannerException implements Exception {
  const CodeScannerException(this.error);

  final CodeScannerError error;

  @override
  String toString() => 'CodeScannerException(${error.name})';
}

/// Reads one QR code with the camera. Android opens the scanner of Google
/// Play services, which needs no camera permission; iOS opens a page of this
/// app.
class CodeScanner {
  const CodeScanner([
    this._channel = const MethodChannel('com.zarz.mornye/scanner'),
  ]);

  final MethodChannel _channel;

  /// Whether this device can scan: it has a camera and, on Android, Google
  /// Play services. False on a computer.
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// The text of the scanned code, or null when the person closed the
  /// scanner. [hint] and [close] label the page iOS shows. Throws
  /// [CodeScannerException].
  Future<String?> scan({required String hint, required String close}) async {
    try {
      return await _channel.invokeMethod<String>('scan', {
        'hint': hint,
        'close': close,
      });
    } on PlatformException catch (error) {
      throw CodeScannerException(
        error.code == 'permission'
            ? CodeScannerError.permission
            : CodeScannerError.failed,
      );
    } on MissingPluginException {
      throw const CodeScannerException(CodeScannerError.failed);
    }
  }
}

final codeScannerProvider = Provider<CodeScanner>((_) => const CodeScanner());

/// Whether to offer scanning at all; asked again each time a page needs it.
final codeScannerAvailableProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(codeScannerProvider).isAvailable(),
);
