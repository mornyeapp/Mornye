import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EShapeClipper;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';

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
  const _Thumb({this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(size * 0.22),
      ),
      child: AppIcon(
        Icons.music_note,
        size: size * 0.5,
        color: colorScheme.onSurfaceVariant,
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

/// The Library tab as it opens: its chips with the chosen one filled and
/// that page below, sliding across as the pager does. [view] is a Library
/// view, `singles` included; pass the last used one for "Last used".
class LibraryOpenViewPreview extends StatelessWidget {
  const LibraryOpenViewPreview({super.key, required this.view});

  final String view;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final page = math.max(
      0,
      libraryPreviewPages.indexOf(view == 'singles' ? 'albums' : view),
    );
    return SettingsPreviewMotion<Offset>(
      value: Offset(page.toDouble(), view == 'singles' ? 1 : 0),
      lerp: (a, b, t) => Offset.lerp(a, b, t)!,
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _LibraryViewPainter(
          page: value.dx,
          singles: value.dy,
          rtl: Directionality.of(context) == TextDirection.rtl,
          screen: colorScheme.surface,
          frame: colorScheme.outlineVariant,
          chip: colorScheme.surfaceContainerHighest,
          chosen: colorScheme.onSurface,
          tile: colorScheme.surfaceContainerHighest,
          text: colorScheme.onSurface,
          quiet: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _LibraryViewPainter extends CustomPainter {
  _LibraryViewPainter({
    required this.page,
    required this.singles,
    required this.rtl,
    required this.screen,
    required this.frame,
    required this.chip,
    required this.chosen,
    required this.tile,
    required this.text,
    required this.quiet,
  });

  final double page;
  final double singles;
  final bool rtl;
  final Color screen;
  final Color frame;
  final Color chip;
  final Color chosen;
  final Color tile;
  final Color text;
  final Color quiet;

  // Chip widths follow the lengths of their English labels.
  static const _chipWeights = [5, 6, 7, 6, 9, 7];
  static const _pad = 10.0;
  static const _chipHeight = 12.0;
  static const _chipGap = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (rtl) {
      // The pager and its chips run from the right in a right-to-left UI.
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final outer = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(outer, Paint()..color = screen);
    canvas.save();
    canvas.clipRRect(outer);

    final chips = _chipRects(size.width);
    final idle = Paint()..color = chip;
    for (final rect in chips) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(_chipHeight / 2)),
        idle,
      );
    }
    final from = page.floor().clamp(0, chips.length - 1);
    final to = page.ceil().clamp(0, chips.length - 1);
    final picked = Rect.lerp(chips[from], chips[to], page - from)!;
    canvas.drawRRect(
      RRect.fromRectAndRadius(picked, const Radius.circular(_chipHeight / 2)),
      Paint()..color = chosen,
    );

    final top = _pad + _chipHeight + 8;
    canvas.clipRect(Rect.fromLTRB(0, top - 2, size.width, size.height));
    for (var index = 0; index < libraryPreviewPages.length; index++) {
      final shift = (index - page) * size.width;
      if (shift.abs() >= size.width) continue;
      final area = Rect.fromLTRB(
        _pad + shift,
        top,
        size.width - _pad + shift,
        size.height,
      );
      switch (libraryPreviewPages[index]) {
        case 'albums':
          _albums(canvas, area);
        case 'artists':
          _rows(canvas, area, _Leading.artist);
        case 'genres':
          _rows(canvas, area, _Leading.genre);
        case 'playlists':
          _rows(canvas, area, _Leading.playlist);
        case 'folders':
          _rows(canvas, area, _Leading.folder);
        default:
          _rows(canvas, area, _Leading.song);
      }
    }
    canvas.restore();
    canvas.drawRRect(
      outer.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = frame,
    );
  }

  List<Rect> _chipRects(double width) {
    final natural = [for (final weight in _chipWeights) 12 + weight * 4.0];
    final room = width - _pad * 2 - _chipGap * (natural.length - 1);
    final fit = math.min(1.0, room / natural.fold(0.0, (a, b) => a + b));
    final rects = <Rect>[];
    var left = _pad;
    for (final chipWidth in natural) {
      rects.add(Rect.fromLTWH(left, _pad, chipWidth * fit, _chipHeight));
      left += chipWidth * fit + _chipGap;
    }
    return rects;
  }

  void _textLines(Canvas canvas, Offset start, double width, int row) {
    final stroke = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    final first = const [0.46, 0.34, 0.54][row % 3] * width;
    final second = const [0.26, 0.32, 0.2][row % 3] * width;
    canvas.drawLine(
      start,
      start.translate(first, 0),
      stroke..color = text.withValues(alpha: text.a * 0.7),
    );
    canvas.drawLine(
      start.translate(0, 6),
      start.translate(second, 6),
      stroke..color = quiet.withValues(alpha: quiet.a * 0.5),
    );
  }

  void _rows(Canvas canvas, Rect area, _Leading leading) {
    const rowHeight = 21.0;
    const thumb = 15.0;
    final fill = Paint()..color = tile;
    for (var row = 0; area.top + row * rowHeight < area.bottom; row++) {
      final y = area.top + row * rowHeight;
      final box = Rect.fromLTWH(area.left, y, thumb, thumb);
      switch (leading) {
        case _Leading.artist:
          final path = M3EShapeClipper(
            AppShapes.artist,
          ).getClip(const Size.square(thumb)).shift(box.topLeft);
          canvas.drawPath(path, fill);
        case _Leading.folder:
          final path = Path()
            ..moveTo(box.left, box.top + 3)
            ..lineTo(box.left + 6, box.top + 3)
            ..lineTo(box.left + 8, box.top + 5)
            ..lineTo(box.right, box.top + 5)
            ..lineTo(box.right, box.bottom - 2)
            ..lineTo(box.left, box.bottom - 2)
            ..close();
          canvas.drawPath(
            path,
            Paint()
              ..color = quiet.withValues(alpha: quiet.a * 0.75)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..strokeJoin = StrokeJoin.round,
          );
        case _Leading.playlist:
          // A mosaic of four covers, as a playlist shows its songs.
          const half = thumb / 2 - 0.5;
          for (final (dx, dy) in const [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0)]) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  box.left + dx * (half + 1),
                  box.top + dy * (half + 1),
                  half,
                  half,
                ),
                const Radius.circular(1.5),
              ),
              fill,
            );
          }
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                box.left + half + 1,
                box.top + half + 1,
                half,
                half,
              ),
              const Radius.circular(1.5),
            ),
            Paint()..color = quiet.withValues(alpha: quiet.a * 0.35),
          );
        case _Leading.genre:
        case _Leading.song:
          canvas.drawRRect(
            RRect.fromRectAndRadius(box, const Radius.circular(3.5)),
            fill,
          );
          if (leading == _Leading.genre) {
            canvas.drawCircle(
              box.center,
              2.5,
              Paint()..color = quiet.withValues(alpha: quiet.a * 0.7),
            );
          }
      }
      final lineStart = Offset(area.left + thumb + 8, y + 4);
      _textLines(canvas, lineStart, area.right - lineStart.dx, row);
      if (leading == _Leading.song) {
        final x = area.right - 6;
        final center = y + thumb / 2;
        canvas.drawPath(
          Path()
            ..moveTo(x - 4, center - 4)
            ..lineTo(x + 2, center)
            ..lineTo(x - 4, center + 4)
            ..close(),
          Paint()..color = quiet.withValues(alpha: quiet.a * 0.8),
        );
      }
    }
  }

  void _albums(Canvas canvas, Rect area) {
    // Albums and Singles share the page under their own two chips.
    const subHeight = 9.0;
    final subs = [
      Rect.fromLTWH(area.left, area.top, 26, subHeight),
      Rect.fromLTWH(area.left + 30, area.top, 28, subHeight),
    ];
    for (final rect in subs) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(subHeight / 2)),
        Paint()..color = chip,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.lerp(subs[0], subs[1], singles)!,
        const Radius.circular(subHeight / 2),
      ),
      Paint()..color = chosen,
    );
    const columns = 4;
    const gap = 6.0;
    final top = area.top + subHeight + 7;
    final side = math.min(
      (area.width - gap * (columns - 1)) / columns,
      area.bottom - top - 12,
    );
    final stroke = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3
      ..color = text.withValues(alpha: text.a * 0.7);
    for (var column = 0; column < columns; column++) {
      final left = area.left + column * (side + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, side, side),
          const Radius.circular(5),
        ),
        Paint()..color = tile,
      );
      canvas.drawLine(
        Offset(left + 1, top + side + 6),
        Offset(
          left + side * const [0.7, 0.5, 0.62, 0.45][column],
          top + side + 6,
        ),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_LibraryViewPainter old) =>
      old.page != page ||
      old.singles != singles ||
      old.rtl != rtl ||
      old.screen != screen ||
      old.chosen != chosen ||
      old.text != text;
}

