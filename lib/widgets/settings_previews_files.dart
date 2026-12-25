import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/widgets/settings_previews.dart';

/// The preset download folders of [track], as `relativeOutputDirFor` plans
/// them (a test holds the two together). Custom templates are the caller's.
List<String> filesPreviewFolders(
  Track track,
  AppSettings settings, {
  String? playlistName,
}) {
  final organization = settings.folderOrganization;
  final hasPlaylist = playlistName != null && playlistName.isNotEmpty;
  final playlist =
      settings.createPlaylistFolder && organization != 'playlist' && hasPlaylist
      ? [playlistName]
      : const <String>[];
  final artist = filesPreviewFolderArtist(track, settings);
  final album = track.albumName;
  if (settings.separateSingles) {
    final structure = settings.albumFolderStructure;
    if (filesPreviewIsSingle(track)) {
      return [
        ...playlist,
        ...switch (structure) {
          'artist_album_singles' => [artist, 'Singles'],
          'artist_album_flat' => [artist],
          _ => ['Singles'],
        },
      ];
    }
    final year = RegExp(r'^(\d{4})').firstMatch(track.releaseDate ?? '')?[1];
    final yearAlbum = year != null ? '[$year] $album' : album;
    return [
      ...playlist,
      ...switch (structure) {
        'artist_album_singles' || 'artist_album_flat' => [artist, album],
        'album_only' => ['Albums', album],
        'artist_year_album' => ['Albums', artist, yearAlbum],
        'year_album' => ['Albums', yearAlbum],
        _ => ['Albums', artist, album],
      },
    ];
  }
  return switch (organization) {
    'playlist' => hasPlaylist ? [playlistName] : const [],
    'artist' => [...playlist, artist],
    'album' => [...playlist, album],
    'artist_album' => [...playlist, artist, album],
    _ => playlist,
  };
}

/// Whether the download rules treat [track] as a single or an EP.
bool filesPreviewIsSingle(Track track) {
  if (track.isSingle) return true;
  final type = track.albumType?.trim().toLowerCase() ?? '';
  if (type.isNotEmpty) return false;
  if (track.totalTracks == 1) return true;
  final album = track.albumName.trim().toLowerCase();
  if (album == 'single' || album == 'singles') {
    return track.totalTracks == null || track.totalTracks! <= 2;
  }
  return false;
}

final _featuredArtist = RegExp(
  r'\s*[,;]\s*|\s+(?:feat\.?|ft\.?|featuring|with|x)\s+',
  caseSensitive: false,
);

/// The artist name a folder takes for [track] under the artist filters.
String filesPreviewFolderArtist(Track track, AppSettings settings) {
  final albumArtist = track.albumArtist?.trim();
  final useAlbumArtist = settings.useAlbumArtistForFolders;
  final hasAlbumArtist = albumArtist != null && albumArtist.isNotEmpty;
  var artist = useAlbumArtist && hasAlbumArtist
      ? albumArtist
      : track.artistName;
  if (settings.usePrimaryArtistOnly ||
      (useAlbumArtist &&
          settings.filterContributingArtistsInAlbumArtist &&
          hasAlbumArtist)) {
    final match = _featuredArtist.firstMatch(artist);
    if (match != null && match.start > 0) {
      artist = artist.substring(0, match.start).trim();
    }
  }
  return artist;
}

/// The levels of a [LinkDevicesPreview]: paired, connected, the other
/// device is a phone, this phone shows its songs, it shows this phone's.
extension on PreviewLevels {
  double get paired => this[0];
  double get connected => this[1];
  double get otherIsPhone => this[2];
  double get phoneGets => this[3];
  double get otherGets => this[4];
}

/// This phone beside the other device, joined while they are connected.
/// Songs that come over the connection show in the other screen's list.
class LinkDevicesPreview extends StatelessWidget with SettingsMockup {
  const LinkDevicesPreview({
    super.key,
    required this.paired,
    required this.connected,
    required this.otherIsPhone,
    required this.phoneGets,
    required this.otherGets,
  });

