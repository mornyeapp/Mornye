import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EShapeClipper;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_window.dart';

/// A rounded bar standing in for a line of text.
class _Line extends StatelessWidget {
  const _Line({required this.width, required this.color, this.height = 6});

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(height / 2),
    ),
  );
}

/// Text that slides its old value up and out as the new one comes in, on
/// the preview spring.
class _SwapText extends StatefulWidget {
  const _SwapText(this.text, {required this.style});

  final String text;
  final TextStyle? style;

  @override
  State<_SwapText> createState() => _SwapTextState();
}

class _SwapTextState extends State<_SwapText> {
  String? _previous;
  int _generation = 0;

  @override
  void didUpdateWidget(_SwapText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _previous = oldWidget.text;
      _generation++;
    }
  }

  Text _text(String value) => Text(
    value,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.fade,
    style: widget.style,
  );

  @override
  Widget build(BuildContext context) => SettingsPreviewMotion<double>(
    value: _generation.toDouble(),
    lerp: (a, b, t) => lerpDouble(a, b, t)!,
    builder: (context, value) {
      final shown = (1 - (_generation - value)).clamp(0.0, 1.0);
      final previous = _previous;
      return Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          if (previous != null && shown < 1)
            Opacity(
              opacity: 1 - shown,
              child: Transform.translate(
                offset: Offset(0, -6 * shown),
                child: _text(previous),
              ),
            ),
          Opacity(
            opacity: previous == null ? 1 : shown,
            child: Transform.translate(
              offset: Offset(0, previous == null ? 0 : 6 * (1 - shown)),
              child: _text(widget.text),
            ),
          ),
        ],
      );
    },
  );
}

/// A song row's placeholder cover, as the Library draws one without art.
class _Thumb extends StatelessWidget {
  const _Thumb();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: _thumb,
      height: _thumb,
      decoration: BoxDecoration(
        color: _thumbFill(context),
        // The row cover's 10 dp corner on 52 dp, at this size.
        borderRadius: BorderRadius.circular(_thumb * 10 / 52),
      ),
      child: AppIcon(
        Icons.music_note,
        size: _thumb * 0.5,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}

// The Library's boxed rows at about 0.6 of their size: a row's height, the
// gap between two, their corners and the cover at their start.
const _rowHeight = 40.0;
const _rowGap = 2.0;
const _rowOuter = Radius.circular(12);
const _rowInner = Radius.circular(3);
const _thumb = 28.0;

/// The height of a drawing of two boxed rows.
const _twoRows = _rowHeight * 2 + _rowGap;

/// A boxed row's fill: one step above the group, as a row on its page.
Color _rowFill(BuildContext context) => Color.alphaBlend(
  settingsGroupOverlay(context),
  settingsGroupColor(context),
);

/// A placeholder cover's fill, a step off its row as the Library's are.
Color _thumbFill(BuildContext context) => Color.alphaBlend(
  Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.07),
  _rowFill(context),
);

/// The corners of row [index] of [count] in a connected list.
BorderRadius _rowRadius(int index, int count) => BorderRadius.vertical(
  top: index == 0 ? _rowOuter : _rowInner,
  bottom: index == count - 1 ? _rowOuter : _rowInner,
);

/// [rows] as a connected list of boxed rows, each laid out between its
/// cover and its end control.
class _Rows extends StatelessWidget {
  const _Rows(this.rows);

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (index, row) in rows.indexed) ...[
        if (index > 0) const SizedBox(height: _rowGap),
        Container(
          height: _rowHeight,
          padding: _rowPadding,
          decoration: BoxDecoration(
            color: _rowFill(context),
            borderRadius: _rowRadius(index, rows.length),
          ),
          child: row,
        ),
      ],
    ],
  );
}

const _rowPadding = EdgeInsetsDirectional.fromSTEB(6, 0, 7, 0);

/// A row's title, and the quieter line under it.
Widget _titleLine(BuildContext context, double width) => _Line(
  width: width,
  height: 7,
  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.72),
);

Widget _subLine(BuildContext context, double width) => _Line(
  width: width,
  height: 5,
  color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
);

/// The tonal play button a Library song row ends with.
class _PlayDot extends StatelessWidget {
  const _PlayDot();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        shape: BoxShape.circle,
      ),
      child: AppIcon(
        Icons.play_arrow,
        size: 16,
        color: colorScheme.onSecondaryContainer,
      ),
    );
  }
}

/// The Library pages a phone opens on, in the order of its chips.
const libraryPreviewPages = [
  'all',
  'albums',
  'artists',
  'genres',
  'playlists',
  'folders',
];

/// The Library tab as it opens, on a small phone: its chips with the chosen
/// one filled and that page below, sliding across as the pager does. [view]
/// is a Library view, `singles` included; pass the last used one for "Last
/// used".
class LibraryOpenViewPreview extends StatelessWidget with SettingsMockup {
  const LibraryOpenViewPreview({super.key, required this.view});

  final String view;

  static const height = _phoneHeight;

  // A lone phone elsewhere; only the computer's window grows.
  @override
  bool get scalesOnWide => isDesktopPlatform;

  @override
  Widget build(BuildContext context) {
    final page = math.max(
      0,
      libraryPreviewPages.indexOf(view == 'singles' ? 'albums' : view),
    );
    final ink = _ScreenInk.of(context);
    return SettingsPreviewMotion<Offset>(
      value: Offset(page.toDouble(), view == 'singles' ? 1 : 0),
      lerp: (a, b, t) => Offset.lerp(a, b, t)!,
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _LibraryViewPainter(
          page: value.dx,
          singles: value.dy,
          rtl: Directionality.of(context) == TextDirection.rtl,
          ink: ink,
          window: _windowInkOf(context),
        ),
      ),
    );
  }
}

/// A computer's colours for its window drawings, or null on a phone.
SettingsWindowInk? _windowInkOf(BuildContext context) => isDesktopPlatform
    ? SettingsWindowInk.of(Theme.of(context).colorScheme)
    : null;

class _LibraryViewPainter extends CustomPainter {
  _LibraryViewPainter({
    required this.page,
    required this.singles,
    required this.rtl,
    required this.ink,
    this.window,
  });

  final double page;
  final double singles;
  final bool rtl;
  final _ScreenInk ink;

  /// A computer draws its window in place of a phone.
  final SettingsWindowInk? window;

  @override
  void paint(Canvas canvas, Size size) {
    if (window case final window?) {
      paintSettingsWindow(
        canvas,
        settingsWindowIn(size),
        window,
        tab: SettingsWindowTab.library,
        rtl: rtl,
        page: (canvas) =>
            _windowLibrary(canvas, ink, page: page, singles: singles),
      );
      return;
    }
    final scale = size.height / _screen.height;
    final origin = Offset((size.width - _screen.width * scale) / 2, 0);
    _paintPhone(canvas, origin, scale, ink, rtl: rtl, (canvas) {
      _libraryTop(canvas, ink, chip: page);
      _libraryPages(canvas, ink, page: page, singles: singles);
      _chrome(canvas, ink);
    });
  }

