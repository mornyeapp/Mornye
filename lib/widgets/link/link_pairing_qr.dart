import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:qr/qr.dart';

/// [text] as a QR code: dark on a white rounded plate with its quiet zone,
/// in both styles and in dark themes, since many scanners need dark on
/// light.
class LinkPairingQr extends StatefulWidget {
  const LinkPairingQr(this.text, {super.key});

  /// About how wide the plate is; whole pixels per module decide the rest.
  static const double _size = 224;

  final String text;

  @override
  State<LinkPairingQr> createState() => _LinkPairingQrState();
}

class _LinkPairingQrState extends State<LinkPairingQr> {
  // The dialog around it repaints every second for its countdown.
  late QrImage _image = _draw();

  QrImage _draw() =>
      QrImage(QrCode(payload: QrPayload()..addAlphaNumeric(widget.text)));

  @override
  void didUpdateWidget(LinkPairingQr oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _image = _draw();
  }

  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final modules = _image.moduleCount + 2 * _QrPainter.quietZone;
    // Whole pixels per module keep the edges sharp for the camera. With only
    // a few of them, rounding down would lose too much of the size.
    final fit = LinkPairingQr._size * pixelRatio / modules;
    final module =
        (fit < 4 ? math.max(1, fit.round()) : fit.floor()) / pixelRatio;
    return Center(
      child: Semantics(
        image: true,
        label: context.l10n.linkDesktopPairQrLabel,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(modules * module),
            painter: _QrPainter(_image, module),
          ),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.image, this.module);

  /// Modules left free on each side, as the QR standard asks.
  static const quietZone = 4;

  final QrImage image;

  /// The side of one module.
  final double module;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final count = image.moduleCount;
    final start = quietZone * module;
    final dark = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (!image.isDark(row, column)) continue;
        final from = column;
        while (column + 1 < count && image.isDark(row, column + 1)) {
          column++;
        }
        canvas.drawRect(
          Rect.fromLTWH(
            start + from * module,
            start + row * module,
            (column - from + 1) * module,
            module,
          ),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.module != module;
}
