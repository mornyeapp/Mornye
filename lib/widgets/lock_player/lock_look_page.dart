import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/lyrics_timeline.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';

/// The lines of the page as the parts of a player sing them.
List<LyricLine> lockLookLines(LockPlayerLyrics lyrics) {
  Duration at(double seconds) =>
      Duration(milliseconds: (seconds * 1000).round());
  return lyricsWithDisplayEnds(
    lyricsTimelineWithGaps([
      for (final line in lyrics.lines)
        LyricLine(
          time: at(line.start),
          text: line.text,
          words: [
            for (final (i, (start, letter)) in line.words.indexed)
              LyricWord(
                time: at(start),
                text: line.text.substring(
                  i == 0 ? 0 : letter,
                  i + 1 < line.words.length
                      ? line.words[i + 1].$2
                      : line.text.length,
                ),
              ),
          ],
        ),
    ]),
  );
}

/// A lock screen people put together, over the phone's lock screen or on a
/// computer left alone. It takes everything it shows from [state], as the
/// app itself does not run where Android shows it.
class LockLookPage extends StatefulWidget {
  const LockLookPage({
    super.key,
    required this.look,
    required this.state,
    required this.theme,
    this.lyrics = LockPlayerLyrics.none,
    this.awake = true,
    this.leftAlone = false,
    this.calm = false,
    this.swipeSkips = true,
    this.onCommand,
    this.onUnlock,
    this.onAside,
    this.onCustomize,
  });

  final PlayerLook look;
  final LockPlayerState state;
  final LockPlayerLyrics lyrics;

  /// The app's own theme.
  final ThemeData theme;

  /// Whether the display is on: the page comes up as it turns true.
  final bool awake;

  /// The page of a computer nobody uses, without buttons.
  final bool leftAlone;

  /// Leaves out the motion that never ends.
  final bool calm;
  final bool swipeSkips;
  final void Function(LockPlayerCommand command, [int value])? onCommand;

  /// The page was pushed up. It stays away until [LockLookPageState.settle].
  final VoidCallback? onUnlock;

  /// The page was pulled down, out of the way of what is under it.
  final VoidCallback? onAside;

  /// The page was held.
  final VoidCallback? onCustomize;

  @override
  State<LockLookPage> createState() => LockLookPageState();
}