  @override
  bool shouldRepaint(_LibraryViewPainter old) =>
      old.page != page ||
      old.singles != singles ||
      old.rtl != rtl ||
      old.window != window ||
      !old.ink.same(ink);
}

// A computer window's Library, in window points: the page starts at
// settingsWindowLeft and runs to settingsWindowRight.
const double _windowWidth = settingsWindowRight - settingsWindowLeft;

/// The Library tab in a computer window: its title, the chips with [page]
/// chosen, and that page below, sliding across as the pager does.
void _windowLibrary(
  Canvas canvas,
  _ScreenInk ink, {
  required double page,
  double singles = 0,
  int? current,
}) {
  _textBar(canvas, 246, 74, 92, 30, ink.soft(ink.text, 0.85));
  const widths = [72.0, 82.0, 76.0, 80.0, 84.0, 80.0];
  Rect chip(int index) {
    var left = settingsWindowLeft;
    for (var i = 0; i < index; i++) {
      left += widths[i] + 8;
    }
    return Rect.fromLTWH(left, 120, widths[index], 40);
  }

  for (var index = 0; index < widths.length; index++) {
    final rect = chip(index);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(20)),
      _fill(ink.group),
    );
    _textBar(
      canvas,
      rect.left + 18,
      rect.center.dy,
      rect.width - 36,
      11,
      ink.soft(ink.quiet, 0.45),
    );
  }
  final from = page.floor().clamp(0, widths.length - 1);
  final to = page.ceil().clamp(0, widths.length - 1);
  final picked = Rect.lerp(chip(from), chip(to), page - from)!;
  canvas.drawRRect(
    RRect.fromRectAndRadius(picked, const Radius.circular(20)),
    _fill(ink.button),
  );
  _textBar(
    canvas,
    picked.left + 18,
    picked.center.dy,
    picked.width - 36,
    11,
    ink.soft(ink.onButton, 0.85),
  );

  canvas.save();
  canvas.clipRect(Rect.fromLTRB(settingsWindowPage.left, 168, 1280, 720));
  const shiftBy = 1060.0;
  for (var index = 0; index < libraryPreviewPages.length; index++) {
    final shift = (index - page) * shiftBy;
    if (shift.abs() >= shiftBy) continue;
    canvas.save();
    canvas.translate(shift, 0);
    switch (libraryPreviewPages[index]) {
      case 'albums':
        _windowCovers(canvas, ink, top: 236, singles: singles);
      case 'artists':
        _windowRows(canvas, ink, leading: _Leading.artist);
      case 'genres':
        _windowRows(canvas, ink, leading: _Leading.genre);
      case 'playlists':
        _windowCovers(canvas, ink, top: 236);
      case 'folders':
        _windowRows(canvas, ink, leading: _Leading.folder);
      default:
        _windowSongs(canvas, ink, current: current);
    }
    canvas.restore();
  }
  canvas.restore();
}

/// A page's count at its start and its tool buttons at its end.
void _windowToolbar(Canvas canvas, _ScreenInk ink, int boxes) {
  _textBar(canvas, 248, 200, 62, 12, ink.soft(ink.quiet, 0.6));
  for (var index = 0; index < boxes; index++) {
    final right = settingsWindowRight - index * 51;
    canvas.drawRRect(
      RRect.fromLTRBR(right - 48, 178, right, 222, const Radius.circular(16)),
      _fill(ink.group),
    );
  }
}

/// A boxed row across the page, with its rounded ends.
RRect _windowRow(double top, {required bool first}) {
  final outer = Radius.circular(first ? 20 : 4);
  return RRect.fromRectAndCorners(
    Rect.fromLTWH(settingsWindowLeft, top, _windowWidth, 68),
    topLeft: outer,
    topRight: outer,
    bottomLeft: const Radius.circular(4),
    bottomRight: const Radius.circular(4),
  );
}

/// Songs as boxed rows; row [current] is the song playing, lit.
void _windowSongs(Canvas canvas, _ScreenInk ink, {int? current}) {
  _windowToolbar(canvas, ink, 3);
  for (var row = 0; row < 7; row++) {
    final top = 236 + row * 71.0;
    final lit = row == current;
    canvas.drawRRect(
      _windowRow(top, first: row == 0),
      _fill(lit ? ink.lit : ink.group),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(settingsWindowLeft + 12, top + 8, 52, 52),
        const Radius.circular(10),
      ),
      _fill(lit ? ink.accent : ink.thumb),
    );
    _windowRowText(canvas, ink, top, row);
    canvas.drawCircle(
      Offset(settingsWindowRight - 36, top + 34),
      24,
      _fill(ink.button),
    );
  }
}

void _windowRowText(Canvas canvas, _ScreenInk ink, double top, int row) {
  _textBar(
    canvas,
    settingsWindowLeft + 80,
    top + 24,
    const [210.0, 168.0, 240.0, 190.0, 226.0, 156.0, 232.0][row % 7],
    15,
    ink.soft(ink.text, 0.72),
  );
  _textBar(
    canvas,
    settingsWindowLeft + 80,
    top + 46,
    const [130.0, 168.0, 112.0, 150.0][row % 4],
    11,
    ink.soft(ink.quiet, 0.45),
  );
}

/// Artists, genres or folders as boxed rows with their leading shapes.
void _windowRows(Canvas canvas, _ScreenInk ink, {required _Leading leading}) {
  _windowToolbar(canvas, ink, 2);
  for (var row = 0; row < 7; row++) {
    final top = 236 + row * 71.0;
    canvas.drawRRect(_windowRow(top, first: row == 0), _fill(ink.group));
    _leadingGlyph(
      canvas,
      ink,
      Rect.fromLTWH(settingsWindowLeft + 12, top + 8, 52, 52),
      leading,
    );
    _windowRowText(canvas, ink, top, row);
  }
}

/// Covers in a grid across the page, each with its title under it. Albums
/// have their own two chips, [singles] of the way to Singles.
void _windowCovers(
  Canvas canvas,
  _ScreenInk ink, {
  required double top,
  double? singles,
}) {
  if (singles != null) {
    const subs = [
      Rect.fromLTWH(settingsWindowLeft, 180, 82, 36),
      Rect.fromLTWH(settingsWindowLeft + 90, 180, 76, 36),
    ];
    for (final rect in subs) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(18)),
        _fill(ink.group),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.lerp(subs[0], subs[1], singles)!,
        const Radius.circular(18),
      ),
      _fill(ink.button),
    );
  } else {
    _windowToolbar(canvas, ink, 1);
  }
  const side = 194.0;
  for (var index = 0; index < 10; index++) {
    final rect = Rect.fromLTWH(
      settingsWindowLeft + index % 5 * (side + 14.5),
      top + index ~/ 5 * (side + 56),
      side,
      side,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(16)),
      _fill(index.isEven ? ink.group : ink.thumb),
    );
    _textBar(
      canvas,
      rect.left + 2,
      rect.bottom + 20,
      const [120.0, 96.0, 132.0, 86.0, 110.0][index % 5],
      13,
      ink.soft(ink.text, 0.72),
    );
  }
}

