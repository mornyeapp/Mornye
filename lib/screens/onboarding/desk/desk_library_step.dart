import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/library_step.dart';

enum _Tab { songs, albums, artists, playlists }

/// The same twelve covers sort themselves four ways, picked from a list
/// beside them.
class DeskLibraryStep extends LibraryStep with DeskStep {
  DeskLibraryStep(super.host);

  static const _ink = Color(0xFF16211B);
  static const _row = Color(0xFFE1EAD8);
  static const _cover = 144.0;
  static const _rows = 9;
  static const _lengths = [
    '3:42', '4:05', '2:58', '3:31', '4:20', '3:12', '3:55', '2:47', '4:11', //
  ];
  static const _artistShapes = [
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.cookie9,
    SoftShape.sun,
    SoftShape.cookie9,
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.circle,
    SoftShape.clover,
  ];
  static const _playlists = [
    ('Morning train', 24),
    ('Late kitchen', 41),
    ('Long drives', 63),
    ('Deep focus', 18),
  ];
  static const _counts = [128, 24, 17, 4];

  final _items = [for (final shape in _artistShapes) LibraryItem(shape)];
  final _edge = ShapeMorph(SoftShape.square, stiffness: 120, damping: .6);

  _Tab _tab = _Tab.albums;
  _Tab? _former;
  double _changedAt = 0;
  bool _touched = false;

  @override
  double get controlsHeight => wide ? 265 : 58;

  @override
  void enter() {
    final random = math.Random(7);
    _former = null;
    _tab = _Tab.albums;
    _changedAt = stage.now;
    // The song itself flies in from the step before.
    _items.first
      ..x.jump(320)
      ..y.jump(232)
      ..size.jump(284 / _cover);
    for (final (i, item) in _items.indexed.skip(1)) {
      item
        ..x.jump(60 + random.nextDouble() * 520)
        ..y.jump(800 + i * 36)
        ..size.jump(.6)
        ..turn.jump(random.nextDouble() * 2 - 1);
    }
  }

  @override
  void leave() => _touched = true;

  @override
  void update() {
    final t = time;
    if (!_touched && !stage.still && !stage.isRead && leaving == 0) {
      _show(
        t > 8
            ? _Tab.albums
            : t > 6.2
            ? _Tab.playlists
            : t > 4.2
            ? _Tab.artists
            : t > 2.4
            ? _Tab.songs
            : _Tab.albums,
      );
      if (t > 8) _touched = true;
    }
    final since = stage.now - _changedAt;
    for (final (i, item) in _items.indexed) {
      if (stage.still || since > i * .02 + (t < .6 ? .12 : 0)) {
        final (x, y, size, turn, corner) = _placeOf(i);
        item
          ..x.target = x
          ..y.target = y
          ..size.target = size
          ..turn.target = turn * math.pi / 180
          ..corner.target = corner;
      }
      item
        ..artist.target =
            _tab == _Tab.artists && (stage.still || since > i * .025) ? 1 : 0
        ..step(stage.frame);
    }
    _edge
      ..to(switch (_tab) {
        _Tab.songs => SoftShape.pill,
        _Tab.albums => SoftShape.square,
        _Tab.artists => SoftShape.circle,
        _Tab.playlists => SoftShape.clover,
      })
      ..step(stage.frame);
  }

  static double _gridX(int i) => 80.0 + i % 4 * 160;
  static double _gridY(int i) => 74.0 + i ~/ 4 * 199;

  (double, double, double, double, double) _placeOf(int i) => switch (_tab) {
    _Tab.songs => (
      40,
      32.0 + math.min(i, _rows - 1) * 65,
      i < _rows ? 45 / _cover : .06,
      0,
      11,
    ),
    _Tab.albums || _Tab.artists => (_gridX(i), _gridY(i), 1, 0, 24),
    _Tab.playlists => (
      156.0 + i ~/ 3 % 2 * 328 + const [0, -52, 52][i % 3],
      122.0 + i ~/ 6 * 306 + const [0, 10, 10][i % 3],
      .92,
      const [0.0, -12.0, 12.0][i % 3],
      24,
    ),
  };