enum _Leading { song, artist, genre, playlist, folder }

/// Two Library song rows, a hi-res FLAC and an MP3, with the label the
/// chosen [mode] gives each, from the Library's own formatting.
class SongQualityLabelPreview extends StatelessWidget {
  const SongQualityLabelPreview({super.key, required this.mode});

  final String mode;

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
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _SongRow(title: 0.42, artist: 44, label: lossless),
        const SizedBox(height: 10),
        _SongRow(title: 0.3, artist: 58, label: lossy),
      ],
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.title,
    required this.artist,
    required this.label,
  });

  /// The title's share of the row.
  final double title;
  final double artist;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return Row(
      children: [
        const _Thumb(),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Line(
                  width: constraints.maxWidth * title,
                  height: 7,
                  color: colorScheme.onSurface.withValues(alpha: 0.72),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    _Line(
                      width: artist,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.45,
                      ),
                    ),
                    Text(' · ', style: style),
                    Flexible(child: _SwapText(label, style: style)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Two album track rows with the file format under the title and the
/// length at the end, as the album page shows them under these choices.
class AlbumRowPreview extends StatefulWidget {
  const AlbumRowPreview({
    super.key,
    required this.showFormat,
    required this.time,
  });

  final bool showFormat;
  final AlbumTrackTime time;

  static const lengths = [226, 245];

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
    builder: (context, value) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final (index, seconds) in AlbumRowPreview.lengths.indexed) ...[
          if (index > 0) const SizedBox(height: 10),
          _AlbumRow(
            title: const [0.5, 0.36][index],
            format: libraryTrackFileFormat('flac', 'track.flac') ?? '',
            formatShown: value.dx,
            length: _written.label(seconds) ?? '',
            lengthShown: value.dy,
          ),
        ],
      ],
    ),
  );
}

