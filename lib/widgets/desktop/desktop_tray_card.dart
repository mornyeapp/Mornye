import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/outside/notice.dart';
import 'package:mornye/services/outside/notice_pictures.dart';

/// One download of the card's bar: how full it is, or that it was lost.
typedef TrayPart = ({Color? color, double fill, bool lost});

/// A run of downloads below the song. [parts] is empty for a long run,
/// which has one bar for all of it.
typedef TrayRun = ({
  String title,
  String count,
  double part,
  List<TrayPart> parts,
  int current,
  OutsideCover? cover,
});

/// The song on the card. [shuffled] and [loved] are null where they cannot
/// be changed, [part] while nobody knows how long the song is.
typedef TraySong = ({
  String title,
  String artist,
  OutsideCover? cover,
  bool playing,
  bool? shuffled,
  bool? loved,
  double? part,
});

/// The card on top of the menu in the menu bar or the taskbar's corner. The
/// app draws it whole; the system's side lays its buttons over [areas].
class TrayCard {
  TrayCard({
    this.song,
    this.run,
    this.look = const OutsideLook(),
    TargetPlatform? platform,
  }) : mac = (platform ?? defaultTargetPlatform) == TargetPlatform.macOS {
    assert(song != null || run != null);
  }

  final TraySong? song;
  final TrayRun? run;
  final OutsideLook look;

  /// Rounded like the menu on a Mac; the menu's own top on Windows.
  final bool mac;

  static const width = 252.0;
  static const _runHeight = 54.0;

  double get _songHeight => song == null
      ? 0
      : mac
      ? 106
      : 94;

  Size get size => Size(width, _songHeight + (run == null ? 0 : _runHeight));

  Rect get _card =>
      mac ? Rect.fromLTRB(5, 0, width - 5, size.height) : Offset.zero & size;

  OutsideTones get tones => outsideTones(
    look.coverColors
        ? (song?.cover ?? run?.cover)?.color ?? outsideBrand
        : outsideBrand,
  );

  /// The commands and where each can be pressed, from left to right.
  Map<String, Rect> get areas {
    final card = _card;
    final song = this.song;
    Rect round(double x, double y, double radius) =>
        Rect.fromCircle(center: Offset(x, y), radius: radius);
    final Map<String, Rect> commands;
    if (song == null) {
      commands = const {};
    } else if (mac) {
      const y = 81.0;
      final middle = card.center.dx;
      commands = {
        if (song.shuffled != null) 'shuffle': round(card.left + 24, y, 15),
        'previous': round(middle - 47, y, 15),
        'playPause': round(middle, y, 17),
        'next': round(middle + 47, y, 15),
        if (song.loved != null) 'favorite': round(card.right - 24, y, 15),
      };
    } else {
      commands = {
        'previous': const Rect.fromLTWH(94, 54, 32, 28),
        'next': const Rect.fromLTWH(129, 54, 32, 28),
        'playPause': round(card.right - 34, 68, 20),
      };
    }
    return {
      ...commands,
      if (run != null)
        'downloads': Rect.fromLTRB(
          card.left,
          _songHeight,
          card.right,
          size.height,
        ),
    };
  }

