import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/widgets/song_mixer/mixer_rows.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';

/// One slider of the mixer: a part of the song, or all of its music.
enum MixerTrack {
  vocals([SongPart.vocals]),
  music(SongPart.music),
  drums([SongPart.drums]),
  bass([SongPart.bass]),
  other([SongPart.other]);

  const MixerTrack(this.parts);

  final List<SongPart> parts;

  /// The part that speaks for the slider; the others have its level.
  SongPart get lead => parts.first;

  static List<MixerTrack> shown({required bool split}) =>
      split ? const [vocals, drums, bass, other] : const [vocals, music];
}

enum MixerCaption { name, level, bubble, message, mark }

/// One part as it is drawn now.
class MixerFader {
  final level = MixerSpring(1, 420, 1);
  final held = MixerSpring(0, 420, 0.8);

  /// 1 while the handle stands too low for the mark, which then waits over it.
  final low = MixerSpring(0, 300, 0.85);
  final off = MixerSpring(0, 260, 1);

  /// Where the mark was drawn.
  double markY = double.infinity;
  bool _led = false;

  Iterable<MixerSpring> get springs => [level, held, low, off];

  /// Under a finger the handle goes along at once. It only travels to where
  /// the finger came down, and into an end that catches it.
  void lead(double to) {
    bool inside(double level) => level > 0 && level < 1;
    final held = this.held.target == 1;
    if (held && _led && inside(to) && inside(level.target)) {
      level.value += to - level.target;
    }
    level.target = to;
    _led = held;
  }
}

/// What the block looks like at this moment. It rises whole and comes apart
/// once the player has the song's parts.
///
/// It is worked out with upright sliders. Those that lie are the same block
/// on its side, which [turn] brings into the [box].
class MixerScene extends ChangeNotifier {
  static const _risen = 0.42;

  /// It does not wait longer than this for a song that can be taken apart.
  static const _patience = 1.6;

  final _faders = {for (final part in SongPart.values) part: MixerFader()};
  final _captions = <(MixerTrack?, MixerCaption), TextPainter>{};

  /// A fixed set of slots. Changing a level replaces its old paragraph,
  /// while the labels beside the moving lines keep their layout.
  TextPainter caption(MixerTrack? track, MixerCaption role) =>
      _captions.putIfAbsent((track, role), TextPainter.new);

  @override
  void dispose() {
    for (final painter in _captions.values) {
      painter.dispose();
    }
    super.dispose();
  }

  final rise = MixerSpring(0, 170, 0.8);
  final cut = MixerSpring(0, 230, 0.66);

  /// The music in its own three sliders.
  final fan = MixerSpring(0, 230, 0.66);
  final alive = MixerSpring(0, 40, 1);
  final waiting = MixerSpring(0, 90, 1);
  late final _springs = [
    rise,
    cut,
    fan,
    waiting,
    for (final fader in _faders.values) ...fader.springs,
  ];

  /// Without motion: everything stands where it ends.
  bool still = false;
  bool rtl = false;
  Size box = Size.zero;

  /// What stands in the sliders where they lie, else null.
  MixerRows? rows;
  double _age = 0;

  /// Runs with the music; the lines travel by it.
  double phase = 0;

  /// The sliders can be used.
  bool apart = false;

  /// The music has a slider for each of its parts.
  bool split = false;
  bool settled = false;

  MixerFader of(SongPart part) => _faders[part]!;

  Size get block => rows == null ? box : box.flipped;
  double get _gap => rows == null ? 10 : 8;

  /// One slider of four.
  double get _own => (block.width - 3 * _gap) / 4;

  /// The voice beside one slider for the music. Upright it stays where it
  /// is with four; two that lie share the block.
  double get _voice => rows == null ? _own : (block.width - _gap) / 2;

  Rect _across(double start, double width) => Rect.fromLTWH(
    rtl && rows == null ? block.width - start - width : start,
    0,
    width,
    block.height,
  );