  void _show(_Tab tab) {
    if (tab == _tab) return;
    _former = _tab;
    _tab = tab;
    _changedAt = stage.now;
    host.refresh();
  }

  @override
  bool move(int x, int y) {
    _touched = true;
    _show(_Tab.values[(_tab.index + x + y) % _Tab.values.length]);
    return true;
  }

  @override
  HeroPose get hero {
    final item = _items.first;
    final size = _cover * item.size.value;
    return HeroPose(
      item.x.value,
      item.y.value,
      size,
      mix(item.corner.value, size / 2, item.artist.value.clamp(0.0, 1.0)),
      turn: item.turn.value,
    );
  }

  @override
  void paintShapes(ShapeBrush brush) => brush.fill(
    const Color(0xFFD5E8D6),
    _edge,
    stage.width - 24,
    34,
    118 * stage.rise(time, after: .05, stiffness: 130),
    _tab == _Tab.songs
        ? -.5
        : stage.still
        ? 0
        : stage.now * -.06,
  );

  /// How far the rows and names of [tab] are shown. They leave quickly.
  double _shown(_Tab tab, int i) {
    final since = stage.now - _changedAt;
    if (tab == _tab) {
      return stage.rise(
        stage.still ? since : math.min(since, time - .3),
        after: .1 + i * .024,
        stiffness: 230,
        damping: .78,
      );
    }
    if (tab != _former || since > .2 || stage.still) return 0;
    return 1 - easeOut(since / .16);
  }

  @override
  void paintScene(ShapeBrush brush) {
    _paintRows(brush);
    // The front one of three comes last.
    for (final front in const [2, 1, 0]) {
      for (var i = front; i < _items.length; i += 3) {
        if (i > 0) _paintCover(brush, i);
      }
    }
    _paintNames(brush);
  }