class _AlbumRow extends StatelessWidget {
  const _AlbumRow({
    required this.title,
    required this.format,
    required this.formatShown,
    required this.length,
    required this.lengthShown,
  });

  final double title;
  final String format;
  final double formatShown;
  final String length;
  final double lengthShown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          SizedBox(
            width: 16,
            child: Center(
              child: _Line(
                width: 7,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Line(
                    width: constraints.maxWidth * title,
                    height: 7,
                    color: colorScheme.onSurface.withValues(alpha: 0.72),
                  ),
                  ClipRect(
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      heightFactor: formatShown,
                      child: Opacity(
                        opacity: formatShown,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(format, maxLines: 1, style: small),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Opacity(
            opacity: lengthShown,
            child: _SwapText(length, style: small),
          ),
          const SizedBox(width: 10),
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: AppIcon(
              Icons.play_arrow,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Artists in the Library's own shape. Without lookups only the picture
/// someone chose shows; with them every artist gets one.
class ArtistPicturesPreview extends StatelessWidget {
  const ArtistPicturesPreview({super.key, required this.on});

  final bool on;

  /// The artist whose picture was chosen by hand and always shows.
  static const chosen = 1;
  static const count = 5;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var index = 0; index < count; index++)
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _ArtistTile(
                  index: index,
                  // One after another, left to right.
                  picture: index == chosen
                      ? 1
                      : ((value - index * 0.08) / 0.68).clamp(0.0, 1.0),
                ),
                const SizedBox(height: 7),
                _Line(
                  width: const [26.0, 20.0, 30.0, 22.0, 26.0][index],
                  height: 4,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
                ),
              ],
            ),
        ],
      ),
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
    const side = 40.0;
    return SizedBox.square(
      dimension: side,
      child: AppShapeClip(
        kind: AppShapes.artist,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: colorScheme.surfaceContainerHighest,
              child: AppIcon(
                Icons.person,
                size: 20,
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

/// Two small phones after a tap on a song: its details open in a sheet,
/// or it plays, with the current song lit and the mini player below. The
/// chosen one is drawn in full and outlined.
class SongTapPreview extends StatelessWidget {
  const SongTapPreview({super.key, required this.plays});

  final bool plays;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: plays ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _SongTapPainter(
          plays: value,
          rtl: Directionality.of(context) == TextDirection.rtl,
          page: colorScheme.surface,
          frame: colorScheme.outlineVariant,
          chosen: colorScheme.primary,
          tile: colorScheme.surfaceContainerHighest,
          lit: colorScheme.primaryContainer,
          text: colorScheme.onSurface,
          quiet: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SongTapPainter extends CustomPainter {
  _SongTapPainter({
    required this.plays,
    required this.rtl,
    required this.page,
    required this.frame,
    required this.chosen,
    required this.tile,
    required this.lit,
    required this.text,
    required this.quiet,
  });

  /// 0 opens the details, 1 plays.
  final double plays;
  final bool rtl;
  final Color page;
  final Color frame;
  final Color chosen;
  final Color tile;
  final Color lit;
  final Color text;
  final Color quiet;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height;
    final width = height * 0.5;
    const gap = 28.0;
    final left = (size.width - width * 2 - gap) / 2;
    // The default, opening the details, comes first as in the choice.
    final first = Offset(rtl ? left + width + gap : left, 0);
    final second = Offset(rtl ? left : left + width + gap, 0);
    _phone(canvas, first, Size(width, height), plays: false);
    _phone(canvas, second, Size(width, height), plays: true);
  }

  void _phone(Canvas canvas, Offset origin, Size size, {required bool plays}) {
    final use = plays ? this.plays : 1 - this.plays;
    final emphasis = 0.35 + 0.65 * use;
    Color faded(Color color, [double alpha = 1]) =>
        color.withValues(alpha: color.a * alpha * emphasis);
    final w = size.width;
    final h = size.height;
    final outer = RRect.fromRectAndRadius(
      origin & size,
      const Radius.circular(10),
    );
    canvas.drawRRect(outer, Paint()..color = page);
    canvas.save();
    canvas.clipRRect(outer);
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    const rowHeight = 15.0;
    const tapped = 1;
    for (var row = 0; row < 5; row++) {
      final y = origin.dy + 12 + row * rowHeight;
      if (plays && row == tapped) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(origin.dx + 3, y - 3, w - 6, rowHeight - 1),
            const Radius.circular(4),
          ),
          Paint()..color = faded(lit),
        );
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(origin.dx + 6, y, 9, 9),
          const Radius.circular(2),
        ),
        Paint()..color = faded(plays && row == tapped ? chosen : tile),
      );
      canvas.drawLine(
        Offset(origin.dx + 19, y + 2.5),
        Offset(
          origin.dx + w * const [0.78, 0.66, 0.84, 0.6, 0.72][row],
          y + 2.5,
        ),
        line..color = faded(text, 0.7),
      );
      canvas.drawLine(
        Offset(origin.dx + 19, y + 7),
        Offset(origin.dx + w * 0.52, y + 7),
        line..color = faded(quiet, 0.45),
      );
    }
    // Where the finger touched the song.
    final touch = Offset(
      origin.dx + w * 0.62,
      origin.dy + 12 + tapped * rowHeight + 4.5,
    );
    canvas.drawCircle(touch, 6, Paint()..color = faded(chosen, 0.22));
    canvas.drawCircle(
      touch,
      6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = faded(chosen, 0.8),
    );
    if (plays) {
      // The mini player at the foot of the screen.
      final bar = Rect.fromLTWH(origin.dx + 4, origin.dy + h - 20, w - 8, 15);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bar, const Radius.circular(5)),
        Paint()..color = faded(tile),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(bar.left + 3, bar.top + 3, 9, 9),
          const Radius.circular(2),
        ),
        Paint()..color = faded(chosen),
      );
      canvas.drawLine(
        Offset(bar.left + 16, bar.center.dy),
        Offset(bar.right - 14, bar.center.dy),
        line..color = faded(text, 0.6),
      );
      final x = bar.right - 7;
      canvas.drawPath(
        Path()
          ..moveTo(x - 2, bar.center.dy - 3.5)
          ..lineTo(x + 3, bar.center.dy)
          ..lineTo(x - 2, bar.center.dy + 3.5)
          ..close(),
        Paint()..color = faded(text, 0.85),
      );
    } else {
      // The song's details rise in a sheet.
      final top = origin.dy + h * 0.5;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(origin.dx, top, origin.dx + w, origin.dy + h),
          topLeft: const Radius.circular(9),
          topRight: const Radius.circular(9),
        ),
        Paint()..color = faded(tile),
      );
      canvas.drawLine(
        Offset(origin.dx + w / 2 - 6, top + 4),
        Offset(origin.dx + w / 2 + 6, top + 4),
        line..color = faded(quiet, 0.6),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(origin.dx + 6, top + 10, 14, 14),
          const Radius.circular(3),
        ),
        Paint()..color = faded(chosen, 0.85),
      );
      canvas.drawLine(
        Offset(origin.dx + 24, top + 13),
        Offset(origin.dx + w - 8, top + 13),
        line..color = faded(text, 0.7),
      );
      canvas.drawLine(
        Offset(origin.dx + 24, top + 20),
        Offset(origin.dx + w * 0.7, top + 20),
        line..color = faded(quiet, 0.5),
      );
      for (var row = 0; row < 3; row++) {
        final y = top + 31 + row * 7;
        if (y > origin.dy + h - 4) break;
        canvas.drawLine(
          Offset(origin.dx + 6, y),
          Offset(origin.dx + w * const [0.8, 0.62, 0.72][row], y),
          line..color = faded(quiet, 0.45),
        );
      }
    }
    canvas.restore();
    canvas.drawRRect(
      outer.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.lerp(frame, chosen, use)!,
    );
  }

  @override
  bool shouldRepaint(_SongTapPainter old) =>
      old.plays != plays ||
      old.rtl != rtl ||
      old.page != page ||
      old.chosen != chosen ||
      old.text != text;
}

