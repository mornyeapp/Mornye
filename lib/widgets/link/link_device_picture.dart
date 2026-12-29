import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// One icon drawn on a canvas. It is laid out again only when its look
/// changes, so a device that turns for hours costs nothing here.
class LinkGlyph {
  final _painter = TextPainter(textDirection: TextDirection.ltr);
  (IconData, double, Color)? _last;

  void paint(Canvas canvas, IconData icon, Offset at, double size, Color ink) {
    final next = (icon, size, ink);
    if (_last != next) {
      _last = next;
      _painter
        ..text = TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: size,
            height: 1,
            color: ink,
          ),
        )
        ..layout();
    }
    _painter.paint(canvas, at - _painter.size.center(Offset.zero));
  }

  void dispose() => _painter.dispose();
}

/// A device's shape with its icon in it, as large as [size].
class LinkDeviceMark extends StatelessWidget {
  const LinkDeviceMark(
    this.look, {
    super.key,
    required this.size,
    this.isPhone = true,
  });

  final LinkDeviceLook look;
  final double size;
  final bool isPhone;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _MarkPainter(look),
      child: Icon(
        linkDeviceIcon(isPhone: isPhone),
        size: size * .5,
        color: look.ink,
      ),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.look);

  final LinkDeviceLook look;

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..translate(size.width / 2, size.height / 2)
    ..scale(size.shortestSide / 2)
    ..drawPath(look.shape.path, Paint()..color = look.color);

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => oldDelegate.look != look;
}

/// The cover of the song in a picture of devices. The old one stays until
/// the next can be drawn.
class LinkCoverArt {
  /// [keepsLast] holds the cover before this one too, until [dropLast].
  LinkCoverArt({this.keepsLast = false});

  final bool keepsLast;
  HomePlaceArt? _art;
  HomePlaceArt? _next;
  HomePlaceArt? _last;
  String? _source;

  ui.Image? get picture => _art?.picture;
  ui.Image? get lastPicture => _last?.picture;
  bool get isEmpty => _art == null && _next == null;

  /// Shows the cover at [source]; [onShown] hears when it is there.
  void load(BuildContext context, String? source, VoidCallback onShown) {
    if (source != null && source == _source && !isEmpty) return;
    _source = source;
    _next?.dispose();
    _next = null;
    if (source == null) {
      _art?.dispose();
      _art = null;
      dropLast();
      return;
    }
    final next = _next = HomePlaceArt(
      id: source,
      label: '',
      image: coverImageProvider(source, cacheWidth: 420),
      icon: Icons.music_note,
    );
    void take() {
      if (_next != next) return;
      dropLast();
      if (keepsLast) {
        _last = _art;
      } else {
        _art?.dispose();
      }
      _art = next;
      _next = null;
      onShown();
    }

    if (next.ready) return take();
    next.load(createLocalImageConfiguration(context), take);
  }

  void dropLast() {
    _last?.dispose();
    _last = null;
  }

  void dispose() {
    _art?.dispose();
    _next?.dispose();
    dropLast();
  }
}

/// [from] on its way to the shape [to]: 0 is the one and 1 the other.
SoftOutline linkShapeBetween(SoftShape from, SoftShape to, double along) =>
    along <= 0 || from == to
    ? from
    : along >= 1
    ? to
    : SoftRadii([
        for (final (i, radius) in from.radii.indexed)
          mix(radius, to.radii[i], smooth(along)),
      ]);

/// The middle square of [picture] in [room].
void paintLinkCover(
  Canvas canvas,
  ui.Image picture,
  Rect room, {
  double alpha = 1,
}) {
  final crop = math.min(picture.width, picture.height).toDouble();
  canvas.drawImageRect(
    picture,
    Rect.fromCenter(
      center: Offset(picture.width / 2, picture.height / 2),
      width: crop,
      height: crop,
    ),
    room,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(0, 0, 0, alpha),
  );
}
