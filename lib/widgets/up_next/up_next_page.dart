import 'dart:async';

import 'package:audio_service/audio_service.dart'
    show AudioServiceRepeatMode, MediaItem;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/string_utils.dart' show formatClock;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PressTracker;
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_playback_controls.dart'
    show PlayerPlaybackModeToolbar, playerControlScheme;
import 'package:mornye/widgets/player_underlay.dart' show PageRecede;
import 'package:mornye/widgets/queue_menu.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_dim.dart';
import 'package:mornye/widgets/swipe_progress_haptic.dart';
import 'package:mornye/widgets/up_next/up_next_hint.dart';
import 'package:mornye/widgets/up_next/up_next_scene.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

/// Lets a phone's player fold into the first song of its queue. [child] is
/// the player; the queue lies over it while any of it shows.
class UpNextHost extends StatefulWidget {
  const UpNextHost({
    super.key,
    required this.enabled,
    this.hints = false,
    this.onActivityChanged,
    required this.child,
  });

  /// False where the queue opens as a sheet or a panel instead.
  final bool enabled;

  /// Whether the player may show how its queue opens.
  final bool hints;

  /// Called when a pull starts or the queue finishes closing.
  final VoidCallback? onActivityChanged;
  final Widget child;

  @override
  State<UpNextHost> createState() => UpNextHostState();
}

class UpNextHostState extends State<UpNextHost> with TickerProviderStateMixin {
  late final stage = UpNextStage(this);
  late final _back = _UpNextBackGesture(this);

  /// Opens the queue; false where a sheet or a panel has to.
  bool open() {
    if (widget.enabled) stage.open();
    return widget.enabled;
  }

  @override
  void initState() {
    super.initState();
    stage.awake.addListener(_activityChanged);
    WidgetsBinding.instance.addObserver(_back);
  }