/// Two song rows pushed aside by a swipe: one way uncovers Play next, the
/// other Add to queue, in the strips the Library uses. Off, they rest.
class QueueSwipePreview extends StatelessWidget {
  const QueueSwipePreview({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => SettingsPreviewMotion<double>(
    value: on ? 1 : 0,
    lerp: (a, b, t) => lerpDouble(a, b, t)!,
    builder: (context, value) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _SwipedRow(swipe: value, playNext: true),
        const SizedBox(height: 8),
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
    final radius = BorderRadius.circular(10);
    // Play next comes from a swipe toward the end, which uncovers the start.
    final toEnd = playNext != rtl;
    return SizedBox(
      height: 32,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shift = constraints.maxWidth * 0.24 * swipe;
          // The row slides within its own bounds, over the strip it uncovers.
          return ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (swipe > 0)
                  Opacity(
                    opacity: swipe,
                    child: Container(
                      decoration: BoxDecoration(
                        color: playNext
                            ? colorScheme.primaryContainer
                            : colorScheme.tertiaryContainer,
                        borderRadius: radius,
                      ),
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
                      color: settingsGroupColor(context),
                      borderRadius: radius,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        const _Thumb(size: 24),
                        const SizedBox(width: 10),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Line(
                              width: playNext ? 96 : 150,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.72,
                              ),
                            ),
                            const SizedBox(height: 5),
                            _Line(
                              width: playNext ? 52 : 118,
                              height: 5,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.45,
                              ),
                            ),
                          ],
                        ),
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

/// Two search results, the first already in the Library: with the mark on
/// it carries the In Library badge the results show.
class InLibraryMarkPreview extends StatelessWidget {
  const InLibraryMarkPreview({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // The badge sits after the artist, where a result shows its badges.
    Widget row({required double title, required double artist, Widget? mark}) =>
        Row(
          children: [
            const _Thumb(size: 26),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Line(
                  width: title,
                  height: 7,
                  color: colorScheme.onSurface.withValues(alpha: 0.72),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    _Line(
                      width: artist,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.45,
                      ),
                    ),
                    ?mark,
                  ],
                ),
              ],
            ),
          ],
        );
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          row(
            title: 104,
            artist: 60,
            mark: Opacity(
              opacity: value.clamp(0.0, 1.0),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Transform.scale(
                  scale: 0.6 + 0.4 * value,
                  child: const IgnorePointer(child: InLibraryBadge()),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          row(title: 84, artist: 70),
        ],
      ),
    );
  }
}

