import 'dart:collection' show UnmodifiableListView;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/stage_glyphs.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/mornye_player_background.dart'
    show mornyeEasedGradient;
import 'package:mornye/widgets/up_next/song_face.dart';
import 'package:mornye/widgets/up_next/up_next_covers.dart';
import 'package:mornye/widgets/up_next/up_next_look.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

/// What the queue does once its last song ends.
enum UpNextEnd { stops, repeats, repeatsSong, autoplay }

/// The player's state as Up next shows it.
@immutable
class UpNextView {
  const UpNextView({
    required this.queue,
    required this.current,
    required this.songs,
    required this.playing,
    required this.loading,
    required this.fixed,
    required this.end,
    required this.autoplay,
    required this.speed,
    required this.sleepAt,
    required this.sleepAfterSong,
    required this.artistOf,
    required this.words,
    required this.timeOf,
  });

  final List<MediaItem> queue;
  final int current;

  /// Whether songs play, not talk or radio.
  final bool songs;
  final bool playing;
  final bool loading;

  /// Whether the queue keeps its order: it is locked, or the device that
  /// plays it takes no edits.
  final bool fixed;
  final UpNextEnd end;
  final bool autoplay;
  final double speed;
  final DateTime? sleepAt;
  final bool sleepAfterSong;
  final String Function(MediaItem item) artistOf;
  final UpNextWords words;

  /// A time of day as the phone writes it.
  final String Function(DateTime time) timeOf;
}

/// The page's texts in the listener's language.
@immutable
class UpNextWords {
  const UpNextWords({
    required this.title,
    required this.count,
    required this.endsAt,
    required this.stopsAt,
    required this.repeats,
    required this.similar,
    required this.last,
    required this.lastEndsAt,
    required this.ends,
    required this.musicStops,
    required this.playsAt,
    required this.startsIn,
    required this.played,
    required this.hide,
    required this.emptyTitle,
    required this.emptyBody,
    required this.playNext,
    required this.remove,
  });

  final String title;
  final String Function(int songs) count;
  final String Function(int songs, String time) endsAt;
  final String Function(int songs, String time) stopsAt;
  final String Function(int songs) repeats;
  final String Function(int songs) similar;
  final String last;
  final String Function(String time) lastEndsAt;
  final String Function(String time) ends;
  final String Function(String time) musicStops;
  final String Function(String time) playsAt;
  final String Function(String time) startsIn;
  final String played;
  final String hide;
  final String emptyTitle;
  final String emptyBody;
  final String playNext;
  final String remove;
}

/// One entry of the queue and where it rests.
class UpNextSong {
  UpNextSong(this._item);

  MediaItem _item;
  MediaItem get item => _item;

  set item(MediaItem next) {
    if (next.artist != _item.artist) _shape = null;
    _item = next;
  }

  String artist = '';
  SoftShape? _shape;
  SoftShape get shape => _shape ??= songShapeOf(item.artist ?? '');

  /// Its place in the queue.
  int index = 0;

  /// How many songs come before it once this one ends, or -1 for a song
  /// that plays or has played.
  int wait = -1;
  bool played = false;

  /// Its place on the pile of played songs; below 0 it is under the others.
  double pile = 0;

  /// Where its row rests in the list.
  double top = 0;
  int _slot = -1;

  /// Length of the waiting songs through this one, in track milliseconds.
  int _through = 0;
  bool first = false;
  bool last = false;

  /// Whether the sleep timer stops the music before its turn.
  bool after = false;

  double upper = 8;
  double lower = 8;
  double dim = 1;
  double turn = 0;
  int order = 0;

  /// Whether it left the queue and is only still drawn on its way out.
  bool gone = false;

  /// Whether it has reached the pile.
  bool home = false;

  /// Whether it had a row when the rows last found their places.
  bool waited = false;

  SongMotion? motion;

  bool get suggested => item.extras?['autoplay'] == true && !chosen;

  /// Whether the listener moved this suggestion among their own songs.
  bool chosen = false;

  bool get plays => wait < 0 && !played;

  double get y => motion?.y.value ?? top;
  double get grown => motion?.grown.value ?? (wait == 0 ? 1 : 0);
  double get now => motion?.now.value ?? (wait < 0 ? 1 : 0);
  double get past => motion?.past.value ?? (played ? 1 : 0);
  double get shown => motion?.shown.value ?? 1;
  double get lift => motion?.lift.value ?? 0;
  double get swipe => motion?.swipe.value ?? 0;
  double get nudge => motion?.nudge.value ?? 0;
  double get tilt => motion?.tilt.value ?? 0;
  double get press => motion?.press.value ?? 0;
  double get slot => motion?.slot.value ?? pile;
}

/// The springs of a song that moves.
class SongMotion {
  SongMotion(UpNextSong song)
    : y = StageSpring(song.top, stiffness: 240, damping: .84),
      grown = StageSpring(song.wait == 0 ? 1 : 0, stiffness: 250, damping: .78),
      now = StageSpring(song.wait < 0 ? 1 : 0, stiffness: 105, damping: .83),
      past = StageSpring(song.played ? 1 : 0, stiffness: 105, damping: .88),
      slot = StageSpring(song.pile, stiffness: 180, damping: .8);

  StageSpring y;

  /// From a row (0) to the larger next one (1).
  final StageSpring grown;

  /// From waiting (0) to playing (1), and from playing to played.
  final StageSpring now;
  final StageSpring past;
  final StageSpring slot;
  final shown = StageSpring(1, stiffness: 170, damping: 1);
  final lift = StageSpring(0, stiffness: 330, damping: .62);
  final swipe = StageSpring(0, stiffness: 260, damping: .82);
  final nudge = StageSpring(0, stiffness: 90, damping: .5);
  final tilt = StageSpring(0, stiffness: 160, damping: .6);
  final press = StageSpring(0, stiffness: 420, damping: .7);

  late final _all = [
    grown, now, past, slot, shown, lift, swipe, nudge, tilt, press, //
  ];

  bool get isResting => y.isResting && _all.every((s) => s.isResting);

  void step(double seconds) {
    y.step(seconds);
    for (final spring in _all) {
      spring.step(seconds);
    }
  }
}

/// A stretch of the list: a song's row or something between the rows.
/// Its geometry stays with the slot. A skip or reorder can put a different
/// song here without allocating another slot for every row in the queue.
class UpNextSlot {
  UpNextSlot._(this.kind, this.top, this.extent, this._song);

  final UpNextSlotKind kind;
  final double top;
  final double extent;
  UpNextSong? _song;
  UpNextSong? get song => _song;
}

enum UpNextSlotKind { song, timer, autoplay, empty }

/// The sizes of the page for a width, a height and a text size.
@immutable
class UpNextMetrics {
  const UpNextMetrics({
    required this.size,
    required this.inset,
    required this.scale,
  });

  factory UpNextMetrics.of(BuildContext context) {
    final media = MediaQuery.of(context);
    return UpNextMetrics(
      size: media.size,
      inset: media.padding.top,
      // Large texts make the rows taller; beyond this they would not fit.
      scale: (media.textScaler.scale(16) / 16).clamp(.85, 1.4),
    );
  }

  final Size size;

  /// The status bar.
  final double inset;

  /// How much larger than usual texts are.
  final double scale;

  static const side = 16.0;
  static const gap = 3.0;

  /// The room under the row with the Autoplay switch.
  static const tailBelow = 7.0;

  double get _more => scale - 1;
  double get width => size.width - 2 * side;
  double get bar => inset + kToolbarHeight;
  double get cardTop => bar + 4;
  double get card => 124 + 46 * _more;
  double get small => 76 + 26 * _more;
  double get heading => 86 + 46 * _more;
  double get next => 88 + 40 * _more;
  double get row => 66 + 36 * _more;
  double get playedRow => 60 + 34 * _more;
  double get tail => 76 + 50 * _more;
  double get timer => 50 + 12 * _more;
  double get empty => 196 + 30 * _more;
  double get listTop => cardTop + card + heading;

  /// The lower edge of the player on its way to the card, and the first row
  /// under it.
  double footAt(double fold) => mix(size.height, cardTop + card, fold);
  double listAt(double fold) =>
      listTop + (1 - fold) * (size.height - listTop + 60);

  @override
  bool operator ==(Object other) =>
      other is UpNextMetrics &&
      other.size == size &&
      other.inset == inset &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(size, inset, scale);
}

/// The Up next page as one picture: every song is a surface that is a row
/// while it waits, the card (or the whole player) while it plays, and a
/// small cover on the pile afterwards.
class UpNextScene extends ChangeNotifier {
  UpNextScene(this.stage) {
    stage.mover = _step;
  }

  final UpNextStage stage;
  late final covers = UpNextCovers();
  final texts = UpNextText();
  final _glyphs = StageGlyphs();

  late UpNextView view;
  UpNextMetrics metrics = const UpNextMetrics(
    size: Size.zero,
    inset: 0,
    scale: 1,
  );
  double _dpr = 3;
  bool _rtl = false;
  bool _still = false;
  bool _turns = false;
  bool _turnTimer = false;

  /// A track without a length has no wave, just its turning cover.
  bool get hasFlow => _turns || _length > Duration.zero;

  /// The sleep marker is the only moving decoration behind the list.
  bool get turnsTimer {
    if (!_turnTimer || _timerSlot == _noTimer) return false;
    final top = metrics.listTop - scrolled() + _lag(0) + _timer.value;
    return top < metrics.size.height && top + metrics.timer > 0;
  }

  /// The list's scroll position, and the way to move it.
  double Function() scrolled = () => 0;
  void Function(double pixels) scrollTo = (_) {};
  double Function() furthest = () => 0;

  /// Finds the player's own parts, for the fold.
  UpNextPartPlace? Function(UpNextPartRole role) findPart = (_) => null;
  final _parts = <UpNextPartRole, UpNextPartPlace?>{};

  /// The player's [role] in the frame that is drawn.
  UpNextPartPlace? partOf(UpNextPartRole role) =>
      _parts.putIfAbsent(role, () => findPart(role));

  /// Runs once a held song is let go, with where it came from and where it
  /// went.
  void Function(UpNextSong song, int from, int to)? onMoved;

  List<UpNextSong> songs = const [];
  int current = -1;
  List<UpNextSlot> slots = const [];
  final _otherSlots = <UpNextSlotKind, int>{};

