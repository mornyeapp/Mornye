import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/home_first/home_places.dart' show HomePlaceArt;
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/screens/recognition/recognition_song.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/services/music_recognition_library.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/expressive_actions.dart';

/// Whether a song that is not in Mornye can be searched for.
final _searchesProvider = Provider.autoDispose<bool>(
  (ref) =>
      resolveSearchExtension(
        ref.watch(extensionProvider.select((state) => state.extensions)),
        ref.watch(settingsProvider.select((state) => state.searchProvider)),
      ) !=
      null,
);

enum _Page {
  /// Listens, waits for the answer, or says why there is none.
  listen,

  /// The large button and the latest songs.
  ready,

  /// Every identified song.
  wall,

  /// One song.
  song,
}

/// Identify Song on phones and tablets in the Material style: a shape draws
/// what the microphone hears and becomes the cover of the song.
class RecognitionView extends ConsumerStatefulWidget {
  const RecognitionView({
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

  @override
  ConsumerState<RecognitionView> createState() => _RecognitionViewState();
}

class _RecognitionViewState extends ConsumerState<RecognitionView>
    with SingleTickerProviderStateMixin {
  final _stage = RecognitionStage();
  final _frame = ValueNotifier(0);
  final _background = ValueNotifier(0);
  bool _surfaceChanged = true;
  bool _visible = true;
  final _screen = GlobalKey();
  late final Ticker _ticker = createTicker(_tick);
  late final _turn = DecorativeFrameTicker(_tick);
  Duration? _last;

  RecognitionRoute<dynamic>? _route;
  bool _started = false;
  bool _leaving = false;

  late var _page = widget.listens ? _Page.listen : _Page.ready;

  /// When the page last changed, for what comes in with it.
  double _changedAt = 0;

  /// How long the words of the page wait for it.
  double _wordsWait = 0;
  double _wallOffset = 0;

  // The song the page is about.
  RecognizedSong? _song;

  /// Where the song was opened from, null for one that was just heard.
  _Page? _cameFrom;
  RecognitionLibraryMatch? _match;
  bool _looked = false;
  SongColors? _colors;
  HomePlaceArt? _art;
  bool _folding = false;
  bool _folded = false;

  bool _wasFaint = false;
  (String, String?)? _said;

  /// Whether the page of a song is under the back button and the other one.
  final _overSong = ValueNotifier((false, false));

  MusicRecognitionController get _controller =>
      ref.read(musicRecognitionProvider.notifier);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _surfaceChanged = true;
    _stage
      ..still = MediaQuery.disableAnimationsOf(context)
      ..tier = MaterialMotionScope.of(context)
      ..box = () => _screen.currentContext?.findRenderObject() as RenderBox?;
    if (_started) {
      _visible ? _wake() : _stop();
      return;
    }
    _started = true;
    final route = ModalRoute.of(context);
    final opens = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    if (route is RecognitionRoute) {
      _route = route;
      final middle = route.origin.center;
      _stage
        ..pageOrigin = middle
        ..page.along = opens ? 0 : 1
        ..hold(#origin, () => (middle: middle, radius: 0));
      route.animation?.addStatusListener(_onRoute);
      _wordsWait = opens ? .5 : 0;
    }
    final origin = opens ? _route?.origin.center : null;
    if (widget.listens) {
      _stage.show(RecognitionLook.listening, recognitionGlyph(Icons.mic));
    } else {
      _stage.show(RecognitionLook.ready, recognitionGlyph(Icons.mic));
    }
    _stage.sit(
      _page,
      from: origin == null ? null : (middle: origin, radius: 10),
    );
    _wake();
  }

  @override
  void dispose() {
    _route?.animation?.removeStatusListener(_onRoute);
    _ticker.dispose();
    _turn.dispose();
    _art?.dispose();
    _stage.dispose();
    _overSong.dispose();
    _frame.dispose();
    _background.dispose();
    super.dispose();
  }

  // ---- time

  void _wake() {
    if (!_visible || _ticker.isActive) return;
    _turn.stop();
    unawaited(_ticker.start().orCancel.catchError((_) {}));
  }

  void _stop() {
    _last = null;
    _ticker.stop();
    _turn.stop();
  }

  bool get _routeMoves => _route?.entrance.isAnimating ?? false;

  /// Whether everything goes back to the button. A page that slides away
  /// goes as it is.
  bool get _returns => _leaving && !(_route?.slides ?? true);

  void _tick(Duration _) {
    // Switching clocks keeps the current position and speed.
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _last;
    final passed = last == null ? 0.0 : (now - last).inMicroseconds / 1e6;
    _last = now;
    final route = _route?.entrance;
    if (route != null) {
      if (_stage.page.along != route.value || _stage.page.opens == _returns) {
        _surfaceChanged = true;
      }
      _stage.page
        ..along = route.value
        ..opens = !_returns;
    }
    final changed = _stage.step(math.min(passed, .1) / MotionPace.timeScale);
    if (!mounted) return;
    _frame.value++;
    // A petal or a playing song moves in front of an unchanged page.
    if (changed || _surfaceChanged) {
      _surfaceChanged = false;
      _background.value++;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final top = MediaQuery.paddingOf(context).top + 28;
      final left = _stage.isOverSong(Offset(28, top));
      final right = _stage.isOverSong(Offset(_stage.size.width - 28, top));
      _overSong.value = rtl ? (right, left) : (left, right);
    }
    if (_routeMoves || _stage.changing) return;
    if (!_stage.isMoving) {
      _stop();
    } else if (_stage.tier != MaterialMotionTier.flagship && !_turn.isActive) {
      _ticker.stop();
      _turn.start();
    }
  }

  void _onRoute(AnimationStatus status) {
    if (status == AnimationStatus.reverse) _leave();
    _wake();
  }

  // ---- what happens

  /// The words of [page] wait until those of the last one are gone.
  void _go(_Page page, {double wait = .12}) {
    setState(() {
      _page = page;
      _changedAt = _stage.clock;
      _wordsWait = _stage.still ? 0 : wait;
    });
    _wake();
  }

  /// Everything goes back to the button it came from, unless the page slides.
  void _leave() {
    if (_leaving) return;
    setState(() => _leaving = true);
    if (_returns) {
      _stage
        ..forgetEvents()
        ..leaveWithSong()
        ..letGo(#origin)
        ..sit(#origin);
    }
    unawaited(_controller.cancel());
  }

  void _changed(MusicRecognitionState? before, MusicRecognitionState now) {
    if (_leaving) return;
    final isNew = before?.phase != now.phase;
    switch (now.phase) {
      case RecognitionPhase.idle:
        if (isNew && _page == _Page.listen) _toReady();
      case RecognitionPhase.listening:
        if (isNew) _toListen();
        if (now.isFaint) _wasFaint = true;
        final changed = _stage.hear(now.level, now.shape, faint: now.isFaint);
        if (!isNew && !changed) return;
      case RecognitionPhase.processing:
        if (!isNew) break;
        _stage.show(RecognitionLook.searching, recognitionGlyph(Icons.search));
        if (before?.isBusy != true) HapticFeedback.lightImpact();
      case RecognitionPhase.result:
        if (before?.isBusy ?? false) _fold(now.song!);
      case RecognitionPhase.noMatch:
        if (!isNew) break;
        HapticFeedback.mediumImpact();
        _stage.show(RecognitionLook.missed, recognitionGlyph(Icons.mic));
      case RecognitionPhase.failed || RecognitionPhase.permissionDenied:
        if (!isNew) break;
        HapticFeedback.mediumImpact();
        _stage.show(
          RecognitionLook.failed,
          recognitionGlyph(_failure(now).icon),
        );
    }
    _wake();
  }

  void _listen() {
    HapticFeedback.mediumImpact();
    _stage.press();
    widget.onListen();
  }

  void _toListen() {
    _wasFaint = false;
    _stage
      ..clearDrawing()
      ..show(RecognitionLook.listening, recognitionGlyph(Icons.mic));
    if (_page == _Page.listen && !_folding) {
      setState(() {});
      return;
    }
    // It grows again out of the song that was there.
    final from = _stage.song?.at;
    _stage
      ..letGo(null)
      ..closeSong()
      ..sit(
        _Page.listen,
        from: from == null ? null : (middle: from.middle, radius: 0),
      );
    _forgetSong();
    _go(_Page.listen, wait: from == null ? .12 : .34);
  }

  void _toReady() {
    _stage
      ..show(RecognitionLook.ready, recognitionGlyph(Icons.mic))
      ..sit(_Page.ready);
    _go(_Page.ready);
  }

  void _toWall(List<RecognizedSong> songs) {
    HapticFeedback.selectionClick();
    // The songs of the row move to their place in the list.
    for (final (index, song) in songs.indexed) {
      final from = _stage.placeOf((_Page.ready, song.historyKey));
      if (from == null) break;
      _stage.fly(_pieceOf(song, from, 128), (
        _Page.wall,
        song.historyKey,
      ), wait: index * .03);
    }
    _wallOffset = 0;
    final fromSong = _stage.song != null;
    _stage
      ..letGo(_song == null ? null : (_Page.wall, _song!.historyKey) as Object)
      ..closeSong()
      ..show(RecognitionLook.parked, recognitionGlyph(Icons.mic))
      ..sit(_Page.wall);
    _forgetSong();
    _go(_Page.wall, wait: fromSong ? .5 : .12);
    unawaited(_controller.cancel());
  }

  /// Back inside the page, null when a press leaves it.
  VoidCallback? get _inner => switch (_page) {
    _Page.wall => _wallBack,
    _Page.song when _cameFrom != null => _songBack,
    _ => null,
  };

  void _wallBack() {
    for (final (index, song)
        in ref.read(recognitionHistoryProvider).take(_rowCount).indexed) {
      final from = _stage.placeOf((_Page.wall, song.historyKey));
      if (from == null || !(Offset.zero & _stage.size).contains(from.middle)) {
        continue;
      }
      _stage.fly(_pieceOf(song, from, 128), (
        _Page.ready,
        song.historyKey,
      ), wait: index * .03);
    }
    _toReady();
  }

  void _songBack() {
    final to = _cameFrom!;
    _stage
      ..letGo((to, _song!.historyKey))
      ..closeSong()
      ..show(
        to == _Page.wall ? RecognitionLook.parked : RecognitionLook.ready,
        recognitionGlyph(Icons.mic),
      )
      ..sit(to);
    _forgetSong();
    // The words wait until the song's colour has left them.
    _go(to, wait: .5);
    unawaited(_controller.cancel());
  }

  int get _rowCount => _rowCountFor(MediaQuery.sizeOf(context));

  static int _rowCountFor(Size size) =>
      ((math.min(size.width, 560) - 20) / 96).floor().clamp(3, 5);

  // ---- a song

  SongPiece _pieceOf(
    RecognizedSong song,
    RecognitionPlace from,
    double width,
  ) => SongPiece(
    id: song.historyKey,
    shape: song.outline,
    art: recognitionArt(context, song, width, _wake),
    from: from,
  );

  /// Gets what the page of [song] needs.
  void _select(RecognizedSong song) {
    _song = song;
    _match = null;
    _looked = false;
    unawaited(
      widget.onFind(song).then((match) {
        if (!mounted || _song != song) return;
        setState(() {
          _match = match;
          _looked = true;
        });
        _revealWhenReady();
      }),
    );
    final cover = song.coverUrl;
    final known = cover == null
        ? _ownColors()
        : switch (CoverPalette.peek(
            cover,
            Brightness.dark,
            neutralGrayscale: true,
          )) {
            final scheme? => SongColors(scheme),
            null => null,
          };
    _colors = known;
    if (known != null || cover == null) return;
    unawaited(
      CoverPalette.resolve(cover, Brightness.dark, neutralGrayscale: true).then(
        (scheme) {
          if (!mounted || _song != song) return;
          setState(() {
            _colors = scheme == null ? _ownColors() : SongColors(scheme);
          });
          _stage.colourSong(_colors!);
          _revealWhenReady();
          if (_page == _Page.song) _openColours();
          _wake();
        },
      ),
    );
  }

  /// The app's own colour on a deep page, for a song without a cover.
  SongColors _ownColors() => SongColors(
    ColorScheme.fromSeed(
      seedColor: Theme.of(context).colorScheme.primary,
      brightness: Brightness.dark,
    ),
  );

  void _forgetSong() {
    _song = null;
    _cameFrom = null;
    _art?.dispose();
    _art = null;
    _folding = _folded = false;
  }

  /// The drawing closes; then its cover fills it.
  void _fold(RecognizedSong song) {
    HapticFeedback.mediumImpact();
    _forgetSong();
    _select(song);
    _art = recognitionArt(context, song, _coverWidth, () {
      _revealWhenReady();
      // After the timeout the stage owns the picture and may be at rest.
      _wake();
    });
    setState(() => _folding = true);
    _stage
      ..fold(song.outline)
      ..after(.46, () {
        _folded = true;
        _revealWhenReady();
      })
      ..after(1.5, () => _reveal());
    _wake();
  }

  double get _coverWidth =>
      math.min(MediaQuery.sizeOf(context).shortestSide, 460);

  void _revealWhenReady() {
    if (!_folding || !_folded || !_looked || _colors == null) return;
    if (_art?.ready ?? false) _reveal();
  }

  void _reveal() {
    final song = _song;
    final art = _art;
    if (!_folding || song == null || art == null || !mounted) return;
    HapticFeedback.heavyImpact();
    final piece = SongPiece(
      id: song.historyKey,
      shape: song.outline,
      art: art,
      from: _stage.shapeAt ?? (middle: Offset.zero, radius: 0),
      turn: _stage.shapeTurn,
      full: 0,
    );
    _art = null;
    _folding = _folded = false;
    _stage
      ..vanish()
      ..take(piece, _Page.song);
    _openColours();
    _go(_Page.song);
  }

  /// A song of the list opens.
  void _open(RecognizedSong song) {
    final from = _stage.placeOf((_page, song.historyKey));
    HapticFeedback.selectionClick();
    final cameFrom = _page;
    _select(song);
    _cameFrom = cameFrom;
    _stage
      ..sit(null)
      ..take(
        _pieceOf(
          song,
          from ?? (middle: _stage.size.center(Offset.zero), radius: 0),
          _coverWidth,
        ),
        _Page.song,
      );
    if (_colors != null) {
      _openColours();
    } else {
      // The cover is here, so its colours take a moment at most.
      _stage.after(.25, _openColours);
    }
    _go(_Page.song);
    _controller.show(song);
  }

  void _openColours() {
    if (_song == null || _leaving) return;
    _stage
      ..colourSong(_colors ?? _ownColors())
      ..openSong();
    _wake();
  }

  // ---- words

  ({IconData icon, String title, String message}) _failure(
    MusicRecognitionState state,
  ) {
    final l10n = context.l10n;
    if (state.phase == RecognitionPhase.permissionDenied) {
      return (
        icon: Icons.mic_off,
        title: l10n.recognizePermissionTitle,
        message: l10n.recognizePermissionMessage,
      );
    }
    return switch (state.failure) {
      RecognitionFailure.notEnoughAudio => (
        icon: Icons.hearing,
        title: l10n.recognizeQuietTitle,
        message: l10n.recognizeQuietMessage,
      ),
      RecognitionFailure.network => (
        icon: Icons.wifi_off,
        title: l10n.recognizeNetworkTitle,
        message: state.canSendAgain
            ? l10n.recognizeKeptMessage
            : l10n.recognizeNetworkMessage,
      ),
      RecognitionFailure.rateLimited => (
        icon: Icons.timer_off,
        title: l10n.recognizeRateLimitedTitle,
        message: l10n.recognizeRateLimitedMessage,
      ),
      RecognitionFailure.microphone => (
        icon: Icons.mic_off,
        title: l10n.recognizeMicrophoneTitle,
        message: l10n.recognizeMicrophoneMessage,
      ),
      RecognitionFailure.unavailable || null => (
        icon: Icons.error_outline,
        title: l10n.recognizeUnavailableTitle,
        message: l10n.recognizeUnavailableMessage,
      ),
    };
  }

  // Past the first try, which comes after four seconds.
  static const _longListen = 4.5 / 12;

  (String, String?) _words(MusicRecognitionState state) {
    final l10n = context.l10n;
    switch (state.phase) {
      case RecognitionPhase.processing || RecognitionPhase.result:
        return (l10n.recognizeSearching, null);
      case RecognitionPhase.noMatch:
        return (l10n.recognizeNoMatchTitle, l10n.recognizeNoMatchMessage);
      case RecognitionPhase.failed || RecognitionPhase.permissionDenied:
        final (icon: _, :title, :message) = _failure(state);
        return (title, message);
      case RecognitionPhase.idle || RecognitionPhase.listening:
        if (state.isFaint) {
          return (l10n.recognizeCloserTitle, l10n.recognizeCloserMessage);
        }
        if (state.progress > _longListen) {
          return (
            l10n.recognizeStillListening,
            l10n.recognizeStillListeningMessage,
          );
        }
        return (
          l10n.recognizeListening,
          _wasFaint
              ? l10n.recognizeCloserThanks
              : l10n.recognizeListeningMessage,
        );
    }
  }

  /// The large button and a second one.
  (ExpressiveAction, bool, ExpressiveAction?) _offers(
    MusicRecognitionState state,
    List<RecognizedSong> history,
  ) {
    final l10n = context.l10n;
    final again = ExpressiveAction(
      icon: Icons.mic,
      label: state.canSendAgain
          ? l10n.recognizeListenAgain
          : l10n.recognizeTryAgain,
      onTap: _listen,
    );
    return switch (state.phase) {
      RecognitionPhase.idle ||
      RecognitionPhase.listening ||
      RecognitionPhase.processing ||
      RecognitionPhase.result => (
        ExpressiveAction(
          icon: Icons.close,
          label: l10n.dialogCancel,
          onTap: _controller.cancel,
        ),
        true,
        null,
      ),
      RecognitionPhase.permissionDenied => (
        ExpressiveAction(
          icon: state.canOpenSettings ? Icons.settings : Icons.mic,
          label: state.canOpenSettings
              ? l10n.setupOpenSettings
              : l10n.recognizePermissionAllow,
          onTap: state.canOpenSettings ? widget.onOpenSettings : _listen,
        ),
        false,
        null,
      ),
      _ when state.canSendAgain => (
        ExpressiveAction(
          icon: Icons.refresh,
          label: l10n.recognizeSendAgain,
          onTap: () => _controller.sendAgain(),
        ),
        false,
        again,
      ),
      _ => (
        again,
        false,
        history.isEmpty
            ? null
            : ExpressiveAction(
                icon: Icons.history,
                label: l10n.recognizeHistory,
                onTap: () => _toWall(const []),
              ),
      ),
    };
  }

  // ---- the screen

  @override
  Widget build(BuildContext context) {
    ref.listen(musicRecognitionProvider, _changed);
    // Each microphone sample goes to the stage. Only a change of words or
    // actions needs to rebuild the page around it.
    ref.watch(
      musicRecognitionProvider.select(
        (state) => (
          state.phase,
          state.failure,
          state.canOpenSettings,
          state.canSendAgain,
          state.isFaint,
          state.progress > _longListen,
        ),
      ),
    );
    final state = ref.read(musicRecognitionProvider);
    final history = ref.watch(recognitionHistoryProvider);
    final scheme = Theme.of(context).colorScheme;
    // Cleared while it was open.
    if (_page == _Page.wall && history.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _page == _Page.wall) _toReady();
      });
    }
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height * 1.15;
    final inner = _inner;
    final page = switch (_page) {
      _Page.listen => _listenPage(state, history, wide),
      _Page.ready => _readyPage(history, wide),
      _Page.wall => _wallPage(history),
      _Page.song => _songPage(wide),
    };
    return PopScope<String>(
      canPop: inner == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _inner?.call();
      },
      child: Semantics(
        namesRoute: true,
        label: context.l10n.recognizeTitle,
        explicitChildNodes: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: Stack(
            key: _screen,
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: RecognitionPainter(
                    stage: _stage,
                    scheme: scheme,
                    ahead: false,
                    repaint: _background,
                  ),
                ),
              ),
              NotificationListener<ScrollNotification>(
                onNotification: (_) {
                  // What the stage draws keeps to its place.
                  _frame.value++;
                  return false;
                },
                child: Material(
                  type: MaterialType.transparency,
                  child: IgnorePointer(
                    ignoring: _leaving || _folding,
                    child: AnimatedOpacity(
                      opacity: _returns ? 0 : 1,
                      duration: const Duration(milliseconds: 120),
                      child: _PageSwap(
                        child: KeyedSubtree(key: ValueKey(_page), child: page),
                      ),
                    ),
                  ),
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  painter: RecognitionPainter(
                    stage: _stage,
                    scheme: scheme,
                    ahead: true,
                    repaint: _frame,
                  ),
                ),
              ),
              _bar(state, history),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(MusicRecognitionState state, List<RecognizedSong> history) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final lists =
        history.isNotEmpty &&
        switch (_page) {
          _Page.song => true,
          _Page.listen => !state.isBusy && !_folding,
          _ => false,
        };
    // What the corner holds: the way to the list, or the list's Clear button.
    final corner = _page == _Page.wall
        ? _Page.wall
        : lists
        ? _Page.listen
        : null;
    return ValueListenableBuilder(
      valueListenable: _overSong,
      builder: (context, over, _) {
        Color ink(bool over) => over
            ? _stage.songColors?.ink ?? scheme.onSurface
            : scheme.onSurface;
        final dark = over.$1 || scheme.brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: dark
                ? Brightness.light
                : Brightness.dark,
          ),
          child: SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: AnimatedOpacity(
                opacity: _returns ? 0 : 1,
                duration: const Duration(milliseconds: 120),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: RecognitionRise(
                    delay: _route == null ? 0 : .3,
                    distance: 0,
                    child: Row(
                      children: [
                        AppIconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).backButtonTooltip,
                          color: ink(over.$1),
                          icon: const AppIcon.adaptive(Icons.arrow_back),
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        const Spacer(),
                        AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 150),
                          transitionBuilder: (child, animation) =>
                              IgnorePointer(
                                ignoring: child.key != ValueKey(corner),
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              ),
                          child: KeyedSubtree(
                            key: ValueKey(corner),
                            child: switch (corner) {
                              _Page.listen => AppIconButton(
                                tooltip: l10n.recognizeHistory,
                                color: ink(over.$2),
                                icon: const AppIcon.adaptive(Icons.history),
                                onPressed: () => _toWall(const []),
                              ),
                              _Page.wall => AppIconButton(
                                tooltip: l10n.recognizeClearHistory,
                                icon: const AppIcon.adaptive(
                                  Icons.delete_sweep_outlined,
                                ),
                                onPressed: widget.onClearHistory,
                              ),
                              _ => const SizedBox.square(dimension: 48),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  EdgeInsets get _around {
    final padding = MediaQuery.paddingOf(context);
    return EdgeInsets.fromLTRB(
      padding.left + 16,
      padding.top + 56,
      padding.right + 16,
      padding.bottom + 20,
    );
  }

  /// A picture with its words and buttons below it, or beside it in a wide
  /// window. Words that need more room than there is can scroll.
  Widget _split({
    required bool wide,
    required Widget picture,
    required Widget words,
  }) {
    final around = _around;
    final text = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: words,
      ),
    );
    if (wide) return _beside(picture, text);
    return Padding(
      padding: around.copyWith(bottom: 0),
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(child: picture),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * .8,
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: around.bottom),
                child: text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// [picture] beside [words], which scroll over the whole height when a
  /// phone on its side has too little of it.
  Widget _beside(Widget picture, Widget words) {
    final around = _around;
    final low = MediaQuery.sizeOf(context).height < 480;
    final top = low ? around.top - 44 : around.top;
    return Padding(
      padding: EdgeInsets.only(left: around.left, right: around.right),
      child: Row(
        spacing: 24,
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: top, bottom: around.bottom),
              child: picture,
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsetsDirectional.only(
                  top: top,
                  bottom: around.bottom,
                  // The button in the corner.
                  end: low ? 44 : 0,
                ),
                child: words,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _listenPage(
    MusicRecognitionState state,
    List<RecognizedSong> history,
    bool wide,
  ) {
    // The last words stay while they fade for the song.
    final (title, message) = state.phase == RecognitionPhase.result
        ? _said ?? _words(state)
        : _said = _words(state);
    final (lead, quiet, other) = _offers(state, history);
    final motion = AppMotion.surface(context);
    final offers = Column(
      key: ValueKey((lead.icon, other?.icon)),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ExpressiveLeadButton(action: lead, tonal: quiet),
        if (other != null) ExpressiveLeadButton(action: other, tonal: true),
      ],
    );
    return _split(
      wide: wide,
      picture: RecognitionSeat(
        stage: _stage,
        id: _Page.listen,
        fill: .92,
        most: 212,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: state.phase == RecognitionPhase.noMatch ? _listen : null,
          child: const SizedBox.expand(),
        ),
      ),
      words: AnimatedOpacity(
        opacity: _folding ? 0 : 1,
        duration: const Duration(milliseconds: 140),
        child: Column(
          children: [
            RecognitionRise(
              delay: _wordsWait,
              child: _Words(title: title, message: message),
            ),
            const SizedBox(height: 24),
            RecognitionRise(
              delay: _wordsWait + .06,
              distance: 48,
              child: motion.duration == Duration.zero
                  ? offers
                  : AnimatedSize(
                      alignment: Alignment.bottomCenter,
                      clipBehavior: Clip.none,
                      duration: motion.duration,
                      curve: motion.curve,
                      child: AnimatedSwitcher(
                        duration: motion.duration * .5,
                        reverseDuration: motion.duration * .25,
                        layoutBuilder: (current, previous) => Stack(
                          // The two old buttons fade over the room of one.
                          clipBehavior: Clip.none,
                          alignment: Alignment.bottomCenter,
                          children: [
                            for (final child in previous)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: ExcludeSemantics(child: child),
                              ),
                            ?current,
                          ],
                        ),
                        child: offers,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(Object seat, {double fill = 1, double most = 160}) =>
      RecognitionSeat(
        stage: _stage,
        id: seat,
        fill: fill,
        most: most,
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => SizedBox.square(
              dimension: math.min(
                most * 2,
                constraints.biggest.shortestSide * fill,
              ),
              child: Semantics(
                button: true,
                container: true,
                label: context.l10n.recognizeStartListening,
                onTap: _listen,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: _listen,
                ),
              ),
            ),
          ),
        ),
      );

  Widget _readyPage(List<RecognizedSong> history, bool wide) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final songs = history.take(_rowCount).toList();
    final heading = RecognitionRise(
      delay: _wordsWait,
      child: _Words(
        title: l10n.recognizeIdleTitle,
        message: l10n.recognizeIdleMessage,
        lines: 1,
      ),
    );
    final below = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (songs.isNotEmpty) ...[
          RecognitionRise(
            delay: _wordsWait + .1,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.recognizeHistory,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _toWall(songs),
                  child: Text(l10n.searchShowAll),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              for (var i = 0; i < _rowCount; i++)
                Expanded(
                  child: i >= songs.length
                      ? const SizedBox.shrink()
                      : RecognitionSongCell(
                          key: ValueKey(songs[i].historyKey),
                          stage: _stage,
                          song: songs[i],
                          seat: (_Page.ready, songs[i].historyKey),
                          delay:
                              (_route != null && _stage.clock < .5
                                  ? _wordsWait
                                  : 0) +
                              .06 +
                              i * .035,
                          wordsWait: _wordsWait,
                          onTap: () => _open(songs[i]),
                        ),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        RecognitionRise(
          delay: _wordsWait + .2,
          child: Text(
            l10n.recognizeServiceNote,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
    final button = _button(_Page.ready, fill: .88, most: 168);
    if (wide) {
      return _beside(
        button,
        Column(children: [heading, const SizedBox(height: 24), below]),
      );
    }
    final around = _around;
    return Padding(
      padding: around.copyWith(bottom: 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final height = constraints.maxHeight - around.bottom;
              return SingleChildScrollView(
                padding: EdgeInsets.only(bottom: around.bottom),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      heading,
                      SizedBox(
                        // What the words leave, never less than a thumb needs.
                        height: math.max(168, height * .46),
                        child: button,
                      ),
                      below,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _wallPage(List<RecognizedSong> history) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.of(context);
    final around = _around;
    const gap = 16.0;
    final width = media.size.width - around.horizontal;
    final columns = (width / 132).floor().clamp(3, 8);
    final cell = (width - gap * (columns - 1)) / columns;
    final rising = _stage.clock - _changedAt < .3;
    var shown = 0;
    return Padding(
      padding: EdgeInsets.only(top: around.top),
      child: Stack(
        children: [
          Positioned.fill(
            child: _WallScroll(
              offset: _wallOffset,
              onMoved: (offset) => _wallOffset = offset,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(around.left, 4, around.right, 0),
                  sliver: SliverToBoxAdapter(
                    child: RecognitionRise(
                      delay: _wordsWait,
                      child: Semantics(
                        header: true,
                        child: Text(
                          context.l10n.recognizeHistory,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                for (final (day, songs) in songsByDay(context, history))
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      around.left,
                      18,
                      around.right,
                      0,
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: RecognitionRise(
                              delay: _wordsWait + .04,
                              child: Semantics(
                                header: true,
                                child: Text(
                                  day,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        () {
                          final first = shown;
                          shown += songs.length;
                          return SliverGrid.builder(
                            itemCount: songs.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: gap,
                                  mainAxisSpacing: 14,
                                  mainAxisExtent: RecognitionSongCell.heightFor(
                                    context,
                                    cell,
                                    showArtist: true,
                                  ),
                                ),
                            itemBuilder: (context, index) =>
                                RecognitionSongCell(
                                  key: ValueKey(songs[index].historyKey),
                                  stage: _stage,
                                  song: songs[index],
                                  seat: (_Page.wall, songs[index].historyKey),
                                  showArtist: true,
                                  delay: rising
                                      ? math.min(.42, (first + index) * .028)
                                      : null,
                                  wordsWait: _wordsWait,
                                  onTap: () => _open(songs[index]),
                                ),
                          );
                        }(),
                      ],
                    ),
                  ),
                SliverPadding(
                  padding: EdgeInsets.only(bottom: around.bottom + 112),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: around.bottom),
              child: SizedBox.square(
                dimension: 90,
                child: _button(_Page.wall, most: 45),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _songPage(bool wide) {
    final song = _song;
    if (song == null) return const SizedBox.shrink();
    return _split(
      wide: wide,
      picture: RecognitionSeat(
        stage: _stage,
        id: _Page.song,
        fill: .98,
        most: 230,
      ),
      words: Consumer(
        builder: (context, ref, _) {
          final l10n = context.l10n;
          final match = _match;
          final playback = match == null
              ? null
              : ref.watch(
                  mediaItemPlaybackUiProvider((
                    id: match.path,
                    path: match.path,
                  )),
                );
          final plays = playback?.isPlaying ?? false;
          if (_stage.songPlays != plays) {
            _stage.songPlays = plays;
            _wake();
          }
          final searches = ref.watch(_searchesProvider);
          final webUrl =
              song.webUrl ??
              (song.key.isEmpty
                  ? null
                  : 'https://www.shazam.com/track/${song.key}');
          final shazam = webUrl == null
              ? null
              : ExpressiveAction(
                  icon: Icons.open_in_new,
                  label: l10n.recognizeOpenInShazam,
                  onTap: () => widget.onOpenInShazam(webUrl),
                );
          final extensions = ExpressiveAction(
            icon: Icons.extension,
            label: l10n.searchGetExtensions,
            onTap: () => openSettingsPart(
              context,
              SettingsPart.extensions,
              page: (_) => const ExtensionsPage(),
            ),
          );
          final again = ExpressiveAction(
            icon: Icons.mic,
            label: l10n.recognizeListenAgain,
            onTap: _listen,
          );
          final standing = !_looked
              ? RecognitionStanding.unknown
              : match != null
              ? RecognitionStanding.inLibrary
              : searches
              ? RecognitionStanding.notInLibrary
              : RecognitionStanding.saved;
          return RecognitionSongInfo(
            song: song,
            standing: standing,
            colors: _colors ?? _ownColors(),
            lead: switch (standing) {
              RecognitionStanding.inLibrary when plays => ExpressiveAction(
                icon: Icons.pause,
                label: l10n.actionPause,
                onTap: () => ref
                    .read(musicPlayerControllerProvider)
                    .togglePlayPause(true),
              ),
              RecognitionStanding.inLibrary => ExpressiveAction(
                icon: Icons.play_arrow,
                // Without the built-in player another app plays it.
                label: ref.watch(playerUiEnabledProvider)
                    ? l10n.recognizePlay
                    : l10n.trackMetadataPlay,
                onTap: () => playback?.isCurrent ?? false
                    ? ref
                          .read(musicPlayerControllerProvider)
                          .togglePlayPause(false)
                    : widget.onPlay(song, match!),
              ),
              RecognitionStanding.saved => shazam ?? extensions,
              _ => ExpressiveAction(
                icon: Icons.search,
                label: l10n.recognizeSearch,
                onTap: _looked
                    ? () => Navigator.pop(context, song.searchQuery)
                    : null,
              ),
            },
            others: [
              if (standing == RecognitionStanding.saved) ...[
                if (shazam != null) extensions,
              ] else
                ?shazam,
              again,
            ],
          );
        },
      ),
    );
  }
}

/// What the page says: a heading and a line that keeps its room when there
/// is nothing to say under it.
class _Words extends StatelessWidget {
  const _Words({required this.title, required this.message, this.lines = 2});

  final String title;
  final String? message;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodyLarge?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final room =
        MediaQuery.textScalerOf(context).scale(small?.fontSize ?? 16) *
        (small?.height ?? 1.5) *
        lines;
    return Column(
      children: [
        _WordSwap(
          child: Semantics(
            key: ValueKey(title),
            header: true,
            liveRegion: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w700,
                letterSpacing: -.4,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: room),
          child: _WordSwap(
            child: message == null
                ? const SizedBox(width: double.infinity)
                : Text(
                    message!,
                    key: ValueKey(message),
                    textAlign: TextAlign.center,
                    style: small,
                  ),
          ),
        ),
      ],
    );
  }
}

/// New words rise into the place of the old ones once those are gone.
class _WordSwap extends StatelessWidget {
  const _WordSwap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          reverseDuration: const Duration(milliseconds: 120),
          switchInCurve: const Interval(.3, 1, curve: Curves.easeOutCubic),
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, ?current],
          ),
          transitionBuilder: (child, animation) {
            final arrives = child.key == this.child.key;
            return ExcludeSemantics(
              excluding: !arrives,
              child: AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, child) => Opacity(
                  opacity: animation.value,
                  // Read out at once, not when it can be seen.
                  alwaysIncludeSemantics: true,
                  child: Transform.translate(
                    offset: Offset(
                      0,
                      (1 - animation.value) * (arrives ? 22 : -12),
                    ),
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: child,
        );
}

/// The old page fades at once; what is on the new one comes in by itself.
class _PageSwap extends StatelessWidget {
  const _PageSwap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSwitcher(
          duration: const Duration(milliseconds: 1),
          reverseDuration: const Duration(milliseconds: 140),
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          transitionBuilder: (child, animation) {
            final arrives = child.key == this.child.key;
            return IgnorePointer(
              ignoring: !arrives,
              child: ExcludeSemantics(
                excluding: !arrives,
                child: FadeTransition(
                  opacity: arrives ? kAlwaysCompleteAnimation : animation,
                  child: child,
                ),
              ),
            );
          },
          child: child,
        );
}

/// The list of songs, which comes back where it was left.
class _WallScroll extends StatefulWidget {
  const _WallScroll({
    required this.offset,
    required this.onMoved,
    required this.slivers,
  });

  final double offset;
  final ValueChanged<double> onMoved;
  final List<Widget> slivers;

  @override
  State<_WallScroll> createState() => _WallScrollState();
}

class _WallScrollState extends State<_WallScroll> {
  late final _controller = ScrollController(initialScrollOffset: widget.offset);

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => widget.onMoved(_controller.offset));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomScrollView(controller: _controller, slivers: widget.slivers);
}
