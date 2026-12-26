import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/source_row.dart';

class _FileRow {
  _FileRow(this.piece, this.name, this.icon);

  final PicturePiece piece;
  String name;
  IconData icon;
  double labelWidth = 0;
}

/// How good downloads are, who is asked for them, where they go and what is
/// written into them.
class DownloadPictures {
  DownloadPictures(this.kit) : _row = SourceRow(kit, 'extension');

  final PictureCanvas kit;
  final SourceRow _row;

  PictureFacts get _facts => kit.facts;

  // ---- quality

  static const _most = 3;

  // A tablet header also changes height while its page scrolls.
  static double _tall(Size size) => smooth(segment(size.height, 226, 294));

  /// Covers that fill up as they are downloaded, as many as go at once, over
  /// a sound wave as fine as the files are.
  void quality(Rect room, double open, {Size? tile, Size? head}) {
    // Choose each layout at rest. A growing card can cross both breakpoints.
    final from = tile ?? head ?? room.size;
    final to = head ?? room.size;
    final tall = _tall(to);
    final count = clamped(
      _facts.downloadsAtOnce.toDouble(),
      1,
      _most.toDouble(),
    ).toInt();
    final line = room.top + room.height * mix(.54, mix(.31, .34, tall), open);

    // The tile: one large cover and two small ones beside it.
    final large = math.min(
      room.height * (from.height < 120 ? .41 : .35),
      room.width * .26,
    );
    final small = large * .45;
    final tileLeft = room.center.dx - large * 1.1 - small;

    // The page: one row of equal covers. Spring the space given up for
    // each extra cover, so resizing the card itself has no delay.
    final limit = math.min(room.height * .225, 56.0);
    double halfFor(int n) =>
        math.min(limit, (room.width - 44 - (n - 1) * 10) / n / 2);
    var half = halfFor(1);
    for (var n = 2; n <= _most; n++) {
      half +=
          (halfFor(n) - halfFor(n - 1)) *
          kit.spring(
            ('download size', n),
            count >= n ? 1 : 0,
            stiffness: 200,
            damping: .85,
          );
    }
    final there = [
      for (var i = 0; i < _most; i++)
        clamped(
          kit.spring(
            ('download', i),
            i < count ? 1 : 0,
            stiffness: 220,
            damping: .7,
          ),
        ),
    ];
    final cell = half * 2 + 10;
    var x = room.center.dx - (there.reduce((a, b) => a + b) * cell - 10) / 2;
    for (var i = 0; i < _most; i++) {
      final shown = mix(1, there[i], open);
      final size = mix(i == 0 ? large : small, half, open) * shown;
      final tileX = i == 0 ? tileLeft + large : tileLeft + large * 2.2 + small;
      final tileY = switch (i) {
        0 => line,
        1 => line - (large - small),
        _ => line + (large - small),
      };
      if (size > 1) {
        _filling(
          i,
          Offset(mix(tileX, x + half * there[i], open), mix(tileY, line, open)),
          size,
        );
      }
      x += cell * there[i];
    }

    final step = kit.spring('download steps', switch (_facts.quality) {
      PictureQuality.small => 13,
      PictureQuality.cd => 3.2,
      PictureQuality.hiRes => 0,
    });
    if (open > 0 && room.height > 150) {
      final fade = smooth(segment(room.height, 150, 180));
      kit.faded(open * fade, () {
        final y = room.top + room.height * mix(.655, .62, tall);
        kit.stroke(_wave(room, y, step), 5, kit.scheme.primary);
      });
    }
    final facts = _facts;
    kit.caption(
      room,
      open,
      'quality',
      facts.words.songSize(facts.format, facts.songMegabytes),
    );
  }