  /// Match the row already on screen after a reorder or a timer change.
  int? slotOf(Object? item) {
    if (item is UpNextSlotKind) return _otherSlots[item];
    if (item is! UpNextSong) return null;
    final index = item._slot;
    if (index < 0 || index >= slots.length) return null;
    return identical(slots[index].song, item) ? index : null;
  }

  /// Clear uses the order the menu opened on. Both players publish immutable
  /// queues, so the button can share their entries until a drag moves one.
  List<MediaItem>? _upcoming;
  List<MediaItem> get upcoming => view.fixed
      ? const []
      : _upcoming ??= UnmodifiableListView(view.queue.skip(current + 1));
  bool hasSuggestions = false;

  /// Counts up whenever the rows found new places.
  final arranged = ValueNotifier<int>(0);
  final _leaving = <UpNextSong>[];
  // Only these rows have springs, changing corners or a changing tint.
  final _moving = <UpNextSong>{};
  int _queuedCount = 0;
  int _queuedLength = 0;
  bool _lengthsKnown = false;
  final _due = <({double at, VoidCallback run})>[];
  double _clock = 0;

  // The colours, on their way to the next song's.
  UpNextColors? _from;
  late UpNextColors _to;
  late UpNextColors colors;
  double _tone = 1;

  final _position = ValueNotifier(Duration.zero);

  /// The card and its accessible slider follow every playback report.
  ValueListenable<Duration> get position => _position;

  final _along = StageSpring(0, stiffness: 120, damping: 1);
  final _waves = StageSpring(1, stiffness: 60, damping: 1);
  final _pause = StageSpring(1, stiffness: 340, damping: .6);
  final _waveShown = StageSpring(1, stiffness: 260, damping: 1);
  final _tail = StageSpring(0, stiffness: 230, damping: .85);
  final _timer = StageSpring(0, stiffness: 230, damping: .85);
  final _timerShown = StageSpring(0, stiffness: 200, damping: 1);
  final _empty = StageSpring(0, stiffness: 130, damping: .8);
  final _armed = StageSpring(0, stiffness: 200, damping: .8);
  final _lock = StageSpring(0, stiffness: 200, damping: 1);

  /// From the pile (0) to the last played songs over the card (1).
  final _spread = StageSpring(0, stiffness: 170, damping: .84);
  final _summary = RollingText();
  final _stops = RollingText();
  final _pileWord = RollingText();
  final _heldTime = RollingText();

  /// How far the wave and the covers have turned, in seconds of music.
  double flow = 0;
  int _order = 0;
  int _timerSlot = _noTimer;
  static const _noTimer = -2;

  bool _spreadOut = false;

  /// The list can start partway through the queue or the played songs.
  /// Keep its position and velocity in pixels when the button is tapped again.
  StageSpring? _spreadScroll;

  /// Whether the played songs show over the card.
  bool get showsPlayed => _spreadOut;

  /// Whether the list has room for them.
  bool get holdsPlayed => _spreadOut || _spreadScroll != null;

  UpNextSong? get playing =>
      current >= 0 && current < songs.length ? songs[current] : null;

  Iterable<UpNextSong> get waiting => songs.skip(current + 1);

  double get _open => stage.fold;

  @override
  void dispose() {
    if (stage.mover == _step) stage.mover = null;
    _position.dispose();
    arranged.dispose();
    covers.dispose();
    texts.dispose();
    _glyphs.dispose();
    super.dispose();
  }

  // --- what plays, and what follows

  /// Takes the look of the page; true when its sizes changed.
  bool dress(BuildContext context, UpNextMetrics metrics) {
    final media = MediaQuery.of(context);
    _dpr = media.devicePixelRatio;
    _rtl = Directionality.of(context) == TextDirection.rtl;
    _still = media.disableAnimations || media.reduceMotion;
    covers.still = _still || !TickerMode.valuesOf(context).enabled;
    final tier = MaterialMotionScope.of(context);
    _turns = !_still && tier.atLeast(MaterialMotionTier.high);
    _turnTimer = !_still && tier == MaterialMotionTier.flagship;
    texts.dress(
      Theme.of(context).textTheme.bodyLarge ?? const TextStyle(),
      Directionality.of(context),
      bold: media.boldText,
    );
    final next = UpNextColors.of(context);
    if (_from == null) {
      _from = _to = colors = next;
    } else if (next != _to) {
      _from = colors;
      _to = next;
      _tone = 0;
      stage.wake();
    }
    if (metrics == this.metrics) return false;
    this.metrics = metrics;
    return true;
  }

  // A skip often changes only the current index. Compare the objects in
  // place, including repeated songs. The queue list itself can be reused
  // after a tag edit, and a drag can have moved a row before its update.
  bool _sameOrder(List<MediaItem> queue) {
    if (queue.length != songs.length) return false;
    for (var i = 0; i < queue.length; i++) {
      if (!identical(queue[i], songs[i].item)) return false;
    }
    return true;
  }

  /// A row follows the same item if possible, otherwise the same song.
  /// A repeated item gets a separate row for each occurrence.
  List<UpNextSong> _match(List<MediaItem> queue, Set<UpNextSong> arrived) {
    if (songs.isEmpty) return [for (final item in queue) UpNextSong(item)];
    final known = Map<MediaItem, UpNextSong>.identity();
    final byId = <String, List<UpNextSong>>{};
    for (final song in songs.followedBy(_leaving)) {
      known[song.item] ??= song;
    }
    final kept = <UpNextSong>{for (final item in queue) ?known[item]};
    for (final song in songs.reversed) {
      if (!kept.contains(song)) {
        (byId[song.item.id] ??= []).add(song);
      }
    }
    return [
      for (final item in queue)
        known.remove(item) ??
            switch (byId[item.id]) {
              final same? when same.isNotEmpty => same.removeLast(),
              _ => () {
                final song = UpNextSong(item);
                arrived.add(song);
                return song;
              }(),
            },
    ];
  }

  /// Shows [next]. With [snap] everything is in its place at once.
  /// With [sameRows] only the transport or queue lock changed.
  void show(UpNextView next, {bool snap = false, bool sameRows = false}) {
    if (next.current < 0 || next.queue.isEmpty) return;
    // Play, pause, buffering and the lock can change independently of the
    // songs. A drag or a moving sleep boundary still needs reconciliation.
    if (sameRows &&
        !snap &&
        songs.isNotEmpty &&
        _held == null &&
        _timerSlot == _slotOfTimer()) {
      view = next;
      _showControls(snap: false);
      return;
    }
    if (_held != null) letGo(commit: false);
    final before = songs;
    final was = current;
    final wasPlaying = playing;
    final arrived = <UpNextSong>{};
    final same = _sameOrder(next.queue);
    final list = same ? before : _match(next.queue, arrived);
    final here = same || before.isEmpty ? null : list.toSet();
    snap = snap || before.isEmpty || here != null && !before.any(here.contains);

    // Those in sight, or on their way, move from where they were.
    if (!snap) {
      for (final song in _restingInView) {
        _move(song);
      }
      // The playing card and the nearby pile can have no row in the
      // list. Songs already in motion keep their existing springs.
      for (
        var i = math.max(0, was - 4);
        i <= was + 4 && i < before.length;
        i++
      ) {
        _move(before[i]);
      }
      if (next.current < list.length && !arrived.contains(list[next.current])) {
        _move(list[next.current]);
      }
    }
    final waitedBefore = same
        ? const <UpNextSong>[]
        : [
            for (final song in before)
              if (song.wait >= 0) song,
          ];

    view = next;
    songs = list;
    _upcoming = null;
    current = math.min(next.current, list.length - 1);
    for (var i = 0; i < list.length; i++) {
      final song = list[i];
      if (!same) song.item = next.queue[i];
      song
        ..index = i
        ..artist = next.artistOf(song.item)
        ..played = i < current
        ..wait = i - current - 1 < 0 ? -1 : i - current - 1
        ..pile = i < current ? (math.min(3, current) - (current - i)) * 1.0 : 0;
      if (song.gone) {
        // It comes back from where it went.
        song.gone = false;
        _leaving.remove(song);
        song.motion?.swipe.target = 0;
        song.motion?.shown.target = 1;
      }
    }
    if (here != null) {
      final cleared =
          waitedBefore.length > 1 && !waitedBefore.any(here.contains);
      for (final song in before) {
        if (!here.contains(song)) _leave(song, cleared: cleared);
      }
    }

    final playingNow = playing;
    if (!identical(playingNow, wasPlaying) || _length <= Duration.zero) {
      _seeking = null;
    }
    if (!snap && !identical(playingNow, wasPlaying)) {
      playingNow?.order = ++_order;
      if (scrolled() > 0) glide(0);
      _along.jump(0);
    }
    _place(snap: snap, arrived: arrived, waitedBefore: waitedBefore);
    if (snap) {
      for (final song in list) {
        // The current song can come straight from the departing rows.
        song
          ..motion = null
          ..home = song.played;
      }
      _leaving.clear();
      _moving.clear();
      _due.clear();
    } else {
      for (final song in _moving) {
        final motion = song.motion;
        if (motion == null) continue;
        motion
          ..now.target = song.plays
              ? 1
              : (song.wait >= 0 ? 0 : motion.now.target)
          ..past.target = song.played ? 1 : 0
          ..slot.target = song.pile;
      }
    }
    _showControls(snap: snap);
  }

  void _showControls({required bool snap}) {
    _pause.target = view.playing ? 1 : 0;
    _waves.target = view.playing ? 1 : 0;
    _lock.target = view.fixed ? 1 : 0;
    if (snap) {
      for (final spring in [_pause, _waves, _lock]) {
        spring.jump(spring.target);
      }
      _spreadOut = false;
      _spreadScroll = null;
      _spread.jump(0);
      _along.jump(_fraction);
    }
    _sayWords(snap: snap);
    notifyListeners();
    if (!snap) stage.wake();
  }

  void moveTo(Duration position, {bool snap = false}) {
    final elapsed = position - _position.value;
    final jumped = elapsed.abs() > const Duration(seconds: 2);
    final countdown = songs.isEmpty ? null : left.ceil();
    _position.value = position;
    if (songs.isEmpty) return;
    if (snap) {
      _along.jump(_fraction);
    } else if (!jumped && _seeking == null && _along.isResting) {
      _along.jump(_fraction);
      // The first row only counts whole seconds. A seek, a sleep marker
      // or the wall clock while paused can still change the list.
      if (elapsed > Duration.zero &&
          countdown == left.ceil() &&
          _stopsIn == null) {
        return;
      }
    } else {
      stage.wake();
    }
    if (_timerSlot != _slotOfTimer()) {
      // On return the new touch targets are already in place. Keep live
      // drags on their springs until the finger lets go.
      if (snap && _held == null && _swept == null) {
        _place(snap: true);
      } else {
        for (final song in _restingInView) {
          _move(song);
        }
        _place();
        stage.wake();
      }
    }
    _sayWords(snap: snap);
    notifyListeners();
  }