/// A week of app opens on a line. The ones that start a scan under [mode]
/// light up, by the same waits the app keeps between automatic scans.
class AutoScanPreview extends StatelessWidget {
  const AutoScanPreview({super.key, required this.mode});

  final String mode;

  /// Hours into the week when the app is opened.
  static const opens = [8, 20, 33, 45, 58, 80, 92, 104, 116, 129, 152, 163];

  /// Which of [opens] start a scan under [mode]: on every open at least ten
  /// minutes after the last scan, once a day or once a week.
  static List<bool> scans(String mode) {
    final wait = switch (mode) {
      'on_open' => 1 / 6,
      'daily' => 24.0,
      'weekly' => 24.0 * 7,
      _ => null,
    };
    final scans = <bool>[];
    int? last;
    for (final hour in opens) {
      final due = wait != null && (last == null || hour - last >= wait);
      if (due) last = hour;
      scans.add(due);
    }
    return scans;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<List<double>>(
      value: [for (final scan in scans(mode)) scan ? 1.0 : 0.0],
      lerp: (a, b, t) => [
        for (var i = 0; i < b.length; i++)
          lerpDouble(i < a.length ? a[i] : 0, b[i], t)!,
      ],
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _AutoScanPainter(
          scans: value,
          rtl: Directionality.of(context) == TextDirection.rtl,
          ground: settingsGroupColor(context),
          line: colorScheme.outlineVariant,
          open: colorScheme.onSurfaceVariant,
          scan: colorScheme.primary,
        ),
      ),
    );
  }
}