  void paint(Canvas canvas) {
    final card = _card;
    final tones = this.tones;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(card, Radius.circular(mac ? 9 : 0)))
      ..drawRect(card, Paint()..color = tones.card);
    if (song case final song?) _paintSong(canvas, song, tones);
    if (run case final run?) _paintRun(canvas, run, tones);
    canvas.restore();
  }

  void _paintSong(Canvas canvas, TraySong song, OutsideTones tones) {
    final card = _card;
    final (at, radius) = mac
        ? (Offset(card.left + 36, 35), 24.0)
        : (const Offset(47, 47), 35.0);
    _cover(canvas, song.cover, at, radius);
    final left = mac ? card.left + 70 : 94.0;
    final room = card.right - 14 - left;
    _words(
      canvas,
      song.title,
      Offset(left, mac ? 13 : 13),
      room,
      TextStyle(
        fontSize: mac ? 13 : 14,
        fontWeight: mac ? FontWeight.w600 : FontWeight.w700,
        color: tones.on,
      ),
    );
    _words(
      canvas,
      song.artist,
      Offset(left, mac ? 30 : 32),
      room,
      TextStyle(fontSize: 11.5, color: tones.soft),
    );
    if ((mac, song.part) case (true, final part?)) {
      _bar(canvas, Rect.fromLTWH(left, 51, room, 3), part, tones.accent);
    }
    for (final MapEntry(key: command, value: place) in areas.entries) {
      _command(canvas, song, command, place, tones);
    }
  }

  void _command(
    Canvas canvas,
    TraySong song,
    String command,
    Rect place,
    OutsideTones tones,
  ) {
    final on = switch (command) {
      'shuffle' => song.shuffled ?? false,
      'favorite' => song.loved ?? false,
      _ => false,
    };
    final IconData icon;
    switch (command) {
      case 'shuffle':
        icon = CupertinoIcons.shuffle;
      case 'favorite':
        icon = on ? CupertinoIcons.star_fill : CupertinoIcons.star;
      case 'previous':
        icon = mac ? CupertinoIcons.backward_fill : Icons.skip_previous_rounded;
      case 'next':
        icon = mac ? CupertinoIcons.forward_fill : Icons.skip_next_rounded;
      case 'playPause':
        icon = mac
            ? (song.playing
                  ? CupertinoIcons.pause_fill
                  : CupertinoIcons.play_fill)
            : (song.playing ? Icons.pause_rounded : Icons.play_arrow_rounded);
        final fill = Paint()..color = tones.accent;
        if (mac) {
          canvas.drawCircle(place.center, 15.5, fill);
        } else {
          final (x, y) = (place.center.dx, place.center.dy);
          canvas.drawPath(placePath(SoftShape.cookie9.path, x, y, 20), fill);
        }
        return paintOutsideIcon(
          canvas,
          icon,
          // A triangle looks centred a little to the right.
          place.center.translate(mac && !song.playing ? 1 : 0, 0),
          mac ? 15 : 21,
          tones.onAccent,
        );
      default:
        return;
    }
    if (!mac) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(place, const Radius.circular(10)),
        Paint()..color = tones.tonal,
      );
    }
    paintOutsideIcon(
      canvas,
      icon,
      place.center,
      18,
      on
          ? tones.accent
          : mac
          ? tones.on
          : tones.onTonal,
    );
  }

  void _paintRun(Canvas canvas, TrayRun run, OutsideTones tones) {
    final card = _card;
    final top = _songHeight;
    if (song != null) {
      canvas.drawRect(
        mac
            ? Rect.fromLTRB(card.left + 14, top, card.right - 14, top + 1)
            : Rect.fromLTRB(card.left, top, card.right, top + 1),
        Paint()..color = tones.tonal,
      );
    }
    final left = card.left + 14;
    final right = card.right - 14;
    final count = _painter(
      run.count,
      TextStyle(
        fontSize: 11.5,
        color: tones.soft,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      ),
      right - left,
    );
    count.paint(canvas, Offset(right - count.width, top + 11));
    _words(
      canvas,
      run.title,
      Offset(left, top + 10),
      right - left - count.width - 10,
      TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tones.on),
    );
    count.dispose();

    final line = Rect.fromLTRB(left, top + 37, right, top + 41);
    var at = line.left + line.width * run.part;
    if (run.parts.isEmpty) {
      _bar(canvas, line, run.part, _lively(run.cover?.color, tones));
    } else {
      const gap = 3.0;
      final count = run.parts.length;
      final each = (line.width - gap * (count - 1)) / count;
      for (final (index, part) in run.parts.indexed) {
        final from = line.left + index * (each + gap);
        final place = Rect.fromLTWH(from, line.top, each, line.height);
        final color = _lively(part.color, tones);
        if (index == run.current) at = from + each * part.fill;
        if (part.lost) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              place.deflate(.5),
              const Radius.circular(2),
            ),
            Paint()
              ..style = PaintingStyle.stroke
              ..color = color,
          );
        } else {
          _bar(canvas, place, part.fill, color);
        }
      }
    }
    if (run.cover != null) {
      const radius = 9.0;
      final x = at.clamp(line.left + radius, line.right - radius);
      _cover(canvas, run.cover, Offset(x, line.center.dy), radius);
    }
  }

  /// The colour of a cover as a line on the dark card.
  Color _lively(Color? cover, OutsideTones tones) => !look.coverColors
      ? tones.accent
      : outsideTones(cover ?? outsideBrand).accent;

  void _bar(Canvas canvas, Rect place, double part, Color color) {
    final corner = Radius.circular(place.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(place, corner),
      Paint()..color = color.withValues(alpha: .28),
    );
    if (part <= 0) return;
    final width = math.max(place.height, place.width * math.min(1.0, part));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(place.left, place.top, width, place.height),
        corner,
      ),
      Paint()..color = color,
    );
  }

  void _cover(Canvas canvas, OutsideCover? cover, Offset at, double radius) =>
      paintOutsideCover(
        canvas,
        cover,
        outsideOutline(look.cut, SoftShape.cookie9, at, radius),
        at,
        radius,
      );

  TextPainter _painter(String text, TextStyle style, double room) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(
            fontFamily: mac ? '.AppleSystemUIFont' : 'Segoe UI Variable Text',
            fontFamilyFallback: mac ? null : const ['Segoe UI'],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(0, room));

  void _words(
    Canvas canvas,
    String text,
    Offset at,
    double room,
    TextStyle style,
  ) {
    if (text.isEmpty) return;
    _painter(text, style, room)
      ..paint(canvas, at)
      ..dispose();
  }

  /// What the system's side needs: the pixels at [scale] (RGBA), and each
  /// command with its place and its label.
  Future<Map<String, Object>> toNative(
    double scale, {
    required Map<String, String> labels,
  }) async {
    final size = this.size;
    return {
      'width': size.width,
      'height': size.height,
      'pixelWidth': (size.width * scale).round(),
      'pixelHeight': (size.height * scale).round(),
      'color': tones.card.toARGB32() & 0xffffff,
      'pixels': await drawOutsidePng(
        size,
        scale,
        paint,
        format: ui.ImageByteFormat.rawRgba,
      ),
      'areas': [
        for (final MapEntry(key: command, value: place) in areas.entries)
          {
            'action': command,
            'label': labels[command] ?? '',
            'left': place.left,
            'top': place.top,
            'width': place.width,
            'height': place.height,
          },
      ],
    };
  }
}