  double? _seeking;

  /// Where a finger holds the song, or null once it let go.
  double? get seeking => _seeking;

  set seeking(double? value) {
    if (_seeking == value) return;
    _seeking = value;
    if (value != null) {
      _along.jump(value);
    } else {
      stage.wake();
    }
    _sayWords();
    notifyListeners();
  }

  Duration get _length => playing?.item.duration ?? Duration.zero;

  double get _fraction {
    if (_seeking case final value?) return value;
    final whole = _length.inMilliseconds;
    return whole <= 0
        ? 0
        : (_position.value.inMilliseconds / whole).clamp(0.0, 1.0);
  }

  double get _speed => view.speed > 0 ? view.speed : 1;

  /// Seconds until the playing song ends.
  double get left => _length.inMilliseconds * (1 - _fraction) / 1000 / _speed;

  double _seconds(int milliseconds) => milliseconds / 1000 / _speed;

  /// Seconds until the sleep timer stops the music, null without one.
  double? get _stopsIn {
    if (view.sleepAfterSong) return left;
    final at = view.sleepAt;
    if (at == null) return null;
    return math.max(0, at.difference(DateTime.now()).inMilliseconds / 1000);
  }

  /// The first index satisfying a monotone test, or [end] if none do.
  static int _first(int start, int end, bool Function(int) matches) {
    while (start < end) {
      final mid = (start + end) >> 1;
      if (matches(mid)) {
        end = mid;
      } else {
        start = mid + 1;
      }
    }
    return start;
  }

  /// The last row whose top precedes [offset]. At an exact boundary the
  /// preceding row may still touch the viewport.
  static int slotAt(List<UpNextSlot> slots, double offset) =>
      _first(1, slots.length, (i) => slots[i].top >= offset) - 1;

  /// The wait of the song the timer stops in, -1 for the playing one.
  int _slotOfTimer() {
    final stop = _stopsIn;
    if (stop == null) return _noTimer;
    final remaining = left;
    if (view.sleepAfterSong || remaining >= stop) return -1;
    final start = _first(
      current + 1,
      songs.length,
      (i) => remaining + _seconds(songs[i]._through) >= stop,
    );
    return start < songs.length ? songs[start].wait : _noTimer;
  }

  /// Finds every row's place. Songs without springs are there at once.
  void _place({
    bool snap = false,
    Set<UpNextSong> arrived = const {},
    List<UpNextSong> waitedBefore = const [],
  }) {
    final m = metrics;
    final rows = waiting.toList();
    final list = <UpNextSlot>[];
    _otherSlots.clear();
    // The order and durations change with the queue. A position report,
    // scrub or held row can read these totals without walking it again.
    _queuedCount = _queuedLength = 0;
    _lengthsKnown = _length > Duration.zero;
    var own = 0;
    var through = 0;
    for (final song in rows) {
      final duration = song.item.duration ?? Duration.zero;
      final length = math.max(0, duration.inMilliseconds);
      through += length;
      song._through = through;
      // Similar songs go on without end when Autoplay is on.
      if (!song.suggested) {
        own++;
      } else if (view.end == UpNextEnd.autoplay) {
        continue;
      }
      _queuedCount++;
      _queuedLength += length;
      if (duration <= Duration.zero) _lengthsKnown = false;
    }
    hasSuggestions = own < rows.length;
    final timer = _timerSlot = _slotOfTimer();
    var y = 0.0;
    void add(UpNextSlotKind kind, double extent, [UpNextSong? song]) {
      if (song == null) {
        _otherSlots[kind] = list.length;
      } else {
        song._slot = list.length;
      }
      final old = list.length < slots.length ? slots[list.length] : null;
      if (old != null &&
          old.kind == kind &&
          old.top == y &&
          old.extent == extent) {
        list.add(old.._song = song);
      } else {
        list.add(UpNextSlot._(kind, y, extent, song));
      }
      y += extent;
    }

    if (timer == -1) {
      _timer.target = y;
      add(UpNextSlotKind.timer, m.timer);
    }
    var tail = !view.songs;
    void addTail() {
      tail = true;
      final above = y > 0 ? UpNextMetrics.tailBelow : 0.0;
      _tail.target = y + above;
      add(UpNextSlotKind.autoplay, m.tail + above + UpNextMetrics.tailBelow);
    }

    for (var i = 0; i < rows.length; i++) {
      final song = rows[i];
      if (song.suggested && !tail) addTail();
      song
        ..after = timer != _noTimer && i > timer
        ..first =
            i == 0 || i == timer + 1 && timer >= 0 || song.suggested && i == own
        ..last = i == own - 1 || i == rows.length - 1 || i == timer;
      add(
        UpNextSlotKind.song,
        (i == 0 ? m.next : m.row) + UpNextMetrics.gap,
        song,
      );
      if (i == timer) {
        _timer.target = y;
        add(UpNextSlotKind.timer, m.timer);
      }
    }
    if (rows.isEmpty) add(UpNextSlotKind.empty, m.empty);
    if (!tail) addTail();
    slots = list;
    _empty.target = rows.isEmpty ? 1 : 0;
    final timed = timer != _noTimer;
    if (_timerShown.target == 0 && timed) _timer.jump(_timer.target);
    _timerShown.target = timed ? 1 : 0;

    if (snap) {
      for (final spring in [_tail, _timer, _timerShown, _empty]) {
        spring.jump(spring.target);
      }
      for (final song in songs) {
        song.waited = song.wait >= 0;
      }
      for (final song in rows) {
        song
          ..top = list[song._slot].top
          ..motion = null;
        _settle(song);
      }
      _moving.removeWhere((song) => song.motion == null);
      arranged.value++;
      return;
    }

    // Songs that come into sight from further away slide in from the edge.
    final shuffled =
        waitedBefore.length > 2 &&
        arrived.isEmpty &&
        waitedBefore.length == rows.length &&
        rows.indexed
                .where((entry) => !identical(entry.$2, waitedBefore[entry.$1]))
                .take(3)
                .length >
            2;
    final ranks = shuffled
        ? {for (final (i, song) in waitedBefore.indexed) song: i}
        : const <UpNextSong, int>{};
    final top = scrolled() - m.listTop;
    final bottom = top + m.size.height;
    var late = 0;
    for (final (i, song) in rows.indexed) {
      final old = arrived.contains(song) ? null : song.top;
      song.top = list[song._slot].top;
      final comes = song.top < bottom + m.row && song.top + m.next > top;
      if (song.motion == null) {
        if (!comes || old == song.top) continue;
        final motion = _move(song);
        if (old == null) {
          // New songs come up one after the other.
          final wait = .03 * late++;
          motion.y.jump(waitedBefore.isEmpty ? 0 : song.top + 80);
          motion.shown.jump(0);
          _later(wait, () {
            if (!song.gone) motion.shown.target = 1;
          });
        } else {
          motion.y.jump(old.clamp(top - m.next, bottom + m.next));
        }
      }
      final motion = song.motion!;
      // A song that played has no row to come from.
      if (!song.waited && old != null) motion.y.jump(song.top);
      final rank = ranks[song];
      if (rank != null && rank != i) {
        // Shuffled songs pass each other on both sides.
        final way = i - rank;
        motion
          ..nudge.velocity += way.sign * 190
          ..tilt.velocity += way.sign * 3
          ..y = (StageSpring(
            motion.y.value,
            stiffness: 105 + 14.0 * math.min(4, way.abs()),
            damping: .84,
          )..velocity = motion.y.velocity);
        song.order = way > 0 ? -1 : 0;
      }
      motion
        ..y.target = song.top
        ..grown.target = song.wait == 0 ? 1 : 0;
    }
    _moving.clear();
    for (final song in songs) {
      song.waited = song.wait >= 0;
      if (song.motion != null) {
        _moving.add(song);
      } else if (!_settled(song)) {
        // A sleep timer can dim thousands of rows at once. Only visible
        // ones need to ease to the new color.
        if (_inSight(song)) {
          _moving.add(song);
        } else {
          _settle(song);
        }
      }
    }
    arranged.value++;
  }

  /// The page has another size.
  void rearrange() {
    if (songs.isEmpty) return;
    if (_held != null) {
      // The old grip and crossing points no longer match the rows.
      show(view, snap: true);
      return;
    }
    _place(snap: true);
    notifyListeners();
  }

  static const _outer = 28.0;
  static const _inner = 8.0;
  static const _dimmed = .42;

  bool _inSight(UpNextSong song) {
    if (song.wait < 0) return song.plays || song.pile >= 0;
    final y = metrics.listTop + song.y - scrolled();
    return y < metrics.size.height + metrics.row && y > -metrics.next;
  }

  /// Row destinations increase even when a timer or the Autoplay switch
  /// divides the list. Springs can cross that order and are drawn separately.
  Iterable<UpNextSong> get _restingInView sync* {
    final top = scrolled() - metrics.listTop;
    final bottom = top + metrics.size.height + metrics.row;
    final start = _first(
      current + 1,
      songs.length,
      (i) => songs[i].top > top - metrics.next,
    );
    for (var i = start; i < songs.length; i++) {
      final song = songs[i];
      if (song.top >= bottom) break;
      if (song.motion == null) yield song;
    }
  }

  bool _settled(UpNextSong song) =>
      song.wait < 0 ||
      song.upper == (song.first ? _outer : _inner) &&
          song.lower == (song.last ? _outer : _inner) &&
          song.dim == (song.after ? _dimmed : 1);

  void _settle(UpNextSong song) {
    song
      ..upper = song.first ? _outer : _inner
      ..lower = song.last ? _outer : _inner
      ..dim = song.after ? _dimmed : 1;
  }

  SongMotion _move(UpNextSong song) {
    if (!song.gone) _moving.add(song);
    return song.motion ??= SongMotion(song);
  }

  /// [song] left the queue: it is drawn until it is out of sight.
  void _leave(UpNextSong song, {required bool cleared}) {
    final motion = song.motion;
    if (motion == null || song.wait < 0) return;
    song.gone = true;
    _leaving.add(song);
    if (motion.swipe.target != 0) return;
    if (!cleared) {
      motion
        ..shown.target = 0
        ..y.target = motion.y.value + 40;
      return;
    }
    // A cleared queue gathers under the card first.
    song.order = -song.wait;
    motion
      ..grown.target = 1
      ..y.target = 0;
    _later(.26, () {
      if (!song.gone) return;
      motion
        ..shown.target = 0
        ..y.target = -26;
    });
  }