  final bool paired;
  final bool connected;
  final bool otherIsPhone;

  /// This phone lists songs from the other device.
  final bool phoneGets;

  /// The other device lists songs from this phone.
  final bool otherGets;

  /// The height the drawing takes: the phone, top to bottom.
  static const height = 120.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    double on(bool value) => value ? 1 : 0;
    return SettingsPreviewMotion<PreviewLevels>(
      value: PreviewLevels([
        on(paired),
        on(paired && connected),
        on(otherIsPhone),
        on(paired && phoneGets),
        on(paired && connected && otherGets),
      ]),
      lerp: PreviewLevels.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _LinkPainter(
          values: values,
          rtl: Directionality.of(context) == TextDirection.rtl,
          box: colorScheme.surfaceContainerHighest,
          frame: colorScheme.onSurfaceVariant,
          quiet: colorScheme.outlineVariant,
          link: colorScheme.primary,
          text: colorScheme.onSurface,
          tint: colorScheme.primaryContainer,
        ),
      ),
    );
  }
}

class _LinkPainter extends CustomPainter {
  _LinkPainter({
    required this.values,
    required this.rtl,
    required this.box,
    required this.frame,
    required this.quiet,
    required this.link,
    required this.text,
    required this.tint,
  });

  final PreviewLevels values;
  final bool rtl;

  /// Rows, fields and bars on a screen.
  final Color box;
  final Color frame;
  final Color quiet;
  final Color link;
  final Color text;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final phone = Size(h * 0.5, h);
    final computer = Size(h * 1.3, h * 0.76);
    final other = Size.lerp(computer, phone, values.otherIsPhone)!;
    const gap = 64.0;
    final total = phone.width + gap + other.width;
    var left = (size.width - total) / 2;
    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    // A narrow cell beside the rows shrinks the pair from the centre.
    final fit = math.min(1.0, size.width / (total + 24));
    if (fit < 1) {
      canvas.translate(size.width / 2, h / 2);
      canvas.scale(fit);
      canvas.translate(-size.width / 2, -h / 2);
    }
    final mine = Offset(left, 0) & phone;
    left += phone.width + gap;
    // A computer screen sits above its stand; a phone fills the height.
    final otherTop = lerpDouble(h * 0.04, 0, values.otherIsPhone)!;
    final theirs = Offset(left, otherTop) & other;

