import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';

/// The services a person can connect, each with its own mark. The outlines
/// are the services' published artwork; see `assets/licenses/logos.txt`.
enum AccountLogo {
  discord(ground: Color(0xFF5865F2)),
  lastfm(ground: Color(0xFFD51007)),

  /// Only has a name written in white on red, set here on two lines.
  librefm(ground: Color(0xFFC2291C)),

  /// Two colours of its own, which ask for a plain ground.
  listenBrainz(ground: Colors.white);

  const AccountLogo({required this.ground});

  /// What the service sets its mark on.
  final Color ground;

  /// The lines of a mark that is a word.
  List<String> get words => this == librefm ? const ['LIBRE', '.FM'] : const [];

  // Artwork units: Discord and Last.fm fill a square of 24, ListenBrainz is
  // 25 wide and 28 high.
  static const _drawing = 24.0;
  static const _hexagon = Rect.fromLTRB(1, 1, 26, 29);

  static final Path _discord = Path()
    ..fillType = PathFillType.evenOdd
    ..moveTo(20.32, 4.37)
    ..cubicTo(18.76, 3.66, 17.12, 3.15, 15.43, 2.85)
    ..cubicTo(15.4, 2.85, 15.37, 2.86, 15.35, 2.89)
    ..cubicTo(15.14, 3.27, 14.91, 3.76, 14.75, 4.14)
    ..cubicTo(12.9, 3.86, 11.07, 3.86, 9.26, 4.14)
    ..cubicTo(9.09, 3.75, 8.85, 3.27, 8.64, 2.89)
    ..cubicTo(8.62, 2.86, 8.59, 2.85, 8.56, 2.85)
    ..cubicTo(6.87, 3.15, 5.23, 3.65, 3.68, 4.37)
    ..cubicTo(3.66, 4.38, 3.65, 4.39, 3.64, 4.4)
    ..cubicTo(.53, 9.05, -.32, 13.58, .1, 18.06)
    ..cubicTo(.1, 18.08, .11, 18.1, .13, 18.11)
    ..cubicTo(2.18, 19.62, 4.17, 20.54, 6.12, 21.14)
    ..cubicTo(6.15, 21.15, 6.19, 21.14, 6.21, 21.12)
    ..cubicTo(6.67, 20.49, 7.08, 19.82, 7.43, 19.12)
    ..cubicTo(7.44, 19.1, 7.44, 19.08, 7.44, 19.06)
    ..cubicTo(7.43, 19.04, 7.41, 19.02, 7.39, 19.02)
    ..cubicTo(6.74, 18.77, 6.12, 18.47, 5.52, 18.12)
    ..cubicTo(5.5, 18.11, 5.48, 18.09, 5.48, 18.06)
    ..cubicTo(5.48, 18.04, 5.49, 18.01, 5.51, 18)
    ..cubicTo(5.64, 17.9, 5.76, 17.8, 5.88, 17.7)
    ..cubicTo(5.91, 17.69, 5.94, 17.68, 5.96, 17.69)
    ..cubicTo(9.89, 19.49, 14.14, 19.49, 18.02, 17.69)
    ..cubicTo(18.05, 17.68, 18.08, 17.69, 18.1, 17.7)
    ..cubicTo(18.22, 17.8, 18.35, 17.9, 18.47, 18)
    ..cubicTo(18.49, 18.01, 18.51, 18.04, 18.5, 18.06)
    ..cubicTo(18.5, 18.09, 18.49, 18.11, 18.47, 18.12)
    ..cubicTo(17.87, 18.47, 17.24, 18.77, 16.59, 19.01)
    ..cubicTo(16.57, 19.02, 16.56, 19.04, 16.55, 19.06)
    ..cubicTo(16.54, 19.08, 16.54, 19.1, 16.55, 19.12)
    ..cubicTo(16.91, 19.82, 17.33, 20.48, 17.78, 21.11)
    ..cubicTo(17.8, 21.14, 17.83, 21.15, 17.86, 21.14)
    ..cubicTo(19.82, 20.54, 21.81, 19.62, 23.87, 18.11)
    ..cubicTo(23.88, 18.1, 23.89, 18.08, 23.9, 18.06)
    ..cubicTo(24.4, 12.88, 23.06, 8.38, 20.35, 4.4)
    ..cubicTo(20.34, 4.39, 20.33, 4.38, 20.32, 4.37)
    ..close()
    ..moveTo(8.02, 15.33)
    ..cubicTo(6.84, 15.33, 5.86, 14.25, 5.86, 12.91)
    ..cubicTo(5.86, 11.58, 6.82, 10.49, 8.02, 10.49)
    ..cubicTo(9.23, 10.49, 10.2, 11.59, 10.18, 12.91)
    ..cubicTo(10.18, 14.25, 9.22, 15.33, 8.02, 15.33)
    ..close()
    ..moveTo(15.99, 15.33)
    ..cubicTo(14.81, 15.33, 13.84, 14.25, 13.84, 12.91)
    ..cubicTo(13.84, 11.58, 14.79, 10.49, 15.99, 10.49)
    ..cubicTo(17.21, 10.49, 18.17, 11.59, 18.15, 12.91)
    ..cubicTo(18.15, 14.25, 17.21, 15.33, 15.99, 15.33)
    ..close();