class _AutoScanPainter extends CustomPainter {
  _AutoScanPainter({
    required this.scans,
    required this.rtl,
    required this.ground,
    required this.line,
    required this.open,
    required this.scan,
  });

  final List<double> scans;
  final bool rtl;

  /// The group's fill, inside each phone so the line stops at its edge.
  final Color ground;
  final Color line;
  final Color open;
  final Color scan;

  @override
  void paint(Canvas canvas, Size size) {
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    const inset = 10.0;
    final width = size.width - inset * 2;
    final y = size.height / 2;
    final rule = Paint()
      ..color = line
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(inset, y), Offset(size.width - inset, y), rule);
    // A tick at each new day.
    for (var day = 0; day <= 7; day++) {
      final x = inset + width * day / 7;
      canvas.drawLine(Offset(x, y - 5), Offset(x, y + 5), rule);
    }
    for (final (index, hour) in AutoScanPreview.opens.indexed) {
      final lit = index < scans.length ? scans[index].clamp(0.0, 1.0) : 0.0;
      final x = inset + width * hour / (24 * 7);
      // A small phone for each time the app opens.
      final phone = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, y), width: 9, height: 15),
        const Radius.circular(2.5),
      );
      if (lit > 0) {
        canvas.drawCircle(
          Offset(x, y),
          9 + 4 * lit,
          Paint()..color = scan.withValues(alpha: scan.a * 0.16 * lit),
        );
      }
      canvas.drawRRect(phone, Paint()..color = Color.lerp(ground, scan, lit)!);
      // An open without a scan is the phone's outline only.
      canvas.drawRRect(
        phone.deflate(0.7),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Color.lerp(open, scan, lit)!,
      );
    }
  }

  @override
  bool shouldRepaint(_AutoScanPainter old) =>
      !_sameList(old.scans, scans) ||
      old.rtl != rtl ||
      old.ground != ground ||
      old.line != line ||
      old.scan != scan;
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
