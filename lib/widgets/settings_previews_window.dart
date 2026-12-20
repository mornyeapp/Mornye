import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The colours a small computer window is drawn in, from one [ColorScheme].
@immutable
class SettingsWindowInk {
  SettingsWindowInk.of(ColorScheme scheme)
    : page = scheme.surface,
      chrome = scheme.surfaceContainer,
      fill = scheme.surfaceContainerHighest,
      text = scheme.onSurface,
      quiet = scheme.onSurfaceVariant,
      chosen = scheme.secondaryContainer,
      onChosen = scheme.onSecondaryContainer,
      accent = scheme.primary,
      frame = scheme.outlineVariant;

  final Color page, chrome, fill, text, quiet, chosen, onChosen, accent, frame;

  @override
  bool operator ==(Object other) =>
      other is SettingsWindowInk &&
      other.page == page &&
      other.chrome == chrome &&
      other.fill == fill &&
      other.text == text &&
      other.quiet == quiet &&
      other.chosen == chosen &&
      other.onChosen == onChosen &&
      other.accent == accent &&
      other.frame == frame;

  @override
  int get hashCode => Object.hash(
    page,
    chrome,
    fill,
    text,
    quiet,
    chosen,
    onChosen,
    accent,
    frame,
  );
}

/// A computer window in points. Drawings paint its screen in these and
/// scale it down whole, so its parts keep the app's proportions.
const Size settingsWindowSize = Size(1280, 800);

/// The page between the navigation and the player bar, in window points.
const Rect settingsWindowPage = Rect.fromLTRB(220, 0, 1280, 720);

/// Where a page's own content starts and ends across the window.
const double settingsWindowLeft = 236;
const double settingsWindowRight = 1264;

/// The navigation's tabs a drawing can show as the open one.
enum SettingsWindowTab { home, library, search }

/// The largest window that fits [size], in its middle.
Rect settingsWindowIn(Size size) {
  final height = math.min(
    size.height,
    size.width * settingsWindowSize.height / settingsWindowSize.width,
  );
  final width = height * settingsWindowSize.width / settingsWindowSize.height;
  return Rect.fromCenter(
    center: size.center(Offset.zero),
    width: width,
    height: height,
  );
}

Paint _fill(Color color, [double alpha = 1]) =>
    Paint()..color = color.withValues(alpha: color.a * alpha.clamp(0, 1));

/// A line of text, drawn as a rounded bar from [from].
void _text(
  Canvas canvas,
  Offset from,
  double length,
  Color color, {
  double thickness = 13,
}) => canvas.drawLine(
  from,
  from.translate(length, 0),
  Paint()
    ..color = color
    ..strokeCap = StrokeCap.round
    ..strokeWidth = thickness,
);

/// Paints a small computer window in [bounds] as the Material app fills
/// one: the navigation down its side with [tab] open, the player bar along
/// its foot, playing as [playing] nears 1, and [page] painted in window
/// points between them.
void paintSettingsWindow(
  Canvas canvas,
  Rect bounds,
  SettingsWindowInk ink, {
  required void Function(Canvas canvas) page,
  SettingsWindowTab? tab,
  double playing = 0,
  bool rtl = false,
}) {
  final scale = bounds.width / settingsWindowSize.width;
  final outer = RRect.fromRectAndRadius(
    bounds,
    Radius.circular(math.max(4, 14 * scale)),
  );
  canvas.save();
  canvas.clipRRect(outer);
  canvas.drawRRect(outer, _fill(ink.chrome));
  canvas.translate(bounds.left, bounds.top);
  canvas.scale(scale);
  if (rtl) {
    // The window reads from the right in a right-to-left UI.
    canvas.translate(settingsWindowSize.width, 0);
    canvas.scale(-1, 1);
  }
  canvas.drawRect(settingsWindowPage, _fill(ink.page));
  canvas.save();
  canvas.clipRect(settingsWindowPage);
  page(canvas);
  canvas.restore();
  _navigation(canvas, ink, tab);
  _playerBar(canvas, ink, playing.clamp(0, 1));
  canvas.restore();
  canvas.drawRRect(
    outer.deflate(0.75),
    Paint()
      ..color = ink.frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
}

/// The navigation: its tabs, the playlists under their heading, and the
/// Repo and Settings at its foot.
void _navigation(Canvas canvas, SettingsWindowInk ink, SettingsWindowTab? tab) {
  // The button that folds the navigation.
  for (final y in const [22.0, 34.0]) {
    _text(canvas, Offset(38, y), 18, ink.quiet, thickness: 4);
  }
  void item(double y, double label, {bool chosen = false}) {
    if (chosen) {
      canvas.drawRRect(
        RRect.fromLTRBR(20, y - 28, 200, y + 28, const Radius.circular(28)),
        _fill(ink.chosen),
      );
    }
    final color = chosen ? ink.onChosen : ink.quiet;
    canvas.drawRRect(
      RRect.fromLTRBR(37, y - 11, 59, y + 11, const Radius.circular(5)),
      _fill(color, 0.85),
    );
    _text(canvas, Offset(70, y), label, color, thickness: 14);
  }

  item(92, 50, chosen: tab == SettingsWindowTab.home);
  item(156, 54, chosen: tab == SettingsWindowTab.library);
  item(220, 52, chosen: tab == SettingsWindowTab.search);
  _text(canvas, const Offset(38, 282), 50, ink.quiet);
  item(322, 72);
  item(612, 34);
  item(676, 54);
}

/// The player bar: the song, the transport over its progress, and the
/// panel buttons at the end.
void _playerBar(Canvas canvas, SettingsWindowInk ink, double playing) {
  canvas.drawRRect(
    RRect.fromLTRBR(12, 732, 68, 788, const Radius.circular(10)),
    _fill(Color.lerp(ink.fill, ink.accent, playing)!),
  );
  // Not playing, then the song's title over its artist.
  if (playing < 0.99) {
    _text(
      canvas,
      const Offset(84, 760),
      70,
      ink.quiet.withValues(alpha: 1 - playing),
    );
  }
  if (playing > 0.01) {
    _text(
      canvas,
      const Offset(84, 750),
      120,
      ink.text.withValues(alpha: playing),
      thickness: 14,
    );
    _text(
      canvas,
      const Offset(84, 770),
      76,
      ink.quiet.withValues(alpha: playing),
      thickness: 11,
    );
  }
  for (final (left, width) in const [(552.0, 48.0), (680.0, 48.0)]) {
    canvas.drawRRect(
      RRect.fromLTRBR(left, 728, left + width, 768, const Radius.circular(14)),
      _fill(ink.fill, 0.7),
    );
  }
  canvas.drawRRect(
    RRect.fromLTRBR(608, 728, 672, 768, const Radius.circular(20)),
    _fill(Color.lerp(ink.fill, ink.chosen, playing)!),
  );
  for (final x in const [512.0, 768.0]) {
    canvas.drawCircle(Offset(x, 748), 7, _fill(ink.quiet, 0.7));
  }
  _text(
    canvas,
    const Offset(446, 784),
    386,
    ink.quiet.withValues(alpha: 0.35),
    thickness: 4,
  );
  if (playing > 0.01) {
    _text(
      canvas,
      const Offset(446, 784),
      150 * playing,
      ink.accent,
      thickness: 4,
    );
  }
  for (var index = 0; index < 5; index++) {
    final left = 1040.0 + index * 46;
    canvas.drawRRect(
      RRect.fromLTRBR(left, 740, left + 44, 780, const Radius.circular(12)),
      _fill(ink.fill, 0.7),
    );
  }
}