  void _filling(int i, Offset middle, double half) {
    final box = Rect.fromCircle(center: middle, radius: half);
    final done = (kit.now * (.13 + i * .023) + i * .31) % 1.25;
    kit.clipped(RRect.fromRectAndRadius(box, Radius.circular(half * .32)), () {
      kit.canvas.drawRect(box, kit.fillPaint(kit.scheme.surface));
      kit.coverIn(i, box, alpha: .32);
      final level = box.bottom - box.height * clamped(done);
      final swell = done < 1 ? 2.4 : 0.0;
      final path = Path()..moveTo(box.left, box.bottom);
      for (var j = 0; j <= 12; j++) {
        final x = box.left + j / 12 * box.width;
        path.lineTo(x, level + math.sin(x / 9 + kit.now * 5 + i) * swell);
      }
      path
        ..lineTo(box.right, box.bottom)
        ..close();
      kit.canvas
        ..save()
        ..clipPath(path);
      kit.coverIn(i, box);
      kit.canvas.restore();
    });
  }

  /// A sound wave in steps of [step], smooth at 0.
  Path _wave(Rect room, double y, double step) {
    final height = math.min(room.height * .05, 18.0);
    final fine = 1 - clamped(step / 6);
    final path = Path();
    final from = room.left + 26;
    for (var x = from; x <= room.right - 26; x += 1.5) {
      final at = step > 1.5 ? (x / step).floor() * step : x;
      final dy =
          math.sin(at / 13 - kit.now * 1.4) * height +
          math.sin(at / 5 - kit.now * 2) * height * .3 * fine;
      x == from ? path.moveTo(x, y + dy) : path.lineTo(x, y + dy);
    }
    return path;
  }

  // ---- extensions

  /// A song asks the first extension, and the next one when it is missing
  /// there and the app may go on.
  void extensions(Rect room, double open) {
    final sources = _facts.extensions;
    final count = SourceRow.shown(sources);
    final y = room.top + room.height * mix(.53, .46, open);
    // The fewer there are, the more room each of them has on a tile.
    final (tall, wide) = switch (count) {
      0 || 1 => (.4, .3),
      2 => (.37, .19),
      _ => (.34, .16),
    };
    final radius = math.min(
      math.min(
        room.height * mix(tall, .23, open),
        room.width * mix(wide, .15, open),
      ),
      74.0,
    );
    final words = _facts.words;
    if (count == 0) {
      kit
        ..shape(
          SoftShape.cookie9,
          room.center.dx,
          y,
          radius,
          kit.scheme.surface,
          kit.now * .12,
        )
        ..glyph(
          Icons.extension,
          room.center.dx,
          y,
          radius * mix(1.04, .9, open),
          kit.scheme.onSurfaceVariant,
        )
        ..caption(room, open, 'extensions', words.noExtensions);
      return;
    }

    double xOf(int i) => room.left + room.width * SourceRow.placeOf(i, count);
    final fallback = count > 1
        ? clamped(kit.flag('fallback', _facts.fallback))
        : 0.0;
    kit.faded(fallback, () {
      final gaps = [
        for (var i = 0; i < count - 1; i++)
          (
            from: xOf(i) + radius * SourceRow.sizeOf(i) * 1.14,
            to: xOf(i + 1) - radius * SourceRow.sizeOf(i + 1) * 1.14,
          ),
      ];
      // As many in each gap as the smallest has room for.
      final least = gaps.map((gap) => gap.to - gap.from).reduce(math.min);
      final dots = clamped((least / 9).floorToDouble(), 1, 3).toInt();
      for (final gap in gaps) {
        for (var j = 1; j <= dots; j++) {
          kit.dot(
            mix(gap.from, gap.to, j / (dots + 1)),
            y,
            clamped(least / 5, 1.5, 3),
            kit.onGround.withValues(alpha: .5),
          );
        }
      }
    });

    const every = 3.4;
    final time = kit.now / every;
    final share = time - time.floor();
    final missing = count > 1 && time.floor().isOdd;
    final goesOn = missing && fallback > .5;
    _row.paint(
      sources,
      room,
      y,
      radius,
      bump: (i) {
        final here = goesOn ? i == 1 : !missing && i == 0;
        if (!here) return 0;
        final start = i == 0 ? .34 : .62;
        return math.max(0, math.sin(clamped((share - start) / .3) * math.pi));
      },
    );

    final first = smooth(segment(share, .08, .34));
    final second = missing ? smooth(segment(share, .42, .62)) : 0.0;
    var x = mix(room.left - 10, xOf(0), first);
    var songY = y - math.sin(first * math.pi) * 40;
    if (count > 1) x = mix(x, xOf(1), second * fallback);
    songY -= math.sin(second * math.pi) * 46 * fallback;
    if (missing && !goesOn) {
      songY += segment(share, .42, .7) * room.height * .6;
    }
    final gone = missing
        ? (goesOn ? segment(share, .62, .7) : 0.0)
        : segment(share, .34, .42);
    kit
      ..cover(0, x, songY, 13 * (1 - gone), corner: 7)
      ..caption(room, open, 'extensions', words.askedFirst(sources.first.name));
  }