  void _later(double seconds, VoidCallback run) {
    if (_still) return run();
    _due.add((at: _clock + seconds, run: run));
    stage.wake();
  }

  // --- the words

  void _sayWords({bool snap = false}) {
    final words = view.words;
    final now = DateTime.now();
    String at(double seconds) =>
        view.timeOf(now.add(Duration(milliseconds: (seconds * 1000).round())));
    final count = _queuedCount;
    final whole = left + _seconds(_queuedLength);
    final stop = _stopsIn;
    final stopsHere = stop != null && _timerSlot != _noTimer;
    final String text;
    if (!view.songs) {
      text = _lengthsKnown ? words.ends(at(whole)) : '';
    } else if (songs.length == current + 1) {
      text = view.end == UpNextEnd.stops && _length > Duration.zero
          ? words.lastEndsAt(at(left))
          : words.last;
    } else if (stopsHere) {
      text = words.stopsAt(count > 0 ? count : waiting.length, at(stop));
    } else if (view.end == UpNextEnd.repeatsSong) {
      text = words.count(count);
    } else if (view.end == UpNextEnd.repeats) {
      text = words.repeats(count);
    } else if (view.end == UpNextEnd.autoplay) {
      text = words.similar(count);
    } else {
      text = _lengthsKnown
          ? words.endsAt(count, at(whole))
          : words.count(count);
    }
    // A screen reader hears the line from the page's own widgets.
    if (text != _summary.text) arranged.value++;
    _summary.show(text, snap: snap);
    if (stopsHere) _stops.show(words.musicStops(at(stop)), snap: snap);
    _pileWord.show(_spreadOut ? words.hide : words.played, snap: snap);
    if (_held case final song?) {
      final before = song.wait > 0 ? songs[song.index - 1]._through : 0;
      final time = left + _seconds(before);
      _heldTime.show(words.playsAt(at(time)), snap: _heldNew);
      _heldNew = false;
    }
  }

  String get summary => _summary.text;
  String get stopsText => _stops.text;

  /// "2:27" until the next song.
  String get _countdown {
    final seconds = left.ceil();
    final minutes = seconds ~/ 60;
    final rest = '${seconds % 60}'.padLeft(2, '0');
    return minutes < 60
        ? '$minutes:$rest'
        : '${minutes ~/ 60}:${'${minutes % 60}'.padLeft(2, '0')}:$rest';
  }

  // --- fingers

  UpNextSong? _held;
  bool _heldNew = false;
  int _heldFrom = 0;
  List<MediaItem> _orderAtLift = const [];
  final _crossings = <double>[];
  int _own = 0;
  double? _tailCenter;
  double _grip = 0;
  double _finger = 0;

  bool get holds => _held != null;

  void press(UpNextSong song, {required bool down}) {
    final target = down ? 1.0 : 0.0;
    if ((song.motion?.press.target ?? 0) == target) return;
    _move(song).press.target = target;
    stage.wake();
  }

  /// Lifts [song] off the list; [finger] is on the page.
  bool lift(UpNextSong song, double finger) {
    if (view.fixed || _held != null || song.wait < 0 || song.gone) return false;
    _held = song;
    _heldNew = true;
    _heldFrom = song.index;
    _orderAtLift = upcoming;
    _finger = finger;
    _grip = finger - _rowTop(song);
    // Removing the held song leaves the same rows in the same order for
    // the whole drag. Work out the crossing points once, before any ticks.
    _own = 0;
    _tailCenter = null;
    var at = 0.0;
    for (final other in waiting) {
      if (identical(other, song)) continue;
      if (!other.suggested) {
        _own++;
      } else if (_tailCenter == null) {
        _tailCenter = at + UpNextMetrics.tailBelow + metrics.tail / 2;
        at += metrics.tail + 2 * UpNextMetrics.tailBelow;
      }
      final first = _crossings.isEmpty;
      final tall = first ? metrics.next : metrics.row;
      _crossings.add(at + tall / 2 - (first ? 21 : 0));
      at += tall + UpNextMetrics.gap;
    }
    song.order = ++_order;
    _move(song)
      ..lift.target = 1
      ..press.target = 0
      ..swipe.target = 0;
    HapticFeedback.mediumImpact();
    _sayWords();
    stage.wake();
    return true;
  }

  void carry(double finger) {
    _finger = finger;
    stage.wake();
  }

  void letGo({bool commit = true}) {
    final song = _held;
    if (song == null) return;
    _held = null;
    _crossings.clear();
    song.motion
      ?..lift.target = 0
      ..y.target = song.top
      ..tilt.target = 0;
    final to = song.index;
    final regroup = song.chosen || _timerSlot != _slotOfTimer();
    if (!commit || to == _heldFrom) song.chosen = false;
    if (!commit && to != _heldFrom) {
      _shift(song, _heldFrom, restoreGroup: regroup);
    } else if (regroup) {
      _place();
    }
    _orderAtLift = const [];
    _sayWords();
    if (commit) HapticFeedback.lightImpact();
    stage.wake();
    if (commit && to != _heldFrom) onMoved?.call(song, _heldFrom, to);
  }

  /// The other rows make room, and the size follows the place it would take.
  void _carry(double seconds) {
    final song = _held;
    if (song == null) return;
    final m = metrics;
    final edge = m.cardTop + _cardHeight + 60;
    var speed = 0.0;
    if (_finger < edge && scrolled() > 0) speed = -(edge - _finger) * 7;
    final foot = m.size.height - 90;
    if (_finger > foot) speed = (_finger - foot) * 7;
    if (speed != 0 && seconds.isFinite) {
      final to = scrolled() + speed.clamp(-520.0, 520.0) * seconds;
      scrollTo(to.clamp(0.0, math.max(0.0, furthest())));
    }
    final motion = song.motion!;
    final before = motion.y.value;
    final y = _finger - _grip - m.listTop + scrolled();
    motion.y.jump(y);
    if (seconds.isFinite && !_still) {
      motion.tilt.target = ((y - before) / math.max(seconds, .004) / 700).clamp(
        -1.1,
        1.1,
      );
    }
    final height = m.row + (m.next - m.row) * song.grown;
    var index = _first(0, _crossings.length, (i) => _crossings[i] >= y);
    final tail = _tailCenter;
    if (!song.suggested) {
      index = math.min(index, _own);
    } else if (tail != null && y + height / 2 > tail) {
      index = math.max(index, _own);
    } else if (tail != null && index <= _own) {
      // Among the listener's songs it is one of them.
      song.chosen = true;
    }
    final to = current + 1 + index;
    if (to == song.index) return;
    _shift(song, to);
    HapticFeedback.selectionClick();
    song.motion!.y.jump(y);
    _sayWords();
  }

  /// A drag moves just one entry from its starting place. Read the rest
  /// from that same snapshot, including after a change of direction.
  static List<MediaItem> _menuOrder(List<MediaItem> start, int from, int to) {
    if (from == to) return start;
    return UnmodifiableListView(
      Iterable.generate(start.length, (i) {
        if (i == to) return start[from];
        if (from <= i && i < to) return start[i + 1];
        if (to < i && i <= from) return start[i - 1];
        return start[i];
      }),
    );
  }

  /// Within a group the row sizes, total duration and all positions outside
  /// the crossed range stay the same. Only a timer or a change of group
  /// can move the dividers.
  void _shift(UpNextSong song, int to, {bool restoreGroup = false}) {
    for (final other in _restingInView) {
      _move(other);
    }
    final from = song.index;
    final start = math.min(from, to);
    final end = math.max(from, to);
    final first = songs[start];
    final last = songs[end];
    final slot = first._slot;
    final upper = first.first;
    final lower = last.last;
    final regroup =
        restoreGroup ||
        song.chosen ||
        _stopsIn != null ||
        last._slot - slot != end - start;
    if (from < to) {
      songs.setRange(from, to, songs, from + 1);
    } else {
      songs.setRange(to + 1, from + 1, songs, to);
    }
    songs[to] = song;
    _upcoming = _menuOrder(
      _orderAtLift,
      _heldFrom - current - 1,
      to - current - 1,
    );
    var through = start == current + 1 ? 0 : songs[start - 1]._through;
    for (var i = start; i <= end; i++) {
      final row = songs[i]
        ..index = i
        ..wait = i - current - 1;
      if (regroup) continue;
      final index = slot + i - start;
      final place = slots[index];
      through += math.max(0, row.item.duration?.inMilliseconds ?? 0);
      row
        .._slot = index
        .._through = through
        ..top = place.top
        ..first = upper && i == start
        ..last = lower && i == end;
      place._song = row;
      if (row.motion case final motion?) {
        motion
          ..y.target = row.top
          ..grown.target = row.wait == 0 ? 1 : 0;
      } else {
        _settle(row);
      }
    }
    if (regroup) {
      _place();
    } else {
      arranged.value++;
    }
  }

  static const swipeAt = 88.0;

  /// Moves a row sideways under a finger, toward the end being positive.
  void swipe(UpNextSong song, double by) {
    final motion = _move(song);
    var far = _swiped + by;
    if (!_toNext) far = math.min(far, 0);
    _swiped = far;
    // The next song already plays next.
    motion.swipe.jump(far > 0 && song.wait == 0 ? far * .25 : far);
    motion.press.target = 0;
    song.order = ++_order;
    _armed.target = motion.swipe.value.abs() > swipeAt ? 1 : 0;
    stage.wake();
    notifyListeners();
  }

  double _swiped = 0;
  bool _toNext = true;

  /// The song under a sideways finger.
  UpNextSong? _swept;

  /// [toNext] is false where the row only leaves the queue.
  void startSwipe(UpNextSong song, {required bool toNext}) {
    _swept = song;
    _swiped = song.swipe;
    _toNext = toNext;
    _armed.jump(0);
  }

  /// Which way [song] goes at [velocity] once it is let go: -1 out of the
  /// queue, 1 to the front of it and 0 back to its place.
  int endSwipe(UpNextSong song, double velocity, {bool commit = true}) {
    final by = commit ? song.swipe : 0.0;
    _swept = null;
    _armed.target = 0;
    final out = by < -swipeAt || by < -30 && velocity < -700;
    final next = by > swipeAt;
    _move(song).swipe
      ..velocity = velocity.clamp(-3000, 3000)
      ..target = out ? -metrics.size.width - 40 : 0;
    stage.wake();
    return out
        ? -1
        : next
        ? 1
        : 0;
  }