    // The connection: dashes once paired, a line while connected.
    final y = h * 0.42;
    final from = Offset(mine.right + 6, y);
    final to = Offset(theirs.left - 6, y);
    final dashes = values.paired * (1 - values.connected);
    if (dashes > 0) {
      final paint = Paint()
        ..color = frame.withValues(alpha: frame.a * 0.6 * dashes)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (var x = from.dx; x < to.dx; x += 9) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 3, to.dx), y), paint);
      }
    }
    if (values.connected > 0) {
      final paint = Paint()
        ..color = link.withValues(alpha: link.a * values.connected)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      final end = Offset.lerp(from, to, values.connected)!;
      canvas.drawLine(from, end, paint);
      canvas.drawCircle(from, 3.5, paint);
      canvas.drawCircle(end, 3.5, paint);
    }

    _device(
      canvas,
      mine,
      known: 1,
      radius: h * 0.08,
      received: values.phoneGets,
    );
    // The stand of a computer, gone as it turns into a phone.
    final stand = (1 - values.otherIsPhone) * (0.4 + 0.6 * values.paired);
    if (stand > 0) {
      final paint = Paint()
        ..color = frame.withValues(alpha: frame.a * stand)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      final foot = theirs.bottom + (h - theirs.bottom) * 0.55;
      canvas.drawLine(
        Offset(theirs.center.dx, theirs.bottom),
        Offset(theirs.center.dx, foot),
        paint,
      );
      canvas.drawLine(
        Offset(theirs.center.dx - theirs.width * 0.18, foot),
        Offset(theirs.center.dx + theirs.width * 0.18, foot),
        paint,
      );
    }
    _device(
      canvas,
      theirs,
      known: values.paired,
      radius: lerpDouble(h * 0.05, h * 0.08, values.otherIsPhone)!,
      received: values.otherGets,
      phone: values.otherIsPhone,
    );
    canvas.restore();
  }

  /// A device's screen; [received] songs from the other device sit on top
  /// of its list in the link colour. A device not [known] yet is a dashed
  /// outline with an empty screen.
  void _device(
    Canvas canvas,
    Rect bounds, {
    required double known,
    required double radius,
    required double received,
    double phone = 1,
  }) {
    final outer = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
    canvas.save();
    canvas.clipRRect(outer);
    if (phone > 0) {
      _phoneLibrary(canvas, bounds, known * phone, received * phone);
    }
    if (phone < 1) {
      _computerLibrary(
        canvas,
        bounds,
        known * (1 - phone),
        received * (1 - phone),
      );
    }
    canvas.restore();
    Paint stroke(double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = frame.withValues(alpha: frame.a * alpha);
    final edge = Path()..addRRect(outer.deflate(0.75));
    if (known > 0) canvas.drawPath(edge, stroke(known));
    if (known < 1) {
      final dashes = Path();
      for (final metric in edge.computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += 8) {
          dashes.addPath(metric.extractPath(d, d + 4), Offset.zero);
        }
      }
      canvas.drawPath(dashes, stroke(0.7 * (1 - known)));
    }
  }

  Paint _fill(Color color, double alpha) =>
      Paint()..color = color.withValues(alpha: color.a * alpha);

  void _bar(Canvas canvas, Offset from, double to, double width, Paint paint) {
    canvas.drawLine(
      from,
      Offset(to, from.dy),
      paint
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  /// The phone app's Library: the large title, the search field, the songs
  /// in joined boxes with a play button, and the floating bar at the foot.
  void _phoneLibrary(Canvas canvas, Rect r, double shown, double received) {
    if (shown <= 0) return;
    final w = r.width;
    final h = r.height;
    final start = r.left + w * 0.1;
    final end = r.right - w * 0.1;
    _bar(
      canvas,
      Offset(start + 1, r.top + h * 0.1),
      r.left + w * 0.5,
      h * 0.035,
      _fill(text, 0.8 * shown),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(
        start,
        r.top + h * 0.155,
        end,
        r.top + h * 0.215,
        Radius.circular(h * 0.03),
      ),
      _fill(box, shown),
    );
    final rowHeight = h * 0.115;
    final gap = rowHeight * 0.08;
    final rows = [
      for (var i = 0; i < 2; i++) (received, true),
      for (var i = 0; i < 3; i++) (shown, false),
    ].where((row) => row.$1 > 0.001).toList();
    var top = r.top + h * 0.25;
    for (var i = 0; i < rows.length; i++) {
      final (alpha, theirs) = rows[i];
      final outer = Radius.circular(rowHeight * 0.36);
      final inner = Radius.circular(rowHeight * 0.1);
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          start,
          top,
          end,
          top + rowHeight,
          topLeft: i == 0 ? outer : inner,
          topRight: i == 0 ? outer : inner,
          bottomLeft: i == rows.length - 1 ? outer : inner,
          bottomRight: i == rows.length - 1 ? outer : inner,
        ),
        _fill(box, alpha),
      );
      final cover = rowHeight * 0.66;
      final inset = (rowHeight - cover) / 2;
      canvas.drawRRect(
        RRect.fromLTRBR(
          start + inset,
          top + inset,
          start + inset + cover,
          top + inset + cover,
          Radius.circular(cover * 0.2),
        ),
        _fill(theirs ? link : quiet, alpha),
      );
      final play = rowHeight * 0.26;
      final lines = start + inset * 2 + cover;
      final lineEnd = end - inset - play * 2 - inset;
      _bar(
        canvas,
        Offset(lines, top + rowHeight * 0.38),
        lineEnd,
        rowHeight * 0.12,
        _fill(theirs ? link : text, (theirs ? 1 : 0.55) * alpha),
      );
      _bar(
        canvas,
        Offset(lines, top + rowHeight * 0.66),
        lines + (lineEnd - lines) * 0.6,
        rowHeight * 0.1,
        _fill(quiet, alpha),
      );
      canvas.drawCircle(
        Offset(end - inset - play, top + rowHeight / 2),
        play,
        _fill(tint, alpha),
      );
      top += (rowHeight + gap) * alpha;
    }
    // The floating bar, the open tab a wider pill.
    final bar = RRect.fromLTRBR(
      r.center.dx - w * 0.3,
      r.bottom - h * 0.125,
      r.center.dx + w * 0.3,
      r.bottom - h * 0.05,
      Radius.circular(h),
    );
    canvas.drawRRect(bar, _fill(box, shown));
    final pad = bar.height * 0.18;
    canvas.drawRRect(
      RRect.fromLTRBR(
        bar.left + pad,
        bar.top + pad,
        bar.left + bar.width * 0.48,
        bar.bottom - pad,
        Radius.circular(h),
      ),
      _fill(tint, shown),
    );
    for (var i = 0; i < 2; i++) {
      canvas.drawCircle(
        Offset(bar.left + bar.width * (0.66 + i * 0.18), bar.center.dy),
        bar.height * 0.16,
        _fill(frame, 0.7 * shown),
      );
    }
  }

  /// The computer app's Library: the sidebar and a table of songs.
  void _computerLibrary(Canvas canvas, Rect r, double shown, double received) {
    if (shown <= 0) return;
    final w = r.width;
    final h = r.height;
    final side = Rect.fromLTRB(
      r.left + h * 0.08,
      r.top + h * 0.08,
      r.left + w * 0.24,
      r.bottom - h * 0.08,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(side, Radius.circular(h * 0.05)),
      _fill(box, shown),
    );
    for (var i = 0; i < 3; i++) {
      _bar(
        canvas,
        Offset(side.left + h * 0.07, side.top + h * (0.12 + i * 0.1)),
        side.right - h * (0.07 + (i.isOdd ? 0.06 : 0)),
        h * 0.035,
        _fill(quiet, shown),
      );
    }
    final start = side.right + h * 0.1;
    final end = r.right - h * 0.1;
    _bar(
      canvas,
      Offset(start + 1, r.top + h * 0.15),
      start + (end - start) * 0.3,
      h * 0.05,
      _fill(text, 0.8 * shown),
    );
    final rowHeight = h * 0.12;
    var top = r.top + h * 0.27;
    final rows = [
      for (var i = 0; i < 2; i++) (received, true),
      for (var i = 0; i < 4; i++) (shown, false),
    ];
    for (final (alpha, theirs) in rows) {
      if (alpha <= 0.001) continue;
      final cover = rowHeight * 0.7;
      canvas.drawRRect(
        RRect.fromLTRBR(
          start,
          top,
          start + cover,
          top + cover,
          Radius.circular(cover * 0.2),
        ),
        _fill(theirs ? link : quiet, alpha),
      );
      final y = top + cover / 2;
      _bar(
        canvas,
        Offset(start + cover * 1.6, y),
        start + (end - start) * 0.62,
        rowHeight * 0.16,
        _fill(theirs ? link : text, (theirs ? 1 : 0.55) * alpha),
      );
      // The length at the end of the row.
      _bar(
        canvas,
        Offset(end - (end - start) * 0.1, y),
        end,
        rowHeight * 0.16,
        _fill(quiet, alpha),
      );
      top += rowHeight * alpha;
    }
  }

  @override
  bool shouldRepaint(_LinkPainter old) =>
      old.values != values ||
      old.rtl != rtl ||
      old.box != box ||
      old.frame != frame ||
      old.quiet != quiet ||
      old.link != link ||
      old.text != text ||
      old.tint != tint;
}
