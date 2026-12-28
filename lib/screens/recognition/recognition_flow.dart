import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/home_first/home_places.dart' show HomePlaceArt;
import 'package:mornye/screens/recognition/recognition_offers.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/services/music_recognition_library.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';

enum RecognitionPage {
  /// Listens, waits for the answer, or says why there is none.
  listen,

  /// The large button and the latest songs.
  ready,

  /// Every identified song.
  wall,

  /// One song.
  song,
}

/// Identify Song in the Material style: a shape draws what the microphone
/// hears and becomes the cover of the song. Phones and computers lay it out
/// each in their own way.
abstract class RecognitionFlow extends ConsumerStatefulWidget {
  const RecognitionFlow({
    super.key,
    required this.listens,
    required this.onListen,
    required this.onOpenSettings,
    required this.onClearHistory,
    required this.onFind,
    required this.onPlay,
    required this.onOpenInShazam,
  });

  /// Whether the page listens as it opens.
  final bool listens;
  final VoidCallback onListen;
  final VoidCallback onOpenSettings;
  final VoidCallback onClearHistory;
  final Future<RecognitionLibraryMatch?> Function(RecognizedSong song) onFind;
  final void Function(RecognizedSong song, RecognitionLibraryMatch match)
  onPlay;
  final ValueChanged<String> onOpenInShazam;
}