/// A song's details page in a computer window: the cover beside its title,
/// artist and album with the Play button, then its tags in boxed rows.
void _windowDetails(Canvas canvas, _ScreenInk ink) {
  canvas.drawCircle(const Offset(256, 28), 20, _fill(ink.group));
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(settingsWindowLeft, 64, 236, 236),
      const Radius.circular(24),
    ),
    _fill(ink.lit),
  );
  const x = settingsWindowLeft + 268;
  for (final (y, width, thickness, color) in [
    (110.0, 260.0, 28.0, ink.soft(ink.text, 0.85)),
    (148.0, 170.0, 16.0, ink.soft(ink.quiet, 0.7)),
    (174.0, 110.0, 13.0, ink.soft(ink.quiet, 0.5)),
  ]) {
    _textBar(canvas, x, y, width, thickness, color);
  }
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(x, 228, 168, 48),
      const Radius.circular(24),
    ),
    _fill(ink.accent),
  );
  canvas.drawPath(
    Path()
      ..moveTo(x + 56, 242)
      ..lineTo(x + 70, 252)
      ..lineTo(x + 56, 262)
      ..close(),
    _fill(ink.onAccent),
  );
  _textBar(canvas, x + 80, 252, 30, 11, ink.onAccent);
  for (final dx in const [200.0, 256.0]) {
    canvas.drawCircle(Offset(x + dx, 252), 24, _fill(ink.group));
  }
  for (var row = 0; row < 7; row++) {
    final top = 332 + row * 53.0;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(settingsWindowLeft, top, _windowWidth, 50),
        topLeft: Radius.circular(row == 0 ? 20 : 4),
        topRight: Radius.circular(row == 0 ? 20 : 4),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      ),
      _fill(ink.group),
    );
    _textBar(
      canvas,
      settingsWindowLeft + 20,
      top + 25,
      const [62.0, 46.0, 52.0, 80.0, 70.0][row % 5],
      11,
      ink.soft(ink.quiet, 0.6),
    );
    _textBar(
      canvas,
      settingsWindowLeft + 200,
      top + 25,
      const [180.0, 210.0, 150.0, 40.0, 46.0][row % 5],
      13,
      ink.soft(ink.text, 0.72),
    );
  }
}

// A phone at the size every drawing here shows one, and the screen it
// draws, in the dp of a 393 dp wide phone.
const _phoneHeight = 136.0;
const _screen = Size(393, 851);

/// The colours a small copy of the app paints with.
class _ScreenInk {
  _ScreenInk.of(BuildContext context)
    : this._(Theme.of(context).colorScheme, settingsGroupColor(context));

  _ScreenInk._(ColorScheme scheme, this.group)
    : page = scheme.surface,
      frame = scheme.outlineVariant,
      thumb = scheme.surfaceContainerHighest,
      chrome = scheme.surfaceContainerHigh,
      text = scheme.onSurface,
      quiet = scheme.onSurfaceVariant,
      button = scheme.secondaryContainer,
      onButton = scheme.onSecondaryContainer,
      accent = scheme.primary,
      onAccent = scheme.onPrimary,
      lit = scheme.primaryContainer;

  final Color page, group, frame, thumb, chrome, text, quiet;
  final Color button, onButton, accent, onAccent, lit;

  List<Color> get _all => [
    page,
    group,
    frame,
    thumb,
    chrome,
    text,
    quiet,
    button,
    onButton,
    accent,
    onAccent,
    lit,
  ];

  bool same(_ScreenInk other) {
    final mine = _all;
    final theirs = other._all;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  Color soft(Color color, double alpha) =>
      color.withValues(alpha: color.a * alpha);
}

Paint _fill(Color color) => Paint()..color = color;

Paint _pen(Color color, double width) => Paint()
  ..color = color
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..style = PaintingStyle.stroke;

/// A line of text, drawn as a rounded bar from [x] at the height [y].
void _textBar(
  Canvas canvas,
  double x,
  double y,
  double width,
  double thickness,
  Color color,
) =>
    canvas.drawLine(Offset(x, y), Offset(x + width, y), _pen(color, thickness));

/// Paints a phone of [scale] at [origin], outlined, with [screen] drawing
/// its content in the phone's own dp.
void _paintPhone(
  Canvas canvas,
  Offset origin,
  double scale,
  _ScreenInk ink,
  void Function(Canvas canvas) screen, {
  required bool rtl,
  Color? frame,
  double emphasis = 1,
}) {
  final rect = origin & (_screen * scale);
  final outer = RRect.fromRectAndRadius(rect, Radius.circular(44 * scale));
  canvas.saveLayer(
    rect.inflate(2),
    Paint()..color = Color.fromRGBO(0, 0, 0, emphasis),
  );
  canvas.drawRRect(outer, _fill(ink.page));
  canvas.clipRRect(outer);
  canvas.translate(origin.dx, origin.dy);
  canvas.scale(scale);
  if (rtl) {
    // The screen reads from the right in a right-to-left UI.
    canvas.translate(_screen.width, 0);
    canvas.scale(-1, 1);
  }
  screen(canvas);
  canvas.restore();
  canvas.drawRRect(outer.deflate(0.75), _pen(frame ?? ink.frame, 1.5));
}

// The Library's chips, by the length of their English labels.
const _chipWidths = [74.0, 82.0, 76.0, 80.0, 92.0, 86.0];

Rect _chipRect(int index) {
  var left = 16.0;
  for (var i = 0; i < index; i++) {
    left += _chipWidths[i] + 8;
  }
  return Rect.fromLTWH(left, 200, _chipWidths[index], 40);
}

/// The Library's title, search field and chips, with [chip] chosen and the
/// chips scrolled so it shows.
void _libraryTop(Canvas canvas, _ScreenInk ink, {required double chip}) {
  _textBar(canvas, 24, 84, 112, 26, ink.soft(ink.text, 0.85));
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(16, 130, 361, 56),
      const Radius.circular(28),
    ),
    _fill(ink.group),
  );
  canvas.drawCircle(const Offset(42, 156), 8, _pen(ink.quiet, 3.5));
  canvas.drawLine(
    const Offset(48, 162),
    const Offset(55, 169),
    _pen(ink.quiet, 3.5),
  );
  _textBar(canvas, 72, 158, 150, 13, ink.soft(ink.quiet, 0.4));

  final from = chip.floor().clamp(0, _chipWidths.length - 1);
  final to = chip.ceil().clamp(0, _chipWidths.length - 1);
  double scrolled(int index) =>
      math.max(0, _chipRect(index).right + 16 - _screen.width);
  final offset = lerpDouble(scrolled(from), scrolled(to), chip - from)!;
  canvas.save();
  canvas.translate(-offset, 0);
  for (var index = 0; index < _chipWidths.length; index++) {
    final rect = _chipRect(index);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(20)),
      _fill(ink.group),
    );
    _textBar(
      canvas,
      rect.left + 18,
      rect.center.dy,
      rect.width - 36,
      11,
      ink.soft(ink.quiet, 0.45),
    );
  }
  final picked = Rect.lerp(_chipRect(from), _chipRect(to), chip - from)!;
  canvas.drawRRect(
    RRect.fromRectAndRadius(picked, const Radius.circular(20)),
    _fill(ink.button),
  );
  _textBar(
    canvas,
    picked.left + 18,
    picked.center.dy,
    picked.width - 36,
    11,
    ink.soft(ink.onButton, 0.85),
  );
  canvas.restore();
}