  void _activityChanged() => widget.onActivityChanged?.call();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    stage
      ..still = MaterialMotionScope.reduced(context)
      ..travel = MediaQuery.sizeOf(context).height * .48;
  }

  @override
  void didUpdateWidget(UpNextHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) {
      _back.interrupt();
      // Turning the phone puts the queue away; not while this one builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.enabled) return;
        // The hint left with the page and cannot fade the modes back in.
        stage
          ..reset()
          ..hint = 0;
      });
    }
  }

  @override
  void dispose() {
    _back.detach();
    stage.awake.removeListener(_activityChanged);
    stage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UpNextScope(
    stage: widget.enabled ? stage : null,
    child: ValueListenableBuilder(
      valueListenable: stage.opened,
      child: widget.child,
      builder: (context, opened, player) => PopScope(
        canPop: !opened,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) stage.close();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: opened,
              child: ExcludeSemantics(
                excluding: opened,
                child: ValueListenableBuilder(
                  valueListenable: stage.covers,
                  child: player,
                  // The landing still needs its layout, but a covered
                  // player has no visible wave, artwork or word sweep.
                  builder: (context, covered, player) => Offstage(
                    offstage: covered,
                    child: TickerMode(enabled: !covered, child: player!),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: stage.awake,
              builder: (context, awake, _) => awake && widget.enabled
                  ? UpNextUnfolded(
                      stage: stage,
                      child: PageRecede(
                        fill: Theme.of(context).colorScheme.surface,
                        child: SleepTimerDim(
                          child: UpNextPage(stage: stage, opened: opened),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (widget.enabled)
              UpNextHint(stage: stage, enabled: widget.hints && !opened),
          ],
        ),
      ),
    ),
  );
}

/// Android's back gesture folds the queue back first. Once accepted, keep
/// the gesture even if the phone turns or the player goes away. Removing
/// the observer mid-gesture sends a late commit to the next page instead.
class _UpNextBackGesture with WidgetsBindingObserver {
  _UpNextBackGesture(this._host);

  UpNextHostState? _host;
  UpNextStage? _preview;
  bool _claimed = false;

  void interrupt() => _preview = null;

  void detach() {
    interrupt();
    _host = null;
    if (!_claimed) _remove();
  }

  void _remove() => WidgetsBinding.instance.removeObserver(this);

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final host = _host;
    if (host == null) {
      _remove();
      return false;
    }
    _claimed =
        !backEvent.isButtonEvent &&
        host.widget.enabled &&
        host.stage.opened.value &&
        !host.stage.pulling &&
        ModalRoute.of(host.context)?.isCurrent == true;
    _preview = _claimed ? host.stage : null;
    _preview?.previewBack(backEvent.progress);
    return _claimed;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      _preview?.previewBack(backEvent.progress);

  @override
  void handleCommitBackGesture() => _endPreview(closes: true);

  @override
  void handleCancelBackGesture() => _endPreview(closes: false);

  void _endPreview({required bool closes}) {
    if (_host == null) scheduleMicrotask(_remove);
    _claimed = false;
    _preview?.endPreview(closes: closes);
    _preview = null;
  }
}

/// The page into which the player folds: the playing song's card, the songs
/// after it and, behind a button, the ones before it. The scene draws all
/// of them; the widgets here take the touches and speak for them.
class UpNextPage extends ConsumerStatefulWidget {
  const UpNextPage({super.key, required this.stage, required this.opened});

  final UpNextStage stage;

  /// Whether touches go to this page and not to the player.
  final bool opened;

  @override
  ConsumerState<UpNextPage> createState() => _UpNextPageState();
}

class _UpNextPageState extends ConsumerState<UpNextPage> {
  late final _scene = UpNextScene(widget.stage);
  late final _scroll = _UpNextScrollController(this);
  final _page = GlobalKey();
  final _list = GlobalKey();
  final _messages = GlobalKey();
  final _phase = DecorativePhase(const Duration(seconds: 10));
  final _timerPhase = ValueNotifier<double>(0);
  final _haptic = SwipeProgressHaptic();
  late final _moved = Listenable.merge([widget.stage, _scene, _scroll]);
  // The playing card is above the list. A decorative tick need not paint
  // the waiting songs again or move the controls that take touches.
  late final _flowing = Listenable.merge([
    _moved,
    _phase,
    _scene.position,
    _scene.covers.front,
  ]);
  late final _behind = Listenable.merge([
    _moved,
    _timerPhase,
    _scene.covers.back,
  ]);
  Timer? _minute;
  Timer? _refused;

  double _lastPhase = 0;
  bool _canFlow = false;
  ({Object rows, Object controls})? _shown;
  bool _building = false;

  /// A finger that came down on the card folds it, however far the list is
  /// scrolled.
  int? _listPointer;
  bool _onCard = false;

  /// Only the finger that chose the row can lift or swipe it. The song
  /// itself may leave the queue before that finger lifts.
  int? _rowPointer;
  UpNextSong? _pressed;
  UpNextSong? _swiped;

  late final _lift = DelayedMultiDragGestureRecognizer(
    delay: const Duration(milliseconds: 340),
  )..onStart = _startLift;
  late final _grip = ImmediateMultiDragGestureRecognizer()
    ..onStart = _startLift;
  late final _swipe = SidewaysDragRecognizer()
    ..allowStart = _allowsSwipe
    ..allowTravel = _allowsTravel
    ..onStart = _startSwipe
    ..onUpdate = _moveSwipe
    ..onEnd = _endSwipe
    ..onCancel = _cancelSwipe;

  @override
  void initState() {
    super.initState();
    _scene
      ..scrolled = _scroll.at
      ..scrollTo = _scroll.place
      ..furthest = _scroll.furthest
      ..findPart = _partOf
      ..onMoved = _move
      ..arranged.addListener(_rearranged);
    _scroll
      ..addListener(_scene.settleList)
      ..addListener(_syncFlow);
    _phase.addListener(_flow);
  }

  @override
  void didUpdateWidget(UpNextPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.opened || widget.opened) return;
    // A message would lie over the player's own buttons.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _messages.currentContext;
      if (context != null) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    _refused?.cancel();
    _phase.dispose();
    _timerPhase.dispose();
    _lift.dispose();
    _grip.dispose();
    _swipe.dispose();
    _scene.arranged.removeListener(_rearranged);
    _scroll.dispose();
    _scene.dispose();
    super.dispose();
  }

  RenderBox? get _box => _page.currentContext?.findRenderObject() as RenderBox?;

  UpNextPartPlace? _partOf(UpNextPartRole role) {
    final box = _box;
    return box == null || !box.hasSize ? null : widget.stage.partOf(role, box);
  }

  double _yOf(Offset global) => _box?.globalToLocal(global).dy ?? global.dy;

  void _rearranged() {
    if (_building || !mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _rearranged());
    } else {
      setState(() {});
    }
  }

  void _syncFlow() {
    // The playing card and timer both leave the screen when the listener
    // scrolls far enough back through the played songs.
    if (_canFlow && _scene.cardY < _scene.metrics.size.height) {
      _phase.start();
    } else {
      _phase.stop();
    }
  }

  void _flow() {
    final value = _phase.value;
    _scene.flowOn((value - _lastPhase) % 1 * 10);
    if (_scene.turnsTimer) _timerPhase.value = value;
    _lastPhase = value;
  }

  // --- what fingers do

  void _releaseRow(PointerEvent event) {
    if (event.pointer == _listPointer) {
      _listPointer = null;
      // Scrollable can report a zero-speed release for a cancelled drag.
      // Restore the queue before it can commit the distance travelled.
      if (event is PointerCancelEvent && mounted) widget.stage.cancelListPull();
    }
    if (event.pointer != _rowPointer) return;
    _rowPointer = null;
    _pressed = null;
    // An accepted drag can report an end even on a pointer cancel.
    if (event is PointerCancelEvent && mounted && _swiped != null) {
      _cancelSwipe();
    }
  }

  Drag? _startLift(Offset position) {
    final song = _pressed;
    if (song == null || !_scene.lift(song, _yOf(position))) return null;
    return _LiftDrag(
      onMove: (position) => _scene.carry(_yOf(position)),
      onDone: _scene.letGo,
    );
  }

  void _move(UpNextSong song, int from, int to) {
    final controller = ref.read(musicPlayerControllerProvider);
    controller.moveQueueItem(from, to, chosen: song.chosen);
    if (ref.read(activeRemotePlaybackProvider) == null) return;
    // Another device may refuse; then its own order shows again.
    _refused?.cancel();
    _refused = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  bool _allowsSwipe(Offset position) {
    final box = _box;
    if (box == null || _pressed == null || _scene.view.fixed) return false;
    const edge = QueueSwipe.edgeExclusion;
    final x = box.globalToLocal(position).dx;
    return x >= edge && x <= box.size.width - edge;
  }

  double _outward(double dx) =>
      Directionality.of(context) == TextDirection.rtl ? -dx : dx;

  bool get _swipesToNext => ref.read(queueEntrySwipeEnabledProvider);

  bool _allowsTravel(double dx) =>
      _pressed != null && (_outward(dx) < 0 || _swipesToNext);

  void _startSwipe(DragStartDetails details) {
    final song = _swiped = _pressed;
    if (song != null) _scene.startSwipe(song, toNext: _swipesToNext);
  }

  void _moveSwipe(DragUpdateDetails details) {
    final song = _swiped;
    if (song == null) return;
    _scene.swipe(song, _outward(details.primaryDelta ?? 0));
    _haptic.update(song.swipe / UpNextScene.swipeAt);
  }

  // A queue update can arrive before the swipe starts or between the last
  // frame and the release. The old index must still hold the same entry.
  bool _movable(UpNextSong song) {
    final queue = ref.read(playQueueProvider).value;
    final current = ref.read(currentQueueIndexProvider);
    return queue != null &&
        current >= 0 &&
        current == _scene.current &&
        song.index > current &&
        song.index < queue.length &&
        identical(queue[song.index], song.item) &&
        !ref.read(settingsProvider).queueLocked &&
        (ref.read(queueEditableProvider).value ?? true);
  }

  void _endSwipe(DragEndDetails details) {
    final song = _swiped;
    if (song == null || !_movable(song)) {
      _cancelSwipe();
      return;
    }
    _swiped = null;
    _haptic.reset();
    switch (_scene.endSwipe(song, _outward(details.primaryVelocity ?? 0))) {
      case -1:
        _remove(song);
      case 1:
        _playNext(song);
    }
  }

  void _cancelSwipe() {
    final song = _swiped;
    _swiped = null;
    _haptic.reset();
    if (song != null) _scene.endSwipe(song, 0, commit: false);
  }

  // --- what they ask for

  void _remove(UpNextSong song) {
    final undo = ref
        .read(musicPlayerControllerProvider)
        .takeQueuedItem(song.item);
    _say(context.l10n.upNextRemoved(song.item.title), undo: undo);
  }

  void _playNext(UpNextSong song) {
    if (song.wait <= 0) return;
    song.chosen = true;
    _move(song, song.index, _scene.current + 1);
    _say(context.l10n.upNextMovedNext(song.item.title));
  }

  void _step(UpNextSong song, int by) =>
      _move(song, song.index, song.index + by);

  void _say(String text, {VoidCallback? undo}) {
    final context = _messages.currentContext;
    if (context == null) return;
    showAppSnackBar(
      context,
      content: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      action: undo == null
          ? null
          : SnackBarAction(label: context.l10n.queueUndo, onPressed: undo),
    );
  }

  void _tapCard() {
    if (_scene.scrolled().abs() > 40) {
      if (_scene.showsPlayed) {
        _scene.spread(false);
      } else {
        _scene.glide(0);
      }
    } else {
      widget.stage.close();
    }
  }

  void _seek(double fraction) {
    final length = _scene.playing?.item.duration;
    if (length != null) _seekTo(length * fraction.clamp(0.0, 1.0));
    _scene.seeking = null;
  }

  void _seekTo(Duration target) {
    final current = ref.read(currentQueueIndexProvider);
    if (current >= 0 && current != _scene.current) return;
    final item = ref.read(currentMediaItemProvider).value;
    if (item == null || item.id != _scene.playing?.item.id) return;
    ref.read(musicPlayerControllerProvider).seek(target);
  }

  // --- what plays

  /// Hands the player's state to the scene. Only painters and layouts
  /// listen to it, so this may happen while the page builds.
  void _show() {
    final l10n = context.l10n;
    var queue = ref.watch(playQueueProvider).value ?? const <MediaItem>[];
    var current = ref.watch(currentQueueIndexProvider);
    final item = ref.watch(currentMediaItemProvider).value;
    // Between two queues the last one stays; the first look needs a song.
    if (current < 0 && _shown == null && item != null) {
      queue = [item];
      current = 0;
    }
    final songs = ref.watch(playerMediaKindProvider).isSong;
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    final locked = ref.watch(settingsProvider.select((s) => s.queueLocked));
    final editable = ref.watch(queueEditableProvider).value ?? true;
    final autoplay = ref.watch(settingsProvider.select((s) => s.autoplay));
    final (repeat, speed) = ref.watch(
      playbackStateProvider.select(
        (state) => (
          state.value?.repeatMode ?? AudioServiceRepeatMode.none,
          state.value?.speed ?? 1.0,
        ),
      ),
    );
    final sleepAt = ref.watch(playerSleepEndProvider);
    final sleepAfterSong =
        ref.watch(playerSleepModeProvider) == SleepTimerMode.endOfItem;
    final clock24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final material = MaterialLocalizations.of(context);

    final resized = _scene.dress(context, UpNextMetrics.of(context));
    final key = (
      rows: (
        queue,
        current,
        songs,
        (autoplay, repeat, speed, sleepAt, sleepAfterSong, clock24),
        Localizations.localeOf(context),
      ),
      controls: (playing, loading, locked || !editable),
    );
    if (key != _shown) {
      if (_pressed case final song? when !_movable(song)) _pressed = null;
      if (_swiped case final song? when !_movable(song)) _cancelSwipe();
    }
    if (key == _shown || current < 0) {
      if (resized) _scene.rearrange();
      return;
    }
    final first = _shown == null;
    final sameRows = songs && key.rows == _shown?.rows;
    _shown = key;
    if (first) _scene.moveTo(ref.read(playbackPositionProvider));
    _scene.show(
      snap: first || resized,
      sameRows: sameRows,
      UpNextView(
        queue: queue,
        current: current,
        songs: songs,
        playing: playing,
        loading: loading,
        fixed: locked || !editable,
        end: switch (repeat) {
          AudioServiceRepeatMode.one => UpNextEnd.repeatsSong,
          AudioServiceRepeatMode.none =>
            autoplay && songs ? UpNextEnd.autoplay : UpNextEnd.stops,
          _ => UpNextEnd.repeats,
        },
        autoplay: autoplay,
        speed: speed,
        sleepAt: sleepAt,
        sleepAfterSong: sleepAfterSong,
        artistOf: (item) => playerQueueSubtitle(l10n, ref, item),
        timeOf: (time) => material.formatTimeOfDay(
          TimeOfDay.fromDateTime(time),
          alwaysUse24HourFormat: clock24,
        ),
        words: UpNextWords(
          title: l10n.nowPlayingUpNext,
          count: l10n.upNextSongCount,
          endsAt: (songs, time) =>
              l10n.upNextEndsAt(l10n.upNextSongCount(songs), time),
          stopsAt: (songs, time) =>
              l10n.upNextStopsAt(l10n.upNextSongCount(songs), time),
          repeats: (songs) =>
              l10n.upNextThenRepeats(l10n.upNextSongCount(songs)),
          similar: (songs) => songs == 0
              ? l10n.upNextSimilarFollow
              : l10n.upNextThenSimilar(l10n.upNextSongCount(songs)),
          last: l10n.upNextLastSong,
          lastEndsAt: l10n.upNextLastSongEndsAt,
          ends: l10n.nowPlayingSleepTimerActive,
          musicStops: l10n.upNextMusicStopsAt,
          playsAt: l10n.upNextPlaysAt,
          startsIn: l10n.upNextStartsIn,
          played: l10n.upNextPlayed,
          hide: l10n.upNextHidePlayed,
          emptyTitle: l10n.upNextEmptyTitle,
          emptyBody: l10n.upNextEmptyMessage,
          playNext: l10n.trackPlayNext,
          remove: l10n.dialogRemove,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = TickerMode.valuesOf(context).enabled;
    final returning = visible && _minute == null && _shown != null;
    if (visible) {
      ref.listen(playbackPositionProvider, (_, position) {
        _scene.moveTo(position);
      });
      // The times stay right while nothing plays.
      _minute ??= Timer.periodic(
        const Duration(seconds: 15),
        (_) => _scene.moveTo(ref.read(playbackPositionProvider)),
      );
    } else {
      _minute?.cancel();
      _minute = null;
    }
    _building = true;
    _show();
    // Resume at the actual position without animating the time spent away.
    if (returning) {
      _scene.moveTo(ref.read(playbackPositionProvider), snap: true);
    }
    _building = false;
    if (_scene.songs.isEmpty) {
      _canFlow = false;
      _phase.stop();
      return const SizedBox.shrink();
    }
    final view = _scene.view;
    _canFlow =
        visible &&
        view.playing &&
        !view.loading &&
        MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        _scene.hasFlow;
    _syncFlow();
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      ignoring: !widget.opened,
      child: ExcludeSemantics(
        excluding: !widget.opened,
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: view.words.title,
          child: AppScaffoldMessenger(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              resizeToAvoidBottomInset: false,
              body: KeyedSubtree(
                key: _messages,
                child: Listener(
                  onPointerDown: _noteFinger,
                  onPointerUp: _releaseRow,
                  onPointerCancel: _releaseRow,
                  child: Stack(
                    key: _page,
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _ScenePainter(_scene.paintBack, _behind),
                        ),
                      ),
                      _songs(context),
                      IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _ScenePainter(_scene.paintFront, _flowing),
                          ),
                        ),
                      ),
                      if (view.songs) _modes(scheme),
                      _buttons(context),
                      if (widget.opened) _systemBars(scheme),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _noteFinger(PointerDownEvent event) {
    if (_listPointer != null || widget.stage.pulling) return;
    _listPointer = event.pointer;
    final y = _yOf(event.position);
    _onCard = y > _scene.cardY && y < _scene.cardY + _scene.cardHeight;
  }

  /// The status bar's icons follow this page while it covers the player.
  Widget _systemBars(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final icons = dark ? Brightness.light : Brightness.dark;
    return IgnorePointer(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: icons,
          statusBarBrightness: scheme.brightness,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: icons,
          systemNavigationBarContrastEnforced: false,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }

  // --- the list

  Widget _songs(BuildContext context) {
    final m = _scene.metrics;
    final view = _scene.view;
    final played = _scene.holdsPlayed ? _scene.current : 0;
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(
        context,
      ).copyWith(overscroll: false, scrollbars: false),
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (notification) {
          if (notification.dragDetails != null) _scene.tookList();
          return false;
        },
        child: CustomScrollView(
          controller: _scroll,
          dragStartBehavior: DragStartBehavior.down,
          physics: const AlwaysScrollableScrollPhysics(
            parent: ClampingScrollPhysics(),
          ),
          anchor: (m.cardTop / m.size.height).clamp(0.0, 1.0),
          center: _list,
          slivers: [
            // Upwards from the card.
            if (played > 0) ...[
              SliverToBoxAdapter(child: SizedBox(height: m.cardTop)),
              SliverFixedExtentList.builder(
                itemExtent: m.playedRow + UpNextMetrics.gap,
                itemCount: played,
                itemBuilder: (context, index) =>
                    _row(_scene.songs[played - 1 - index], corner: 26),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
            ],
            SliverToBoxAdapter(
              key: _list,
              child: Padding(
                padding: EdgeInsets.only(top: m.card),
                child: Semantics(
                  header: true,
                  label: '${view.words.title}, ${_scene.summary}',
                  child: SizedBox(height: m.heading, width: double.infinity),
                ),
              ),
            ),
            UpNextRows(
              scene: _scene,
              builder: (context, slot) => switch (slot.kind) {
                UpNextSlotKind.song => _row(slot.song!, corner: 28),
                UpNextSlotKind.timer => Semantics(
                  label: _scene.stopsText,
                  child: const SizedBox.expand(),
                ),
                UpNextSlotKind.empty => _empty(context),
                UpNextSlotKind.autoplay => _autoplay(context, slot),
              },
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.paddingOf(context).bottom + 24,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What a painted row answers to.
  Widget _row(UpNextSong song, {required double corner}) {
    final l10n = context.l10n;
    final view = _scene.view;
    final controller = ref.read(musicPlayerControllerProvider);
    final waits = song.wait >= 0;
    final moves = waits && !view.fixed;
    final last = _scene.songs.length - 1;
    void press(bool down) => _scene.press(song, down: down);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        UpNextMetrics.side,
        0,
        UpNextMetrics.side,
        UpNextMetrics.gap,
      ),
      child: _UnderCard(
        scene: _scene,
        page: () => _box,
        child: Semantics(
          container: true,
          button: true,
          label: [
            song.item.title,
            if (song.artist.isNotEmpty) song.artist,
          ].join(', '),
          customSemanticsActions: !moves
              ? null
              : {
                  if (song.wait > 0)
                    CustomSemanticsAction(label: l10n.trackPlayNext): () =>
                        _playNext(song),
                  if (song.wait > 0)
                    CustomSemanticsAction(label: l10n.queueMoveUp): () =>
                        _step(song, -1),
                  if (song.index < last)
                    CustomSemanticsAction(label: l10n.queueMoveDown): () =>
                        _step(song, 1),
                  CustomSemanticsAction(label: l10n.queueRemoveEntry): () =>
                      _remove(song),
                },
          child: Listener(
            onPointerDown: (event) {
              if (!moves || _rowPointer != null) return;
              _rowPointer = event.pointer;
              _pressed = song;
              _lift.addPointer(event);
              _swipe.addPointer(event);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                Material(
                  type: MaterialType.transparency,
                  // Colour on contact while the gesture can still turn
                  // into a scroll, lift or swipe. Only the ink can play.
                  child: PressTracker(
                    onHighlightChanged: press,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(corner),
                      splashFactory: NoSplash.splashFactory,
                      highlightColor: Colors.transparent,
                      onHighlightChanged: press,
                      onTap: () => controller.jumpTo(song.index),
                    ),
                  ),
                ),
                if (moves)
                  PositionedDirectional(
                    top: 0,
                    bottom: 0,
                    end: 0,
                    width: 48,
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: _gripped,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The row's own listener runs after this one and names the song.
  void _gripped(PointerDownEvent event) {
    if (_rowPointer == null) _grip.addPointer(event);
  }

  Widget _empty(BuildContext context) => Flow(
    delegate: _FlowOf(_moved, (_, size) => BoxConstraints.loose(size), (flow) {
      final child = flow.getChildSize(0)!;
      flow.paintChild(
        0,
        transform: Matrix4.translationValues(
          (flow.size.width - child.width) / 2,
          flow.size.height - child.height - 34,
          0,
        ),
        opacity: _scene.emptyShown,
      );
    }),
    clipBehavior: Clip.none,
    children: [
      ExpressiveButton(
        tonal: true,
        icon: const Icon(Icons.shuffle, size: 18),
        onPressed: () => shuffleLibraryQueue(
          _messages.currentContext ?? context,
          ref.read(musicPlayerControllerProvider),
        ),
        child: Text(
          context.l10n.nowPlayingShuffleLibrary,
          semanticsLabel:
              '${_scene.view.words.emptyTitle}, '
              '${context.l10n.nowPlayingShuffleLibrary}',
        ),
      ),
    ],
  );

  /// What follows the last song, with the switch for it.
  Widget _autoplay(BuildContext context, UpNextSlot slot) {
    final l10n = context.l10n;
    final view = _scene.view;
    final colors = _scene.colors;
    final m = _scene.metrics;
    final rests = _scene.tailRests;
    final above = slot.extent - m.tail - UpNextMetrics.tailBelow;
    final waits =
        view.autoplay &&
        (view.end == UpNextEnd.repeats || view.end == UpNextEnd.repeatsSong);
    final follow = _scene.hasSuggestions;
    final notifier = ref.read(settingsProvider.notifier);
    final text = Theme.of(context).textTheme;
    return Flow(
      delegate: _FlowOf(
        _moved,
        (_, size) => BoxConstraints.tight(size),
        (flow) => flow.paintChild(
          0,
          transform: Matrix4.translationValues(0, _scene.tailShift(rests), 0),
          opacity: _scene.tailShown,
        ),
      ),
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            UpNextMetrics.side,
            above,
            UpNextMetrics.side,
            UpNextMetrics.tailBelow,
          ),
          child: _UnderCard(
            scene: _scene,
            page: () => _box,
            child: MergeSemantics(
              child: Material(
                color: colors.row,
                borderRadius: BorderRadius.circular(26),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => notifier.setAutoplay(!view.autoplay),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      SizedBox.square(
                        dimension: 48,
                        child: CustomPaint(
                          painter: _ShapePainter(
                            view.autoplay ? colors.accent : colors.off,
                          ),
                          child: AppIcon(
                            Icons.all_inclusive,
                            color: view.autoplay
                                ? colors.onAccent
                                : colors.quiet,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.queueAutoplay,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textScaler: TextScaler.linear(m.scale),
                              style: text.titleMedium?.copyWith(
                                color: colors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              waits
                                  ? l10n.upNextSimilarWaits
                                  : follow
                                  ? l10n.upNextSimilarFollow
                                  : l10n.upNextSimilarAfterLast,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textScaler: TextScaler.linear(m.scale),
                              style: text.bodyMedium?.copyWith(
                                color: colors.quiet,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppSwitch(
                        value: view.autoplay,
                        onChanged: notifier.setAutoplay,
                      ),
                      const SizedBox(width: 14),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // --- over the list

  /// Shuffle and repeat ride from the player's foot to the heading, and
  /// leave under the card with it.
  Widget _modes(ColorScheme scheme) => ClipPath(
    clipper: _BelowCard(_scene, _moved),
    child: Flow(
      delegate: _FlowOf(_moved, (_, size) => BoxConstraints.loose(size), (
        flow,
      ) {
        final size = flow.getChildSize(0)!;
        final m = _scene.metrics;
        final shown = widget.stage.fold.clamp(0.0, 1.0);
        final open = widget.stage.fold;
        final to = _scene.onScreen(
          Rect.fromLTWH(
            m.size.width - 24 - size.width,
            _scene.headingTop + (m.heading - size.height) / 2 - 4,
            size.width,
            size.height,
          ),
        );
        final from = _scene.partOf(UpNextPartRole.modes)?.rect;
        final place = from == null ? to : Rect.lerp(from, to, open)!;
        flow.paintChild(
          0,
          transform: Matrix4.translationValues(
            place.center.dx - size.width / 2,
            place.center.dy - size.height / 2,
            0,
          ),
          opacity: (from == null ? shown : 1) * (1 - widget.stage.hint),
        );
      }),
      children: [
        // The buttons are a veil of the text colour: the page's own colour
        // under them keeps the rows they pass from showing through.
        CustomPaint(
          painter: _ModesGround(_scene, scheme.surface, widget.stage),
          child: PlayerPlaybackModeToolbar(
            colorScheme: playerControlScheme(scheme),
          ),
        ),
      ],
    ),
  );

  Widget _buttons(BuildContext context) {
    final l10n = context.l10n;
    final view = _scene.view;
    final colors = _scene.colors;
    final controller = ref.read(musicPlayerControllerProvider);
    final playing = _scene.playing;
    final length = playing?.item.duration ?? Duration.zero;
    final m = _scene.metrics;
    final bar = context.tokens.minTouchTarget;
    final upcoming = _scene.upcoming;
    final menu = queuePhoneMenuItems(
      context,
      ref,
      songs: view.songs,
      locked: ref.watch(settingsProvider.select((s) => s.queueLocked)),
      hasQueue: view.queue.isNotEmpty,
      upcoming: upcoming,
    );
    // Each child, its size and where it is drawn now.
    final parts = <(Widget, Size, Rect Function(), double Function())>[
      if (playing != null)
        (
          Semantics(
            button: true,
            label: [
              playing.item.title,
              if (playing.artist.isNotEmpty) playing.artist,
            ].join(', '),
            hint: l10n.nowPlayingTabPlayer,
            onTap: _tapCard,
            child: GestureDetector(
              key: const ValueKey('up-next-card'),
              excludeFromSemantics: true,
              behavior: HitTestBehavior.translucent,
              onTap: _tapCard,
            ),
          ),
          Size(m.width, m.card),
          () => Rect.fromLTWH(
            UpNextMetrics.side,
            _scene.cardY,
            m.width,
            _scene.cardHeight,
          ),
          () => 1,
        ),
      if (length > Duration.zero)
        (
          ValueListenableBuilder(
            valueListenable: _scene.position,
            builder: (context, position, child) {
              Duration bounded(Duration at) {
                if (at.isNegative) return Duration.zero;
                return at > length ? length : at;
              }

              const step = Duration(seconds: 5);
              final now = bounded(position);
              final next = bounded(now + step);
              final previous = bounded(now - step);
              return Semantics(
                slider: true,
                label: l10n.playbackSeekBar,
                value: formatClock(now.inSeconds),
                increasedValue: formatClock(next.inSeconds),
                decreasedValue: formatClock(previous.inSeconds),
                onIncrease: () => _seekTo(next),
                onDecrease: () => _seekTo(previous),
                child: child,
              );
            },
            child: _Seek(key: ObjectKey(playing), scene: _scene, onDone: _seek),
          ),
          Size(_scene.waveRect.width, 28),
          () => _scene.waveRect,
          () => 1,
        ),
      if (playing != null)
        (
          Semantics(
            button: true,
            label: view.playing ? l10n.actionPause : l10n.tooltipPlay,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('up-next-play'),
                borderRadius: BorderRadius.circular(18),
                onTap: view.loading
                    ? null
                    : () => controller.togglePlayPause(view.playing),
                child: Center(
                  child: view.loading
                      ? AppLoadingIndicator(size: 28, color: colors.onAccent)
                      : null,
                ),
              ),
            ),
          ),
          const Size(56, 56),
          () => _scene.playRect,
          () => 1,
        ),
      (
        _barButton(
          (ink) => AppIconButton(
            key: const ValueKey('up-next-close'),
            tooltip: l10n.nowPlayingTabPlayer,
            icon: AppIcon(Icons.keyboard_arrow_down, color: ink),
            onPressed: widget.stage.close,
          ),
        ),
        Size.square(bar),
        // Where the player's own bar has its two.
        () => Rect.fromCenter(
          center: Offset(28, m.inset + kToolbarHeight / 2),
          width: bar,
          height: bar,
        ),
        () => 1,
      ),
      (
        _barButton(
          (ink) => QueueMenuButton(upcoming: upcoming, color: ink, items: menu),
        ),
        Size.square(bar),
        () => Rect.fromCenter(
          center: Offset(m.size.width - 24, m.inset + kToolbarHeight / 2),
          width: bar,
          height: bar,
        ),
        () => 1,
      ),
      if (_scene.current > 0)
        (
          Semantics(
            button: true,
            expanded: _scene.showsPlayed,
            label: _scene.showsPlayed ? view.words.hide : view.words.played,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('up-next-played'),
                borderRadius: BorderRadius.circular(24),
                onTap: () => _scene.spread(!_scene.showsPlayed),
              ),
            ),
          ),
          _scene.pileRect.size,
          () => _scene.pileRect,
          () => 1,
        ),
    ];
    return Flow(
      delegate: _FlowOf(
        _moved,
        (index, _) => BoxConstraints.tight(parts[index].$2),
        (flow) {
          for (final (index, (_, size, place, shown)) in parts.indexed) {
            final rect = _scene.onScreen(place());
            flow.paintChild(
              index,
              transform: Matrix4.translationValues(rect.left, rect.top, 0)
                ..scaleByDouble(
                  rect.width / size.width,
                  rect.height / size.height,
                  1,
                  1,
                ),
              opacity: shown(),
            );
          }
        },
      ),
      children: [for (final (child, _, _, _) in parts) child],
    );
  }

  /// Built again only when its ink changes, not on every frame that moves.
  Widget _barButton(Widget Function(Color ink) button) {
    Widget? built;
    Color? drawn;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.stage, _scene]),
      builder: (context, _) {
        final ink = _scene.barInk(overCover: widget.stage.coverFades);
        if (built case final same? when ink == drawn) return same;
        return built = button(drawn = ink);
      },
    );
  }
}

/// Under shuffle and repeat. On the player they lie on its backdrop.
class _ModesGround extends CustomPainter {
  _ModesGround(this.scene, this.color, Listenable moved)
    : super(repaint: moved);

  final UpNextScene scene;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.shortestSide / 2),
    ),
    Paint()..color = color.withValues(alpha: color.a * scene.covered),
  );

  @override
  bool shouldRepaint(_ModesGround old) =>
      scene != old.scene || color != old.color;
}

/// A held song on its way.
class _LiftDrag extends Drag {
  _LiftDrag({required this.onMove, required this.onDone});

  final void Function(Offset position) onMove;
  final void Function({required bool commit}) onDone;

  @override
  void update(DragUpdateDetails details) => onMove(details.globalPosition);

  @override
  void end(DragEndDetails details) => onDone(commit: true);

  @override
  void cancel() => onDone(commit: false);
}

/// Taps and drags on the card's timeline.
class _Seek extends StatelessWidget {
  const _Seek({super.key, required this.scene, required this.onDone});

  final UpNextScene scene;
  final ValueChanged<double> onDone;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      double read(Offset position) {
        final x = (position.dx / box.maxWidth).clamp(0.0, 1.0);
        return Directionality.of(context) == TextDirection.rtl ? 1 - x : x;
      }

      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerCancel: (_) => scene.seeking = null,
        child: GestureDetector(
          key: const ValueKey('up-next-seek'),
          excludeFromSemantics: true,
          behavior: HitTestBehavior.translucent,
          onTapUp: (details) => onDone(read(details.localPosition)),
          onHorizontalDragStart: (details) =>
              scene.seeking = read(details.localPosition),
          onHorizontalDragUpdate: (details) =>
              scene.seeking = read(details.localPosition),
          onHorizontalDragEnd: (_) {
            if (scene.seeking case final value?) onDone(value);
          },
          onHorizontalDragCancel: () => scene.seeking = null,
        ),
      );
    },
  );
}

/// The touch targets and accessible contents of the waiting rows.
class UpNextRows extends StatelessWidget {
  const UpNextRows({super.key, required this.scene, required this.builder});

  final UpNextScene scene;
  final Widget Function(BuildContext context, UpNextSlot slot) builder;

  @override
  Widget build(BuildContext context) {
    final slots = scene.slots;
    return SliverGrid.builder(
      gridDelegate: _RowDelegate(slots),
      itemCount: slots.length,
      findChildIndexCallback: (key) =>
          key is ObjectKey ? scene.slotOf(key.value) : null,
      itemBuilder: (context, index) {
        final slot = slots[index];
        return KeyedSubtree(
          key: ObjectKey(slot.song ?? slot.kind),
          child: builder(context, slot),
        );
      },
    );
  }
}

/// One column, with the exact offsets the painter has already worked out.
/// A varied-extent list would sum all preceding heights for each child.
class _RowDelegate extends SliverGridDelegate {
  const _RowDelegate(this.slots);

  final List<UpNextSlot> slots;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _RowLayout(slots, constraints.crossAxisExtent);

  @override
  bool shouldRelayout(_RowDelegate oldDelegate) =>
      !identical(slots, oldDelegate.slots);
}

class _RowLayout extends SliverGridLayout {
  const _RowLayout(this.slots, this.width);

  final List<UpNextSlot> slots;
  final double width;

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      UpNextScene.slotAt(slots, scrollOffset);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      UpNextScene.slotAt(slots, scrollOffset);

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0) return 0;
    final last = slots[childCount - 1];
    return last.top + last.extent;
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    // An unbounded viewport can ask for one past the end.
    final slot = index < slots.length ? slots[index] : null;
    return SliverGridGeometry(
      scrollOffset: slot?.top ?? computeMaxScrollOffset(slots.length),
      mainAxisExtent: slot?.extent ?? 0,
      crossAxisOffset: 0,
      crossAxisExtent: width,
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.draw, Listenable moved) : super(repaint: moved);

  final void Function(Canvas canvas) draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas);

  @override
  bool? hitTest(Offset position) => false;

  // The page that built this one changed something the scene reads.
  @override
  bool shouldRepaint(_ScenePainter oldDelegate) => true;
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    placePath(
      SoftShape.cookie9.path,
      size.width / 2,
      size.height / 2,
      size.width / 2,
      0,
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) => color != oldDelegate.color;
}

/// Places children while they paint, so the scene moves them without a
/// build or a layout.
class _FlowOf extends FlowDelegate {
  _FlowOf(Listenable moved, this.sizeOf, this.draw) : super(repaint: moved);

  final BoxConstraints Function(int index, Size size) sizeOf;
  final void Function(FlowPaintingContext flow) draw;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      sizeOf(i, constraints.biggest);

  @override
  void paintChildren(FlowPaintingContext context) => draw(context);

  @override
  bool shouldRelayout(_FlowOf oldDelegate) => true;

  @override
  bool shouldRepaint(_FlowOf oldDelegate) => true;
}

/// Everything under the card, for what scrolls away beneath it.
class _BelowCard extends CustomClipper<Path> {
  _BelowCard(this.scene, Listenable moved) : super(reclip: moved);

  final UpNextScene scene;

  @override
  Path getClip(Size size) {
    if (scene.scrolled() <= 0) return Path()..addRect(Offset.zero & size);
    final foot = scene.cardY + scene.cardHeight;
    return Path()..addRect(Rect.fromLTRB(0, foot + 1, size.width, size.height));
  }

  @override
  bool shouldReclip(_BelowCard oldClipper) => true;
}

/// A row that touches do not reach where the card lies over it.
class _UnderCard extends SingleChildRenderObjectWidget {
  const _UnderCard({
    required this.scene,
    required this.page,
    required super.child,
  });

  final UpNextScene scene;
  final RenderBox? Function() page;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderUnderCard(scene, page);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderUnderCard renderObject,
  ) => renderObject
    ..scene = scene
    ..page = page;
}

class _RenderUnderCard extends RenderProxyBox {
  _RenderUnderCard(this.scene, this.page);

  UpNextScene scene;
  RenderBox? Function() page;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final page = this.page();
    if (page == null) return false;
    final y = localToGlobal(position, ancestor: page).dy;
    // Played songs lie over the card and leave under the bar.
    final hidden = scene.scrolled() < 0
        ? y < scene.metrics.bar
        : y < scene.cardY + scene.cardHeight;
    return !hidden && super.hitTest(result, position: position);
  }
}

/// A list whose top folds the player back out when it is pulled down.
class _UpNextScrollController extends ScrollController {
  _UpNextScrollController(this.page);

  final _UpNextPageState page;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _UpNextScrollPosition(
    page: page,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );

  _UpNextScrollPosition? get _position =>
      hasClients ? positions.last as _UpNextScrollPosition : null;

  double at() {
    final position = _position;
    return position != null && position.hasPixels ? position.pixels : 0;
  }

  double furthest() {
    final position = _position;
    return position != null && position.hasContentDimensions
        ? position.maxScrollExtent
        : 0;
  }

  void place(double pixels) => _position?.place(pixels);
}

class _UpNextScrollPosition extends ScrollPositionWithSingleContext {
  _UpNextScrollPosition({
    required this.page,
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final _UpNextPageState page;

  UpNextStage get _stage => page.widget.stage;

  /// Moves the list there on the scene's own motion.
  void place(double value) {
    if (!hasPixels || value == pixels) return;
    goIdle();
    forcePixels(value);
  }

  bool _folds(double delta) =>
      _stage.pulling ||
      delta > 0 &&
          (page._onCard ||
              pixels <= minScrollExtent && !page._scene.showsPlayed);

  @override
  void applyUserOffset(double delta) {
    if (!_folds(delta)) {
      super.applyUserOffset(delta);
      return;
    }
    _stage.pull(delta);
    if (_stage.pulledOut && delta < 0) _stage.release(0);
  }

  @override
  void goBallistic(double velocity) {
    if (_stage.pulling && activity is DragScrollActivity) {
      // Scrolling counts up where the finger goes up.
      _stage.release(-velocity);
      goIdle();
      return;
    }
    super.goBallistic(velocity);
  }
}