  // ---- files

  final _rows = <String, _FileRow>{};

  /// The folders a song goes into and its file, as they are named now.
  void files(Rect room, double open, {Size? tile, Size? head}) {
    final wanted = _wantedFiles();
    final depth = _facts.files.folders.length;
    for (final MapEntry(key: id, value: row) in _rows.entries) {
      if (!wanted.containsKey(id)) kit.aim(row.piece, false);
    }
    final fresh = _rows.isEmpty;
    var index = 0;
    for (final MapEntry(key: id, value: file) in wanted.entries) {
      final indent = math.min(index, depth).toDouble();
      final at = index.toDouble();
      final row = _rows[id] ??= _FileRow(
        PicturePiece(indent, at, there: fresh),
        file.name,
        file.icon,
      );
      row
        ..name = file.name
        ..icon = file.icon
        ..labelWidth = kit.spring(
          ('file', id),
          kit.widthOf(file.name, .45, 640),
          stiffness: 240,
          damping: .85,
        );
      kit.aim(row.piece, true, indent, at);
      index++;
    }

    final from = tile ?? head ?? room.size;
    final to = head ?? room.size;
    double least(Size size) => size.height < 120 ? 11 : 18;
    double most(Size size) => mix(34, 46, _tall(size));
    final lines = math.max(mix(2.4, 5, open), wanted.length);
    final roomy = clamped(
      (room.height - 24) / lines - 5,
      mix(least(from), least(to), open),
      mix(most(from), most(to), open),
    );
    // Fit the final names, but centre the rows as drawn. Measuring names
    // in row heights keeps the springs independent of the opening card.
    double widestAt(double height, {bool moving = false}) {
      var widest = 0.0;
      for (final row in _rows.values) {
        final piece = row.piece;
        final share = moving ? clamped(piece.shown.value) : piece.shown.target;
        if (share == 0) continue;
        final x = moving ? piece.x.value : piece.x.target;
        final label = moving ? row.labelWidth : kit.widthOf(row.name, .45, 640);
        widest = math.max(
          widest,
          share * (x * math.min(height * .82, 30) + _fileWidth(label, height)),
        );
      }
      return widest;
    }

    // A long name makes the rows a little smaller before it is cut.
    final height = roomy * clamped((room.width - 28) / widestAt(roomy), .75, 1);
    final step = height + clamped(height * .22, 3, 10);
    final indent = math.min(height * .82, 30.0);
    final count = kit.spring(
      'file count',
      wanted.length.toDouble(),
      stiffness: 190,
      damping: .8,
    );
    final top = room.top + (room.height - count * step + step - height) / 2;
    final widest = widestAt(height, moving: true);
    final left = room.left + math.max(14, (room.width - widest) / 2);
    for (final MapEntry(key: id, value: row) in _rows.entries) {
      final shown = row.piece.shown.value;
      if (shown < .02) continue;
      final x = left + row.piece.x.value * indent;
      _file(
        id,
        row,
        Offset(x, top + row.piece.y.value * step + height / 2),
        height,
        room.right - x - 14,
        shown,
      );
    }
  }