  // --- the played songs

  static const _pileMost = 4;

  int get _spreadCount => math.min(_pileMost, math.max(0, current));

  double get _spreadHeight => _spreadCount == 0
      ? 0
      : _spreadCount * (metrics.playedRow + UpNextMetrics.gap) + 8;

  /// Shows the last played songs over the card, or gathers them again.
  void spread(bool out) {
    if (out == _spreadOut || out && current <= 0) return;
    _spreadOut = out;
    _glide = null;
    final scroll = _spreadScroll ??= StageSpring(
      scrolled(),
      stiffness: _spread.stiffness,
      damping: _spread.damping,
    );
    scroll.target = out ? -_spreadHeight : 0;
    _spread.target = out ? 1 : 0;
    _sayWords();
    arranged.value++;
    stage.wake();
  }

  /// A finger took the list: it goes on from where it is.
  void tookList() {
    _glide = null;
    if (_spreadScroll == null) return;
    _spreadScroll = null;
    _spread.jump(_spread.target);
  }

  /// The list was scrolled past the card: the played songs are away again.
  void settleList() {
    if (_spreadOut && _spreadScroll == null && scrolled() >= 0) {
      _spreadOut = false;
      _spread.target = 0;
      _sayWords();
      arranged.value++;
      stage.wake();
    }
  }

  double? _glide;

  /// Moves the list to [pixels] on its own.
  void glide(double pixels) {
    _glide = pixels;
    stage.wake();
  }

  // --- one moment

  bool _step(double elapsed) {
    final seconds = _still ? double.infinity : elapsed;
    final some = seconds.isFinite;
    if (some) _clock += seconds;
    if (_due.isNotEmpty) {
      final ready = [
        for (final due in _due)
          if (!some || due.at <= _clock) due,
      ];
      _due.removeWhere(ready.contains);
      for (final due in ready) {
        due.run();
      }
    }
    var moves = _due.isNotEmpty || _held != null;
    if (_tone < 1) {
      _tone = some ? math.min(1, _tone + seconds / .55) : 1;
      colors = UpNextColors.lerp(_from!, _to, smooth(_tone));
      moves = moves || _tone < 1;
    }
    _along.target = _fraction;
    _waveShown.target = (playing?.now ?? 1) > .72 ? 1 : 0;
    for (final spring in [
      _along, _waves, _pause, _waveShown, _tail, _timer, _timerShown, //
      _empty, _armed, _lock, _spread,
    ]) {
      spring.step(seconds);
      moves = moves || !spring.isResting;
    }
    for (final text in [_summary, _stops, _pileWord, _heldTime]) {
      text.step(seconds);
      moves = moves || !text.isResting;
    }
    if (_spreadScroll case final scroll?) {
      final next = scroll.step(seconds);
      if (_spread.isResting && (next - scroll.target).abs() < .1) {
        scrollTo(scroll.target);
        _spreadScroll = null;
        arranged.value++;
      } else {
        scrollTo(next);
        moves = true;
      }
    } else if (_glide case final to?) {
      final from = scrolled();
      final next = some
          ? from + (to - from) * (1 - math.exp(-seconds * 9))
          : to;
      final done = (next - to).abs() < .4;
      scrollTo(done ? to : next);
      if (done) _glide = null;
      moves = true;
    }
    // Scrolling at the edge follows a held finger even with motion off.
    _carry(elapsed);
    final corner = some ? 1 - math.exp(-seconds * 14) : 1.0;
    final fade = some ? 1 - math.exp(-seconds * 8) : 1.0;
    for (final song in _moving.followedBy(_leaving)) {
      final motion = song.motion;
      if (song.wait >= 0 || motion != null) {
        final held = identical(song, _held);
        final upper = held ? 30.0 : (song.first ? _outer : _inner);
        final lower = held ? 30.0 : (song.last ? _outer : _inner);
        final dim = song.after && !held ? _dimmed : 1.0;
        if ((song.upper - upper).abs() > .05 ||
            (song.lower - lower).abs() > .05 ||
            (song.dim - dim).abs() > .005) {
          song
            ..upper += (upper - song.upper) * corner
            ..lower += (lower - song.lower) * corner
            ..dim += (dim - song.dim) * fade;
          moves = true;
        } else {
          song
            ..upper = upper
            ..lower = lower
            ..dim = dim;
        }
      }
      if (motion == null) continue;
      motion.step(seconds);
      if (song.past > .998) song.home = true;
      if (motion.past.target == 0 && song.past < .01) song.home = false;
      if (!motion.isResting) {
        moves = true;
      } else if (motion.press.target == 0 &&
          !identical(song, _held) &&
          !identical(song, _swept) &&
          !song.gone) {
        song.motion = null;
        song.order = 0;
      }
    }
    _moving.removeWhere((song) => song.motion == null && _settled(song));
    _leaving.removeWhere((song) => song.shown < .01);
    for (final song in _leaving) {
      // The strip goes with its row, not once the row's spring has settled.
      if (song.motion!.swipe.target != 0 &&
          song.swipe.abs() > metrics.size.width * .8) {
        song.motion!.shown.target = 0;
      }
    }
    return moves;
  }

  /// Only the painters with moving decorations listen to this clock.
  void flowOn(double seconds) {
    flow += seconds;
    if (!_turns) return;
    playing?.turn += seconds * .16;
    _held?.turn += seconds * .5;
  }

  // --- where a song is drawn

  double get _collapsed =>
      (scrolled() / 48).clamp(0.0, 1.0) * _open.clamp(0.0, 1.0);

  double get _cardHeight =>
      mix(metrics.card, metrics.small, scrolled().clamp(0.0, 48.0) / 48);

  double get _cardY => metrics.cardTop + math.max(0, -scrolled());

  double get cardY => _cardY;
  double get cardHeight => mix(metrics.card, metrics.small, _collapsed);

  double _lag(double y) =>
      metrics.listAt(_open) - metrics.listTop + (1 - _open) * y * .55;

  double _rowTop(UpNextSong song) =>
      metrics.listTop + song.y - scrolled() + _lag(song.y);

  /// The whole player, or with [across] the page beside it.
  SongFace _playerFace(double across) {
    final size = metrics.size;
    final cover = partOf(UpNextPartRole.cover);
    final title = partOf(UpNextPartRole.title);
    final artist = partOf(UpNextPartRole.artist);
    final card = _cardFace();
    final words = title?.rect ?? artist?.rect;
    final face = SongFace(
      box: Offset.zero & size,
      topCorner: 0,
      bottomCorner: 0,
      // Without a cover on the player, as over lyrics, it grows on the card.
      cover: cover == null
          ? Rect.fromCircle(center: card.cover.center, radius: 1)
          : _logical(cover.rect),
      coverCorner: cover?.corner ?? 0,
      shape: cover == null ? 1 : 0,
      fade: cover != null && cover.fadeStart < 1 ? 1 : 0,
      words: Offset(
        words == null ? 28 : _logical(words).left,
        title?.baseline ?? size.height * .58,
      ),
      // Room for the longer of the two, which this page may set a little
      // wider than the player.
      wordsWidth: words == null
          ? size.width - 56
          : math.max(words.width, artist?.rect.width ?? 0) * 1.06,
      titleSize: title?.fontSize ?? 24,
      artistDrop: title != null && artist != null
          ? artist.baseline - title.baseline
          : 27,
      artistSize: artist?.fontSize ?? 16,
    );
    return across == 0 ? face : face.shift(Offset(size.width * across, 0));
  }

  /// A place on the screen as the canvas has it, which runs in the reading
  /// direction.
  Rect _logical(Rect rect) => _rtl
      ? Rect.fromLTRB(
          metrics.size.width - rect.right,
          rect.top,
          metrics.size.width - rect.left,
          rect.bottom,
        )
      : rect;

  /// A place of the scene on the screen.
  Rect onScreen(Rect place) => _logical(place);

  /// Where the heading starts, under the card.
  double get headingTop =>
      metrics.cardTop + metrics.card - scrolled() + _lag(0);

  SongFace _cardFace() {
    final m = metrics;
    final c = _collapsed;
    final k = m.scale;
    final height = mix(m.card, m.small, c);
    final radius = mix(49, 28, c);
    final x = UpNextMetrics.side;
    return SongFace(
      box: Rect.fromLTWH(x, _cardY, m.width, height),
      topCorner: mix(36, 28, c),
      bottomCorner: mix(36, 28, c),
      cover: Rect.fromCircle(
        center: Offset(x + mix(62, 40, c), _cardY + height / 2),
        radius: radius,
      ),
      coverCorner: 0,
      shape: 1,
      words: Offset(x + mix(124, 80, c), _cardY + mix(44, 31, c) * k),
      wordsWidth: mix(m.width - 206, m.width - 162, c),
      titleSize: mix(21, 17.5, c) * k,
      artistDrop: mix(21, 18, c) * k,
      artistSize: mix(15.5, 14, c) * k,
    );
  }

  /// How close the next song is to its turn, in its last nine seconds.
  double _near(UpNextSong song) =>
      song.wait == 0 && _held == null && view.end != UpNextEnd.repeatsSong
      ? smooth((9 - left) / 9)
      : 0;

  SongFace _rowFace(UpNextSong song) {
    final m = metrics;
    final k = m.scale;
    final grown = song.grown;
    final lift = song.lift;
    final height = m.row + (m.next - m.row) * grown;
    final size = 48 + 20 * grown + 4 * lift;
    final y = _rowTop(song);
    final x = UpNextMetrics.side + song.nudge + song.swipe;
    final near = _near(song);
    final shape = math.max(lift.clamp(0.0, 1.0), near * .9);
    return SongFace(
      box: Rect.fromLTWH(x, y, m.width, height),
      topCorner: song.upper,
      bottomCorner: song.lower,
      cover: Rect.fromCircle(
        center: Offset(x + 10 + size / 2 + 2 * grown, y + height / 2),
        radius: size / 2 * (1 + .1 * shape),
      ),
      coverCorner: 12 + 3 * grown,
      shape: shape,
      words: Offset(
        x + 24 + size + 2 * grown,
        y + height / 2 - (3 + grown) * k,
      ),
      wordsWidth:
          m.width -
          size -
          24 -
          46 * (1 - _lock.value) -
          14 * _lock.value -
          (grown > 0 ? _startsIn.$2 * grown.clamp(0.0, 1.0) : 0),
      titleSize: (16.5 + 2.5 * grown) * k,
      artistDrop: (20 + 1.5 * grown) * k,
      artistSize: (14 + grown) * k,
    );
  }