/// What happens on the page, whatever it looks like.
abstract class RecognitionFlowState<T extends RecognitionFlow>
    extends ConsumerState<T>
    with SingleTickerProviderStateMixin<T>, RecognitionOffers<T> {
  final stage = RecognitionStage();

  /// Changes with every step of the stage, and with the colours behind it.
  final frame = ValueNotifier(0);
  final background = ValueNotifier(0);
  bool _surfaceChanged = true;
  bool _visible = true;
  final screenKey = GlobalKey();
  late final Ticker _ticker = createTicker(_tick);
  late final _turn = DecorativeFrameTicker(_tick);
  Duration? _last;

  RecognitionRoute<dynamic>? route;
  bool _started = false;
  bool leaving = false;

  late RecognitionPage page = widget.listens
      ? RecognitionPage.listen
      : RecognitionPage.ready;

  /// When the page last changed, for what comes in with it.
  double changedAt = 0;

  /// How long the words of the page wait for it.
  double wordsWait = 0;
  double wallOffset = 0;

  // The song the page is about.
  RecognizedSong? song;

  /// Where the song was opened from, null for one that was just heard.
  RecognitionPage? cameFrom;
  SongColors? colors;
  HomePlaceArt? _art;
  bool folding = false;
  bool _folded = false;

  // ---- what a layout decides

  /// Seconds until the page has grown under its first words.
  @protected
  double get openingWait => .5;

  /// Seconds until the colour of a song has come under its name.
  @protected
  double get songWait => .12;

  /// How wide the cover of the page's song is drawn.
  @protected
  double get coverWidth;

  /// The songs shown beside the large button.
  @protected
  List<RecognizedSong> get rowSongs;

  /// The place of a song on [page].
  @protected
  Object seatOf(RecognitionPage page, String key) => (page, key);

  /// Where the page's song goes when listening starts again, null to close
  /// where it is, and how much of it shows there.
  @protected
  (Object?, double) homeOf(String key) => (null, 1);

  /// The shape has another look on the listening page.
  @protected
  void pose(RecognitionLook look) {}

  /// Whether a failure shows what was drawn so far.
  @protected
  bool drawsFailure(MusicRecognitionState state) => true;

  /// The colours behind the page moved.
  @protected
  void onBackground();

  /// Back inside the page, null when a press leaves it.
  @protected
  VoidCallback? get inner => switch (page) {
    RecognitionPage.wall => wallBack,
    RecognitionPage.song when cameFrom != null => songBack,
    _ => null,
  };

  // ---- the life of the page

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _surfaceChanged = true;
    stage
      ..still = MediaQuery.disableAnimationsOf(context)
      ..tier = MaterialMotionScope.of(context, MotionArea.pictures)
      ..box = () => screenKey.currentContext?.findRenderObject() as RenderBox?;
    if (_started) {
      _visible ? wake() : _stop();
      return;
    }
    _started = true;
    final route = ModalRoute.of(context);
    final opens = MaterialMotionScope.allows(
      context,
      MaterialMotionTier.mid,
      MotionArea.pages,
    );
    if (route is RecognitionRoute) {
      this.route = route;
      stage
        ..pageOrigin = route.origin.center
        ..page.along = opens ? 0 : 1
        ..hold(#origin, () => (middle: route.origin.center, radius: 0));
      route.animation?.addStatusListener(_onRoute);
      wordsWait = opens ? openingWait : 0;
    }
    final origin = opens ? this.route?.origin.center : null;
    if (widget.listens) {
      stage.show(RecognitionLook.listening, recognitionGlyph(Icons.mic));
    } else {
      stage.show(RecognitionLook.ready, recognitionGlyph(Icons.mic));
    }
    stage.sit(page, from: origin == null ? null : (middle: origin, radius: 10));
    wake();
  }

  @override
  @mustCallSuper
  void dispose() {
    route?.animation?.removeStatusListener(_onRoute);
    _ticker.dispose();
    _turn.dispose();
    _art?.dispose();
    stage.dispose();
    frame.dispose();
    background.dispose();
    super.dispose();
  }

  // ---- time

  /// Whether the page is in view.
  bool get isVisible => _visible;

  void wake() {
    if (!_visible || _ticker.isActive) return;
    _turn.stop();
    unawaited(_ticker.start().orCancel.catchError((_) {}));
  }

  /// Something around the page moved, as a resized window does.
  void refresh() {
    _surfaceChanged = true;
    wake();
  }

  void _stop() {
    _last = null;
    _ticker.stop();
    _turn.stop();
  }

  bool get _routeMoves => route?.entrance.isAnimating ?? false;

  /// Whether everything goes back to the button. A page that slides away
  /// goes as it is.
  bool get returns => leaving && !(route?.slides ?? true);

  void _tick(Duration _) {
    // Switching clocks keeps the current position and speed.
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _last;
    final passed = last == null ? 0.0 : (now - last).inMicroseconds / 1e6;
    _last = now;
    final route = this.route?.entrance;
    if (route != null) {
      if (stage.page.along != route.value || stage.page.opens == returns) {
        _surfaceChanged = true;
      }
      stage.page
        ..along = route.value
        ..opens = !returns;
    }
    final changed = stage.step(math.min(passed, .1) / MotionPace.timeScale);
    if (!mounted) return;
    frame.value++;
    // A petal or a playing song moves in front of an unchanged page.
    if (changed || _surfaceChanged) {
      _surfaceChanged = false;
      background.value++;
      onBackground();
    }
    if (_routeMoves || stage.changing) return;
    if (!stage.isMoving) {
      _stop();
    } else if (stage.tier != MaterialMotionTier.flagship && !_turn.isActive) {
      _ticker.stop();
      _turn.start();
    }
  }

  void _onRoute(AnimationStatus status) {
    if (status == AnimationStatus.reverse) _leave();
    wake();
  }

  // ---- what happens

  /// The words of [page] wait until those of the last one are gone.
  void go(RecognitionPage page, {double wait = .12}) {
    setState(() {
      this.page = page;
      changedAt = stage.clock;
      wordsWait = stage.still ? 0 : wait;
    });
    wake();
  }

  /// Everything goes back to the button it came from, unless the page slides.
  void _leave() {
    if (leaving) return;
    setState(() => leaving = true);
    if (returns) {
      // The window may have another size by now.
      if (route case final route?) stage.pageOrigin = route.origin.center;
      stage
        ..forgetEvents()
        ..leaveWithSong()
        ..letGo(#origin)
        ..sit(#origin);
    }
    unawaited(controller.cancel());
  }

  void changed(MusicRecognitionState? before, MusicRecognitionState now) {
    if (leaving) return;
    final isNew = before?.phase != now.phase;
    switch (now.phase) {
      case RecognitionPhase.idle:
        if (isNew && page == RecognitionPage.listen) toReady();
      case RecognitionPhase.listening:
        if (isNew) _toListen();
        if (now.isFaint) wasFaint = true;
        final changed = stage.hear(now.level, now.shape, faint: now.isFaint);
        if (!isNew && !changed) return;
      case RecognitionPhase.processing:
        if (!isNew) break;
        _show(RecognitionLook.searching, Icons.search);
        if (before?.isBusy != true) HapticFeedback.lightImpact();
      case RecognitionPhase.result:
        if (before?.isBusy ?? false) _fold(now.song!);
      case RecognitionPhase.noMatch:
        if (!isNew) break;
        HapticFeedback.mediumImpact();
        _show(RecognitionLook.missed, Icons.mic);
      case RecognitionPhase.failed || RecognitionPhase.permissionDenied:
        if (!isNew) break;
        HapticFeedback.mediumImpact();
        _show(
          RecognitionLook.failed,
          failure(now).icon,
          draws: drawsFailure(now),
        );
    }
    wake();
  }

  void _show(RecognitionLook look, IconData icon, {bool draws = true}) {
    stage.show(look, recognitionGlyph(icon), draws: draws);
    pose(look);
  }

  @override
  void listen() {
    HapticFeedback.mediumImpact();
    stage.press();
    widget.onListen();
  }

  void _toListen() {
    wasFaint = false;
    stage
      ..clearDrawing()
      ..show(RecognitionLook.listening, recognitionGlyph(Icons.mic));
    if (page == RecognitionPage.listen && !folding) {
      stage.sit(RecognitionPage.listen);
      setState(() {});
      return;
    }
    // It grows again out of the song that was there.
    final from = stage.song?.at;
    final (home, shown) = switch (song) {
      final song? => homeOf(song.historyKey),
      null => (null, 1.0),
    };
    stage
      ..letGo(home, lands: shown)
      ..closeSong()
      ..sit(
        RecognitionPage.listen,
        from: from == null ? null : (middle: from.middle, radius: 0),
      );
    forgetSong();
    go(RecognitionPage.listen, wait: from == null ? .12 : .34);
  }

  void toReady() {
    stage
      ..show(RecognitionLook.ready, recognitionGlyph(Icons.mic))
      ..sit(RecognitionPage.ready);
    go(RecognitionPage.ready);
  }

  @override
  void toWall(List<RecognizedSong> songs) {
    HapticFeedback.selectionClick();
    // The songs of the row move to their place in the list.
    for (final (index, song) in songs.indexed) {
      if (song.historyKey == this.song?.historyKey) continue;
      final from = stage.placeOf(
        seatOf(RecognitionPage.ready, song.historyKey),
      );
      if (from == null) break;
      stage.fly(
        _pieceOf(song, from, 128),
        seatOf(RecognitionPage.wall, song.historyKey),
        wait: index * .03,
      );
    }
    wallOffset = 0;
    final fromSong = stage.song != null;
    stage
      ..letGo(switch (song) {
        final song? => seatOf(RecognitionPage.wall, song.historyKey),
        null => null,
      })
      ..closeSong()
      ..show(RecognitionLook.parked, recognitionGlyph(Icons.mic))
      ..sit(RecognitionPage.wall);
    forgetSong();
    go(RecognitionPage.wall, wait: fromSong ? .5 : .12);
    unawaited(controller.cancel());
  }

  void wallBack() {
    for (final (index, song) in rowSongs.indexed) {
      final from = stage.placeOf(seatOf(RecognitionPage.wall, song.historyKey));
      if (from == null || !(Offset.zero & stage.size).contains(from.middle)) {
        continue;
      }
      stage.fly(
        _pieceOf(song, from, 128),
        seatOf(RecognitionPage.ready, song.historyKey),
        wait: index * .03,
      );
    }
    toReady();
  }

  void songBack() {
    final to = cameFrom == RecognitionPage.wall
        ? RecognitionPage.wall
        : RecognitionPage.ready;
    stage
      ..letGo(seatOf(to, song!.historyKey))
      ..closeSong()
      ..show(
        to == RecognitionPage.wall
            ? RecognitionLook.parked
            : RecognitionLook.ready,
        recognitionGlyph(Icons.mic),
      )
      ..sit(to);
    forgetSong();
    // The words wait until the song's colour has left them.
    go(to, wait: .5);
    unawaited(controller.cancel());
  }

  // ---- a song

  SongPiece _pieceOf(
    RecognizedSong song,
    RecognitionPlace from,
    double width,
  ) => SongPiece(
    id: song.historyKey,
    shape: song.outline,
    art: recognitionArt(context, song, width, wake),
    from: from,
  );

  /// Gets what the page of [song] needs.
  void _select(RecognizedSong song) {
    this.song = song;
    match = null;
    looked = false;
    unawaited(
      widget.onFind(song).then((match) {
        if (!mounted || this.song != song) return;
        setState(() {
          this.match = match;
          looked = true;
        });
        _revealWhenReady();
      }),
    );
    final cover = song.coverUrl;
    final known = cover == null
        ? ownColors()
        : switch (CoverPalette.peek(
            cover,
            Brightness.dark,
            neutralGrayscale: true,
          )) {
            final scheme? => SongColors(scheme),
            null => null,
          };
    colors = known;
    if (known != null || cover == null) return;
    unawaited(
      CoverPalette.resolve(cover, Brightness.dark, neutralGrayscale: true).then(
        (scheme) {
          if (!mounted || this.song != song) return;
          setState(() {
            colors = scheme == null ? ownColors() : SongColors(scheme);
          });
          stage.colourSong(colors!);
          _revealWhenReady();
          if (page == RecognitionPage.song) _openColours();
          wake();
        },
      ),
    );
  }

  /// The app's own colour on a deep page, for a song without a cover.
  SongColors ownColors() => SongColors(
    ColorScheme.fromSeed(
      seedColor: Theme.of(context).colorScheme.primary,
      brightness: Brightness.dark,
    ),
  );

  void forgetSong() {
    song = null;
    cameFrom = null;
    _art?.dispose();
    _art = null;
    folding = _folded = false;
  }

  /// The drawing closes; then its cover fills it.
  void _fold(RecognizedSong song) {
    HapticFeedback.mediumImpact();
    forgetSong();
    _select(song);
    _art = recognitionArt(context, song, coverWidth, () {
      _revealWhenReady();
      // After the timeout the stage owns the picture and may be at rest.
      wake();
    });
    setState(() => folding = true);
    stage
      ..fold(song.outline)
      ..after(.46, () {
        _folded = true;
        _revealWhenReady();
      })
      ..after(1.5, () => _reveal());
    wake();
  }

  void _revealWhenReady() {
    if (!folding || !_folded || !looked || colors == null) return;
    if (_art?.ready ?? false) _reveal();
  }

  void _reveal() {
    final song = this.song;
    final art = _art;
    if (!folding || song == null || art == null || !mounted) return;
    HapticFeedback.heavyImpact();
    final piece = SongPiece(
      id: song.historyKey,
      shape: song.outline,
      art: art,
      from: stage.shapeAt ?? (middle: Offset.zero, radius: 0),
      turn: stage.shapeTurn,
      full: 0,
    );
    _art = null;
    folding = _folded = false;
    stage
      ..vanish()
      ..take(piece, RecognitionPage.song);
    _openColours();
    go(RecognitionPage.song, wait: songWait);
  }

  /// A song of the list opens, or takes the place of the one that is open.
  void open(RecognizedSong song) {
    if (song.historyKey == this.song?.historyKey) return;
    final before = this.song;
    final from = stage.placeOf(seatOf(page, song.historyKey));
    HapticFeedback.selectionClick();
    final cameFrom = page == RecognitionPage.song ? this.cameFrom : page;
    if (before != null) {
      stage.letGo(seatOf(RecognitionPage.ready, before.historyKey));
    }
    _select(song);
    this.cameFrom = cameFrom;
    stage
      ..sit(null)
      ..take(
        _pieceOf(
          song,
          from ?? (middle: stage.size.center(Offset.zero), radius: 0),
          coverWidth,
        ),
        RecognitionPage.song,
      );
    if (colors != null) {
      _openColours();
    } else {
      // The cover is here, so its colours take a moment at most.
      stage.after(.25, _openColours);
    }
    go(RecognitionPage.song, wait: before == null ? songWait : .12);
    if (ref.read(musicRecognitionProvider).isBusy) {
      unawaited(
        controller.cancel().then((_) {
          if (mounted && this.song == song) controller.show(song);
        }),
      );
    } else {
      controller.show(song);
    }
  }

  void _openColours() {
    if (song == null || leaving) return;
    stage
      ..colourSong(colors ?? ownColors())
      ..openSong();
    wake();
  }

  @override
  void onPlays(bool plays) {
    if (stage.songPlays == plays) return;
    stage.songPlays = plays;
    wake();
  }

  /// The state of the microphone. Each sample goes to the stage; only a
  /// change of words or actions rebuilds the page around it.
  @protected
  MusicRecognitionState watchState() {
    ref.listen(musicRecognitionProvider, changed);
    ref.watch(
      musicRecognitionProvider.select(
        (state) => (
          state.phase,
          state.failure,
          state.canOpenSettings,
          state.canSendAgain,
          state.isFaint,
          state.progress > RecognitionOffers.longListen,
        ),
      ),
    );
    return ref.read(musicRecognitionProvider);
  }

  /// The identified songs. The list closes once it is cleared.
  @protected
  List<RecognizedSong> watchHistory() {
    final history = ref.watch(recognitionHistoryProvider);
    if (page == RecognitionPage.wall && history.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && page == RecognitionPage.wall) toReady();
      });
    }
    return history;
  }
}