/// Every Library page side by side under the chips, [page] in view.
void _libraryPages(
  Canvas canvas,
  _ScreenInk ink, {
  required double page,
  required double singles,
}) {
  canvas.save();
  canvas.clipRect(Rect.fromLTRB(0, 246, _screen.width, _screen.height));
  for (var index = 0; index < libraryPreviewPages.length; index++) {
    final shift = (index - page) * _screen.width;
    if (shift.abs() >= _screen.width) continue;
    canvas.save();
    canvas.translate(shift, 0);
    switch (libraryPreviewPages[index]) {
      case 'albums':
        _albumsPage(canvas, ink, singles: singles);
      case 'artists':
        _headedRows(canvas, ink, _Leading.artist);
      case 'genres':
        _headedRows(canvas, ink, _Leading.genre);
      case 'playlists':
        _playlistsPage(canvas, ink);
      case 'folders':
        _folderRows(canvas, ink);
      default:
        _songsPage(canvas, ink);
    }
    canvas.restore();
  }
  canvas.restore();
}

/// A page's count and its connected tool buttons, [boxes] of them.
void _toolbar(Canvas canvas, _ScreenInk ink, double top, int boxes) {
  _textBar(canvas, 16, top + 22, 62, 12, ink.soft(ink.quiet, 0.6));
  const width = 48.0;
  const gap = 3.0;
  var left = _screen.width - 16 - boxes * width - (boxes - 1) * gap;
  for (var index = 0; index < boxes; index++) {
    const outer = Radius.circular(22);
    const inner = Radius.circular(6);
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(left, top, width, 44),
        topLeft: index == 0 ? outer : inner,
        bottomLeft: index == 0 ? outer : inner,
        topRight: index == boxes - 1 ? outer : inner,
        bottomRight: index == boxes - 1 ? outer : inner,
      ),
      _fill(ink.group),
    );
    _textBar(canvas, left + 16, top + 22, 16, 4, ink.quiet);
    left += width + gap;
  }
}

/// A boxed row of a connected list, with its rounded ends.
RRect _listRow(double top, {required bool first, bool last = false}) {
  const outer = Radius.circular(20);
  const inner = Radius.circular(4);
  return RRect.fromRectAndCorners(
    Rect.fromLTWH(16, top, 361, 68),
    topLeft: first ? outer : inner,
    topRight: first ? outer : inner,
    bottomLeft: last ? outer : inner,
    bottomRight: last ? outer : inner,
  );
}

/// A row's title and the quieter line under it, after its cover.
void _rowText(Canvas canvas, _ScreenInk ink, double top, int row) {
  _textBar(
    canvas,
    93,
    top + 24,
    const [150.0, 118.0, 170.0, 134.0, 156.0, 110.0, 162.0][row % 7],
    15,
    ink.soft(ink.text, 0.72),
  );
  _textBar(
    canvas,
    93,
    top + 46,
    const [100.0, 128.0, 88.0, 116.0][row % 4],
    11,
    ink.soft(ink.quiet, 0.45),
  );
}

/// The Songs page: its tools, a date and song rows. Row [current] is the
/// song playing, lit and paused from its button.
void _songsPage(Canvas canvas, _ScreenInk ink, {int? current}) {
  _toolbar(canvas, ink, 254, 3);
  _textBar(canvas, 28, 335, 110, 12, ink.soft(ink.text, 0.55));
  for (var row = 0; 354 + row * 71.0 < _screen.height; row++) {
    final top = 354 + row * 71.0;
    final lit = row == current;
    canvas.drawRRect(
      _listRow(top, first: row == 0),
      _fill(lit ? ink.lit : ink.group),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(28, top + 8, 52, 52),
        const Radius.circular(10),
      ),
      _fill(lit ? ink.accent : ink.thumb),
    );
    _rowText(canvas, ink, top, row);
    final button = Offset(_screen.width - 16 - 12 - 24, top + 34);
    canvas.drawCircle(button, 24, _fill(ink.button));
    if (lit) {
      for (final dx in const [-5.0, 5.0]) {
        canvas.drawLine(
          button.translate(dx, -8),
          button.translate(dx, 8),
          _pen(ink.onButton, 6),
        );
      }
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(button.dx - 6, button.dy - 10)
          ..lineTo(button.dx + 10, button.dy)
          ..lineTo(button.dx - 6, button.dy + 10)
          ..close(),
        _fill(ink.onButton),
      );
    }
  }
}

/// Albums and Singles under their own two chips, then the covers, two
/// to a row.
void _albumsPage(Canvas canvas, _ScreenInk ink, {required double singles}) {
  const subs = [
    Rect.fromLTWH(16, 254, 82, 36),
    Rect.fromLTWH(106, 254, 76, 36),
  ];
  for (final rect in subs) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(18)),
      _fill(ink.group),
    );
  }
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.lerp(subs[0], subs[1], singles)!,
      const Radius.circular(18),
    ),
    _fill(ink.button),
  );
  _toolbar(canvas, ink, 302, 2);
  _covers(canvas, ink, 358, (canvas, center, index) {
    canvas.drawCircle(center, 22, _fill(ink.soft(ink.quiet, 0.6)));
    canvas.drawCircle(center, 6, _fill(ink.group));
  });
}

