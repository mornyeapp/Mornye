import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

enum _Tab { songs, albums, artists, playlists }

/// The same nine covers sort themselves into songs, albums, artists and
/// playlists.
class LibraryStep extends OnboardingStep {
  LibraryStep(super.host);

  static const _ink = Color(0xFF16211B);
  static const _row = Color(0xFFDFE9D5);
  static const _cover = 108.0;
  static const _rows = 7;
  static const _artistShapes = [
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.cookie9,
    SoftShape.cookie9,
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.clover,
    SoftShape.cookie9,
    SoftShape.circle,
  ];
  static const _playlists = [
    ('Morning train', 24),
    ('Late kitchen', 41),
    ('Long drives', 63),
  ];

  final _items = [for (var i = 0; i < 9; i++) LibraryItem(_artistShapes[i])];
  final _edges = [
    (x: 376.0, y: -176.0, radius: 72.0, color: const Color(0xFFD5E8D6)),
    (x: 22.0, y: 566.0, radius: 58.0, color: const Color(0xFFF3E6C6)),
  ];
  final _edgeShapes = [
    ShapeMorph(SoftShape.square, stiffness: 120, damping: .6),
    ShapeMorph(SoftShape.square, stiffness: 120, damping: .6),
  ];

  _Tab _tab = _Tab.albums;
  _Tab? _former;
  double _changedAt = 0;
  bool _touched = false;

  @override
  OnboardingPage get page => OnboardingPage.library;
  @override
  Color get background => const Color(0xFFF5F7F0);
  @override
  Color get ink => _ink;
  @override
  (Color, Color) get echo => (const Color(0xFFFA7BA5), const Color(0xFF1F4A38));
  @override
  String get title => l10n.onboardingLibraryTitle;
  @override
  String get message => l10n.onboardingLibraryMessage;

  @override
  void enter() {
    final random = math.Random(7);
    _former = null;
    _tab = _Tab.albums;
    _changedAt = stage.now;
    // The song itself flies in from the step before.
    _items.first
      ..x.jump(206)
      ..y.jump(150)
      ..size.jump(176 / _cover);
    for (final (i, item) in _items.indexed.skip(1)) {
      item
        ..x.jump(46 + random.nextDouble() * 320)
        ..y.jump(700 + i * 40)
        ..size.jump(.5)
        ..turn.jump(random.nextDouble() * 2 - 1);
    }
  }

  @override
  void update() {
    final t = time;
    if (!_touched && !stage.still && !stage.isRead) {
      final tab = t > 7.4
          ? _Tab.albums
          : t > 5.7
          ? _Tab.playlists
          : t > 3.8
          ? _Tab.artists
          : t > 2.1
          ? _Tab.songs
          : _Tab.albums;
      _show(tab);
      if (t > 7.4) _touched = true;
    }
    final since = stage.now - _changedAt;
    for (final (i, item) in _items.indexed) {
      if (stage.still || since > i * .022 + (t < .6 ? .12 : 0)) {
        final (x, y, size, turn, corner) = _placeOf(i);
        item
          ..x.target = x
          ..y.target = y
          ..size.target = size
          ..turn.target = turn
          ..corner.target = corner;
      }
      item
        ..artist.target = _tab == _Tab.artists && since > i * .03 ? 1 : 0
        ..step(stage.frame);
    }
    for (final shape in _edgeShapes) {
      shape
        ..to(switch (_tab) {
          _Tab.songs => SoftShape.pill,
          _Tab.albums => SoftShape.square,
          _Tab.artists => SoftShape.circle,
          _Tab.playlists => SoftShape.clover,
        })
        ..step(stage.frame);
    }
  }

