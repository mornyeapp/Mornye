import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The colours a small computer window is drawn in, from one [ColorScheme].
@immutable
class SettingsWindowInk {
  SettingsWindowInk.of(ColorScheme scheme)
    : page = scheme.surface,
      chrome = scheme.surfaceContainer,
      player = scheme.surfaceContainerHigh,
      fill = scheme.surfaceContainerHighest,
      text = scheme.onSurface,
      quiet = scheme.onSurfaceVariant,
      chosen = scheme.secondaryContainer,
      onChosen = scheme.onSecondaryContainer,
      accent = scheme.primary,
      frame = scheme.outlineVariant;

  final Color page, chrome, player, fill, text, quiet;
  final Color chosen, onChosen, accent, frame;

  @override
  bool operator ==(Object other) =>
      other is SettingsWindowInk &&
      other.page == page &&
      other.chrome == chrome &&
      other.player == player &&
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
    player,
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

/// The page beside the navigation's panel, in window points.
const Rect settingsWindowPage = Rect.fromLTRB(220, 0, 1280, 800);

/// The player's island, over the foot of the page in its middle.
const Rect _island = Rect.fromLTWH(520, 718, 460, 64);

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
/// one: the navigation's round panel down its side with [tab] open, [page]
/// painted in window points beside it, and the player's island over its
/// foot, playing as [playing] nears 1.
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
  canvas.drawRRect(outer, _fill(ink.page));
  canvas.translate(bounds.left, bounds.top);
  canvas.scale(scale);
  if (rtl) {
    // The window reads from the right in a right-to-left UI.
    canvas.translate(settingsWindowSize.width, 0);
    canvas.scale(-1, 1);
  }
  canvas.save();
  canvas.clipRect(settingsWindowPage);
  page(canvas);
  canvas.restore();
  _navigation(canvas, ink, tab);
  _playerIsland(canvas, ink, playing.clamp(0, 1));
  canvas.restore();
  canvas.drawRRect(
    outer.deflate(0.75),
    Paint()
      ..color = ink.frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
}

/// The navigation's panel: the app's icon and name, its tabs, a playlist
/// under its heading, and the Store and the profile at its foot.
void _navigation(Canvas canvas, SettingsWindowInk ink, SettingsWindowTab? tab) {
  canvas.drawRRect(
    RRect.fromLTRBR(12, 12, 208, 788, const Radius.circular(36)),
    _fill(ink.chrome),
  );
  canvas.drawRRect(
    RRect.fromLTRBR(28, 28, 68, 68, const Radius.circular(12)),
    _fill(ink.accent),
  );
  _text(canvas, const Offset(84, 48), 74, ink.text, thickness: 18);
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

  item(112, 50, chosen: tab == SettingsWindowTab.home);
  item(172, 54, chosen: tab == SettingsWindowTab.library);
  item(232, 52, chosen: tab == SettingsWindowTab.search);
  _text(canvas, const Offset(44, 294), 50, ink.quiet);
  item(334, 72);
  item(692, 34);
  item(752, 54);
}

/// The player's island over the foot of the page: the cover, the song and
/// the transport, with its progress along the lower edge.
void _playerIsland(Canvas canvas, SettingsWindowInk ink, double playing) {
  final island = RRect.fromRectAndRadius(_island, const Radius.circular(22));
  canvas.drawRRect(island, _fill(ink.player));
  // An edge keeps it apart from the rows it floats over.
  canvas.drawRRect(
    island,
    Paint()
      ..color = ink.frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );
  canvas.drawRRect(
    RRect.fromLTRBR(530, 728, 574, 772, const Radius.circular(12)),
    _fill(Color.lerp(ink.fill, ink.accent, playing)!),
  );
  // Not playing, then the song's title over its artist.
  if (playing < 0.99) {
    _text(
      canvas,
      const Offset(594, 750),
      70,
      ink.quiet.withValues(alpha: 1 - playing),
    );
  }
  if (playing > 0.01) {
    _text(
      canvas,
      const Offset(594, 741),
      130,
      ink.text.withValues(alpha: playing),
      thickness: 14,
    );
    _text(
      canvas,
      const Offset(593, 761),
      76,
      ink.quiet.withValues(alpha: playing),
      thickness: 11,
    );
  }
  for (final left in const [806.0, 926.0]) {
    canvas.drawRRect(
      RRect.fromLTRBR(left, 728, left + 44, 772, const Radius.circular(14)),
      _fill(ink.chosen),
    );
  }
  canvas.drawRRect(
    RRect.fromLTRBR(858, 728, 918, 772, const Radius.circular(22)),
    _fill(Color.lerp(ink.chosen, ink.accent, playing)!),
  );
  if (playing > 0.01) {
    canvas.save();
    canvas.clipRRect(island);
    canvas.drawRect(
      Rect.fromLTWH(_island.left, _island.bottom - 5, 170 * playing, 5),
      _fill(ink.accent),
    );
    canvas.restore();
  }
}