/// The covers of the last few songs, so that the card opens at once.
class TrayCovers {
  TrayCovers({this.load = loadOutsideCover});

  final Future<OutsideCover?> Function(String source) load;

  static const _kept = 14;

  /// A menu does not wait longer for a cover.
  static const patience = Duration(milliseconds: 150);
  final _covers = <String, Future<OutsideCover?>>{};

  Future<OutsideCover?> cover(String source) {
    if (source.isEmpty) return Future.value();
    final cover = _covers.remove(source) ?? load(source);
    _covers[source] = cover;
    while (_covers.length > _kept) {
      _drop(_covers.remove(_covers.keys.first)!);
    }
    return cover.timeout(patience, onTimeout: () => null);
  }

  void clear() {
    _covers.values.forEach(_drop);
    _covers.clear();
  }

  static void _drop(Future<OutsideCover?> cover) =>
      unawaited(cover.then((cover) => cover?.image?.dispose()));
}

/// The parts of a run's bar for its [songs]. [percent] covers the whole run;
/// what is left of it belongs to the songs coming in.
({List<TrayPart> parts, int current}) trayParts(
  List<RunSong> songs,
  List<OutsideCover?> covers,
  int percent,
) {
  final ended = songs
      .where((song) => song.state.index <= RunSongState.failed.index)
      .length;
  final running = songs.where((song) => song.state == RunSongState.now).length;
  final share = running == 0
      ? 0.0
      : ((percent / 100 * songs.length - ended) / running).clamp(0.0, 1.0);
  final now = songs.indexWhere((song) => song.state == RunSongState.now);
  final next = songs.indexWhere((song) => song.state == RunSongState.waiting);
  return (
    parts: [
      for (final (index, song) in songs.indexed)
        (
          color: covers[index]?.color,
          fill: switch (song.state) {
            RunSongState.done => 1.0,
            RunSongState.now => share,
            _ => 0.0,
          },
          lost: song.state == RunSongState.failed,
        ),
    ],
    current: now >= 0
        ? now
        : next >= 0
        ? next
        : songs.length - 1,
  );
}