  Map<String, ({String name, IconData icon})> _wantedFiles() {
    final files = _facts.files;
    final wanted = <String, ({String name, IconData icon})>{};
    for (final folder in files.folders) {
      var id = 'folder $folder';
      while (wanted.containsKey(id)) {
        id = '$id again';
      }
      wanted[id] = (name: _named(folder), icon: Icons.folder);
    }
    wanted['song'] = (name: _named(files.name), icon: Icons.music_note);
    if (files.folderCover) {
      wanted['cover'] = (name: 'folder.jpg', icon: Icons.image);
    }
    return wanted;
  }

  String _named(String pattern) {
    final song = kit.songAt(0);
    final words = _facts.words;
    // A name in a path has no slashes.
    String or(String? own, String example) =>
        own == null || own.isEmpty ? example : own.replaceAll('/', '_');
    return pattern
        .replaceAll(PictureFiles.title, or(song?.title, words.exampleTitle))
        .replaceAll(PictureFiles.artist, or(song?.artist, words.exampleArtist))
        .replaceAll(PictureFiles.album, or(song?.album, words.exampleAlbum))
        .replaceAll(PictureFiles.playlist, words.examplePlaylist);
  }

  double _fileWidth(double label, double height) =>
      clamped(label * height, 0, 400) + height * 1.55;

  void _file(
    String id,
    _FileRow row,
    Offset at,
    double height,
    double most,
    double shown,
  ) {
    final scheme = kit.scheme;
    final song = id == 'song';
    final size = height * .45;
    final width = math.min(_fileWidth(row.labelWidth, height), most);
    kit.faded(shown, () {
      kit.placed(at.dx, at.dy, scale: mix(.8, 1, shown), () {
        kit
          ..box(
            0,
            -height / 2,
            width,
            height,
            height * .36,
            song ? scheme.primary : scheme.surface,
          )
          ..glyph(
            row.icon,
            height * .58,
            0,
            height * .58,
            song ? scheme.onPrimary : scheme.onSurfaceVariant,
          )
          ..rolling(
            ('file', id),
            row.name,
            height * 1.06,
            height * .16,
            size,
            640,
            song ? scheme.onPrimary : scheme.onSurface,
            maxWidth: width - height * 1.45,
          );
      });
    });
  }

  // ---- tags

  final _tags = <String, PicturePiece>{};

  /// The cover and the words written into a file. A small cover shows its
  /// squares.
  void tags(Rect room, double open, {Size? head}) {
    // Tags is the second tab. Back fades it into Files, so keep its page
    // layout together until it is gone, including the breaks between words.
    if (head == null || head.isEmpty || open == 1) {
      _drawTags(room, open);
      return;
    }
    final fit = math.min(room.width / head.width, room.height / head.height);
    kit.placed(
      room.center.dx - head.width * fit / 2,
      room.center.dy - head.height * fit / 2,
      scale: fit,
      () => _drawTags(Offset.zero & head, 1),
    );
  }