/// Square covers two to a row from [top], each with its title and a line
/// under it, and [glyph] in its middle.
void _covers(
  Canvas canvas,
  _ScreenInk ink,
  double top,
  void Function(Canvas canvas, Offset center, int index) glyph,
) {
  const side = 174.5;
  for (var index = 0; index < 4; index++) {
    final rect = Rect.fromLTWH(
      16 + index % 2 * (side + 12),
      top + index ~/ 2 * (side + 62),
      side,
      side,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(16)),
      _fill(ink.group),
    );
    glyph(canvas, rect.center, index);
    _textBar(
      canvas,
      rect.left + 2,
      rect.bottom + 20,
      const [110.0, 96.0, 120.0, 86.0][index],
      13,
      ink.soft(ink.text, 0.72),
    );
    _textBar(
      canvas,
      rect.left + 2,
      rect.bottom + 40,
      60,
      10,
      ink.soft(ink.quiet, 0.45),
    );
  }
}

/// Saved songs, Loved and two playlists as cards, after the count and the
/// new playlist button.
void _playlistsPage(Canvas canvas, _ScreenInk ink) {
  _textBar(canvas, 16, 276, 62, 12, ink.soft(ink.quiet, 0.6));
  const add = Offset(377 - 24, 276);
  canvas.drawCircle(add, 24, _fill(ink.group));
  _textBar(canvas, add.dx - 8, add.dy, 16, 4, ink.quiet);
  canvas.drawLine(
    add.translate(0, -8),
    add.translate(0, 8),
    _pen(ink.quiet, 4),
  );
  _covers(canvas, ink, 306, (canvas, center, index) {
    switch (index) {
      case 0:
        canvas.drawCircle(center, 18, _pen(ink.accent, 4));
        _textBar(canvas, center.dx - 8, center.dy, 16, 4, ink.accent);
        canvas.drawLine(
          center.translate(0, -8),
          center.translate(0, 8),
          _pen(ink.accent, 4),
        );
      case 1:
        // A heart from two rounded lobes and a point.
        canvas.drawPath(
          Path()
            ..moveTo(center.dx, center.dy + 16)
            ..cubicTo(
              center.dx - 30,
              center.dy - 4,
              center.dx - 12,
              center.dy - 22,
              center.dx,
              center.dy - 8,
            )
            ..cubicTo(
              center.dx + 12,
              center.dy - 22,
              center.dx + 30,
              center.dy - 4,
              center.dx,
              center.dy + 16,
            )
            ..close(),
          _fill(ink.accent),
        );
      default:
        for (var line = 0; line < 3; line++) {
          _textBar(
            canvas,
            center.dx - 16,
            center.dy - 10 + line * 10,
            line == 2 ? 14 : 28,
            5,
            ink.soft(ink.quiet, 0.8),
          );
        }
    }
  });
}

/// Rows under letter headings, as Artists and Genres list them.
void _headedRows(Canvas canvas, _ScreenInk ink, _Leading leading) {
  for (var row = 0; 270 + row * 122.0 < _screen.height; row++) {
    final top = 270 + row * 122.0;
    _textBar(canvas, 32, top + 12, 6, 13, ink.soft(ink.text, 0.6));
    final box = top + 30;
    canvas.drawRRect(_listRow(box, first: true, last: true), _fill(ink.group));
    _leadingGlyph(canvas, ink, Rect.fromLTWH(28, box + 8, 52, 52), leading);
    _rowText(canvas, ink, box, row);
    _chevron(canvas, ink, box);
  }
}

/// Folders as one connected list, each opening its own page.
void _folderRows(Canvas canvas, _ScreenInk ink) {
  for (var row = 0; 254 + row * 71.0 < _screen.height; row++) {
    final top = 254 + row * 71.0;
    canvas.drawRRect(_listRow(top, first: row == 0), _fill(ink.group));
    _leadingGlyph(
      canvas,
      ink,
      Rect.fromLTWH(28, top + 8, 52, 52),
      _Leading.folder,
    );
    _rowText(canvas, ink, top, row);
    _chevron(canvas, ink, top);
  }
}

void _chevron(Canvas canvas, _ScreenInk ink, double top) {
  const x = 377 - 28.0;
  canvas.drawPath(
    Path()
      ..moveTo(x - 4, top + 27)
      ..lineTo(x + 3, top + 34)
      ..lineTo(x - 4, top + 41),
    _pen(ink.quiet, 3.5),
  );
}

void _leadingGlyph(Canvas canvas, _ScreenInk ink, Rect box, _Leading leading) {
  final fill = _fill(ink.thumb);
  final mark = ink.soft(ink.quiet, 0.75);
  switch (leading) {
    case _Leading.artist:
      canvas.drawPath(
        M3EShapeClipper(AppShapes.artist).getClip(box.size).shift(box.topLeft),
        fill,
      );
      canvas.drawCircle(box.center.translate(0, -6), 7, _fill(mark));
      canvas.drawArc(
        Rect.fromCenter(
          center: box.center.translate(0, 14),
          width: 26,
          height: 20,
        ),
        math.pi,
        math.pi,
        true,
        _fill(mark),
      );
    case _Leading.genre:
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(10)),
        fill,
      );
      canvas.drawCircle(box.center.translate(-6, 6), 5, _pen(mark, 3));
      canvas.drawRect(
        Rect.fromCenter(
          center: box.center.translate(7, 6),
          width: 10,
          height: 10,
        ),
        _pen(mark, 3),
      );
      canvas.drawPath(
        Path()
          ..moveTo(box.center.dx, box.center.dy - 14)
          ..lineTo(box.center.dx + 6, box.center.dy - 4)
          ..lineTo(box.center.dx - 6, box.center.dy - 4)
          ..close(),
        _pen(mark, 3),
      );
    case _Leading.folder:
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(10)),
        fill,
      );
      final c = box.center;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - 12, c.dy - 8)
          ..lineTo(c.dx - 3, c.dy - 8)
          ..lineTo(c.dx, c.dy - 5)
          ..lineTo(c.dx + 12, c.dy - 5)
          ..lineTo(c.dx + 12, c.dy + 9)
          ..lineTo(c.dx - 12, c.dy + 9)
          ..close(),
        _pen(mark, 3),
      );
  }
}