  static final Path _lastfm = Path()
    ..moveTo(10.58, 17.21)
    ..lineTo(9.7, 14.82)
    ..cubicTo(9.7, 14.82, 8.27, 16.41, 6.13, 16.41)
    ..cubicTo(4.23, 16.41, 2.89, 14.76, 2.89, 12.12)
    ..cubicTo(2.89, 8.74, 4.59, 7.53, 6.27, 7.53)
    ..cubicTo(8.69, 7.53, 9.46, 9.1, 10.12, 11.11)
    ..lineTo(11, 13.86)
    ..cubicTo(11.88, 16.52, 13.53, 18.67, 18.28, 18.67)
    ..cubicTo(21.69, 18.67, 24, 17.62, 24, 14.87)
    ..cubicTo(24, 12.65, 22.73, 11.49, 20.37, 10.94)
    ..lineTo(18.61, 10.56)
    ..cubicTo(17.4, 10.28, 17.04, 9.79, 17.04, 8.96)
    ..cubicTo(17.04, 8.03, 17.79, 7.48, 19, 7.48)
    ..cubicTo(20.32, 7.48, 21.03, 7.97, 21.14, 9.16)
    ..lineTo(23.89, 8.83)
    ..cubicTo(23.67, 6.35, 21.97, 5.33, 19.16, 5.33)
    ..cubicTo(16.69, 5.33, 14.27, 6.27, 14.27, 9.27)
    ..cubicTo(14.27, 11.14, 15.17, 12.32, 17.46, 12.87)
    ..lineTo(19.33, 13.31)
    ..cubicTo(20.73, 13.64, 21.2, 14.21, 21.2, 15.01)
    ..cubicTo(21.2, 16.03, 20.21, 16.44, 18.34, 16.44)
    ..cubicTo(15.56, 16.44, 14.41, 14.98, 13.75, 12.98)
    ..lineTo(12.84, 10.23)
    ..cubicTo(11.68, 6.65, 9.84, 5.33, 6.19, 5.33)
    ..cubicTo(2.14, 5.33, 0, 7.89, 0, 12.23)
    ..cubicTo(0, 16.41, 2.14, 18.67, 5.99, 18.67)
    ..cubicTo(9.1, 18.67, 10.58, 17.21, 10.58, 17.21)
    ..close();

  static final Path _listenLeft = Path()
    ..addPolygon(const [
      Offset(13, 1),
      Offset(1, 8),
      Offset(1, 22),
      Offset(13, 29),
    ], true);

  static final Path _listenRight = Path()
    ..addPolygon(const [
      Offset(14, 1),
      Offset(26, 8),
      Offset(26, 22),
      Offset(14, 29),
    ], true);

  /// Paints the mark [size] wide or high around [center], all of it in [ink]
  /// where one is given. A mark of [words] paints nothing.
  void paint(Canvas canvas, Offset center, double size, {Color? ink}) {
    if (size <= 0 || words.isNotEmpty) return;
    final box = this == listenBrainz
        ? _hexagon
        : const Rect.fromLTWH(0, 0, _drawing, _drawing);
    Paint fill(Color color) => Paint()..color = ink ?? color;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(size / box.longestSide)
      ..translate(-box.center.dx, -box.center.dy);
    switch (this) {
      case discord:
        canvas.drawPath(_discord, fill(Colors.white));
      case lastfm:
        canvas.drawPath(_lastfm, fill(Colors.white));
      case listenBrainz:
        canvas
          ..drawPath(_listenLeft, fill(const Color(0xFF353070)))
          ..drawPath(_listenRight, fill(const Color(0xFFEB743B)));
      case librefm:
        break;
    }
    canvas.restore();
  }
}

/// A service's mark on its own colour, at the start of its row in Settings.
class AccountLogoTile extends StatelessWidget {
  const AccountLogoTile(this.logo, {super.key});

  final AccountLogo logo;

  static const double size = 40;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: context.tokens.borderRadiusCover,
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: logo.ground,
          child: logo.words.isEmpty
              ? CustomPaint(painter: _LogoPainter(logo))
              : _Words(logo.words),
        ),
      ),
    ),
  );
}

class _Words extends StatelessWidget {
  const _Words(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5),
    child: FittedBox(
      child: Text(
        lines.join('\n'),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          height: 1,
          letterSpacing: 0,
        ),
      ),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.logo);

  final AccountLogo logo;

  @override
  void paint(Canvas canvas, Size size) =>
      logo.paint(canvas, size.center(Offset.zero), size.shortestSide * .6);

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) => logo != oldDelegate.logo;
}