  (double, double, double, double, double) _placeOf(int i) => switch (_tab) {
    _Tab.songs => (
      60,
      114.0 + math.min(i, 6) * 65,
      i < _rows ? 48 / _cover : .1,
      0,
      11,
    ),
    _Tab.albums ||
    _Tab.artists => (80.0 + i % 3 * 126, 138.0 + i ~/ 3 * 148, 1.08, 0, 20),
    _Tab.playlists => (
      94.0 + const [0, -17, 17][i % 3],
      154.0 + i ~/ 3 * 139,
      .8,
      const [0, -13, 13][i % 3] * math.pi / 180,
      20,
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
  void paintShapes(ShapeBrush brush) {
    for (final (i, edge) in _edges.indexed) {
      brush.fill(
        edge.color,
        _edgeShapes[i],
        i == 0 && !stage.sideBySide ? stage.width - 36 : frame.x(edge.x),
        frame.y(edge.y),
        edge.radius *
            stage.rise(time, after: .05 + i * .06, stiffness: 130) *
            (stage.sideBySide ? frame.scale : 1),
        _tab == _Tab.songs
            ? -.5
            : (stage.still ? 0.0 : stage.now * (i.isOdd ? .06 : -.06)) + i,
      );
    }
  }

  /// How far the rows and names of [tab] are shown. They leave quickly.
  double _shown(_Tab tab, int i) {
    final since = stage.now - _changedAt;
    if (tab == _tab) {
      return stage.rise(
        math.min(since, time - .3),
        after: .1 + i * .028,
        stiffness: 230,
        damping: .78,
      );
    }
    if (tab != _former || since > .2) return 0;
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
    if (_tab == _Tab.songs && i >= _rows && item.size.value < .12) return;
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
    void row(Rect rect, double shown, bool first, bool last, double round) {
      if (shown <= .01) return;
      brush.canvas.drawRRect(
        RRect.fromRectAndCorners(
          rect.translate(0, (1 - shown) * 20),
          topLeft: Radius.circular(first ? round : 6),
          topRight: Radius.circular(first ? round : 6),
          bottomLeft: Radius.circular(last ? round : 6),
          bottomRight: Radius.circular(last ? round : 6),
        ),
        Paint()..color = _row.withValues(alpha: shown.clamp(0.0, 1.0)),
      );
    }

    for (var i = 0; i < _rows; i++) {
      row(
        Rect.fromCenter(
          center: Offset(206, 114.0 + i * 65),
          width: 364,
          height: 62,
        ),
        _shown(_Tab.songs, i),
        i == 0,
        i == _rows - 1,
        22,
      );
    }
    for (var i = 0; i < _playlists.length; i++) {
      row(
        Rect.fromCenter(
          center: Offset(206, 154.0 + i * 139),
          width: 364,
          height: 136,
        ),
        _shown(_Tab.playlists, i),
        i == 0,
        i == _playlists.length - 1,
        26,
      );
    }
  }

  void _paintNames(ShapeBrush brush) {
    void pair(String name, String note, Offset at, double shown, double size) {
      if (shown <= .01) return;
      final opacity = shown.clamp(0.0, 1.0);
      final left = at.dx + (1 - shown) * 26;
      brush
        ..text(
          name,
          Offset(left, at.dy - size * 1.24),
          size: size,
          color: _ink,
          weight: FontWeight.w700,
          maxWidth: 230,
          height: 1.2,
          opacity: opacity,
        )
        ..text(
          note,
          Offset(left, at.dy + 2),
          size: size - 3,
          color: _ink,
          weight: FontWeight.w500,
          maxWidth: 230,
          height: 1.2,
          opacity: opacity * .7,
        );
    }

    for (var i = 0; i < _rows; i++) {
      pair(
        SampleMusic.title(i),
        SampleMusic.artist(i),
        Offset(98, 114.0 + i * 65),
        _shown(_Tab.songs, i),
        17,
      );
    }
    for (final (i, (name, songs)) in _playlists.indexed) {
      pair(
        name,
        l10n.onboardingSongCount(songs),
        Offset(174, 154.0 + i * 139),
        _shown(_Tab.playlists, i),
        19,
      );
    }
    for (var i = 0; i < _items.length; i++) {
      for (final (tab, name) in [
        (_Tab.albums, SampleMusic.title(i)),
        (_Tab.artists, SampleMusic.artist(i)),
      ]) {
        final shown = _shown(tab, i);
        if (shown <= .01) continue;
        brush.text(
          name,
          Offset(80.0 + i % 3 * 126, 200 + i ~/ 3 * 148 + (1 - shown) * 14),
          size: 13.5,
          color: _ink,
          anchor: .5,
          maxWidth: 120,
          opacity: shown.clamp(0.0, 1.0),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: const [Size(356, 56)],
    place: (put) {
      final come = stage.rise(time, after: .15, stiffness: 170);
      put(0, 206, 28 - (1 - come) * 60, opacity: (come * 2).clamp(0.0, 1.0));
    },
    children: [
      StageGroup(
        labels: [
          l10n.searchSongs,
          l10n.searchAlbums,
          l10n.searchArtists,
          l10n.searchPlaylists,
        ],
        selected: _tab.index,
        onPicked: (i) {
          _touched = true;
          HapticFeedback.selectionClick();
          _show(_Tab.values[i]);
        },
        color: const Color(0xFF1F4A38),
        ink: const Color(0xFFDFF3E4),
        restColor: const Color(0xFFD3E0CC),
        restInk: _ink,
        fontSize: 15,
      ),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    const count = 7;
    final height = stage.height / count;
    for (var i = 0; i < count; i++) {
      final delay = i * 3 % count;
      final width =
          (stage.width + 88) *
          smooth(segment(f, delay * .055, .64 + delay * .06));
      if (width <= 0) continue;
      path.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            stage.width - width,
            i * height - .6,
            width + 90,
            height + 1.2,
          ),
          Radius.circular(height / 2 - .2),
        ),
      );
    }
    return path;
  }
}

/// A cover on its way between the places it has on the tabs.
class LibraryItem {
  LibraryItem(this.shape);

  final SoftShape shape;
  final x = StageSpring(206, stiffness: 190, damping: .72);
  final y = StageSpring(600, stiffness: 190, damping: .72);
  final size = StageSpring(.2, stiffness: 190, damping: .72);
  final turn = StageSpring(0, stiffness: 190, damping: .6);
  final corner = StageSpring(20, stiffness: 190, damping: .9);

  /// From a cover to the shape of an artist.
  final artist = StageSpring(0, stiffness: 170, damping: .6);
  double? _at;
  Path? _outline;

  Path outline(double half) {
    final outline = _outline;
    final at = artist.value;
    if (outline != null && at == _at) return outline;
    _at = at;
    final square = SoftShape.roundSquare.radii;
    final edge = half / square[0];
    return _outline = placePath(
      softPath([
        for (final (i, radius) in shape.radii.indexed)
          math.max(0, mix(square[i] * edge, radius * half, at)) / half,
      ]),
      0,
      0,
      half,
    );
  }

  void step(double seconds) {
    x.step(seconds);
    y.step(seconds);
    size.step(seconds);
    turn.step(seconds);
    corner.step(seconds);
    artist.step(seconds);
  }
}
