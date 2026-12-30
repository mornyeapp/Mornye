import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/song_parts.dart';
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

/// One part as it is drawn now.
class MixerFader {
  final level = MixerSpring(1, 420, 1);
  final held = MixerSpring(0, 420, 0.8);

  /// 1 while the handle stands too low for the mark, which then waits over it.
  final low = MixerSpring(0, 300, 0.85);
  final off = MixerSpring(0, 260, 1);

  /// Where the mark was drawn.
  double markY = double.infinity;

  Iterable<MixerSpring> get springs => [level, held, low, off];
}

/// What the block looks like at this moment. It rises whole and comes apart
/// once the player has the song's parts.
class MixerScene extends ChangeNotifier {
  static const _gap = 10.0;
  static const _risen = 0.42;

  /// It does not wait longer than this for a song that can be taken apart.
  static const _patience = 1.6;

  final _faders = {for (final part in SongPart.values) part: MixerFader()};
  final rise = MixerSpring(0, 170, 0.8);
  final cut = MixerSpring(0, 230, 0.66);

  /// The music in its own three sliders.
  final fan = MixerSpring(0, 230, 0.66);
  final alive = MixerSpring(0, 40, 1);
  final waiting = MixerSpring(0, 90, 1);

  /// Without motion: everything stands where it ends.
  bool still = false;
  bool rtl = false;
  Size block = Size.zero;
  double _age = 0;

  /// Runs with the music; the lines travel by it.
  double phase = 0;

  /// The sliders can be used.
  bool apart = false;

  /// The music has a slider for each of its parts.
  bool split = false;
  bool settled = false;

  MixerFader of(SongPart part) => _faders[part]!;

  /// The slider of [track] once everything stands: the voice takes a
  /// quarter, the music the rest.
  static Rect place(MixerTrack track, Size block, bool rtl) {
    final own = (block.width - 3 * _gap) / 4;
    final left = track.lead.index * (own + _gap);
    final width = track == MixerTrack.music ? block.width - left : own;
    return Rect.fromLTWH(
      rtl ? block.width - left - width : left,
      0,
      width,
      block.height,
    );
  }

  /// Where [part] is now.
  Rect rectOf(SongPart part) {
    final slot = part.index;
    final cut = math.max(0.0, this.cut.value);
    // Joined parts do not show a seam again when the spring swings back.
    final joining = this.fan.target == 0 && this.fan.value < 0.05;
    final fan = joining ? 0.0 : this.fan.value * math.min(1, cut);
    final own = (block.width - 3 * _gap) / 4;
    final third = (block.width - own - _gap) / 3;
    double go(double whole, double joined, double alone) =>
        lerpDouble(lerpDouble(whole, joined, cut), alone, fan)!;
    final left = go(
      slot * block.width / 4,
      slot == 0 ? 0 : own + _gap + (slot - 1) * third,
      slot * (own + _gap),
    );
    final width = math.max(
      8.0,
      go(block.width / 4, slot == 0 ? own : third, own),
    );
    return Rect.fromLTWH(
      rtl ? block.width - left - width : left,
      0,
      width,
      block.height,
    );
  }

  Rect rectOfTrack(MixerTrack track) =>
      track.parts.map(rectOf).reduce((all, rect) => all.expandToInclude(rect));

  double handleOf(MixerTrack track) => handleAt(of(track.lead).level.value);

  double handleAt(double level) =>
      block.height - 2 - (block.height - 4) * level.clamp(0.0, 1.0);

  double levelAt(double y) =>
      ((block.height - 2 - y) / (block.height - 4)).clamp(0.0, 1.0);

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
      fader.level.target = level;
      fader.low.target = fader.level.value * block.height < 58 ? 1 : 0;
      fader.off.target = level < 0.02 ? 1 : 0;
    }
    var moving = false;
    for (final spring in [
      rise,
      cut,
      fan,
      waiting,
      for (final fader in _faders.values) ...fader.springs,
    ]) {
      still ? spring.jump(spring.target) : spring.step(paced);
      moving |= !spring.resting;
    }
    alive.step(seconds);
    moving |= !alive.resting;
    settled = !moving && !(playing && !still) && (apart || cannot);
    notifyListeners();
  }
}