  static final _figure = RegExp(r'\d');

  /// The time until the next song and the room it takes: without its words
  /// where they would leave the title too little.
  (String, double) get _startsIn {
    if (_length <= Duration.zero || view.end == UpNextEnd.repeatsSong) {
      return ('', 0);
    }
    final k = metrics.scale;
    final time = _countdown;
    // The same figure throughout: the title keeps still while they count.
    double room(String text) =>
        texts.measure(
          text.replaceAll(_figure, '0'),
          14.5 * k,
          FontWeight.w600,
        ) +
        12;
    final words = view.words.startsIn(time);
    final wide = room(words);
    return metrics.width - 138 - wide < 120 * k
        ? (time, room(time))
        : (words, wide);
  }

  // The pile of played songs in the bar.
  double get _pileWidth {
    final covers = math.min(3, math.max(1, current));
    return 14 + 18.0 * (covers - 1) + 28 + 8 + _pileWordWidth + 16;
  }

  double get _pileWordWidth =>
      texts.measure(view.words.played, 15 * metrics.scale, FontWeight.w600);

  double get _hideWidth =>
      texts.measure(view.words.hide, 15 * metrics.scale, FontWeight.w600) + 32;

  static const _pileEnd = 52.0;

  /// The button of the played songs.
  Rect get pileRect {
    final width = mix(_pileWidth, _hideWidth, _spread.value.clamp(0.0, 1.0));
    final height = 40 + 8 * (metrics.scale - 1);
    return Rect.fromLTWH(
      metrics.size.width - _pileEnd - width,
      metrics.inset + (kToolbarHeight - height) / 2,
      width,
      height,
    );
  }

  SongFace _playedFace(UpNextSong song) {
    final m = metrics;
    final k = m.scale;
    final up = current - song.index;
    final y = _cardY - 8 - up * (m.playedRow + UpNextMetrics.gap);
    final x = UpNextMetrics.side;
    return SongFace(
      box: Rect.fromLTWH(x, y, m.width, m.playedRow),
      topCorner: song.index == 0 ? 26 : _inner,
      bottomCorner: up == 1 ? 26 : _inner,
      cover: Rect.fromCircle(
        center: Offset(x + 32, y + m.playedRow / 2),
        radius: 22,
      ),
      coverCorner: 11,
      words: Offset(x + 68, y + m.playedRow / 2 - 3 * k),
      wordsWidth: m.width - 84,
      titleSize: 16 * k,
      artistDrop: 19 * k,
      artistSize: 14 * k,
    );
  }

  SongFace _pileFace(UpNextSong song) {
    final m = metrics;
    final start = m.size.width - _pileEnd - _pileWidth + 28 + song.slot * 18;
    final middle = Offset(start, m.inset + kToolbarHeight / 2);
    final pile = SongFace(
      box: Rect.fromCircle(center: middle, radius: 14),
      topCorner: 14,
      bottomCorner: 14,
      cover: Rect.fromCircle(center: middle, radius: 14.5),
      coverCorner: 0,
      shape: 1,
      roundness: smooth(song.past * 1.3),
      words: middle,
      wordsWidth: m.width - 140,
      titleSize: 8,
      artistDrop: 6,
      artistSize: 5,
    );
    final from = song.home
        ? pile
        : SongFace.lerp(_playerFace(-1), pile, _open.clamp(0.0, 1.0));
    final spread = current - song.index <= _pileMost ? _spread.value : 0.0;
    return spread == 0 ? from : SongFace.lerp(from, _playedFace(song), spread);
  }

  /// The playing song between the player and the card. The cover folds
  /// ahead of the surface.
  SongFace _foldFace() {
    final open = _open;
    if (open == 1) return _cardFace();
    final ahead = open < 1
        ? 1 - math.pow(1 - open.clamp(0.0, 1.0), 1.9).toDouble()
        : open;
    return SongFace.lerp(_playerFace(0), _cardFace(), open, coverAt: ahead);
  }

  SongFace _faceOf(UpNextSong song) {
    final now = song.now;
    final past = song.past;
    if (past >= 1) return _pileFace(song);
    final fold = _foldFace();
    var face = now < .999
        ? SongFace.lerp(
            _open >= 1
                ? _rowFace(song)
                : SongFace.lerp(_playerFace(1), _rowFace(song), _open),
            fold,
            now,
          )
        : fold;
    if (past > .001) {
      final card = face;
      face = SongFace.lerp(face, _pileFace(song), past);
      if (!song.home && now > .5 && _open > .5) {
        // The card stays for the next song; only the cover flies off.
        face = SongFace(
          box: card.box,
          topCorner: card.topCorner,
          bottomCorner: card.bottomCorner,
          cover: face.cover,
          coverCorner: face.coverCorner,
          shape: face.shape,
          roundness: face.roundness,
          fade: face.fade,
          words: face.words,
          wordsWidth: face.wordsWidth,
          titleSize: face.titleSize,
          artistDrop: face.artistDrop,
          artistSize: face.artistSize,
        );
      }
    }
    return face;
  }

  // --- drawing

  void _turned(Canvas canvas) {
    if (!_rtl) return;
    canvas
      ..translate(metrics.size.width, 0)
      ..scale(-1, 1);
  }

  static Color _faded(Color color, double alpha) =>
      color.withValues(alpha: color.a * alpha.clamp(0.0, 1.0));

  /// How much of the card covers the player that folds into it.
  double get covered => (_open * 5).clamp(0.0, 1.0);

  /// The page's two bar buttons: as white as the player's own over its
  /// full-screen cover, under which those lie while it flies.
  Color barInk({required bool overCover}) =>
      Color.lerp(overCover ? Colors.white : colors.text, colors.text, covered)!;

  /// The heading and everything that comes with it.
  double get _arrived => (_open * 1.6 - .6).clamp(0.0, 1.0);