  void _drawTags(Rect room, double open) {
    final scheme = kit.scheme;
    final written = clamped(kit.flag('tags', _facts.writesTags));
    final tall = room.width < 560 ? _tall(room.size) : 0.0;
    final half = mix(
      math.min(
        math.min(room.height * .34, room.width * (room.width < 200 ? .17 : .2)),
        100,
      ),
      math.min(room.height * .24, 100),
      tall,
    );
    // A wide head keeps the two together in its middle.
    final side = math.max(mix(18, 26, open), (room.width - 560) / 2);
    final x = mix(room.left + side + half, room.center.dx, tall);
    final y = room.top + room.height * mix(.5, .33, tall);
    _tagCover(x, y, half, written);

    // As a narrow header expands, pass below the cover before moving left.
    final down = smooth(segment(tall, 0, .5));
    final across = smooth(segment(tall, .5, 1));
    final start = mix(x + half + mix(12, 20, open), room.left + 24, across);
    final width = room.right - math.max(12, side - 8) - start;
    // A tile's words shrink with it, a wide head's grow.
    final scale = clamped(
      math.min(room.height / 150, room.width / 300),
      .62,
      room.width > 560 ? 1.3 : 1,
    );
    final height = 32 * scale;
    final step = height + 7 * scale;
    final top = mix(room.top + 10, y + half + 26, down);
    final rows = ((room.bottom - 10 - top + 7 * scale) / step).floor();

    final words = _tagWords();
    final places = <String, ({double x, double row, double width})>{};
    var along = 0.0;
    var row = 0;
    for (final MapEntry(key: id, value: word) in words.entries) {
      final wide = math.min(
        kit.widthOf(word, 14.5 * scale, 620) + 26 * scale,
        width,
      );
      if (along > 0 && along + wide > width) {
        along = 0;
        row++;
      }
      if (row >= rows) break;
      places[id] = (x: along, row: row.toDouble(), width: wide);
      along += wide + 7 * scale;
    }
    final used = kit.spring('tag rows', math.min(row + 1, rows).toDouble());
    final first = mix(
      room.center.dy - (used * step - 7 * scale) / 2,
      y + half + 26,
      down,
    );

    final fresh = _tags.isEmpty;
    for (final MapEntry(key: id, value: word) in _allTags().entries) {
      final place = places[id];
      final piece = _tags[id] ??= PicturePiece(
        place?.x ?? 0,
        place?.row ?? 0,
        there: fresh && place != null && _facts.writesTags,
      );
      kit.aim(piece, place != null && _facts.writesTags, place?.x, place?.row);
      final shown = piece.shown.value;
      if (shown < .02) continue;
      final wide =
          place?.width ??
          math.min(kit.widthOf(word, 14.5 * scale, 620) + 26 * scale, width);
      kit.faded(
        shown,
        () => kit.placed(
          start + piece.x.value + wide / 2,
          first + piece.y.value * step + height / 2,
          scale: mix(.7, 1, shown),
          () => kit
            ..box(
              -wide / 2,
              -height / 2,
              wide,
              height,
              height / 2,
              id == 'title' ? scheme.primary : scheme.surface,
            )
            ..text(
              word,
              0,
              5 * scale,
              14.5 * scale,
              620,
              id == 'title' ? scheme.onPrimary : scheme.onSurface,
              centered: true,
              maxWidth: wide - 20 * scale,
            ),
        ),
      );
    }
  }

  void _tagCover(double x, double y, double half, double written) {
    final scheme = kit.scheme;
    final corner = math.min(22.0, half * .36);
    kit
      ..box(x - half, y - half, half * 2, half * 2, corner, scheme.surface)
      ..faded(
        1 - written,
        () => kit.glyph(Icons.music_note, x, y, half, scheme.outlineVariant),
      );
    final side = switch (_facts.tagCoverSize) {
      0 => 0,
      <= 500 => 26,
      <= 1000 => 60,
      _ => 120,
    };
    kit.faded(written, () {
      if (side == 0) {
        kit.cover(0, x, y, half, corner: corner);
      } else {
        kit.coarseCover(0, side, x, y, half, corner);
      }
    });
  }

  Map<String, String> _allTags() {
    final words = _facts.words;
    final title = kit.songAt(0)?.title ?? '';
    return {
      'title': title.isEmpty ? words.exampleTitle : title,
      'genre': words.genre,
      'label': words.label,
      'composer': words.composer,
      'copyright': words.copyright,
      'comment': words.comment,
      'isrc': words.isrc,
      'upc': words.upc,
    };
  }

  Map<String, String> _tagWords() =>
      _allTags()..removeWhere((id, _) => _facts.skippedTags.contains(id));

  // ---- shared

  bool get isSettling =>
      _rows.values.any((row) => !PictureCanvas.isPieceResting(row.piece)) ||
      _tags.values.any((tag) => !PictureCanvas.isPieceResting(tag));

  void step(double seconds) {
    for (final row in _rows.values) {
      kit.stepPiece(row.piece, seconds);
    }
    _rows.removeWhere((id, row) {
      final gone = row.piece.shown.target == 0 && row.piece.shown.isResting;
      if (gone) kit.forgetText(('file', id));
      return gone;
    });
    for (final tag in _tags.values) {
      kit.stepPiece(tag, seconds);
    }
  }
}