  void _paintCover(ShapeBrush brush, int i) {
    final item = _items[i];
    if (_tab == _Tab.songs && i >= _rows && item.size.value < .09) return;
    final canvas = brush.canvas
      ..save()
      ..translate(item.x.value, item.y.value)
      ..rotate(item.turn.value)
      ..scale(item.size.value);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: _cover,
      height: _cover,
    );
    if (item.artist.value > .01) {
      canvas.clipPath(item.outline(_cover / 2));
    } else {
      canvas.clipRRect(
        RRect.fromRectAndRadius(
          rect,
          Radius.circular(item.corner.value / math.max(.1, item.size.value)),
        ),
      );
    }
    stage.paintCover(canvas, i, rect);
    canvas.restore();
  }

  void _paintRows(ShapeBrush brush) {
    for (var i = 0; i < _rows; i++) {
      final shown = _shown(_Tab.songs, i);
      if (shown <= .01) continue;
      brush.canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromCenter(
            center: Offset(320, 32 + i * 65 + (1 - shown) * 20),
            width: 640,
            height: 61,
          ),
          topLeft: Radius.circular(i == 0 ? 26 : 8),
          topRight: Radius.circular(i == 0 ? 26 : 8),
          bottomLeft: Radius.circular(i == _rows - 1 ? 26 : 8),
          bottomRight: Radius.circular(i == _rows - 1 ? 26 : 8),
        ),
        Paint()..color = _row.withValues(alpha: shown.clamp(0.0, 1.0)),
      );
    }
    for (var i = 0; i < _playlists.length; i++) {
      final shown = _shown(_Tab.playlists, i);
      if (shown <= .01) continue;
      brush.box(
        Rect.fromCenter(
          center: Offset(
            156.0 + i % 2 * 328,
            147 + i ~/ 2 * 306 + (1 - shown) * 20,
          ),
          width: 312,
          height: 294,
        ),
        32,
        _row.withValues(alpha: shown.clamp(0.0, 1.0)),
      );
    }
  }

  void _paintNames(ShapeBrush brush) {
    void line(
      String text,
      double x,
      double y,
      double shown, {
      required double size,
      required double width,
      FontWeight weight = FontWeight.w600,
      double opacity = 1,
      double anchor = 0,
    }) => brush.text(
      text,
      Offset(x, y),
      size: size,
      color: _ink,
      weight: weight,
      maxWidth: width,
      anchor: anchor,
      anchorY: .5,
      opacity: shown.clamp(0.0, 1.0) * opacity,
    );

    for (var i = 0; i < _rows; i++) {
      final shown = _shown(_Tab.songs, i);
      if (shown <= .01) continue;
      final aside = (1 - shown) * 26;
      final y = 32.0 + i * 65;
      line(
        SampleMusic.title(i),
        78 + aside,
        y - 10,
        shown,
        size: 17,
        width: 250,
        weight: FontWeight.w700,
      );
      line(
        SampleMusic.artist(i),
        78 + aside,
        y + 11,
        shown,
        size: 14.5,
        width: 250,
        weight: FontWeight.w500,
        opacity: .75,
      );
      line(
        SampleMusic.title((i + 9) % 18),
        352 + aside,
        y,
        shown,
        size: 15.5,
        width: 200,
        weight: FontWeight.w500,
        opacity: .75,
      );
      line(
        _lengths[i],
        616 + aside,
        y,
        shown,
        size: 15.5,
        width: 60,
        weight: FontWeight.w500,
        opacity: .75,
        anchor: 1,
      );
    }
    for (final (i, (name, songs)) in _playlists.indexed) {
      final shown = _shown(_Tab.playlists, i);
      if (shown <= .01) continue;
      final x = 25.0 + i % 2 * 328 + (1 - shown) * 26;
      final y = 243.0 + i ~/ 2 * 306;
      line(
        name,
        x,
        y - 12,
        shown,
        size: 21,
        width: 262,
        weight: FontWeight.w700,
      );
      line(
        l10n.onboardingSongCount(songs),
        x,
        y + 14,
        shown,
        size: 16,
        width: 262,
        weight: FontWeight.w500,
        opacity: .75,
      );
    }
    for (var i = 0; i < _items.length; i++) {
      final album = _shown(_Tab.albums, i);
      final artist = _shown(_Tab.artists, i);
      final y = _gridY(i) + 90;
      if (album > .01) {
        line(
          SampleMusic.title(i),
          _gridX(i) - _cover / 2 + 2,
          y + (1 - album) * 14,
          album,
          size: 16,
          width: _cover,
        );
      }
      if (artist > .01) {
        line(
          SampleMusic.artist(i),
          _gridX(i),
          y + (1 - artist) * 14,
          artist,
          size: 16,
          width: 158,
          anchor: .5,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      l10n.searchSongs,
      l10n.searchAlbums,
      l10n.searchArtists,
      l10n.searchPlaylists,
    ];
    const icons = [
      Icons.music_note,
      Icons.album,
      Icons.person,
      Icons.queue_music,
    ];
    final width = wide ? stage.columnWidth : (stage.columnWidth - 9) / 4;
    return DeskControls(
      step: this,
      places: [
        for (var i = 0; i < labels.length; i++)
          wide
              ? Rect.fromLTWH(0, i * 67, width, 64)
              : Rect.fromLTWH(i * (width + 3), 0, width, 58),
      ],
      children: [
        for (final (i, label) in labels.indexed)
          DeskButton(
            color: i == _tab.index
                ? const Color(0xFF1F4A38)
                : const Color(0xFFDBE6D2),
            ink: i == _tab.index ? const Color(0xFFDFF3E4) : _ink,
            selected: i == _tab.index,
            radius: _corners(i, labels.length),
            onPressed: () {
              _touched = true;
              _show(_Tab.values[i]);
            },
            child: Padding(
              padding: EdgeInsets.only(
                left: wide ? 22 : 12,
                right: wide ? 24 : 12,
              ),
              child: Row(
                children: [
                  Icon(icons[i], size: wide ? 26 : 22),
                  SizedBox(width: wide ? 16 : 9),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: wide ? 18.5 : 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (wide)
                    ExcludeSemantics(
                      child: Opacity(
                        opacity: .75,
                        child: Text(
                          '${_counts[i]}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  BorderRadius _corners(int i, int count) {
    const round = Radius.circular(32);
    if (i == _tab.index) return const BorderRadius.all(round);
    if (wide) return deskRowRadius(i, count);
    return BorderRadius.horizontal(
      left: Radius.circular(i == 0 ? 26 : 9),
      right: Radius.circular(i == count - 1 ? 26 : 9),
    );
  }
}