/// The floating chrome of a Material phone: the bar with the Library tab
/// chosen and, while a song plays, the mini player card above it.
void _chrome(Canvas canvas, _ScreenInk ink, {bool player = false}) {
  const bar = Rect.fromLTWH(12, 779, 369, 64);
  canvas.drawRRect(
    RRect.fromRectAndRadius(bar, const Radius.circular(32)),
    _fill(ink.chrome),
  );
  // The chosen tab is a wider pill with its label; the others are icons.
  const pill = 124.0;
  const chosen = 1;
  const slot = (369 - 16 - pill) / 4;
  var x = bar.left + 8;
  for (var tab = 0; tab < 5; tab++) {
    if (tab == chosen) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, bar.top + 8, pill, 48),
          const Radius.circular(24),
        ),
        _fill(ink.button),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x + 18, bar.center.dy - 10, 20, 20),
          const Radius.circular(5),
        ),
        _pen(ink.onButton, 3.5),
      );
      _textBar(canvas, x + 50, bar.center.dy, 54, 12, ink.onButton);
      x += pill;
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x + slot / 2, bar.center.dy),
            width: 22,
            height: 22,
          ),
          const Radius.circular(6),
        ),
        _pen(ink.soft(ink.quiet, 0.85), 3.5),
      );
      x += slot;
    }
  }
  if (!player) return;
  const card = Rect.fromLTWH(12, 707, 369, 64);
  canvas.drawRRect(
    RRect.fromRectAndRadius(card, const Radius.circular(20)),
    _fill(ink.chrome),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(card.left + 8, card.top + 8, 48, 48),
      const Radius.circular(10),
    ),
    _fill(ink.accent),
  );
  _textBar(
    canvas,
    card.left + 70,
    card.top + 24,
    120,
    14,
    ink.soft(ink.text, 0.8),
  );
  _textBar(
    canvas,
    card.left + 70,
    card.top + 44,
    70,
    11,
    ink.soft(ink.quiet, 0.5),
  );
  // Pause, then next.
  for (final dx in const [292.0, 304.0]) {
    canvas.drawLine(
      Offset(dx, card.center.dy - 9),
      Offset(dx, card.center.dy + 9),
      _pen(ink.text, 6),
    );
  }
  canvas.drawPath(
    Path()
      ..moveTo(332, card.center.dy - 10)
      ..lineTo(346, card.center.dy)
      ..lineTo(332, card.center.dy + 10)
      ..close(),
    _fill(ink.text),
  );
  canvas.drawLine(
    Offset(350, card.center.dy - 10),
    Offset(350, card.center.dy + 10),
    _pen(ink.text, 4),
  );
}

/// A song's details page: the cover over its title, artist and album, the
/// Play button between its two neighbours, then the tags in boxed rows.
void _detailsPage(Canvas canvas, _ScreenInk ink) {
  for (final left in const [12.0, 333.0]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 6, 48, 48),
        const Radius.circular(16),
      ),
      _fill(ink.group),
    );
  }
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(94, 40, 205, 205),
      const Radius.circular(24),
    ),
    _fill(ink.lit),
  );
  const middle = 393 / 2;
  for (final (y, width, thickness, color) in [
    (276.0, 200.0, 26.0, ink.soft(ink.text, 0.85)),
    (306.0, 150.0, 16.0, ink.soft(ink.quiet, 0.7)),
    (330.0, 90.0, 13.0, ink.soft(ink.quiet, 0.5)),
    (355.0, 180.0, 12.0, ink.soft(ink.quiet, 0.5)),
  ]) {
    _textBar(canvas, middle - width / 2, y, width, thickness, color);
  }
  for (final left in const [28.0, 317.0]) {
    canvas.drawCircle(Offset(left + 24, 406), 24, _fill(ink.group));
  }
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(90, 382, 213, 48),
      const Radius.circular(24),
    ),
    _fill(ink.accent),
  );
  canvas.drawPath(
    Path()
      ..moveTo(170, 396)
      ..lineTo(184, 406)
      ..lineTo(170, 416)
      ..close(),
    _fill(ink.onAccent),
  );
  _textBar(canvas, 194, 406, 30, 11, ink.onAccent);
  _textBar(canvas, 32, 478, 76, 13, ink.soft(ink.quiet, 0.7));
  for (var row = 0; 500 + row * 53.0 < _screen.height; row++) {
    final top = 500 + row * 53.0;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(16, top, 361, 50),
        topLeft: Radius.circular(row == 0 ? 20 : 4),
        topRight: Radius.circular(row == 0 ? 20 : 4),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      ),
      _fill(ink.group),
    );
    _textBar(
      canvas,
      36,
      top + 25,
      const [62.0, 46.0, 52.0, 80.0, 70.0][row % 5],
      11,
      ink.soft(ink.quiet, 0.6),
    );
    _textBar(
      canvas,
      174,
      top + 25,
      const [120.0, 140.0, 104.0, 24.0, 30.0][row % 5],
      13,
      ink.soft(ink.text, 0.72),
    );
  }
}

enum _Leading { artist, genre, folder }

/// Two Library song rows, a hi-res FLAC and an MP3, with the label the
/// chosen [mode] gives each, from the Library's own formatting.
class SongQualityLabelPreview extends StatelessWidget {
  const SongQualityLabelPreview({super.key, required this.mode});

  final String mode;

  static const height = _twoRows;

  /// The labels of the two sample songs under [mode].
  static (String, String) labels(String mode) => (
    buildLibraryAudioQualityLabel(
          mode: mode,
          format: 'flac',
          filePath: 'song.flac',
          bitrateKbps: 2843,
          bitDepth: 24,
          sampleRate: 96000,
        ) ??
        '',
    buildLibraryAudioQualityLabel(
          mode: mode,
          format: 'mp3',
          filePath: 'song.mp3',
          bitrateKbps: 320,
        ) ??
        '',
  );

  @override
  Widget build(BuildContext context) {
    final (lossless, lossy) = labels(mode);
    return _Rows([
      _SongRow(title: 0.5, artist: 0.16, label: lossless),
      _SongRow(title: 0.38, artist: 0.22, label: lossy),
    ]);
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.title,
    required this.artist,
    required this.label,
  });

  /// The title's and the artist's shares of the text's width.
  final double title;
  final double artist;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Row(
      children: [
        const _Thumb(),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titleLine(context, constraints.maxWidth * title),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _subLine(context, constraints.maxWidth * artist),
                    Text(' · ', style: style),
                    Flexible(child: _SwapText(label, style: style)),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        const _PlayDot(),
      ],
    );
  }
}

/// Two album track rows with the length after the title and the file format
/// under it, as the album page shows them under these choices.
class AlbumRowPreview extends StatefulWidget {
  const AlbumRowPreview({
    super.key,
    required this.showFormat,
    required this.time,
  });

  final bool showFormat;
  final AlbumTrackTime time;

  static const lengths = [226, 245];
  static const height = _twoRows;

  @override
  State<AlbumRowPreview> createState() => _AlbumRowPreviewState();
}

class _AlbumRowPreviewState extends State<AlbumRowPreview> {
  // The last shown style, so the length fades out as it was written.
  late AlbumTrackTime _written = widget.time == AlbumTrackTime.hidden
      ? AlbumTrackTime.compact
      : widget.time;

  @override
  void didUpdateWidget(AlbumRowPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.time != AlbumTrackTime.hidden) _written = widget.time;
  }

  @override
  Widget build(BuildContext context) => SettingsPreviewMotion<Offset>(
    value: Offset(
      widget.showFormat ? 1 : 0,
      widget.time == AlbumTrackTime.hidden ? 0 : 1,
    ),
    lerp: (a, b, t) => Offset.lerp(a, b, t)!,
    builder: (context, value) => _Rows([
      for (final (index, seconds) in AlbumRowPreview.lengths.indexed)
        _AlbumRow(
          number: index + 1,
          title: const [0.42, 0.3][index],
          format: libraryTrackFileFormat('flac', 'track.flac') ?? '',
          formatShown: value.dx,
          length: _written.label(seconds) ?? '',
          lengthShown: value.dy,
        ),
    ]),
  );
}