  /// Turns the block into the box, with the loud end where reading ends.
  Float64List? get turn => rows == null
      ? null
      : rtl
      ? Float64List.fromList([0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
      : Float64List.fromList([
          0, 1, 0, 0, //
          -1, 0, 0, 0,
          0, 0, 1, 0,
          box.width, 0, 0, 1,
        ]);

  Rect toBox(Rect rect) => rows == null
      ? rect
      : rtl
      ? Rect.fromLTRB(rect.top, rect.left, rect.bottom, rect.right)
      : Rect.fromLTRB(
          box.width - rect.bottom,
          rect.left,
          box.width - rect.top,
          rect.right,
        );

  /// How far [at] in the box is from the loud end.
  double depthOf(Offset at) => rows == null
      ? at.dy
      : rtl
      ? at.dx
      : box.width - at.dx;

  /// The slider of [track] in the box, once everything stands.
  Rect place(MixerTrack track) {
    final (start, width) = switch (track) {
      MixerTrack.vocals => (0.0, split ? _own : _voice),
      MixerTrack.music => (_voice + _gap, block.width - _voice - _gap),
      _ => (track.lead.index * (_own + _gap), _own),
    };
    return toBox(_across(start, width));
  }

  /// How far the music is in its own sliders. Joined parts do not show a
  /// seam again when the spring swings back.
  double get fanned => fan.target == 0 && fan.value < 0.05 ? 0 : fan.value;

  /// Where [part] is now.
  Rect rectOf(SongPart part) {
    final slot = part.index;
    final cut = math.max(0.0, this.cut.value);
    final fan = fanned * math.min(1, cut);
    final own = _own;
    final voice = _voice;
    final third = (block.width - voice - _gap) / 3;
    double go(double whole, double joined, double alone) =>
        lerpDouble(lerpDouble(whole, joined, cut), alone, fan)!;
    final left = go(
      slot * block.width / 4,
      slot == 0 ? 0 : voice + _gap + (slot - 1) * third,
      slot * (own + _gap),
    );
    final width = math.max(
      8.0,
      go(block.width / 4, slot == 0 ? voice : third, own),
    );
    return _across(left, width);
  }

  Rect rectOfTrack(MixerTrack track) =>
      track.parts.map(rectOf).reduce((all, rect) => all.expandToInclude(rect));

  double handleOf(MixerTrack track) => handleAt(of(track.lead).level.value);

  double handleAt(double level) =>
      block.height - 2 - (block.height - 4) * level.clamp(0.0, 1.0);

  double levelAt(double y) =>
      ((block.height - 2 - y) / (block.height - 4)).clamp(0.0, 1.0);

  /// Under this the handle leaves the mark of [part] no room.
  double _limitOf(SongPart part) =>
      rows?.limitOf(
        MixerTrack.shown(
          split: split,
        ).firstWhere((track) => track.parts.contains(part)),
      ) ??
      58;

  void hold(MixerTrack track, bool held) {
    for (final part in track.parts) {
      of(part).held.target = held ? 1 : 0;
    }
  }

  /// Stands apart at once at [levels], as a picture of the mixer does.
  void settle({required bool split}) {
    apart = true;
    this.split = split;
    for (final spring in [rise, cut, alive]) {
      spring.jump(1);
    }
    fan.jump(split ? 1 : 0);
  }

  void step(
    double seconds, {
    required bool playing,
    required SongPartsState state,
    required SongLevels levels,
  }) {
    final paced = mixerPace(seconds);
    _age += paced;
    final cannot =
        state == SongPartsState.unavailable || state == SongPartsState.slow;
    rise.target = 1;
    if (cannot) {
      apart = false;
    } else if (!apart &&
        (still || _age > _risen) &&
        (state == SongPartsState.ready || _age > _patience)) {
      apart = true;
    }
    cut.target = apart ? 1 : 0;
    fan.target = apart && split ? 1 : 0;
    waiting.target = cannot || !apart && _age > _risen + 0.25 ? 1 : 0;
    alive.target = playing && !still ? 1 : 0;
    if (playing) phase += seconds;
    for (final part in SongPart.values) {
      final fader = of(part);
      final level = levels.of(part);
      fader.lead(level);
      if (still) fader.level.jump(level);
      fader.low.target = fader.level.value * block.height < _limitOf(part)
          ? 1
          : 0;
      fader.off.target = level < 0.02 ? 1 : 0;
    }
    var moving = false;
    for (final spring in _springs) {
      still ? spring.jump(spring.target) : spring.step(paced);
      moving |= !spring.resting;
    }
    still ? alive.jump(alive.target) : alive.step(seconds);
    moving |= !alive.resting;
    settled = !moving && !(playing && !still) && (apart || cannot);
    notifyListeners();
  }
}