class LockLookPageState extends State<LockLookPage>
    with TickerProviderStateMixin
    implements LookRemote {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 320,
    ratio: .92,
  );

  /// Where the page is: -1 pushed up, 1 pulled down.
  late final _shift = AnimationController.unbounded(vsync: this, value: 0);
  late final _wake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: widget.awake ? 1 : 0,
  );

  /// How far the finger has moved the song to the side.
  late final _swipe = AnimationController.unbounded(vsync: this, value: 0);
  final _metadata = PlayerMetadataController();

  final _items = StreamController<MediaItem?>();
  final _states = StreamController<PlaybackState>();
  late final _container = ProviderContainer(
    overrides: [
      currentMediaItemProvider.overrideWithBuild((_, _) => _items.stream),
      playbackStateProvider.overrideWith((_) => _states.stream),
      calmAnimationsProvider.overrideWith((_, _) => widget.calm),
      // The page reads no settings of its own.
      settingsProvider.overrideWithBuild((_, _) => const AppSettings()),
    ],
  );

  late LockPlayerState _state = widget.state;
  late List<LyricLine> _lines = lockLookLines(widget.lyrics);

  /// Whether the lyrics are open, once their button was pressed.
  bool? _wantsLyrics;

  /// The look with its lyrics opened or closed.
  PlayerLook? _source;
  PlayerLook? _turned;

  /// The song the page went to by itself, until the player plays it.
  String? _ahead;
  Timer? _late;
  Timer? _leaving;
  Timer? _beat;
  double _way = 0;
  double _caught = 0;
  Axis? _drag;

  int get _now => DateTime.now().millisecondsSinceEpoch;
  bool get _reduced => MaterialMotionScope.reduced(context);

  /// Whether the page is on its way out, or away.
  bool _leaves = false;

  /// Lyrics on their way do not change the page back and forth.
  bool get _awaitsLyrics => widget.lyrics.id != (_state.song?.id ?? '');
  List<LyricLine> get _sung => _awaitsLyrics ? const [] : _lines;

  @override
  void initState() {
    super.initState();
    _tell(song: true);
    _keepTime();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_reduced) return;
    if (_wake.isAnimating) _wake.value = widget.awake ? 1 : 0;
    if (_swipe.isAnimating) _swipe.value = 0;
    if (_shift.isAnimating) _shift.value = _leaves ? _shift.value.sign : 0;
  }

  @override
  void didUpdateWidget(LockLookPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.calm != widget.calm) {
      _container.invalidate(calmAnimationsProvider);
    }
    if (oldWidget.state != widget.state &&
        (_ahead == null || widget.state.song?.id == _ahead)) {
      _ahead = null;
      _take(widget.state);
    }
    if (oldWidget.lyrics != widget.lyrics) {
      _lines = lockLookLines(widget.lyrics);
    }
    if (oldWidget.look != widget.look) _wantsLyrics = null;
    if (oldWidget.swipeSkips && !widget.swipeSkips) {
      if (_drag == Axis.horizontal) _drag = null;
      _glide(_swipe, 0, 0);
    }
    if (oldWidget.awake != widget.awake) {
      _leaving?.cancel();
      _leaves = false;
      _drag = null;
      _way = _caught = 0;
      _shift.value = 0;
      _swipe.value = 0;
      if (!widget.awake) {
        _wantsLyrics = null;
        _wake.value = 0;
      } else if (_reduced) {
        _wake.value = 1;
      } else {
        unawaited(_wake.forward(from: 0));
      }
      _tell();
    }
    _keepTime();
  }

  @override
  void dispose() {
    _late?.cancel();
    _leaving?.cancel();
    _beat?.cancel();
    _container.dispose();
    unawaited(_items.close());
    unawaited(_states.close());
    _metadata.dispose();
    _shift.dispose();
    _wake.dispose();
    _swipe.dispose();
    super.dispose();
  }

  // ---- the song

  static MediaItem _itemOf(LockPlayerSong song) => MediaItem(
    id: song.id,
    title: song.title,
    artist: song.artist,
    duration: song.length,
    artUri: song.cover.isEmpty ? null : Uri.file(song.cover),
  );

  void _take(LockPlayerState state) {
    final song = state.song != _state.song;
    _state = state;
    _tell(song: song);
  }

  /// Gives the parts of the page the song and where it is now.
  void _tell({bool song = false}) {
    if (song) {
      final playing = _state.song;
      _items.add(playing == null ? null : _itemOf(playing));
    }
    final runs = _state.playing && _state.speed > 0;
    _states.add(
      PlaybackState(
        playing: _state.playing,
        processingState: _state.playing && !runs
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        updatePosition: Duration(
          milliseconds: (_state.secondsAt(_now) * 1000).round(),
        ),
        speed: runs ? _state.speed : 1,
        shuffleMode: _state.shuffled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: _state.repeat,
        queueIndex: _state.index,
      ),
    );
  }

  /// The player says where the song is twice a second, and so does this.
  void _keepTime() {
    final runs = widget.awake && _state.playing && _state.speed > 0;
    if (!runs) {
      _beat?.cancel();
      _beat = null;
    } else {
      _beat ??= Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => _tell(),
      );
    }
  }

  void _change(LockPlayerState state) {
    setState(() => _take(state));
    _keepTime();
  }

  /// The page has gone on by itself. Until the player is there too, what it
  /// tells about the song before is late.
  bool _skip(int way) {
    final to = _state.skipped(way, at: _now);
    if (to == null) return false;
    _change(to);
    _ahead = to.song?.id;
    _late?.cancel();
    _late = Timer(const Duration(seconds: 4), () {
      if (_ahead == null) return;
      _ahead = null;
      _change(widget.state);
    });
    widget.onCommand?.call(LockPlayerCommand.skip, way);
    return true;
  }

  @override
  void toggle() {
    _change(_state.changed(playing: !_state.playing, at: _now));
    widget.onCommand?.call(LockPlayerCommand.toggle);
  }

  @override
  void next() {
    if (!_skip(1)) widget.onCommand?.call(LockPlayerCommand.next);
  }

  @override
  void previous() {
    if (_state.previous == null) {
      widget.onCommand?.call(LockPlayerCommand.previous);
    } else if (_state.secondsAt(_now) > 3 || !_skip(-1)) {
      unawaited(seek(Duration.zero));
    }
  }

  @override
  void jump(int ahead) => _skip(ahead);

  @override
  Future<void> seek(Duration to) async {
    _change(_state.changed(position: to, at: _now));
    widget.onCommand?.call(LockPlayerCommand.seek, to.inMilliseconds);
  }

  @override
  void shuffle(bool on) {
    _change(_state.changed(shuffled: on, at: _now));
    widget.onCommand?.call(LockPlayerCommand.shuffle, on ? 1 : 0);
  }

  @override
  void repeat(AudioServiceRepeatMode mode) {
    _change(_state.changed(repeat: mode, at: _now));
    widget.onCommand?.call(LockPlayerCommand.repeat, mode.index);
  }

  @override
  void love() {
    _change(_state.changed(loved: !_state.loved, at: _now));
    widget.onCommand?.call(LockPlayerCommand.favorite);
  }

  // ---- the finger on the page

  /// Brings the page back after an unlock that was given up.
  void settle() {
    _leaving?.cancel();
    _leaves = false;
    _glide(_shift, 0, 0);
  }

  void _glide(AnimationController at, double to, double speed) {
    if (!at.isAnimating && at.value == to && speed == 0) return;
    if (_reduced || !widget.awake) {
      at.value = to;
    } else {
      unawaited(
        at.animateWith(
          SpringSimulation(
            _spring,
            at.value,
            to,
            speed,
            // It would rest a pixel or two before its place.
            snapToEnd: true,
          ),
        ),
      );
    }
  }

  void _pushed(DragUpdateDetails details, double height) {
    if (_drag != Axis.vertical) return;
    _way += details.primaryDelta!;
    final shift = _caught + _way / height * .9;
    final can = shift < 0 ? widget.onUnlock : widget.onAside;
    _shift.value = can == null ? 0 : shift;
  }

  void _let(DragEndDetails details) {
    if (_drag != Axis.vertical) return;
    _drag = null;
    final at = _shift.value;
    final up = at < 0;
    final along = (details.primaryVelocity ?? 0) / 900 * (up ? -1 : 1);
    final goes = at.abs() > .2 || at.abs() > .02 && along > .6;
    if (!goes) return _glide(_shift, 0, 0);
    _leaves = true;
    _glide(_shift, up ? -1 : 1, math.max(0, along) * (up ? -1 : 1));
    unawaited(HapticFeedback.lightImpact());
    if (up) {
      widget.onUnlock?.call();
    } else {
      _leaving?.cancel();
      _leaving = Timer(
        Duration(milliseconds: _reduced ? 0 : 200),
        () => widget.onAside?.call(),
      );
    }
  }

  void _pulled(DragUpdateDetails details) {
    if (_drag != Axis.horizontal) return;
    _way += details.primaryDelta!;
    // It follows less the further it goes.
    final way = _caught + _way;
    _swipe.value = way.sign * 110 * (1 - math.exp(-way.abs() / 190));
  }

  void _released(DragEndDetails details, Size page) {
    if (_drag != Axis.horizontal) return;
    _drag = null;
    final reach = page.width * (page.width > page.height ? .5 : .9);
    final speed = details.primaryVelocity ?? 0;
    final goes =
        _way.abs() > reach * .3 || speed.abs() > 420 && speed.sign == _way.sign;
    if (goes && _way.sign == _swipe.value.sign) _skip(_way < 0 ? 1 : -1);
    _glide(_swipe, 0, 0);
  }

  void _held() {
    unawaited(HapticFeedback.mediumImpact());
    widget.onCustomize?.call();
  }

  // ---- widgets

  /// The look with its lyrics [open] or not, and what this song has.
  PlayerLook _lookFor(LookForm form, {required bool open}) {
    var look = widget.look;
    if (open != lockLookSings(look, form)) {
      final turned = _turned;
      if (turned != null &&
          identical(_source, look) &&
          lockLookSings(turned, form) == open) {
        look = turned;
      } else {
        _source = look;
        look = _turned = lockLookTurned(look, lyrics: open);
      }
    }
    final page = look.page(form);
    final parts = {
      for (final part in page.parts)
        if ((part != LookPart.favorite || _state.canLove) &&
            // A station has no end.
            (part != LookPart.timeline ||
                (_state.song?.length ?? Duration.zero) > Duration.zero))
          part,
    };
    return parts.length == page.parts.length
        ? look
        : look.withPage(form, page.copyWith(parts: parts));
  }

  Widget _page(
    BuildContext context,
    PlayerLook look,
    LookForm form,
    ColorScheme cover,
  ) {
    final media = MediaQuery.of(context);
    final light = Theme.of(context).brightness == Brightness.light;
    final icons = light ? Brightness.dark : Brightness.light;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        systemNavigationBarColor: const Color(0x00000000),
        systemNavigationBarContrastEnforced: false,
        statusBarIconBrightness: icons,
        systemNavigationBarIconBrightness: icons,
      ),
      child: LookPlayer(
        look: look,
        form: form,
        cover: cover,
        // Fingers move the page, also where a disc is.
        touches: false,
        status: widget.leftAlone ? 0 : media.viewPadding.top,
      ),
    );
  }

  Widget _touched(Size size, Widget page) {
    if (widget.leftAlone) return page;
    final media = MediaQuery.of(context);
    // Stop a returning page on contact. Carry its visible position into the
    // drag, but only count the new movement towards another skip.
    void catchPage(DragDownDetails _) {
      if (_leaves || !widget.awake) return;
      _shift.stop();
      _swipe.stop();
    }

    void start(DragStartDetails _) {
      if (_leaves || !widget.awake) return;
      _drag = Axis.vertical;
      _way = 0;
      _caught = _shift.value;
    }

    void startSwipe(DragStartDetails _) {
      if (_leaves || !widget.awake) return;
      _drag = Axis.horizontal;
      _way = 0;
      // Invert the resistance in _pulled before adding a finger's movement.
      final at = _swipe.value;
      _caught =
          -at.sign * 190 * math.log(math.max(.000001, 1 - at.abs() / 110));
    }

    return MediaQuery(
      data: media.copyWith(
        gestureSettings: const DeviceGestureSettings(touchSlop: 11),
      ),
      child: Semantics(
        customSemanticsActions: {
          CustomSemanticsAction(label: context.l10n.lockPlayerUnlock):
              ?widget.onUnlock,
        },
        child: Listener(
          // A drag that has already won can deliver End even on cancel.
          // Drop it before that callback can unlock or change songs.
          onPointerCancel: (_) {
            if (_leaves) return;
            _drag = null;
            _glide(_swipe, 0, 0);
            _glide(_shift, 0, 0);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragDown: catchPage,
            onVerticalDragStart: start,
            onVerticalDragUpdate: (details) => _pushed(details, size.height),
            onVerticalDragEnd: _let,
            onVerticalDragCancel: () {
              if (!_leaves) _glide(_shift, 0, 0);
            },
            onHorizontalDragStart: widget.swipeSkips ? startSwipe : null,
            onHorizontalDragUpdate: widget.swipeSkips ? _pulled : null,
            onHorizontalDragEnd: widget.swipeSkips
                ? (details) => _released(details, size)
                : null,
            onHorizontalDragCancel: widget.swipeSkips
                ? () => _glide(_swipe, 0, 0)
                : null,
            onLongPress: widget.onCustomize == null ? null : _held,
            child: MediaQuery(data: media, child: page),
          ),
        ),
      ),
    );
  }

  Widget _moved(Size size, Widget page) => AnimatedBuilder(
    animation: Listenable.merge([_shift, _wake]),
    builder: (context, child) {
      final away = _shift.value.abs();
      final awake = Curves.easeOutCubic.transform(_wake.value);
      return Opacity(
        opacity: awake,
        child: Transform.translate(
          offset: Offset(0, _shift.value * size.height * 1.02),
          child: Transform.scale(
            scale: (1 - .05 * math.min(1, away * 4)) * (.96 + .04 * awake),
            child: ClipRRect(
              clipBehavior: away == 0 ? Clip.none : Clip.antiAlias,
              borderRadius: BorderRadius.circular(40 * math.min(1, away * 8)),
              child: child,
            ),
          ),
        ),
      );
    },
    child: page,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _built(context, constraints.biggest),
  );

  Widget _built(BuildContext context, Size size) {
    final song = _state.song;
    final lines = _sung;
    final form = lookFormFor(size, computer: widget.leftAlone);
    final open =
        (_wantsLyrics ?? lockLookSings(widget.look, form)) &&
        (lines.isNotEmpty || _awaitsLyrics);
    final look = _lookFor(form, open: open);
    Widget shown(BuildContext context, ColorScheme cover) =>
        _page(context, look, form, cover);

    return ColoredBox(
      color: const Color(0xff000000),
      child: UncontrolledProviderScope(
        container: _container,
        child: TickerMode(
          enabled: widget.awake,
          child: Theme(
            data: widget.theme,
            child: PlayerArtworkTheme(
              artUri: song == null || song.cover.isEmpty ? null : song.cover,
              child: LookPlaybackScope(
                metadata: _metadata,
                remote: this,
                lines: lines,
                loved: _state.loved,
                index: _state.index,
                next: [
                  for (final song in [?_state.next, ..._state.later])
                    _itemOf(song),
                ],
                child: LookHost(
                  lyricsOpen: open,
                  onLyrics: lines.isEmpty
                      ? null
                      : () => setState(() => _wantsLyrics = !open),
                  onUnlock: widget.onUnlock,
                  child: LookSwipe(
                    offset: _swipe,
                    child: _moved(
                      size,
                      _touched(
                        size,
                        // Tooltips open in one.
                        Overlay.wrap(
                          child: LookThemed(
                            look: look,
                            app: widget.theme.colorScheme,
                            builder: shown,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