class _AlbumRow extends StatelessWidget {
  const _AlbumRow({
    required this.number,
    required this.title,
    required this.format,
    required this.formatShown,
    required this.length,
    required this.lengthShown,
  });

  final int number;
  final double title;
  final String format;
  final double formatShown;
  final String length;
  final double lengthShown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        SizedBox(
          width: _thumb,
          child: Text(
            '$number',
            textAlign: TextAlign.center,
            style: small?.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The length follows the title, as the row writes it.
                Row(
                  children: [
                    _titleLine(context, constraints.maxWidth * title),
                    const SizedBox(width: 6),
                    Opacity(
                      opacity: lengthShown,
                      child: _SwapText(length, style: small),
                    ),
                  ],
                ),
                ClipRect(
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    heightFactor: formatShown,
                    child: Opacity(
                      opacity: formatShown,
                      child: Text(format, maxLines: 1, style: small),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        const _PlayDot(),
      ],
    );
  }
}

/// Two rows of the Library's Artists list, each artist in its own shape.
/// Without lookups only the picture someone chose shows; with them every
/// artist gets one.
class ArtistPicturesPreview extends StatelessWidget {
  const ArtistPicturesPreview({super.key, required this.on});

  final bool on;

  /// The row whose picture was chosen by hand and always shows.
  static const chosen = 1;
  static const height = _twoRows;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => _Rows([
        for (var index = 0; index < 2; index++)
          Row(
            children: [
              _ArtistTile(index: index, picture: index == chosen ? 1 : value),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _titleLine(
                        context,
                        constraints.maxWidth * const [0.34, 0.44][index],
                      ),
                      const SizedBox(height: 4),
                      _subLine(context, constraints.maxWidth * 0.2),
                    ],
                  ),
                ),
              ),
              AppIcon(
                Icons.chevron_right,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
      ]),
    );
  }
}

class _ArtistTile extends StatelessWidget {
  const _ArtistTile({required this.index, required this.picture});

  final int index;