  /// Under the list: the page, the heading and the songs that wait.
  void paintBack(Canvas canvas) {
    covers.beginPaint(front: false);
    _parts.clear();
    if (songs.isEmpty) return;
    canvas.save();
    _turned(canvas);
    final page = Offset.zero & metrics.size;
    if (covered >= 1) {
      canvas.drawRect(page, Paint()..color = colors.page);
    } else {
      // The player shows through the card until the card covers it.
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(page.inflate(1))
          ..addRRect(_foldFace().surface),
        Paint()..color = colors.page,
      );
    }
    _paintHeading(canvas);
    if (_open > .02) {
      _paintWaiting(canvas);
      if (_spreadOut && _spread.value >= .999) {
        // Played rows have a fixed height and count up from the card.
        final step = metrics.playedRow + UpNextMetrics.gap;
        final below = _cardY - 8 - metrics.size.height;
        final first = math.max(1, (below / step).floor());
        for (var i = current - first; i >= 0; i--) {
          final song = songs[i];
          final face = _playedFace(song);
          if (face.box.bottom < 0) break;
          if (face.box.top > metrics.size.height) continue;
          _paintPlayed(canvas, song, face, 1);
        }
      }
    }
    canvas.restore();
  }

  void _paintWaiting(Canvas canvas) {
    if (_moving.isEmpty && _leaving.isEmpty) {
      for (final song in _restingInView) {
        _paintRow(canvas, song);
      }
      return;
    }
    final drawn = [
      ..._leaving,
      ..._restingInView,
      for (final song in _moving)
        if (song.motion != null &&
            song.wait >= 0 &&
            song.now < .002 &&
            song.past < .002 &&
            !identical(song, _held))
          song,
    ];
    // A row that moved last is drawn over the others.
    final sorted = drawn.indexed.toList()
      ..sort((a, b) {
        if (a.$2.gone != b.$2.gone) return a.$2.gone ? -1 : 1;
        final order = a.$2.order - b.$2.order;
        if (order != 0) return order;
        return a.$2.gone ? a.$1 - b.$1 : a.$2.index - b.$2.index;
      });
    for (final (_, song) in sorted) {
      _paintRow(canvas, song);
    }
  }

  void _paintHeading(Canvas canvas) {
    final shown = _arrived;
    if (shown <= .01) return;
    final m = metrics;
    final k = m.scale;
    final scroll = scrolled();
    final lag = _lag(0);
    final top = m.cardTop + m.card - scroll + lag;
    final room = m.size.width - 24 - (view.songs ? 144 : 24);
    final width = texts.paint(
      canvas,
      view.words.title,
      Offset(24, top + 42 * k),
      27 * k,
      FontWeight.w700,
      _faded(colors.text, shown),
      maxWidth: room - 30 * _lock.value,
    );
    if (_lock.value > .02) {
      _glyphs.paint(
        canvas,
        Icons.lock,
        _faded(colors.quiet, shown * _lock.value),
        Offset(24 + width + 18, top + 33 * k),
        20 * _lock.value,
      );
    }
    _summary.paint(
      texts,
      canvas,
      Offset(24, top + 65 * k),
      15 * k,
      FontWeight.w500,
      _faded(colors.quiet, shown),
      maxWidth: room,
    );
    final listY = m.listTop - scroll + lag;
    final empty = (_empty.value * shown * 1.4 - .4).clamp(0.0, 1.0);
    if (empty > 0) {
      final low = 14 * (1 - _empty.value);
      for (final (text, y, size, weight, color) in [
        (view.words.emptyTitle, 42.0, 22.0, FontWeight.w700, colors.text),
        if (view.end == UpNextEnd.stops)
          (view.words.emptyBody, 68.0, 15.5, FontWeight.w500, colors.quiet),
      ]) {
        texts.paint(
          canvas,
          text,
          Offset(m.size.width / 2, listY + y * k + low),
          size * k,
          weight,
          _faded(color, empty),
          maxWidth: m.width,
          side: TextSide.middle,
        );
      }
    }
    final timer = (_timerShown.value * shown).clamp(0.0, 1.0);
    if (timer > .01) {
      final y = listY + _timer.value + (m.timer - UpNextMetrics.gap) / 2;
      if (y < -m.timer || y > m.size.height + m.timer) return;
      canvas.drawPath(
        placePath(
          SoftShape.cookie12.path,
          42,
          y,
          17,
          _turnTimer ? flow * .1 : 0,
        ),
        Paint()..color = _faded(colors.accent, timer),
      );
      _glyphs.paint(
        canvas,
        Icons.bedtime,
        _faded(colors.onAccent, timer),
        Offset(42, y),
        18,
      );
      _stops.paint(
        texts,
        canvas,
        Offset(70, y + 5.4 * k),
        15.5 * k,
        FontWeight.w600,
        _faded(colors.accent, timer),
        maxWidth: m.width - 70,
      );
    }
  }

  /// How far below its place the row with the Autoplay switch is drawn.
  double tailShift(double rests) => _tail.value - rests + _lag(rests) * 1.05;

  double get tailRests => _tail.target;
  double get tailShown => _arrived;

  /// How far the button for an empty queue is away.
  double get emptyShown => (_empty.value * _arrived * 1.4 - .4).clamp(0.0, 1.0);

  void _paintRow(Canvas canvas, UpNextSong song) {
    final face = _rowFace(song);
    final m = metrics;
    if (face.box.top > m.size.height + 6 || face.box.bottom < 0) return;
    final alpha = (song.shown * song.dim).clamp(0.0, 1.0);
    if (alpha < .01) return;
    final k = m.scale;
    final lift = song.lift;
    canvas.save();
    if (lift.abs() > .001 || song.tilt.abs() > .001) {
      canvas
        ..translate(m.size.width / 2, face.box.center.dy)
        ..rotate(song.tilt * .02)
        ..scale(1 + .025 * lift)
        ..translate(-m.size.width / 2, -face.box.center.dy);
    }
    _paintSwipe(canvas, song, face, alpha);

    final near = _near(song);
    var fill = Color.lerp(
      colors.row,
      colors.held,
      math.max(lift, song.press).clamp(0.0, 1.0),
    )!;
    if (near > 0) fill = Color.lerp(fill, colors.card, near * .45)!;
    canvas.drawRRect(face.surface, Paint()..color = _faded(fill, alpha));
    _paintCover(canvas, song, face, alpha);
    texts
      ..paint(
        canvas,
        song.item.title,
        face.words,
        face.titleSize,
        FontWeight.w600,
        _faded(colors.text, alpha),
        maxWidth: face.wordsWidth,
      )
      ..paint(
        canvas,
        song.artist,
        face.words + Offset(0, face.artistDrop),
        face.artistSize,
        FontWeight.w500,
        _faded(colors.quiet, alpha * (1 - lift * 2.2)),
        maxWidth: face.wordsWidth,
      );
    if (lift > .3 && identical(song, _held)) {
      // Under the title, where no finger hides it.
      _heldTime.paint(
        texts,
        canvas,
        face.words + Offset(0, face.artistDrop),
        face.artistSize + .4,
        FontWeight.w600,
        _faded(colors.accent, (lift * 2 - 1) * alpha),
        maxWidth: face.wordsWidth + 50,
      );
    }
    final middle = face.box.center.dy;
    final grip = alpha * (1 - _lock.value);
    if (grip > .01) {
      final paint = Paint()..color = _faded(colors.quiet, grip * .8);
      for (final y in const [-3.0, 3.0]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(face.box.right - 26, middle + y),
              width: 16,
              height: 2,
            ),
            const Radius.circular(1),
          ),
          paint,
        );
      }
    }
    if (song.wait == 0 && song.grown > .02 && lift < .98) {
      texts.paint(
        canvas,
        _startsIn.$1,
        Offset(face.box.right - 46 + 30 * _lock.value, middle + 5 * k),
        14.5 * k,
        FontWeight.w600,
        _faded(
          colors.quiet,
          alpha *
              (song.grown * 2 - 1).clamp(0.0, 1.0) *
              (1 - lift * 5).clamp(0.0, 1.0),
        ),
        side: TextSide.end,
        tabular: true,
      );
    }
    canvas.restore();
  }

  void _paintSwipe(
    Canvas canvas,
    UpNextSong song,
    SongFace face,
    double alpha,
  ) {
    final by = song.swipe;
    final width = math.min(metrics.width, by.abs()) - UpNextMetrics.gap;
    if (by.abs() <= 2 || width <= 0) return;
    final toNext = by > 0;
    final x = toNext
        ? UpNextMetrics.side
        : UpNextMetrics.side + metrics.width - width;
    final corner = math.min(26.0, 8 + width / 5);
    final strip = RRect.fromRectAndRadius(
      Rect.fromLTWH(x, face.box.top, width, face.box.height),
      Radius.circular(corner.clamp(0.0, width / 2)),
    );
    final (fill, mark, icon, word) = toNext
        ? (
            colors.accent,
            colors.onAccent,
            Icons.playlist_play,
            view.words.playNext,
          )
        : (
            colors.remove,
            colors.onRemove,
            Icons.delete_outline,
            view.words.remove,
          );
    canvas
      ..save()
      ..clipRRect(strip)
      ..drawRRect(strip, Paint()..color = _faded(fill, alpha));
    final inset = math.min(width / 2, 34.0);
    final at = toNext ? x + inset : x + width - inset;
    final middle = face.box.center.dy;
    _glyphs.paint(
      canvas,
      icon,
      _faded(mark, alpha * width / 34),
      Offset(at, middle),
      25 *
          (.55 + .45 * (width / 60).clamp(0.0, 1.0)) *
          (1 + .22 * _armed.value),
    );
    if (by.abs() > swipeAt && width > 130) {
      texts.paint(
        canvas,
        word,
        Offset(toNext ? at + 24 : at - 24, middle + 5.5 * metrics.scale),
        15.5 * metrics.scale,
        FontWeight.w600,
        _faded(mark, alpha * (width - 130) / 30),
        maxWidth: width - 70,
        side: toNext ? TextSide.start : TextSide.end,
      );
    }
    canvas.restore();
  }

  void _paintPlayed(
    Canvas canvas,
    UpNextSong song,
    SongFace face,
    double shown,
  ) {
    canvas.drawRRect(
      face.surface,
      Paint()
        ..color = _faded(
          Color.lerp(colors.row, colors.held, song.press.clamp(0.0, 1.0))!,
          shown,
        ),
    );
    _paintCover(canvas, song, face, shown);
    texts
      ..paint(
        canvas,
        song.item.title,
        face.words,
        face.titleSize,
        FontWeight.w600,
        _faded(colors.text, shown * .85),
        maxWidth: face.wordsWidth,
      )
      ..paint(
        canvas,
        song.artist,
        face.words + Offset(0, face.artistDrop),
        face.artistSize,
        FontWeight.w500,
        _faded(colors.quiet, shown * .85),
        maxWidth: face.wordsWidth,
      );
  }

  /// Over the list: the card, the songs on their way to it and from it, the
  /// bar and the song a finger holds.
  void paintFront(Canvas canvas) {
    covers.beginPaint(front: true);
    if (songs.isEmpty) return;
    canvas.save();
    _turned(canvas);
    final scroll = scrolled();
    if (_open > .9) _paintCap(canvas, scroll);

    final arrived = _arrived;
    final pill = current > 0 ? arrived : 0.0;
    if (pill > .01) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(pileRect, Radius.circular(pileRect.height / 2)),
        Paint()..color = _faded(colors.row, pill),
      );
    }
    final spread = _spread.value.clamp(0.0, 1.0);
    final cardVisible = _open < 1 || _cardY < metrics.size.height;
    final live = <UpNextSong>[
      for (var i = math.max(0, current - 5); i < current; i++)
        if (!(_spreadOut && spread >= .999)) songs[i],
      for (final song in _moving)
        if (song.motion != null &&
            !song.plays &&
            !identical(song, _held) &&
            (song.played
                ? song.index < current - 5 && song.past < .999
                : song.now >= .002 || song.past >= .002))
          song,
      if (cardVisible || playing?.motion != null) ?playing,
    ];
    for (final song in live) {
      _paintLive(canvas, song, spread);
    }
    if (pill > .01) {
      _pileWord.paint(
        texts,
        canvas,
        Offset(pileRect.right - 16, pileRect.center.dy + 5.3 * metrics.scale),
        15 * metrics.scale,
        FontWeight.w600,
        _faded(colors.text, pill),
        side: TextSide.end,
      );
    }
    if (cardVisible) _paintControls(canvas);
    if (_held case final song?) _paintRow(canvas, song);
    canvas.restore();
  }

  /// The rows leave under the card, and the played ones under the bar.
  void _paintCap(Canvas canvas, double scroll) {
    final width = metrics.size.width;
    final paint = Paint()..color = colors.page;
    void fadeBelow(double y, double height, double strength) {
      if (strength <= 0) return;
      canvas.drawRect(
        Rect.fromLTWH(0, y - 1, width, height + 1),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, y), Offset(0, y + height), [
            _faded(colors.page, .9 * strength),
            _faded(colors.page, 0),
          ]),
      );
    }

    if (scroll >= 0) {
      if (scroll == 0) return;
      final foot = _cardY + cardHeight;
      canvas.drawRect(Rect.fromLTRB(0, 0, width, foot - 30), paint);
      fadeBelow(foot - 31, 47, (scroll / 40).clamp(0.0, 1.0));
    } else {
      final foot = metrics.bar - 6;
      canvas.drawRect(Rect.fromLTRB(0, 0, width, foot), paint);
      fadeBelow(foot, 14, 1);
    }
  }

  /// What the playing song lies on: the player's page, then the card.
  Color get _ground =>
      Color.lerp(colors.page, colors.card, (_open * 1.4 - .2).clamp(0.0, 1.0))!;

  void _paintLive(Canvas canvas, UpNextSong song, double spread) {
    final open = _open;
    if (song.past > .998 && open < .02) return;
    final now = song.now.clamp(0.0, 1.0);
    final past = song.past.clamp(0.0, 1.0);
    final near = current - song.index <= _pileMost && song.played;
    // Songs under the pile do not show.
    final onPile = (song.slot + 1).clamp(0.0, 1.0) * (open * 3 - 1);
    final seen = song.plays || open < .5 && !song.home
        ? 1.0
        : mix(
            1,
            mix(onPile.clamp(0.0, 1.0), near ? 1 : 0, spread),
            past,
          ).clamp(0.0, 1.0);
    final face = _faceOf(song);
    final shown = song.shown.clamp(0.0, 1.0);

    // Its surface.
    var fill = Color.lerp(colors.row, _ground, now)!;
    if (song.home) fill = colors.row;
    var solid = open < .5 && !song.home
        ? 1.0
        : (1 -
                  (open > .5 && now > .5
                      ? smooth(segment(past, .72, .96))
                      : (past * 1.5 - .1).clamp(0.0, 1.0))) *
              shown;
    if (song.home) solid = 0;
    if (near) solid += past * spread;
    if (open < .2) solid *= covered;
    if (solid > .004) {
      canvas.drawRRect(face.surface, Paint()..color = _faded(fill, solid));
    }
    // A ring in the bar's colour keeps the covers of the pile apart.
    if (past > .6 && spread < .5 && open > .5 && seen > .01) {
      canvas.drawCircle(
        face.cover.center,
        face.cover.width / 2 + 2,
        Paint()..color = _faded(colors.row, seen * (past - .6) * 2.5),
      );
    }
    if (seen > .01) _paintCover(canvas, song, face, seen * shown);

    final rows = near
        ? (spread * 2 - 1).clamp(0.0, 1.0) *
              (past * 2 - 1).clamp(0.0, 1.0) *
              .85
        : 0.0;
    final words =
        shown * (open < .5 && !song.home ? 1 : (1 - past * 3).clamp(0.0, 1.0)) +
        rows;
    if (words < .01) return;
    final onCard = song.home ? 0.0 : now * open.clamp(0.0, 1.0);
    final title = partOf(UpNextPartRole.title);
    final comes = title == null && song.plays ? segment(open, .1, .32) : 1.0;
    // They leave the player in its own style; in steps, as each is laid out.
    final share = song.plays
        ? ((1 - segment(open, 0, .3)) * 6).round() / 6
        : 0.0;
    final ink = inkOn(fill, colors.text, colors.onCard, onCard);
    void line(double alpha) => texts.paint(
      canvas,
      song.item.title,
      face.words,
      face.titleSize,
      FontWeight.w700,
      _faded(ink, words * comes * alpha),
      maxWidth: face.wordsWidth,
      own: title?.style,
      share: share,
    );
    final own = title?.style;
    if (song.plays &&
        open < .4 &&
        own != null &&
        title!.rect.height >= title.fontSize * 2) {
      texts.paintFolding(
        canvas,
        song.item.title,
        face.words,
        face.titleSize,
        _faded(ink, words),
        own,
        lineWidth: title.rect.width.ceilToDouble() + 1,
        ownSize: title.fontSize,
        second: 1 - segment(open, 0, .16),
        rest: segment(open, .14, .38),
        paintLine: line,
      );
    } else {
      line(1);
    }
    texts.paint(
      canvas,
      song.artist,
      face.words + Offset(0, face.artistDrop),
      face.artistSize,
      FontWeight.w500,
      _faded(
        inkOn(fill, colors.quiet, colors.onCardQuiet, onCard),
        words * comes,
      ),
      maxWidth: face.wordsWidth,
      own: partOf(UpNextPartRole.artist)?.style,
      share: share,
    );
  }

  void _paintCover(
    Canvas canvas,
    UpNextSong song,
    SongFace face,
    double alpha,
  ) {
    if (alpha < .01 || face.cover.width < 2) return;
    final large = partOf(UpNextPartRole.cover)?.pictureWidth ?? 0;
    final wide = face.cover.longestSide > 110;
    final small = (104 * _dpr).round();
    final row = covers.of(song.item, small);
    // The player's own picture stands in until the small one is there.
    final player = large <= small
        ? null
        : wide
        ? covers.of(song.item, large)
        : row == null || row.shown < 1
        ? covers.known(song.item, large)
        : null;
    final drawn = player ?? row;
    canvas.save();
    final box = face.coverBox;
    if (box != null) {
      canvas.clipRRect(box);
    } else {
      canvas.clipPath(face.coverPath(song.shape, song.turn));
    }
    final square = Rect.fromCenter(
      center: face.cover.center,
      width: face.picture,
      height: face.picture,
    );
    void draw(double alpha) {
      final shown = drawn?.shown ?? 0;
      if (shown < 1) {
        canvas.drawRect(square, Paint()..color = _faded(colors.noCover, alpha));
        _glyphs.paint(
          canvas,
          Icons.music_note,
          _faded(colors.quiet, alpha),
          square.center,
          // The player's own note keeps this size on any cover.
          math.min(40, square.width * .42),
        );
      }
      if (drawn == null) return;
      final picture = drawn.image;
      final side = math.min(picture.width, picture.height).toDouble();
      canvas.save();
      if (_rtl) {
        canvas
          ..translate(square.center.dx * 2, 0)
          ..scale(-1, 1);
      }
      canvas
        ..drawImageRect(
          picture,
          Rect.fromCenter(
            center: Offset(picture.width / 2, picture.height / 2),
            width: side,
            height: side,
          ),
          square,
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, (alpha * shown).clamp(0.0, 1.0))
            ..filterQuality = FilterQuality.medium,
        )
        ..restore();
    }

    if (face.fade > .001) {
      final cover = partOf(UpNextPartRole.cover);
      final start = cover?.fadeStart ?? 1;
      canvas.saveLayer(face.cover, Paint());
      draw(alpha);
      cover?.shade?.paint(
        canvas,
        face.cover,
        height: cover.rect.height,
        fadeStart: start,
        strength: face.fade * alpha,
      );
      // The player's own shade under its bar, which this cover hides.
      final bar = metrics.bar;
      final under =
          Offset.zero &
          Size(metrics.size.width, bar + MaterialPlayerBackdrop.barShadeTail);
      canvas
        ..drawRect(
          under.intersect(face.cover),
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, face.fade * alpha)
            ..shader = MaterialPlayerBackdrop.barShade(bar).createShader(under),
        )
        ..drawRect(
          face.cover,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = mornyeEasedGradient(
              const Color(0xFFFFFFFF),
              Color.fromRGBO(255, 255, 255, (1 - face.fade).clamp(0.0, 1.0)),
              start: start.clamp(0.0, .99),
            ).createShader(face.cover),
        )
        ..restore();
    } else {
      draw(alpha);
    }
    canvas.restore();
  }

  /// The place of the card's wave.
  Rect get waveRect {
    final m = metrics;
    final c = _collapsed;
    final y = _cardY + cardHeight - mix(32, 13, c);
    return Rect.fromLTWH(
      UpNextMetrics.side + mix(124, 80, c),
      y - 14,
      mix(m.width - 212, m.width - 162, c),
      28,
    );
  }

  /// The place of the card's play button.
  Rect get playRect {
    final side = mix(56, 48, _collapsed);
    return Rect.fromLTWH(
      UpNextMetrics.side + metrics.width - 16 - side,
      _cardY + cardHeight / 2 - side / 2,
      side,
      side,
    );
  }

  /// What the player and the card share: the song's wave and its button.
  void _paintControls(Canvas canvas) {
    final open = _open;
    final on = open.clamp(0.0, 1.0);
    final c = _collapsed;
    if (_length > Duration.zero) {
      final seek = partOf(UpNextPartRole.seek);
      // A phone's slider keeps its touch radius free at both ends.
      final from = seek == null
          ? null
          : const EdgeInsets.symmetric(
              horizontal: 24,
            ).deflateRect(_logical(seek.rect));
      final to = waveRect;
      final place = from == null ? to : Rect.lerp(from, to, open)!;
      final shown =
          mix(1, _waveShown.value, on) *
          (from == null ? segment(open, .2, .6) : 1);
      if (shown > .01) {
        _paintWave(
          canvas,
          place,
          (_along.value).clamp(0.0, 1.0),
          swing: mix(3, mix(3, 2.2, c), on) * _waves.value,
          line: mix(4, mix(4, 3.4, c), on),
          length: mix(40, 20, on),
          bar: 1 - on,
          color: _faded(
            inkOn(_ground, colors.accent, colors.onCard, on),
            shown,
          ),
          rest: _faded(
            Color.lerp(
              colors.track,
              Color.lerp(colors.card, colors.onCard, .28),
              on,
            )!,
            shown,
          ),
        );
      }
    }
    final play = partOf(UpNextPartRole.play);
    final to = playRect;
    final place = play == null ? to : Rect.lerp(_logical(play.rect), to, open)!;
    final shown = play == null ? segment(open, .2, .6) : 1.0;
    if (shown <= .01) return;
    // Square while it plays and round while it rests, as in the player.
    final playing = _pause.value;
    final corner = mix(
      place.height / 2,
      mix(play?.corner ?? 28, 18, on),
      playing.clamp(0.0, 1.2),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        place,
        Radius.circular(corner.clamp(0.0, place.shortestSide / 2)),
      ),
      Paint()..color = _faded(colors.accent, shown),
    );
    if (view.loading) return;
    final size = mix(40, mix(29, 26, c), on);
    final pause = playing.clamp(0.0, 1.0);
    _glyphs
      ..paint(
        canvas,
        Icons.pause,
        _faded(colors.onAccent, shown * (pause * 2 - 1)),
        place.center,
        size * (.7 + .3 * pause),
      )
      ..paint(
        canvas,
        Icons.play_arrow,
        _faded(colors.onAccent, shown * (1 - pause * 2)),
        place.center,
        size * (1 - .3 * pause),
      );
  }

  void _paintWave(
    Canvas canvas,
    Rect place,
    double fraction, {
    required double swing,
    required double line,
    required double length,
    required double bar,
    required Color color,
    required Color rest,
  }) {
    final y = place.center.dy;
    final end = place.left + place.width * fraction;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = line
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final gap = 5 + 3 * bar;
    final cap = line / 2;
    if (end + gap + cap < place.right - cap) {
      canvas.drawLine(
        Offset(end + gap + cap, y),
        Offset(place.right - cap, y),
        paint..color = rest,
      );
      if (bar > .02 && end + gap < place.right - 8) {
        // The mark at the end of the player's track.
        canvas.drawCircle(
          Offset(place.right - 4, y),
          2 * bar,
          Paint()..color = color,
        );
      }
    }
    final stop = end - gap * bar;
    final start = place.left + cap;
    if (stop > start) {
      final path = Path()..moveTo(start, y);
      for (var x = start; x < stop; x += 1.5) {
        final calm = math.min(1.0, math.min((x - start) / 9, (stop - x) / 9));
        path.lineTo(
          x,
          y +
              math.sin((x - place.left - flow * 26) / length * math.pi * 2) *
                  swing *
                  calm,
        );
      }
      path.lineTo(stop, y);
      canvas.drawPath(path, paint..color = color);
    }
    if (bar > .02) {
      canvas.drawLine(
        Offset(end, y - 10 * bar),
        Offset(end, y + 10 * bar),
        paint..color = color,
      );
    }
  }
}
