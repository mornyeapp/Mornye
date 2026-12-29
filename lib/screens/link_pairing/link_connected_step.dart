import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/link_pairing/link_code_step.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';
import 'package:mornye/services/link/features/link_paired_songs.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/link/link_digit_shapes.dart';

/// The shapes of the code open as places for the covers of the other
/// device, which fly in as its songs join the Library.
class LinkConnectedStep extends LinkPairingStep {
  LinkConnectedStep(
    super.host, {
    required this.from,
    required this.onDone,
    required this.images,
  });

  /// The page before, whose shapes become this one.
  final LinkCodeStep from;
  final VoidCallback onDone;

  /// For the size covers are read at.
  final ImageConfiguration Function() images;

  static const _place = Color(0xFF17604E);
  static const _button = Color(0xFFD9F7E6);
  static const _echo = (Color(0xFFFF9318), Color(0xFFFF86B6));
  static const _middleY = 262.0;
  static const _radius = 59.0;

  /// Shapes for a device that showed no code.
  static const _others = '508362';

  final _places = List.generate(6, (_) => _Place());
  LinkPairedSongs _songs = const LinkPairedSongs();
  bool _showsSongs = true;
  double _count = 0;
  int _shownCount = 0;
  double _nextAt = 0;

  @override
  Color get background => const Color(0xFF0C4A3B);
  @override
  Color get ink => _button;
  @override
  (Color, Color) get echo => _echo;

  @override
  String get title => l10n.linkPairConnectedTitle;

  @override
  String get message => !_showsSongs
      ? l10n.linkPairedWithoutLibrary(session.name)
      : _shownCount == 0
      ? l10n.linkPaired(session.name)
      : l10n.linkPairSongs(_shownCount);

  /// Counting never moves the picture.
  @override
  double get wordsHeight => math.max(super.wordsHeight, 152);

  String get _code {
    final code = session.pin.length == 6 ? session.pin : session.code;
    return code != null && code.length == 6 ? code : _others;
  }

  /// Takes what has joined the Library by now. Without [showsSongs] the
  /// songs of the other device stay out of it.
  void take(LinkPairedSongs songs, {required bool showsSongs}) {
    _songs = songs;
    _showsSongs = showsSongs;
    for (final (i, cover) in songs.covers.indexed) {
      if (i >= _places.length || _places[i].art != null) continue;
      _places[i].art =
          HomePlaceArt(
            id: cover,
            label: '',
            image: coverImageProvider(cover, cacheWidth: 320),
            icon: Icons.music_note,
          )..load(
            images(),
            // A cached cover answers at once, maybe while the page builds.
            () => scheduleMicrotask(host.refresh),
          );
    }
  }

  @override
  void enter() {
    super.enter();
    _count = 0;
    _shownCount = 0;
    _nextAt = 0;
    HapticFeedback.mediumImpact();
  }

  @override
  void update() {
    super.update();
    final t = time;
    for (final (i, place) in _places.indexed) {
      // One cover after the other, once the page is open.
      if (place.land.target == 0 &&
          place.art?.picture != null &&
          t > .82 &&
          (t >= _nextAt || stage.still)) {
        place.land.target = 1;
        _nextAt = t + .17;
      }
      // Without a cover the shape keeps its own colour.
      place.lit
        ..target = !_showsSongs || !_songs.reading && t > 1 + i * .08 ? 1 : 0
        ..step(stage.frame);
      final was = place.land.value;
      place.land.step(stage.frame);
      if (was < .9 && place.land.value >= .9) place.hop.velocity += 7;
      place.hop.step(stage.frame);
    }
    final target = _songs.count.toDouble();
    _count = stage.still
        ? target
        : mix(target, _count, math.exp(-stage.frame * 5));
    if ((target - _count).abs() < .5) _count = target;
    if (_count.round() != _shownCount) {
      _shownCount = _count.round();
      host.refresh();
    }
  }

  static (double, double, double) _placeAt(int i) =>
      (206 + (i % 3 - 1) * 131, _middleY + (i < 3 ? -.5 : .5) * 152, _radius);

  @override
  void paintScene(ShapeBrush brush) {
    final t = time;
    final code = _code;
    final open = stage.rise(t, after: .1, stiffness: 160, damping: .8);
    final spread = stage.rise(t, after: .12, stiffness: 120, damping: .7);
    // A cover on its way passes over all the places.
    final covers = <VoidCallback>[];
    for (final (i, place) in _places.indexed) {
      final (gx, gy, gr) = LinkCodeStep.gridPlace(i);
      final (wx, wy, wr) = _placeAt(i);
      final x = mix(gx, wx, spread);
      final y = mix(gy, wy, spread);
      final look = linkDigitLooks[int.parse(code[i])];
      final turn = stage.still ? 0.0 : stage.now * (i.isOdd ? -.11 : .11);
      // While nothing has come yet, the places breathe one after another.
      final waits = !stage.still && _songs.reading && place.land.target == 0;
      final breath = waits
          ? math.max(0, math.sin(t * 2.4 - i * .7)) * .05
          : 0.0;
      final radius =
          mix(gr, wr, spread) *
          math.min(1.0, open) *
          (1 + breath + place.hop.value * .1);
      brush.fill(
        Color.lerp(_place, look.color, place.lit.value.clamp(0.0, 1.0))!,
        look.shape,
        x,
        y,
        radius,
        turn,
      );
      final land = place.land.value;
      final picture = place.art?.picture;
      if (land <= 0 || picture == null) continue;
      covers.add(
        () => brush.picture(
          picture,
          look.shape,
          mix(SceneFrame.width + 120, x, land),
          mix(120 + i * 22, y, land) -
              math.sin(land.clamp(0.0, 1.0) * math.pi) * 34,
          mix(radius * .74, radius + .5, land),
          turn: turn + (1 - land) * 2.4,
          lean: (1 - land) * 1.2,
        ),
      );
    }
    for (final paint in covers) {
      paint();
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: buildFoot(
      action: bigButton(
        l10n.dialogDone,
        key: const ValueKey('link-pair-done'),
        onPressed: onDone,
      ),
    ),
  );

  /// The page grows out of the six shapes.
  @override
  Path entrance(double f) {
    final path = Path();
    final code = _code;
    final before = from.frame;
    for (var i = 0; i < 6; i++) {
      final (x, y, radius) = LinkCodeStep.gridPlace(i);
      StageStep.grow(
        path,
        linkDigitLooks[int.parse(code[i])].shape,
        before.x(x),
        before.y(y),
        radius * before.scale * smooth(segment(f, 0, .16 + i * .02)) +
            660 * reach * StageStep.rush(segment(f, .1 + (i * 5 % 6) * .05, 1)),
        f * (i.isOdd ? 1.4 : -1.4),
      );
    }
    return path;
  }

  @override
  void dispose() {
    for (final place in _places) {
      place.art?.dispose();
    }
    super.dispose();
  }
}

class _Place {
  HomePlaceArt? art;
  final land = StageSpring(0, stiffness: 105, damping: .74);
  final lit = StageSpring(0, stiffness: 60, damping: 1);
  final hop = StageSpring(0, stiffness: 260, damping: .5);
}
