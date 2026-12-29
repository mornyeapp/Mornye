import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/widgets/link/link_digit_shapes.dart';
import 'package:mornye/widgets/motion/brand_mark.dart';
import 'package:qr/qr.dart';

/// What is written on [linkCodePaper].
const deskPairingInk = Color(0xFF33240A);

/// A pairing code to scan as the page of a computer draws it: modules that
/// melt into their neighbours, and the app's mark in the middle. The page
/// around it is its quiet zone, and level Q makes up for the mark.
class DeskPairingQr {
  DeskPairingQr(this.text)
    : _image = QrImage(
        QrCode(
          payload: QrPayload()..addAlphaNumeric(text),
          errorCorrectLevel: QrErrorCorrectLevel.quartile,
        ),
      );

  /// What a phone reads.
  final String text;

  static const _tile = Color(0xFF2B4D4E);
  static const _mark = Color(0xFFBFECEE);

  /// The steps in which a module grows, drawn together.
  static const _steps = 12;

  final QrImage _image;

  /// Modules on each side.
  int get count => _image.moduleCount;

  /// Half the room of the mark. 11 modules of 53, and never more of a
  /// smaller code.
  late final double _free = math.min(5.5, count * 5.5 / 53);

  late final double _middle = (count - 1) / 2;

  bool _isEye(int row, int column) =>
      row < 7 && (column < 7 || column > count - 8) ||
      row > count - 8 && column < 7;

  bool _isDark(int row, int column) =>
      row >= 0 &&
      column >= 0 &&
      row < count &&
      column < count &&
      _image.isDark(row, column) &&
      !((row - _middle).abs() < _free && (column - _middle).abs() < _free);

  late final List<(int, int)> _modules = [
    for (var row = 0; row < count; row++)
      for (var column = 0; column < count; column++)
        if (_isDark(row, column) && !_isEye(row, column)) (row, column),
  ];

  late final Path _path = _melted();

  Path _melted() {
    const round = Radius.circular(.42);
    const over = .012;
    final path = Path();
    for (final (row, column) in _modules) {
      final up = _isDark(row - 1, column);
      final down = _isDark(row + 1, column);
      final left = _isDark(row, column - 1);
      final right = _isDark(row, column + 1);
      path.addRRect(
        RRect.fromLTRBAndCorners(
          column - (left ? over : 0),
          row - (up ? over : 0),
          column + 1 + (right ? over : 0),
          row + 1 + (down ? over : 0),
          topLeft: up || left ? Radius.zero : round,
          topRight: up || right ? Radius.zero : round,
          bottomLeft: down || left ? Radius.zero : round,
          bottomRight: down || right ? Radius.zero : round,
        ),
      );
    }
    return path;
  }

  /// How large the module at [row] and [column] is while the code is [grown]
  /// this far, from its middle outwards.
  double _sizeAt(num row, num column, double grown) {
    final from =
        math.sqrt(math.pow(row - _middle, 2) + math.pow(column - _middle, 2)) /
        (_middle * math.sqrt2) *
        .6;
    return smooth(segment(grown * 1.6, from, from + 1));
  }

  /// Draws the code over a square with sides of [size], [grown] from 0 to 1
  /// and [faded] into the paper.
  void paint(Canvas canvas, double size, {double grown = 1, double faded = 0}) {
    if (grown <= .001) return;
    Color onPaper(Color color) => Color.lerp(color, linkCodePaper, faded)!;
    final ink = Paint()..color = onPaper(deskPairingInk);
    canvas
      ..save()
      ..scale(size / count);
    if (grown >= 1) {
      canvas.drawPath(_path, ink);
    } else {
      _paintGrowing(canvas, grown, ink.color);
    }
    for (final (row, column) in [(0, 0), (0, count - 7), (count - 7, 0)]) {
      final eye = _sizeAt(row + 3, column + 3, grown);
      if (eye < .02) continue;
      RRect ring(double side, double round) => RRect.fromRectAndRadius(
        Rect.fromCircle(center: Offset.zero, radius: side / 2),
        Radius.circular(round),
      );
      canvas
        ..save()
        ..translate(column + 3.5, row + 3.5)
        ..scale(eye)
        ..drawDRRect(ring(7, 2.1), ring(5, 1.2), ink)
        ..drawRRect(ring(3, .9), ink)
        ..restore();
    }
    final mark =
        (grown >= 1 ? 1.0 : springAt(grown * .7, stiffness: 200, damping: .7)) *
        _free /
        5.5;
    canvas
      ..translate(count / 2, count / 2)
      ..scale(math.max(0, mark))
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCircle(center: Offset.zero, radius: 4.6),
          const Radius.circular(2.7),
        ),
        Paint()..color = onPaper(_tile),
      );
    BrandMark.paint(
      canvas,
      const Offset(-2.3 * BrandMark.aspectRatio, -2.3),
      4.6,
      onPaper(_mark),
    );
    canvas.restore();
  }

  void _paintGrowing(Canvas canvas, double grown, Color ink) {
    final bySize = List.generate(_steps + 1, (_) => <double>[]);
    for (final (row, column) in _modules) {
      final step = (_sizeAt(row, column, grown) * _steps).round();
      if (step > 0) bySize[step].addAll([column + .5, row + .5]);
    }
    final paint = Paint()
      ..color = ink
      ..strokeCap = StrokeCap.square;
    for (final (step, points) in bySize.indexed) {
      if (points.isEmpty) continue;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(points),
        paint..strokeWidth = step / _steps * 1.02,
      );
    }
  }
}