  /// 0 shows the placeholder, 1 the picture.
  final double picture;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: _thumb,
      child: AppShapeClip(
        kind: AppShapes.artist,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: _thumbFill(context),
              child: AppIcon(
                Icons.person,
                size: _thumb * 0.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (picture > 0)
              Opacity(
                opacity: picture,
                child: Transform.scale(
                  scale: 0.86 + 0.14 * picture,
                  child: CustomPaint(
                    painter: _PortraitPainter(
                      background: colorScheme.primaryContainer,
                      figure: colorScheme.primary.withValues(
                        alpha: const [1.0, 0.82, 0.92, 0.74, 0.88][index],
                      ),
                      lean: const [0.0, 0.06, -0.05, 0.03, -0.02][index],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A head and shoulders on a plain ground, standing in for a photo.
class _PortraitPainter extends CustomPainter {
  _PortraitPainter({
    required this.background,
    required this.figure,
    required this.lean,
  });

  final Color background;
  final Color figure;

  /// Moves the figure sideways, a fraction of the width.
  final double lean;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final paint = Paint()..color = figure;
    final x = s * (0.5 + lean);
    canvas.drawCircle(Offset(x, s * 0.4), s * 0.17, paint);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(x, s * 0.92),
        width: s * 0.68,
        height: s * 0.56,
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PortraitPainter old) =>
      old.background != background || old.figure != figure || old.lean != lean;
}

/// Two small phones after a tap on a Library song: its details page opens,
/// or it plays, lit in the list with the mini player above the bar. The
/// chosen one is drawn in full and outlined.
class SongTapPreview extends StatelessWidget with SettingsMockup {
  const SongTapPreview({super.key, required this.plays});

  final bool plays;

  static const height = _phoneHeight;

  @override
  Widget build(BuildContext context) {
    final ink = _ScreenInk.of(context);
    return SettingsPreviewMotion<double>(
      value: plays ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _SongTapPainter(
          plays: value,
          rtl: Directionality.of(context) == TextDirection.rtl,
          ink: ink,
          window: _windowInkOf(context),
        ),
      ),
    );
  }
}

class _SongTapPainter extends CustomPainter {
  _SongTapPainter({
    required this.plays,
    required this.rtl,
    required this.ink,
    this.window,
  });

  /// 0 opens the details, 1 plays.
  final double plays;
  final bool rtl;
  final _ScreenInk ink;

  /// A computer shows what the click does in its one window.
  final SettingsWindowInk? window;

  @override
  void paint(Canvas canvas, Size size) {
    if (window case final window?) {
      paintSettingsWindow(
        canvas,
        settingsWindowIn(size),
        window,
        tab: SettingsWindowTab.library,
        playing: plays,
        rtl: rtl,
        page: (canvas) {
          _windowFade(canvas, 1 - plays, () => _windowDetails(canvas, ink));
          _windowFade(canvas, plays, () {
            _windowLibrary(canvas, ink, page: 0, current: 1);
            // Where the pointer clicked the song.
            const click = Offset(settingsWindowLeft + 420, 236 + 71 + 34);
            canvas.drawCircle(click, 30, _fill(ink.soft(ink.accent, 0.22)));
            canvas.drawCircle(click, 30, _pen(ink.soft(ink.accent, 0.8), 6));
          });
        },
      );
      return;
    }
    final scale = size.height / _screen.height;
    final width = _screen.width * scale;
    const gap = 28.0;
    final left = (size.width - width * 2 - gap) / 2;
    // The default, opening the details, comes first as in the choice.
    for (final playing in [false, true]) {
      final use = playing ? plays : 1 - plays;
      final first = playing == rtl;
      _paintPhone(
        canvas,
        Offset(first ? left : left + width + gap, 0),
        scale,
        ink,
        rtl: rtl,
        frame: Color.lerp(ink.frame, ink.accent, use),
        emphasis: 0.35 + 0.65 * use,
        (canvas) {
          if (!playing) {
            _detailsPage(canvas, ink);
            _chrome(canvas, ink);
            return;
          }
          _libraryTop(canvas, ink, chip: 0);
          _songsPage(canvas, ink, current: 1);
          // Where the finger touched the song.
          const touch = Offset(230, 354 + 71 + 34);
          canvas.drawCircle(touch, 30, _fill(ink.soft(ink.accent, 0.22)));
          canvas.drawCircle(touch, 30, _pen(ink.soft(ink.accent, 0.8), 6));
          _chrome(canvas, ink, player: true);
        },
      );
    }
  }

  @override
  bool shouldRepaint(_SongTapPainter old) =>
      old.plays != plays ||
      old.rtl != rtl ||
      old.window != window ||
      !old.ink.same(ink);
}

/// Paints what [paint] draws at [alpha], or nothing once it is gone.
void _windowFade(Canvas canvas, double alpha, void Function() paint) {
  if (alpha <= 0.01) return;
  final layer = alpha < 0.99;
  if (layer) {
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
  }
  paint();
  if (layer) canvas.restore();
}

/// Two song rows pushed aside by a swipe: one way uncovers Play next, the
/// other Add to queue, in the strips the Library uses. Off, they rest.
class QueueSwipePreview extends StatelessWidget {
  const QueueSwipePreview({super.key, required this.on});

  final bool on;

  static const height = _twoRows;

  @override
  Widget build(BuildContext context) => SettingsPreviewMotion<double>(
    value: on ? 1 : 0,
    lerp: (a, b, t) => lerpDouble(a, b, t)!,
    builder: (context, value) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SwipedRow(swipe: value, playNext: true),
        const SizedBox(height: _rowGap),
        // The second follows a moment later.
        _SwipedRow(
          swipe: ((value - 0.12) / 0.88).clamp(0.0, 1.0),
          playNext: false,
        ),
      ],
    ),
  );
}

class _SwipedRow extends StatelessWidget {
  const _SwipedRow({required this.swipe, required this.playNext});

  final double swipe;
  final bool playNext;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final radius = _rowRadius(playNext ? 0 : 1, 2);
    // Play next comes from a swipe toward the end, which uncovers the start.
    final toEnd = playNext != rtl;
    return SizedBox(
      height: _rowHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shift = constraints.maxWidth * 0.24 * swipe;
          // The row slides within its own box, over the strip it uncovers.
          return ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (swipe > 0)
                  Opacity(
                    opacity: swipe,
                    child: Container(
                      color: playNext
                          ? colorScheme.primaryContainer
                          : colorScheme.tertiaryContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: playNext
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.centerEnd,
                      child: AppIcon(
                        playNext ? Icons.playlist_play : Icons.queue_music,
                        size: 20,
                        color: playNext
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(toEnd ? shift : -shift, 0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: _rowFill(context),
                      borderRadius: radius,
                    ),
                    padding: _rowPadding,
                    child: Row(
                      children: [
                        const _Thumb(),
                        const SizedBox(width: 10),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) => Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _titleLine(
                                  context,
                                  constraints.maxWidth * (playNext ? 0.4 : 0.5),
                                ),
                                const SizedBox(height: 4),
                                _subLine(
                                  context,
                                  constraints.maxWidth *
                                      (playNext ? 0.26 : 0.34),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const _PlayDot(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Two Search results, the first already in the Library: with the mark on,
/// In Library joins its artist line as a phone result writes it.
class InLibraryMarkPreview extends StatelessWidget {
  const InLibraryMarkPreview({super.key, required this.on});

  final bool on;

  static const height = _twoRows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    Widget row(int index, {double mark = 0}) => Row(
      children: [
        const _Thumb(),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titleLine(
                  context,
                  constraints.maxWidth * const [0.44, 0.36][index],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _subLine(
                      context,
                      constraints.maxWidth * const [0.2, 0.26][index],
                    ),
                    if (mark > 0)
                      Flexible(
                        child: Opacity(
                          opacity: mark.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(-6 * (1 - mark), 0),
                            child: Text(
                              ' · ${context.l10n.libraryInLibrary}',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.fade,
                              style: style,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        AppIcon(Icons.more_vert, size: 18, color: colorScheme.onSurfaceVariant),
      ],
    );
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => _Rows([row(0, mark: value), row(1)]),
    );
  }
}

bool _sameList(List<double> a, List<double> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

List<double> _lerpShares(List<double> a, List<double> b, double t) => [
  for (var i = 0; i < b.length; i++)
    lerpDouble(i < a.length ? a[i] : 0, b[i], t)!,
];

/// The colour of the [index]th kind in a [StorageShareBar], and of its own
/// row's [StorageShareLine]: the accent in steps from full to faint.
Color storageShareColor(ColorScheme colorScheme, int index) {
  const steps = [1.0, 0.78, 0.6, 0.46, 0.35, 0.26, 0.19];
  return colorScheme.primary.withValues(alpha: steps[index % steps.length]);
}

/// One bar split into each kind's share of the space, in row order.
class StorageShareBar extends StatelessWidget {
  const StorageShareBar({super.key, required this.shares, this.height = 14});

  /// Each kind's share of the whole, together at most 1.
  final List<double> shares;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SettingsPreviewMotion<List<double>>(
        value: shares,
        lerp: _lerpShares,
        builder: (context, value) => CustomPaint(
          size: Size(double.infinity, height),
          painter: _ShareBarPainter(
            shares: value,
            rtl: Directionality.of(context) == TextDirection.rtl,
            track: colorScheme.surfaceContainerHighest,
            colors: [
              for (var i = 0; i < value.length; i++)
                storageShareColor(colorScheme, i),
            ],
          ),
        ),
      ),
    );
  }
}

/// A kind's own share under its row, in its colour from the bar above.
class StorageShareLine extends StatelessWidget {
  const StorageShareLine({super.key, required this.share, required this.index});

  final double share;
  final int index;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SettingsPreviewMotion<List<double>>(
        value: [share],
        lerp: _lerpShares,
        builder: (context, value) => CustomPaint(
          size: const Size(double.infinity, 4),
          painter: _ShareBarPainter(
            shares: value,
            rtl: Directionality.of(context) == TextDirection.rtl,
            track: colorScheme.surfaceContainerHighest,
            colors: [storageShareColor(colorScheme, index)],
          ),
        ),
      ),
    );
  }
}

class _ShareBarPainter extends CustomPainter {
  _ShareBarPainter({
    required this.shares,
    required this.rtl,
    required this.track,
    required this.colors,
  });

  final List<double> shares;
  final bool rtl;
  final Color track;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(bar, Paint()..color = track);
    canvas.save();
    canvas.clipRRect(bar);
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    const gap = 2.0;
    var left = 0.0;
    for (final (index, share) in shares.indexed) {
      final width = size.width * share.clamp(0.0, 1.0);
      if (width < 0.5) continue;
      canvas.drawRect(
        Rect.fromLTWH(left, 0, width, size.height),
        Paint()..color = colors[index],
      );
      left += width;
      // A seam keeps neighbours apart.
      canvas.drawRect(
        Rect.fromLTWH(left, 0, math.min(gap, size.width - left), size.height),
        Paint()..color = track,
      );
      left += gap;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShareBarPainter old) =>
      !_sameList(old.shares, shares) ||
      old.rtl != rtl ||
      old.track != track ||
      old.colors.length != colors.length ||
      old.colors.indexed.any((entry) => entry.$2 != colors[entry.$1]);
}
