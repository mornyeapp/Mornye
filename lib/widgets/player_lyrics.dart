import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle, ImageFilter;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/rendering.dart'
    show
        GrowthDirection,
        OverflowBoxFit,
        PaintingContext,
        PipelineOwner,
        RenderAbstractViewport,
        RenderObjectVisitor,
        RenderProxyBox,
        RenderSliverList,
        RenderSliverPadding,
        RenderSliverVariedExtentList,
        RenderViewport,
        ScrollDirection,
        ShaderMaskLayer,
        SliverConstraints,
        SliverPaintOrder;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/lyrics_timeline.dart';
import 'package:mornye/utils/synced_lyrics_scroll.dart';
import 'package:mornye/utils/text_direction.dart';
import 'package:mornye/utils/view_display.dart';
import 'package:mornye/widgets/aligned_lyric_pronunciation.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/lyric_blur.dart';
import 'package:mornye/widgets/lyric_supplement_transition.dart';
import 'package:mornye/widgets/lyric_scroll_motion.dart';
import 'package:mornye/widgets/lyric_gap_indicator.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';
import 'package:mornye/widgets/lyrics_text_scale.dart';
import 'package:mornye/widgets/progress_wave.dart' show PlayingInView;
import 'package:mornye/widgets/tv_navigation.dart';

part 'player_lyrics_line_style.dart';
part 'player_lyrics_word_sweep.dart';

const _mornyeLyricFontSize = 34.0;

/// How long a line change eases the brightness, size and blur of the lines
/// around it.
const _lineEmphasis = Duration(milliseconds: 420);

/// How opaque Mornye's lines around the current one are, and its words that
/// are not sung yet.
const _mornyeWaitingOpacity = 0.48, _mornyePendingOpacity = 0.4;

/// Whether Material lyrics are read from farther away than on a phone: the
/// wide panel of a computer, or a television.
bool get _materialLargeLyrics => isDesktopPlatform || isAndroidTv;

/// Null keeps the text theme's size (phones and tablets).
double? get _materialLyricFontSize => _materialLargeLyrics ? 32 : null;
double get _materialBackgroundLyricFontSize => _materialLargeLyrics ? 24 : 18;
const mornyeLyricsContentInset = 28.0 + MornyePlayerSlider.horizontalInset;

/// How much of the lyrics area's bottom the player's controls cover. The
/// Mornye phone player lays lyrics out under its controls so they can grow
/// when the controls hide; content that is not a scrolling lyric list keeps
/// clear of this part.
class LyricsCoveredBottom extends InheritedWidget {
  const LyricsCoveredBottom({
    super.key,
    required this.height,
    required super.child,
  });

  final double height;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<LyricsCoveredBottom>()
          ?.height ??
      0;

  @override
  bool updateShouldNotify(LyricsCoveredBottom oldWidget) =>
      height != oldWidget.height;
}

/// Lets lyrics run on [height] above their own place, up to what covers
/// them there. The lines rest where they would without that room.
class LyricsRoomAbove extends InheritedWidget {
  const LyricsRoomAbove({
    super.key,
    required this.height,
    required this.fade,
    required super.child,
  });

  final double height;

  /// Where a line leaving at the top is gone and where it is whole, from
  /// the top of the list. Null keeps the lists' own fade.
  final LyricsTopFade? fade;

  /// No fade: the lines run to the top, under a blur of their own.
  static const LyricsTopFade noFade = (clear: 0, whole: 0);

  static double heightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LyricsRoomAbove>()?.height ??
      0;

  static LyricsTopFade? fadeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LyricsRoomAbove>()?.fade;

  /// The room lyrics that do not scroll keep clear on both sides.
  static EdgeInsets clearOf(BuildContext context) => EdgeInsets.only(
    top: heightOf(context),
    bottom: LyricsCoveredBottom.of(context),
  );

  @override
  bool updateShouldNotify(LyricsRoomAbove oldWidget) =>
      height != oldWidget.height || fade != oldWidget.fade;
}

typedef LyricsTopFade = ({double clear, double whole});

/// The top fade of lyrics without timing outside a [LyricsRoomAbove]: whole
/// above their first line, which rests closer to the top than a timed one.
const LyricsTopFade plainLyricsTopFade = (clear: 2, whole: 12);

/// Keeps lyrics out of the last row of a [ShaderMask] that fades them out.
///
/// The mask only partly covers a bottom edge that falls between device pixels,
/// so the text in that row would show through as a thin line.
class LyricsMaskEdgeClip extends StatelessWidget {
  const LyricsMaskEdgeClip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ClipRect(clipper: const _LyricsMaskEdgeClipper(), child: child);
}

class _LyricsMaskEdgeClipper extends CustomClipper<Rect> {
  const _LyricsMaskEdgeClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 0, size.width, (size.height - 1).clamp(0, size.height));

  @override
  bool shouldReclip(_LyricsMaskEdgeClipper oldClipper) => false;
}

/// Mornye's lyric ink: white over the player, the surface's own ink in a
/// light side panel.
Color _mornyeLyricInk(ColorScheme colorScheme) =>
    colorScheme.brightness == Brightness.light
    ? colorScheme.onSurface
    : Colors.white;

class SyncedLyricsView extends ConsumerStatefulWidget {
  final ParsedLyrics lyrics;
  final ValueListenable<Duration?> seekPreview;
  final LyricsCredits? credits;
  final ColorScheme colorScheme;
  final bool isActive;
  final bool showPronunciation;
  final bool showTranslation;

  /// Hidden retained panels keep line positions current without word frames.
  final bool animateWords;

  /// Long-pressing a sung line starts sharing it.
  final ValueChanged<LyricLine>? onLongPressLine;

  /// The song's [songLyricsOffsetKey], whose own timing offset is added to
  /// the app-wide one. Empty for none.
  final String songKey;

  const SyncedLyricsView({
    super.key,
    required this.lyrics,
    required this.seekPreview,
    this.credits,
    required this.colorScheme,
    required this.isActive,
    required this.showPronunciation,
    required this.showTranslation,
    this.animateWords = true,
    this.onLongPressLine,
    this.songKey = '',
  });

  @override
  ConsumerState<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<SyncedLyricsView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // Pixels saved for an earlier song or centre row have a different origin.
  final _scroll = ScrollController(keepScrollOffset: false);
  ({Key key, int row})? _materialAnchor;
  ({int request, int row})? _pendingAnchor;
  ProviderSubscription<Duration>? _positionSubscription;
  ProviderSubscription<bool>? _playingSubscription;
  ProviderSubscription<bool>? _loadingSubscription;
  ProviderSubscription<int>? _offsetSubscription;

  /// The listener's lyrics timing, app-wide plus the song's own, already
  /// applied to [_lines].
  Duration _offset = Duration.zero;
  Timer? _lineBoundaryTimer;
  Timer? _userScrollIdleTimer;
  late List<LyricLine> _lines;
  late LyricTimelineIndex _timeline;
  late LyricDisplayLayout _displayLayout;
  // Far seeks only need to inspect rows the lazy list has built.
  final _lineKeys = <int, GlobalKey>{};
  GlobalKey _keyFor(int index) =>
      _lineKeys[index] ??= GlobalKey(debugLabel: 'lyric-line-$index');
  int _active = -1;
  Set<int> _activeLines = {};

  /// The line the view scrolls to; see [_focusFor].
  int _focus = -1;
  Duration _activeTransitionPosition = Duration.zero;
  bool _playing = false;
  bool _loading = false;
  Duration _displayLead = Duration.zero;

  /// Mornye eases a line change: the new line is the clear one only halfway
  /// through, which read as lyrics behind the song when it began on time.
  bool _easedLineChanges = false;

  /// A word sweep keeps exact time, so its lines start early by moving the
  /// end of the one before; see [lyricsStartedAhead].
  bool _wordTimed = false;

  /// When each of [_lines] is sung, which may be after it is shown.
  List<Duration> _sungStarts = const [];

  /// How the last move to a line was paced; see [lyricLinePace].
  double _pace = 1;

  /// [duration] of a line change at this pace, never longer than usual.
  Duration _hurried(Duration duration) =>
      _pace < 1 ? duration * _pace : duration;

  /// How early a line change starts, so that it is half done at the line.
  Duration get _anticipation =>
      _easedLineChanges && !_wordTimed ? _lineEmphasis ~/ 2 : Duration.zero;

  /// How far ahead of the audio lines change, in track time: a frame's wait
  /// while playing ([lyricsDisplayLead]) and [_anticipation]. None scrubbing.
  Duration get _lead {
    if (widget.seekPreview.value != null) return Duration.zero;
    final display = _playing && !_loading ? _displayLead : Duration.zero;
    return (display + _anticipation) * _speed;
  }

  double get _speed {
    final speed = ref.read(playbackStateProvider).value?.speed ?? 1.0;
    return speed.isFinite && speed > 0 ? speed : 0;
  }

  /// The position the lines were last set for, and how far [_steady] held
  /// it ahead of the one it was given.
  Duration? _shownPosition;
  Duration _heldAhead = Duration.zero;

  /// [position], or the later one already shown when playback advances and
  /// [position] is only a little behind it. Position reports land a few
  /// tens of milliseconds either side of the lyric clock. One just behind
  /// the end of a line brought that line back for a moment: it lit again,
  /// and a list holding on it scrolled back and forward again. A seek back
  /// is further away and moves at once.
  Duration _steady(Duration position) {
    final shown = _shownPosition;
    if (shown != null &&
        _playing &&
        !_loading &&
        widget.seekPreview.value == null &&
        position < shown &&
        shown - position < const Duration(milliseconds: 750)) {
      _heldAhead = shown - position;
      return shown;
    }
    _heldAhead = Duration.zero;
    return _shownPosition = position;
  }

  bool _hasStarted = false;
  bool _userScrolling = false;
  double _dragY = 0;
  int _scrollRequest = 0;
  bool _scrollQueued = false;
  bool _snapToFocus = false;
  bool _previewMoving = false;

  /// Hides the list until it first lands on the playing line. A view that
  /// opens on screen would otherwise paint the start of the lyrics, then an
  /// estimated offset, before settling on the line.
  bool _awaitingFirstScroll = false;
  bool _tickerEnabled = true;
  // An inactive app is still on screen: a desktop window behind another
  // app's window, or a phone under a system overlay.
  bool get _visible =>
      widget.isActive &&
      _tickerEnabled &&
      switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };
  static const double _estimatedLyricExtent = 64;
  static const _nearbyRows = 24;

  /// Each line's own direction, worked out once for these lyrics; null
  /// follows the app's.
  List<TextDirection?> _lineDirections = const [];
  _LyricExtentSnapshot? _lineExtents;
  List<(double, double, double)> _lineMeasurements = [];
  List<LyricPronunciationLayout?> _pronunciationLayouts = [];
  Object? _lineLayoutKey;
  final Set<int> _unmeasuredRows = {};
  final Set<int> _changedMeasurementRows = {};
  TextPainter? _measurementPainter;
  void Function(int)? _measureRow;
  Timer? _measurementTimer;
  int _measurementRevision = 0;
  int _layoutMeasurementRevision = 0;
  bool _measurementFramePending = false;
  double? _viewportHeight;
  double? _materialTopPadding;
  Offset? _layoutVisibility;

  /// The [LyricsRoomAbove] of the last build.
  double _roomAbove = 0;
  late final AnimationController _rowReveal =
      AnimationController(vsync: this, duration: _lineEmphasis)
        ..addListener(_refreshExtents)
        ..addStatusListener(_revealStatusChanged);
  // Rows are rebuilt only when their inputs change. A reveal tick moves row
  // extents and the rows being revealed, which listen to it themselves.
  bool _rowsDirty = true;
  bool _emphasisChanged = false;
  // A waiting lead depends only on its ink and distance from focus until
  // a shared input changes. Keep no widget references off screen.
  final _restingRows = <int, (bool, double)>{};
  int _rowsRevision = 0;
  Object? _rowInputs;
  List<double> _revealFrom = [];
  List<double> _revealTo = [];
  late List<int> _conditionalLines;
  _LyricExtentSnapshot? _targetLineExtents;
  _LyricExtentGeometry? _extentGeometry;
  Object? _extentGeometryKey;
  bool _preserveRevealAnchor = false;
  late final AnimationController _scrollMotion = AnimationController(
    vsync: this,
    duration: LyricScrollMotion.duration,
    value: 1,
  );
  bool _animateRows = true;
  bool _motionReduced = false;
  _LyricSeek? _seekMotion;
  // The list has already rebuilt for the active line when its post-frame
  // measurement arrives. Only the translations need that new distance.
  final _staggerTarget = ValueNotifier((
    focus: 0,
    distance: 0.0,
    revision: 0,
    previous: 1.0,
  ));

  void _stopScrollMotion() {
    if (!_scrollMotion.isAnimating && _scrollMotion.value == 1) return;
    _scrollMotion.stop();
    _scrollMotion.value = 1;
  }

  void _takeOverScrollMotion() {
    final target = _staggerTarget.value;
    if (!_scrollMotion.isAnimating || target.distance == 0) return;
    if (context.isMornye || _motionReduced) {
      _stopScrollMotion();
      return;
    }
    // Carry each row's current offset into a move with no new stagger.
    // The finger controls the list immediately as the offsets settle.
    _startScrollMotion(target.focus, 0, _lineEmphasis);
  }

  void _startScrollMotion(int row, double distance, Duration duration) {
    _staggerTarget.value = (
      focus: row,
      distance: distance,
      revision: _staggerTarget.value.revision + 1,
      previous: _scrollMotion.value,
    );
    _scrollMotion
      ..duration = duration
      ..forward(from: 0);
  }

  @override
  void setState(VoidCallback fn) {
    _rowsDirty = true;
    super.setState(fn);
  }

  /// A reveal tick or a batch of measurements can move the rows without
  /// changing their contents. Rebuild the list shell and keep the rows.
  void _refreshExtents() {
    if (mounted) super.setState(() {});
  }

  void _revealStatusChanged(AnimationStatus status) {
    if (mounted && status.isCompleted) setState(() {});
  }

  List<double> get _rowVisibility {
    final progress = Curves.easeInOutCubic.transform(_rowReveal.value);
    if (progress == 1 || identical(_revealFrom, _revealTo)) return _revealTo;
    return _LyricRowVisibility(_revealFrom, _revealTo, progress);
  }

  void _updateRowVisibility({bool immediate = false, bool sameFocus = false}) {
    _emphasisChanged = true;
    _preserveRevealAnchor = sameFocus;
    double visibility(int index) {
      final line = _lines[index];
      if (line.text.isEmpty) return _activeLines.contains(index) ? 1.0 : 0.0;
      // Backing vocals come in with their lead, ready to be read.
      return index <= _active || _displayLayout.leadForLine[index] <= _active
          ? 1.0
          : 0.0;
    }

    final snap = immediate || _motionReduced;
    // Only gaps and backing vocals change visibility as playback advances.
    // Keep the existing extents and list between those changes.
    if (!_conditionalLines.any((i) => visibility(i) != _revealTo[i])) {
      if (snap) {
        _rowReveal.stop();
        _revealFrom = _revealTo;
      }
      return;
    }
    final target = List<double>.filled(_lines.length, 1);
    for (final i in _conditionalLines) {
      target[i] = visibility(i);
    }
    if (snap) {
      _rowReveal.stop();
      _revealFrom = target;
      _revealTo = target;
      return;
    }
    _revealFrom = List.of(_rowVisibility);
    _revealTo = target;
    _rowReveal
      ..duration = _hurried(_lineEmphasis)
      ..forward(from: 0);
  }

  // The header stays fixed when controls collapse. Anchor lyrics to it, not
  // to a fraction of the growing viewport, including during the transition.
  double get _focusInset =>
      _roomAbove + (MediaQuery.sizeOf(context).height * 0.06).clamp(16.0, 48.0);

  /// Centre the lyric below the header.
  double? _lineOffset(int index) {
    final box = _lineKeys[index]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final viewport = RenderAbstractViewport.of(box);
    final height = _scroll.position.viewportDimension;
    final free = height - box.size.height;
    final alignment = free <= 0 ? 0.5 : 0.5 + _roomAbove / (2 * free);
    return viewport.getOffsetToReveal(box, alignment).offset;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenOffset();
    _resetLineKeys();
    widget.seekPreview.addListener(_previewChanged);
    // Cupertino keeps a fixed design tier. Its Lyrics switch can change
    // without an inherited motion or device change.
    ref.listenManual(
      chosenMotionTierProvider(
        MotionArea.lyrics,
      ).select((tier) => tier == MaterialMotionTier.low),
      (_, _) => setState(_syncMotion),
    );
  }

  /// Follows the offset of [SyncedLyricsView.songKey]; a change re-times the
  /// lines at once.
  void _listenOffset() {
    _offsetSubscription?.close();
    _offsetSubscription = ref.listenManual<int>(
      lyricsOffsetMsForSongProvider(widget.songKey),
      (previous, next) => _setOffset(next),
    );
    _offset = Duration(milliseconds: _offsetSubscription!.read());
  }

  void _setOffset(int offsetMs) {
    final offset = Duration(milliseconds: offsetMs);
    if (offset == _offset) return;
    setState(() {
      _offset = offset;
      _resetLineKeys(rowsBeforeRetiming: _lines.length);
    });
    _syncPositionSubscription(resetUserScroll: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _displayLead = lyricsDisplayLead(
      displayOf(View.maybeOf(context))?.refreshRate,
    );
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncMotion();
    // Appearance can rebuild when transport controls fade. Keep the existing
    // subscription and the user's scroll ownership on an active page.
    if ((_positionSubscription != null) != _visible) {
      _syncPositionSubscription(resetUserScroll: false);
    }
  }

  void _syncMotion() {
    _rowsDirty = true;
    final wasReduced = _motionReduced;
    // Automatic savings still ease a line into focus on a slow phone.
    // An explicit opt-out, like system reduced motion, lands it directly.
    _motionReduced =
        MaterialMotionScope.reduced(context) ||
        ref.read(chosenMotionTierProvider(MotionArea.lyrics)) ==
            MaterialMotionTier.low;
    final motion = !_motionReduced;
    _easedLineChanges = context.isMornye && motion;
    final wasAnimating = _animateRows;
    _animateRows =
        motion &&
        (context.isMornye ||
            MaterialMotionScope.of(
              context,
              MotionArea.lyrics,
            ).atLeast(MaterialMotionTier.mid));
    if ((wasAnimating != _animateRows || wasReduced != _motionReduced) &&
        _positionSubscription != null &&
        _wordTimed) {
      // Changing the switcher or motion policy remounts the word sweep.
      _activeTransitionPosition = _displayPosition - _lead;
    }
    if (!_animateRows) _stopScrollMotion();
    if (wasReduced == _motionReduced ||
        !_visible ||
        _positionSubscription == null) {
      return;
    }
    if (_motionReduced) {
      _updateRowVisibility(immediate: true);
      if (!_userScrolling) _queueAutoScroll(immediate: true);
    }
    // Anticipation is only needed while easing line-by-line lyrics.
    if (context.isMornye && !_wordTimed) {
      _scheduleNextLine(_steady(_displayPosition));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Focus moving between windows keeps the lyrics running as they are.
    if ((_positionSubscription != null) != _visible) {
      _syncPositionSubscription(resetUserScroll: false);
    }
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A parent rebuild with the same inputs leaves the rows as they are. A
    // row's long press reads the current callback when it fires.
    if (oldWidget.colorScheme != widget.colorScheme ||
        oldWidget.isActive != widget.isActive ||
        oldWidget.animateWords != widget.animateWords ||
        oldWidget.showPronunciation != widget.showPronunciation ||
        oldWidget.showTranslation != widget.showTranslation ||
        oldWidget.seekPreview != widget.seekPreview ||
        (oldWidget.onLongPressLine == null) !=
            (widget.onLongPressLine == null) ||
        oldWidget.credits?.writers != widget.credits?.writers ||
        oldWidget.credits?.provider != widget.credits?.provider ||
        (oldWidget.credits == null) != (widget.credits == null)) {
      _rowsDirty = true;
    }
    if (oldWidget.seekPreview != widget.seekPreview) {
      oldWidget.seekPreview.removeListener(_previewChanged);
      widget.seekPreview.addListener(_previewChanged);
    }
    final sameSong = oldWidget.songKey == widget.songKey;
    if (!sameSong) _listenOffset();
    final newLines = !sameSong || oldWidget.lyrics != widget.lyrics;
    final previousStarts = _timeline.starts;
    if (newLines) _resetLineKeys(sameSong: sameSong);
    if (oldWidget.showPronunciation != widget.showPronunciation ||
        oldWidget.showTranslation != widget.showTranslation) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _visible && !_userScrolling && _scroll.hasClients) {
          // Cancel a pending line-scroll once, then let layout preserve the
          // current anchor throughout the supplement animation.
          _scroll.jumpTo(_scroll.offset);
        }
      });
    }
    final activationChanged = oldWidget.isActive != widget.isActive;
    if (activationChanged || newLines) {
      // An arriving translation replaces the lyrics of the same song.
      // Keep the drag on its existing rows until the listener lets go.
      _syncPositionSubscription(
        resetUserScroll:
            activationChanged ||
            !sameSong ||
            (_userScrolling && !listEquals(previousStarts, _timeline.starts)),
      );
    }
  }

  void _resetLineKeys({bool sameSong = true, int? rowsBeforeRetiming}) {
    _rowsDirty = true;
    // Even a hidden page can lay out again before it next reads playback.
    _active = _focus = -1;
    _activeLines = {};
    _stopScrollMotion();
    _measurementTimer?.cancel();
    _measurementTimer = null;
    _measurementPainter?.dispose();
    _measurementPainter = null;
    _measureRow = null;
    _unmeasuredRows.clear();
    _changedMeasurementRows.clear();
    _hasStarted = false;
    _lineExtents = null;
    _lineLayoutKey = null;
    _lines = lyricsWithDisplayEnds(
      lyricsTimelineWithGaps(lyricsShiftedBy(widget.lyrics.lines, _offset)),
    );
    _lineDirections = lyricLineDirections(_lines.map((line) => line.text));
    _wordTimed = _lines.any(
      (line) => line.hasWordTiming || line.romanizationWords.isNotEmpty,
    );
    _sungStarts = [for (final line in _lines) line.time];
    if (_wordTimed) _lines = lyricsStartedAhead(_lines);
    _timeline = LyricTimelineIndex(_lines);
    _rowReveal.stop();
    _conditionalLines = [
      for (var i = 0; i < _lines.length; i++)
        if (_lines[i].isBackground || _lines[i].text.isEmpty) i,
    ];
    _revealFrom = _revealTo = List<double>.filled(_lines.length, 1);
    for (final i in _conditionalLines) {
      _revealTo[i] = 0;
    }
    _targetLineExtents = null;
    _extentGeometry = null;
    _extentGeometryKey = null;
    _displayLayout = LyricDisplayLayout(_lines);
    final anchor = _materialAnchor;
    if (anchor != null && rowsBeforeRetiming != null && _lines.isNotEmpty) {
      // Retiming can add or remove a countdown near the start. Keep the
      // scroll origin on the same lyric, including at the end of a song.
      final shift = _lines.length - rowsBeforeRetiming;
      _materialAnchor = (
        key: anchor.key,
        row: (anchor.row + shift).clamp(0, _lines.length - 1),
      );
    } else if (!sameSong || (anchor?.row ?? 0) >= _lines.length) {
      _materialAnchor = null;
    }
    _pendingAnchor = null;
    _lineKeys.clear();
  }

  void _syncPositionSubscription({required bool resetUserScroll}) {
    _rowsDirty = true;
    _positionSubscription?.close();
    _playingSubscription?.close();
    _loadingSubscription?.close();
    _lineBoundaryTimer?.cancel();
    _positionSubscription = null;
    _playingSubscription = null;
    _loadingSubscription = null;
    _userScrollIdleTimer?.cancel();
    if (resetUserScroll) _userScrolling = false;
    if (!_visible) {
      _scrollRequest++;
      _measurementTimer?.cancel();
      _measurementTimer = null;
      _stopScrollMotion();
      _rowReveal.stop();
      return;
    }
    if (_userScrolling &&
        !_scroll.positions.any(
          (position) => position.isScrollingNotifier.value,
        )) {
      _scheduleUserScrollReturn();
    }
    _scheduleLineMeasurements();

    _playing = ref.read(playbackPlayingProvider);
    _loading = ref.read(playbackLoadingProvider);
    _shownPosition = null;
    final position = _steady(_displayPosition);
    _active = _activeIndexAt(position);
    _activeLines = _timeline.activeIndices(position, _active);
    _focus = _focusFor(_active, _activeLines, position);
    _updateRowVisibility(immediate: true);
    _activeTransitionPosition = position - _lead;
    // Only before the first layout: a list already on screen keeps its
    // lines while it moves.
    _awaitingFirstScroll = !_scroll.hasClients && _focus >= 0;
    _queueAutoScroll(immediate: true);
    _scheduleNextLine(position);
    _positionSubscription = ref.listenManual<Duration>(
      playbackPositionProvider,
      (previous, next) {
        if (widget.seekPreview.value != null) return;
        final shown = _steady(next + _lead);
        final active = _steadyActiveIndex(_activeIndexAt(shown), shown);
        _setActiveLine(active, position: shown);
        _scheduleNextLine(shown);
      },
    );
    _playingSubscription = ref.listenManual<bool>(playbackPlayingProvider, (
      previous,
      next,
    ) {
      _playing = next;
      final position = _steady(_displayPosition);
      _setActiveLine(_activeIndexAt(position), position: position);
      _scheduleNextLine(position);
    });
    _loadingSubscription = ref.listenManual<bool>(playbackLoadingProvider, (
      previous,
      next,
    ) {
      _loading = next;
      final position = _steady(_displayPosition);
      _setActiveLine(_activeIndexAt(position), position: position);
      _scheduleNextLine(position);
    });
  }

  // Subscription, new focus and viewport changes can all request the same
  // scroll before layout. Only the latest line should move the viewport.
  void _queueAutoScroll({bool immediate = false}) {
    _scrollRequest++;
    _snapToFocus |= immediate;
    // Keep unchanged snapshots, but don't capture new ones for lines
    // about to leave the viewport during a fast scrub.
    _previewMoving =
        !_snapToFocus && _easedLineChanges && widget.seekPreview.value != null;
    if (_scrollQueued) return;
    _scrollQueued = true;
    Future<void> move(Duration _) async {
      _scrollQueued = false;
      final snap = _snapToFocus;
      _snapToFocus = false;
      if (!mounted || !_visible) return;
      final request = _scrollRequest;
      await _maybeAutoScroll(_active, request, immediate: snap);
      if (mounted &&
          request == _scrollRequest &&
          (_awaitingFirstScroll || _previewMoving)) {
        setState(() {
          _awaitingFirstScroll = false;
          _previewMoving = false;
        });
      }
    }

    // A slider can cross a line on every frame. A scroll started after
    // layout would spend its next tick at zero, then be replaced. Start
    // on vsync once the viewport is stable, following the row as it opens.
    final binding = WidgetsBinding.instance;
    if (!immediate && widget.seekPreview.value != null && !_motionReduced) {
      binding.scheduleFrameCallback((frame) {
        if (!mounted) return;
        if (!_snapToFocus &&
            widget.seekPreview.value != null &&
            _scroll.hasClients &&
            _scroll.position.haveDimensions) {
          unawaited(move(frame));
        } else {
          binding.addPostFrameCallback(move);
        }
      });
    } else {
      binding
        ..addPostFrameCallback(move)
        ..ensureVisualUpdate();
    }
  }

  /// Where line [index] is sung in the track, before the lyrics timing
  /// setting moved it, for seeking to it and sharing it.
  Duration _sungTime(int index) {
    final time = _sungStarts[index] - _offset;
    return time < Duration.zero ? Duration.zero : time;
  }

  /// The position lyrics are drawn for: the scrub preview, else the audio
  /// position plus [_lead].
  Duration get _displayPosition =>
      widget.seekPreview.value ??
      (ref.read(playbackStateProvider).value?.position ?? Duration.zero) +
          _lead;

  void _scheduleUserScrollReturn() {
    _userScrollIdleTimer?.cancel();
    if (!_visible) return;
    _userScrollIdleTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || !_visible) return;
      _userScrolling = false;
      _queueAutoScroll();
    });
  }

  void _previewChanged() {
    if (!mounted || !_visible) return;
    final position = _steady(_displayPosition);
    final wasUserScrolling = _userScrolling;
    _userScrolling = false;
    _userScrollIdleTimer?.cancel();
    final active = _activeIndexAt(position);
    if (active == _active && (wasUserScrolling || active < 0)) {
      _queueAutoScroll();
    }
    _setActiveLine(active, position: position);
    _scheduleNextLine(position);
  }

  int _activeIndexAt(Duration position) {
    // Scrubbing is an explicit preview, even at zero or while audio buffers.
    if (widget.seekPreview.value != null) {
      return LyricsParser.activeIndex(_lines, position);
    }
    if (context.isMornye) {
      // Read one transport snapshot: playing/loading derived providers can
      // notify separately during the same playback event.
      final playback = ref.read(playbackStateProvider).value;
      if (playback?.processingState == AudioProcessingState.loading ||
          playback?.processingState == AudioProcessingState.buffering) {
        return -1;
      }
      // [position] is ahead of the audio by the lead.
      _hasStarted =
          _hasStarted ||
          playback?.playing == true ||
          position - _lead > Duration.zero;
      if (!_hasStarted) return -1;
    }
    return LyricsParser.activeIndex(_lines, position);
  }

  /// [active] at [position], keeping the line already shown while playback
  /// advances. The boundary timer moves to a line at its start, and a
  /// position report that arrives late (common over Link) would otherwise
  /// step back to the line before for a moment.
  int _steadyActiveIndex(int active, Duration position) {
    final shown = _active;
    if (!_playing ||
        _loading ||
        shown < 0 ||
        shown >= _timeline.starts.length) {
      return active;
    }
    return steadySyncedLyricsIndex(
      index: active,
      shown: shown,
      shownStart: _timeline.starts[shown],
      position: position,
    );
  }

  /// The scroll anchor for [active]. When the next line starts while the
  /// previous one is still being sung, the view holds on the earlier line
  /// until its timed end, so both stay fully visible instead of the unfinished
  /// one scrolling away. Only the directly preceding lead line can hold.
  int _focusFor(int active, Set<int> activeLines, Duration position) {
    if (active < 0) return -1;
    final focus = _displayLayout.focusForLine[active];
    final start = _lines[focus].time;
    for (var i = focus - 1; i >= 0; i--) {
      final line = _lines[i];
      if (line.isBackground || line.time >= start) continue;
      if (line.text.isEmpty) return focus;
      final end = line.end;
      final held = _displayLayout.focusForLine[i];
      return activeLines.contains(i) && end != null && end > position
          ? held
          : focus;
    }
    return focus;
  }

  void _setActiveLine(int active, {required Duration position}) {
    if (!mounted) return;
    final activeLines = _timeline.activeIndices(position, active);
    final indexChanged = active != _active;
    final previousFocus = _focus;
    // A seek can report more than once before its row first mounts. Keep
    // the latest audio time for that sweep without rebuilding the list.
    if (_wordTimed) _activeTransitionPosition = position - _lead;
    if (!indexChanged &&
        activeLines.length == _activeLines.length &&
        activeLines.containsAll(_activeLines)) {
      return;
    }
    final focus = _focusFor(active, activeLines, position);
    if (focus != previousFocus) _pace = _paceOf(focus);
    super.setState(() {
      _active = active;
      _activeLines = activeLines;
      _focus = focus;
      _updateRowVisibility(sameFocus: focus >= 0 && focus == previousFocus);
    });
    if (focus != previousFocus) _queueAutoScroll();
  }

  /// The pace of the move to [focus], from the time until the next one.
  double _paceOf(int focus) {
    final speed = _speed;
    if (focus < 0 || speed == 0) return 1;
    final start = _lines[focus].time;
    for (var i = focus + 1; i < _lines.length; i++) {
      final line = _lines[i];
      if (!line.isBackground && line.time > start) {
        return lyricLinePace((line.time - start) * (1 / speed));
      }
    }
    return 1;
  }

  void _scheduleNextLine(Duration position) {
    _lineBoundaryTimer?.cancel();
    if (!_visible ||
        !_playing ||
        _loading ||
        widget.seekPreview.value != null) {
      return;
    }

    final lines = _lines;
    final dueIndex = syncedLyricsDueLineIndex(
      lineStarts: _timeline.starts,
      currentIndex: _active,
      position: position,
    );
    _setActiveLine(dueIndex, position: position);

    final nextIndex = dueIndex + 1;
    Duration? nextBoundary = nextIndex < lines.length
        ? lines[nextIndex].time
        : null;
    for (final index in _activeLines) {
      final end = lines[index].end;
      if ((index != dueIndex ||
              lines[index].voice != null ||
              lines[index].isBackground) &&
          end != null &&
          end > position &&
          (nextBoundary == null || end < nextBoundary)) {
        nextBoundary = end;
      }
    }
    if (nextBoundary == null) return;
    final boundary = nextBoundary;
    // A held position is ahead of the audio, which has that much further
    // to go to the boundary.
    final remaining = boundary - position + _heldAhead;
    final speed = ref.read(playbackStateProvider).value?.speed ?? 1.0;
    final delay = speed.isFinite && speed > 0
        ? Duration(microseconds: (remaining.inMicroseconds / speed).ceil())
        : remaining;
    _lineBoundaryTimer = Timer(delay, () {
      if (!mounted || !_visible || !_playing || _loading) return;
      // A delayed callback must catch up to the audio clock, rather than
      // treating its scheduled boundary as the current playback position.
      _scheduleNextLine(_steady(_displayPosition));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.seekPreview.removeListener(_previewChanged);
    _positionSubscription?.close();
    _playingSubscription?.close();
    _loadingSubscription?.close();
    _offsetSubscription?.close();
    _lineBoundaryTimer?.cancel();
    _userScrollIdleTimer?.cancel();
    _measurementTimer?.cancel();
    _measurementPainter?.dispose();
    _scroll.dispose();
    _rowReveal.dispose();
    _staggerTarget.dispose();
    _scrollMotion.dispose();
    super.dispose();
  }

  void _measureMornyeLines(BuildContext context, double width) {
    final style = _primaryLyricStyle(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final key = (width, style, scaler, direction, locale);
    if (_lineLayoutKey == key) {
      _measureVisibleRows();
      _scheduleLineMeasurements();
      return;
    }
    _lineLayoutKey = key;
    _rowsDirty = true;
    _measurementTimer?.cancel();
    _measurementTimer = null;
    _measurementPainter?.dispose();
    final painter = _measurementPainter = TextPainter(
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
    );
    _lineMeasurements = List.filled(_lines.length, (
      _estimatedLyricExtent,
      0.0,
      0.0,
    ));
    _pronunciationLayouts = List.filled(_lines.length, null);
    _unmeasuredRows
      ..clear()
      ..addAll(Iterable.generate(_lines.length));
    _changedMeasurementRows.clear();
    _measurementRevision++;
    _measureRow = (row) {
      if (!_unmeasuredRows.remove(row)) return;
      _changedMeasurementRows.add(row);
      final index = _displayLayout.lineOrder[row];
      final line = _lines[index];
      if (line.text.isEmpty) {
        _lineMeasurements[row] = (56, 0, 0);
        _measurementRevision++;
        return;
      }
      final lineDirection = _lineDirections[index] ?? direction;
      painter.textDirection = lineDirection;
      painter.text = TextSpan(
        text: line.text,
        style: _primaryLyricStyle(context, background: line.isBackground),
      );
      painter.layout(maxWidth: width);
      final padding = _linePadding(index).vertical;
      var height = painter.height + padding;
      var pronunciationHeight = 0.0;
      var translationHeight = 0.0;
      LyricPronunciationLayout? pronunciationLayout;
      for (final (text, style, _, translation) in _lyricSupplements(
        context,
        line,
      )) {
        painter.textDirection = strongTextDirection(text) ?? lineDirection;
        painter.text = TextSpan(text: text, style: style);
        painter.layout(maxWidth: width);
        if (translation) {
          translationHeight = 6 + painter.height;
        } else {
          pronunciationHeight = 6 + painter.height;
          final aligned = LyricPronunciationLayout.measure(
            line: line,
            primaryStyle: _primaryLyricStyle(
              context,
              background: line.isBackground,
            ),
            pronunciationStyle: style,
            maxWidth: width,
            textScaler: scaler,
            textDirection: lineDirection,
            locale: locale,
          );
          if (aligned != null) {
            pronunciationLayout = aligned;
            height = aligned.primaryHeight + padding;
            pronunciationHeight = aligned.pronunciationHeight;
          }
        }
      }
      _lineMeasurements[row] = (height, pronunciationHeight, translationHeight);
      _pronunciationLayouts[index] = pronunciationLayout;
      // A fast scroll can build a row before its phrase alignment is ready.
      // A new alignment changes the row's contents as well as its height.
      if (pronunciationLayout != null &&
          _lineKeys[index]?.currentContext != null) {
        _rowsDirty = true;
      }
      _measurementRevision++;
    };
    if (_lines.length <= 128) {
      while (_unmeasuredRows.isNotEmpty) {
        _measureRow!(_unmeasuredRows.first);
      }
    } else {
      _measureVisibleRows();
    }
    _scheduleLineMeasurements();
  }

  void _measureVisibleRows() {
    final measure = _measureRow;
    if (measure == null || _unmeasuredRows.isEmpty) return;
    final extents = _lineExtents;
    final anchor = _scroll.hasClients && extents != null
        ? _rowAtScrollOffset(extents, _scroll.offset)
        : _focus < 0
        ? 0
        : _displayLayout.rowForLine[_focus];
    // Exact geometry for the viewport and a small overscan. The rest is
    // prepared in bounded idle batches, including hidden supplements.
    final first = (anchor - 4).clamp(0, _lines.length);
    final last = (anchor + 28).clamp(0, _lines.length);
    for (var row = first; row < last; row++) {
      measure(row);
    }
  }

  void _scheduleLineMeasurements() {
    if (!_visible || _measurementTimer != null || _unmeasuredRows.isEmpty) {
      return;
    }
    _measurementTimer = Timer(const Duration(milliseconds: 16), () {
      _measurementTimer = null;
      if (!mounted || !_visible || _unmeasuredRows.isEmpty) return;
      if ((_scroll.hasClients && _scroll.position.isScrollingNotifier.value) ||
          _rowReveal.isAnimating ||
          _scrollMotion.isAnimating) {
        _scheduleLineMeasurements();
        return;
      }
      final budget = Stopwatch()..start();
      var measured = 0;
      while (_unmeasuredRows.isNotEmpty &&
          measured < 32 &&
          (measured == 0 || budget.elapsedMicroseconds < 2000)) {
        _measureRow!(_unmeasuredRows.first);
        measured++;
      }
      _refreshExtents();
      _scheduleLineMeasurements();
    });
  }

  void _scheduleVisibleMeasurements(double offset) {
    final extents = _lineExtents;
    if (_unmeasuredRows.isEmpty ||
        extents == null ||
        _measurementFramePending ||
        !_visible) {
      return;
    }
    final first = _rowAtScrollOffset(extents, offset);
    final last = (first + 28).clamp(0, _lines.length);
    if (!Iterable.generate(
      last - first,
      (index) => first + index,
    ).any(_unmeasuredRows.contains)) {
      return;
    }
    _measurementFramePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementFramePending = false;
      if (mounted && _visible) _refreshExtents();
    });
  }

  int _rowAtScrollOffset(_LyricExtentSnapshot extents, double offset) =>
      extents.rowAtOffset((offset - _focusInset).clamp(0.0, double.infinity));

  bool _canContinueScroll(int index, int request) =>
      mounted &&
      request == _scrollRequest &&
      _visible &&
      !_userScrolling &&
      _scroll.hasClients &&
      index < _lines.length &&
      (_active < 0 || index == _focus);

  // Material rows wrap freely. An absolute estimate measured from the start
  // drifts further away with every wrapped or translated line.
  (int, double)? _nearestRow(int row) {
    final order = _displayLayout.lineOrder;
    double? offsetAt(int at) {
      if (at < 0 || at >= order.length) return null;
      final offset = _lineOffset(order[at]);
      if (offset == null) return null;
      // A viewport may retain the first child of the opposite sliver
      // after a long manual scroll. It can be screens away from the user.
      final pos = _scroll.position;
      if (_materialAnchor != null &&
          (offset - pos.pixels).abs() > 2 * pos.viewportDimension) {
        return null;
      }
      return offset;
    }

    if (offsetAt(row) case final here?) return (row, here);
    for (var i = 1; i <= _nearbyRows; i++) {
      if (offsetAt(row - i) case final before?) return (row - i, before);
      if (offsetAt(row + i) case final after?) return (row + i, after);
    }
    return null;
  }

  /// Whether [line] is a countdown that playback has just sung past on its
  /// way to [next], rather than one a seek left behind.
  bool _ranOutBefore(int line, int next) {
    final end = _lines[line].end;
    if (_lines[line].text.isNotEmpty || _revealTo[line] != 0 || end == null) {
      return false;
    }
    final since = _lines[next].time - end;
    return since >= Duration.zero && since < const Duration(seconds: 1);
  }

  /// The height [line] takes up now; nothing while its row is not built.
  double _rowHeight(int line) {
    final box = _lineKeys[line]?.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.size.height
        : 0;
  }

  // This request can itself arrive at the end of a frame. A shared
  // endOfFrame future could complete before the replacement list lays out.
  Future<void> _afterLayout() {
    final ready = Completer<void>();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => ready.complete())
      ..ensureVisualUpdate();
    return ready.future;
  }

  // A long jump on a SliverList lays out all intervening rows. Start at
  // the destination instead, growing lazily in both directions.
  Future<void> _startAtRow(int row, int index, int request) async {
    _stopScrollMotion();
    setState(() => _pendingAnchor = (request: request, row: row));
    await _afterLayout();
    if (!_canContinueScroll(index, request)) return;
    if (_lineOffset(index) case final offset?) {
      await _scroll.position.moveTo(offset);
    }
  }

  Future<void> _maybeAutoScroll(
    int index,
    int request, {
    required bool immediate,
  }) async {
    // A short intro may have no countdown row. Still return to the first
    // upcoming lyric when the user scrubs back before any vocals.
    final mornye = context.isMornye;
    if (index < 0 && (!mornye || widget.seekPreview.value != null)) index = 0;
    if (!_visible ||
        _userScrolling ||
        index < 0 ||
        index >= _lines.length ||
        !_scroll.hasClients ||
        !_scroll.position.haveDimensions) {
      return;
    }
    index = index == _active && _focus >= 0
        ? _focus
        : _displayLayout.focusForLine[index];
    final row = _displayLayout.rowForLine[index];
    final seeking = widget.seekPreview.value != null;
    final duration = immediate || _motionReduced
        ? Duration.zero
        : seeking
        ? const Duration(milliseconds: 220)
        : LyricScrollMotion.scrollDuration * _pace;
    // Scrubbing follows the finger quickly; playback eases between lines.
    final curve = seeking ? Curves.easeOutCubic : LyricScrollMotion.scrollCurve;
    if (duration == Duration.zero) _stopScrollMotion();
    final extents = mornye ? _targetLineExtents : null;
    final nearest = extents != null && row < extents.length
        ? (row, extents.offsetForRow(row))
        : _nearestRow(row);
    // Keep the lead steady as backing rows expand. On the upper sliver its
    // own backing part pushes it up. A seek can also pass a backing part or
    // countdown still changing size.
    final origin = _materialAnchor?.row ?? 0;
    bool movesLead(int line) {
      final at = _displayLayout.rowForLine[line];
      if (row < origin) return at > row && at < origin;
      return at >= origin &&
          at < row &&
          _rowReveal.isAnimating &&
          _revealFrom[line] != _revealTo[line];
    }

    // A countdown that has just run out closes while the view scrolls. Aim
    // for where the line below it comes to rest, as Mornye's extents do.
    var closing = 0.0;
    final position = _scroll.position;
    final follow =
        seeking && duration != Duration.zero && _rowReveal.isAnimating;
    if (!mornye && (nearest == null || !follow)) {
      final moving = row == origin
          ? const <int>[]
          : _conditionalLines.where(movesLead).toList();
      final glides =
          !seeking &&
          duration != Duration.zero &&
          nearest?.$1 == row &&
          moving.every((line) => _ranOutBefore(line, index));
      if (nearest == null || (moving.isNotEmpty && !glides)) {
        return _startAtRow(row, index, request);
      }
      for (final line in moving) {
        closing += _rowHeight(line);
      }
    }
    final target = switch (nearest) {
      (final at, final offset) when at == row => offset - closing,
      _ when row == 0 && _materialAnchor == null => position.minScrollExtent,
      (final at, final offset) => offset + (row - at) * _estimatedLyricExtent,
      null => syncedLyricsEstimatedOffset(
        index: row,
        estimatedLineExtent: _estimatedLyricExtent,
      ),
    };
    final clamped = target.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (follow && position is ScrollPositionWithSingleContext) {
      // The target can be beyond the current scroll range. Follow it
      // while the list grows. Cupertino keeps the lead in place at layout.
      // Material follows the mounted row until its last echo has opened.
      _takeOverScrollMotion();
      _preserveRevealAnchor = true;
      final remaining = _rowReveal.duration! * (1 - _rowReveal.value);
      final hold = !mornye && remaining > duration;
      final seek = _seekMotion = _LyricSeek(
        position,
        duration: hold ? remaining : duration,
        curve: hold
            ? Interval(
                0,
                duration.inMicroseconds / remaining.inMicroseconds,
                curve: curve,
              )
            : curve,
        target: () {
          if (!mornye) {
            return (_lineOffset(index) ?? target).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            );
          }
          final rows = _lineExtents;
          return rows == null || row >= rows.length
              ? position.pixels
              : rows.offsetForRow(row);
        },
      );
      position.beginActivity(seek);
      await seek.done;
      if (_seekMotion == seek) _seekMotion = null;
    } else if (duration == Duration.zero || clamped == position.pixels) {
      // Even when the desired pixels coincide, a previous animation can
      // still be waiting for its first tick.
      if (clamped != position.pixels || position.isScrollingNotifier.value) {
        _scroll.jumpTo(clamped);
      }
    } else {
      final distance = clamped - position.pixels;
      if (seeking) {
        _takeOverScrollMotion();
      } else if (_animateRows && distance.abs() >= 0.5) {
        _startScrollMotion(row, distance, LyricScrollMotion.duration * _pace);
      } else {
        _stopScrollMotion();
      }
      await _scroll.animateTo(clamped, duration: duration, curve: curve);
    }
    // A Material seek reads the previous layout in its last tick. Check
    // once more after the last backing row has its final height.
    if (nearest?.$1 == row && (!follow || mornye)) return;
    if (!_canContinueScroll(index, request)) return;
    await _afterLayout();
    if (!_canContinueScroll(index, request)) return;
    final offset = _lineOffset(index);
    // Extra lines of text can put even a nearby row many viewports
    // beyond the estimate. Correct once instead of stepping through them.
    if (offset == null && !mornye) {
      return _startAtRow(row, index, request);
    }
    if (offset != null && (offset - _scroll.offset).abs() > 0.01) {
      await _scroll.position.moveTo(
        offset,
        duration: duration == Duration.zero
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _roomAbove = LyricsRoomAbove.heightOf(context);
    // Watch providers in build() rather than inside TweenAnimationBuilder so
    // animation frames never leak duplicate Riverpod .select() subscriptions.
    final loading = _visible
        ? ref.watch(playbackLoadingProvider)
        : ref.read(playbackLoadingProvider);
    final mornye = context.isMornye;
    final highContrast = MediaQuery.highContrastOf(context);
    final blurStrength = ref.watch(
      themeProvider.select((theme) => theme.lyricsBlur),
    );
    final blurLyrics =
        mornye &&
        !highContrast &&
        blurStrength > 0 &&
        // Defocused lines are filtered on every frame while their focus eases.
        ref.watch(mornyeLiquidGlassProvider);
    // Keep row measurements and opacity in sync even during spring overshoot.
    final supplements = AppMotion.spatialSlow(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.standard,
    );
    return LyricsTextScale(
      child: TweenAnimationBuilder<Offset>(
        tween: Tween(
          end: Offset(
            widget.showPronunciation ? 1 : 0,
            widget.showTranslation ? 1 : 0,
          ),
        ),
        duration: _motionReduced ? Duration.zero : supplements.duration,
        curve: supplements.curve,
        builder: (context, visibility, _) => _buildLyrics(
          context,
          Offset(visibility.dx.clamp(0, 1), visibility.dy.clamp(0, 1)),
          loading: loading,
          mornye: mornye,
          highContrast: highContrast,
          blurStrength: blurStrength,
          blurLyrics: blurLyrics,
        ),
      ),
    );
  }

  Widget _buildLyrics(
    BuildContext context,
    Offset visibility, {
    required bool loading,
    required bool mornye,
    required bool highContrast,
    required double blurStrength,
    required bool blurLyrics,
  }) {
    final lines = _lines;
    final active = _active;
    final rowVisibility = _rowVisibility;
    // Line emphasis eases over most of the scroll, so the new line brightens
    // as it arrives instead of switching ahead of the movement.
    final motion = _motionReduced ? Duration.zero : _hurried(_lineEmphasis);

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth != 0 ||
            notification.metrics.axis != Axis.vertical) {
          return false;
        }
        if (notification is ScrollUpdateNotification) {
          _scheduleVisibleMeasurements(notification.metrics.pixels);
        }
        final finger = switch (notification) {
          ScrollStartNotification() => notification.dragDetails?.localPosition,
          ScrollUpdateNotification() => notification.dragDetails?.localPosition,
          _ => null,
        };
        if (finger != null ||
            (notification is UserScrollNotification &&
                notification.direction != ScrollDirection.idle)) {
          _takeOverScrollMotion();
          _userScrolling = true;
          // Hold the row under the finger, even as earlier backing rows
          // finish opening. Keyboard and wheel input keep the top anchor.
          if (finger != null) _dragY = finger.dy;
          _userScrollIdleTimer?.cancel();
        } else if (notification is ScrollEndNotification && _userScrolling) {
          _dragY = 0;
          // Start the return-to-playback timeout only after the drag and its
          // momentum finish. A direction notification is not an idle event:
          // a long drag can keep that direction while controls fade in/out.
          _scheduleUserScrollReturn();
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inset = mornye ? mornyeLyricsContentInset : 24.0;
          final contentWidth = (constraints.maxWidth - inset * 2).clamp(
            0.0,
            double.infinity,
          );
          // Lay out at the existing lyric width, then fit the whole line to
          // the timeline. Scaling text, phrase gaps and supplements together
          // preserves wrapping instead of pushing extra words onto a new row.
          final layoutWidth = (constraints.maxWidth - 48).clamp(
            0.0,
            double.infinity,
          );
          final lyricScale = mornye && layoutWidth > 0
              ? contentWidth / layoutWidth
              : 1.0;
          if (mornye) {
            final previousExtents = _lineExtents;
            final previousScrollAnchor =
                previousExtents != null && _scroll.hasClients
                ? _rowAtScrollOffset(
                    previousExtents,
                    _scroll.offset + (_userScrolling ? _dragY : 0),
                  )
                : 0;
            final focusAnchor = _focus < 0
                ? 0
                : _displayLayout.rowForLine[_focus];
            final previousScrollOffset =
                previousExtents?.offsetForRow(previousScrollAnchor) ?? 0;
            final previousFocusOffset =
                previousExtents?.offsetForRow(focusAnchor) ?? 0;
            _measureMornyeLines(context, layoutWidth);
            // Reuse text measurements; only interpolate row heights as the
            // supplements fade. Scrolling follows the same animation clock.
            final geometryKey = (
              _lineMeasurements,
              lyricScale,
              _revealFrom,
              _revealTo,
            );
            if (_extentGeometryKey != geometryKey) {
              _extentGeometryKey = geometryKey;
              _extentGeometry = _LyricExtentGeometry(
                _lineMeasurements,
                _displayLayout.lineOrder,
                _revealFrom,
                _revealTo,
                (index) => _lines[index].text.isEmpty ? 1.0 : lyricScale,
                (index) => _linePadding(index).vertical,
                _keptGap,
              );
            } else {
              for (final row in _changedMeasurementRows) {
                _extentGeometry!.updateRow(row, _lineMeasurements[row]);
              }
            }
            _changedMeasurementRows.clear();
            _lineExtents = _LyricExtentSnapshot(
              _extentGeometry!,
              visibility,
              Curves.easeInOutCubic.transform(_rowReveal.value),
            );
            _targetLineExtents = _LyricExtentSnapshot(
              _extentGeometry!,
              visibility,
              1,
            );
            if (previousExtents != null &&
                ((_layoutMeasurementRevision != _measurementRevision) ||
                    (_layoutVisibility != null &&
                        _layoutVisibility != visibility) ||
                    ((_preserveRevealAnchor || _userScrolling) &&
                        previousExtents.progress != _lineExtents!.progress)) &&
                previousExtents.length == _lineExtents!.length &&
                _scroll.hasClients) {
              final preserveScroll =
                  _userScrolling ||
                  _layoutMeasurementRevision != _measurementRevision;
              final anchor = preserveScroll
                  ? previousScrollAnchor
                  : focusAnchor;
              final correction =
                  _lineExtents!.offsetForRow(anchor) -
                  (preserveScroll ? previousScrollOffset : previousFocusOffset);
              // Correct before the ListView lays out/paints. A post-frame
              // jump leaves every painted frame one animation step behind.
              if (correction != 0) {
                final progress = preserveScroll
                    ? 1.0
                    : _seekMotion?.progress ?? 1.0;
                _scroll.position.correctBy(correction * progress);
              }
            }
          }
          _layoutVisibility = visibility;
          _layoutMeasurementRevision = _measurementRevision;
          if (_viewportHeight != constraints.maxHeight) {
            _viewportHeight = constraints.maxHeight;
            _queueAutoScroll(immediate: true);
          }
          final centerPadding = syncedLyricsCenterPadding(
            viewportDimension: constraints.maxHeight - _roomAbove,
            estimatedLineExtent: _estimatedLyricExtent,
          );
          final topPadding = mornye ? _focusInset : _roomAbove + centerPadding;
          // Material folds the controls out of the lyric viewport. Keep the
          // line under the finger as the centering space grows or shrinks.
          final previousPadding = _materialTopPadding;
          _materialTopPadding = mornye ? null : topPadding;
          if (!mornye &&
              _userScrolling &&
              previousPadding != null &&
              previousPadding != topPadding &&
              _scroll.hasClients) {
            _scroll.position.correctBy(topPadding - previousPadding);
          }
          // Leave enough trailing space for the final line to reach the same
          // upper focus position as every other line.
          final bottomPadding = !mornye
              ? centerPadding
              : _lineExtents!.isNotEmpty
              ? (constraints.maxHeight - _lineExtents!.last - topPadding).clamp(
                  topPadding,
                  double.infinity,
                )
              : topPadding;
          final ambientDirection = Directionality.of(context);
          final rowInputs = (
            visibility,
            loading,
            mornye,
            highContrast,
            blurStrength,
            blurLyrics,
            motion,
            constraints.maxWidth,
            widget.seekPreview.value != null,
            _previewMoving,
            _visible,
            _rowReveal.isAnimating,
            ambientDirection,
          );
          if (_rowsDirty || rowInputs != _rowInputs) {
            _restingRows.clear();
            _rowsDirty = false;
            _rowInputs = rowInputs;
            _rowsRevision++;
          } else if (_emphasisChanged) {
            _rowsRevision++;
          }
          _emphasisChanged = false;
          final creditsHeight = mornye && widget.credits != null
              ? widget.credits!.heightFor(context, contentWidth)
              : null;
          // A seek can supersede the last one between frames. Keep the
          // current list (and any user drag) until the replacement layout.
          final pending = _pendingAnchor;
          _pendingAnchor = null;
          if (!mornye &&
              pending != null &&
              _canContinueScroll(
                _displayLayout.lineOrder[pending.row],
                pending.request,
              )) {
            _materialAnchor = (key: UniqueKey(), row: pending.row);
            _lineKeys.clear();
          } else if (!mornye &&
              _awaitingFirstScroll &&
              _focus >= 0 &&
              _materialAnchor == null &&
              !_scroll.hasClients) {
            final row = _displayLayout.rowForLine[_focus];
            if (row > _nearbyRows) {
              _materialAnchor = (key: UniqueKey(), row: row);
            }
          }
          final list = _lyricList(
            revision: _rowsRevision,
            controller: _scroll,
            anchor: mornye ? null : _materialAnchor,
            height: constraints.maxHeight,
            extents: mornye ? _lineExtents : null,
            creditsHeight: creditsHeight,
            padding: EdgeInsets.fromLTRB(
              inset,
              topPadding,
              inset,
              bottomPadding,
            ),
            itemCount: lines.length + (widget.credits == null ? 0 : 1),
            itemBuilder: (context, row) {
              if (row == lines.length) {
                return LyricEdgeFade(child: widget.credits!);
              }
              final index = _displayLayout.lineOrder[row];
              final line = lines[index];
              final leadIndex = _displayLayout.leadForLine[index];
              final textAlign = _lyricTextAlign(context, lines[leadIndex]);
              // Each line reads in its own direction: a Latin line in an
              // Arabic song stays left to right, and the reverse.
              final lineDirection = _lineDirections[index] ?? ambientDirection;
              // A row about to open is built now: no later frame of its
              // reveal rebuilds it.
              if (rowVisibility[index] == 0 &&
                  !(_rowReveal.isAnimating && _revealTo[index] != 0)) {
                return SizedBox(key: _keyFor(index), height: _keptGap(index));
              }
              final isActive = _activeLines.contains(index);
              final isPast = index < active;
              var sigma = 0.0;
              if (blurLyrics && !isActive && leadIndex != _focus) {
                final distance = _focus < 0
                    ? 3
                    : (_displayLayout.rowForLine[leadIndex] -
                              _displayLayout.rowForLine[_focus])
                          .abs();
                sigma =
                    blurStrength *
                    (distance == 1
                        ? 2.4
                        : distance == 2
                        ? 3.6
                        : 4.8);
              }
              if (!line.isBackground && line.text.isNotEmpty) {
                if (isActive) {
                  _restingRows.remove(index);
                } else {
                  final emphasis = (!mornye && isPast, sigma);
                  if (_restingRows[index] == emphasis) {
                    final mounted = _lineKeys[index]?.currentWidget;
                    if (mounted != null) return mounted;
                  }
                  _restingRows[index] = emphasis;
                }
              }

              final color = mornye
                  ? _mornyeLyricInk(widget.colorScheme)
                  : isActive
                  ? widget.colorScheme.onSurface
                  : isPast
                  ? widget.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)
                  : widget.colorScheme.onSurfaceVariant.withValues(alpha: 0.8);

              if (line.text.isEmpty) {
                return _revealRow(
                  index,
                  textAlign,
                  lineDirection,
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: context.tokens.lyricsLinePaddingV,
                    ),
                    child: SizedBox(
                      height: 24,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child:
                            isActive &&
                                _visible &&
                                (!loading || widget.seekPreview.value != null)
                            ? ValueListenableBuilder<Duration?>(
                                valueListenable: widget.seekPreview,
                                builder: (context, preview, _) =>
                                    LyricGapIndicator(
                                      key: ValueKey(line.time),
                                      start: line.time,
                                      end: line.end!,
                                      color: color,
                                      position: preview,
                                    ),
                              )
                            : null,
                      ),
                    ),
                  ),
                );
              }

              final hasSweep =
                  line.hasWordTiming || line.romanizationWords.isNotEmpty;
              final timed = isActive && hasSweep;
              Widget content;
              if (timed) {
                // Scrolling can leave the sung line alive in the list cache.
                // Resume from the audio position when it comes back in view.
                content = PlayingInView(
                  child: _WordHighlightedLyricLine(
                    line: line,
                    colorScheme: widget.colorScheme,
                    animate: _visible && widget.animateWords,
                    initialPosition: _activeTransitionPosition,
                    seekPreview: widget.seekPreview,
                    supplementVisibility: visibility,
                    pronunciationLayout: mornye
                        ? _pronunciationLayouts[index]
                        : null,
                    textAlign: textAlign,
                  ),
                );
              } else {
                content = Text(
                  line.text,
                  textAlign: textAlign,
                  style: _primaryLyricStyle(
                    context,
                    background: line.isBackground,
                  ).copyWith(color: color),
                );
                content = _withLyricSupplements(
                  context,
                  line,
                  content,
                  color,
                  direction: lineDirection,
                  visibility: visibility,
                  pronunciationLayout: mornye
                      ? _pronunciationLayouts[index]
                      : null,
                  textAlign: textAlign,
                );
              }
              content = SizedBox(width: double.infinity, child: content);
              // When the next phrase arrives before this line's emphasis
              // settles, keep the sweep and scale but paint the text once.
              final end = line.end;
              final quickPhrase =
                  !mornye && end != null && end - line.time <= _lineEmphasis;
              // Mornye's word-timed line lights up in step with the copy it
              // replaces, whatever the pace of the move.
              final emphasis = mornye && timed && motion > Duration.zero
                  ? LyricArrivalCurve.duration
                  : motion;
              // An existing switcher keeps its outgoing child and its old
              // reverse duration even if the new duration is zero.
              if (_animateRows && hasSweep && !quickPhrase) {
                content = AnimatedSwitcher(
                  // The first word is already being sung as the line appears.
                  duration: timed
                      ? LyricArrivalCurve.copyDuration
                      : const Duration(milliseconds: 320),
                  // The sung copy leaves as the plain one arrives. The plain
                  // one stays longer, while the line is still brightening.
                  reverseDuration: timed
                      ? const Duration(milliseconds: 320)
                      : mornye
                      ? LyricArrivalCurve.duration
                      : const Duration(milliseconds: 260),
                  switchInCurve: LyricHandOverCurve.arrival,
                  switchOutCurve: !mornye
                      ? const LyricHandOverCurve(0.5)
                      : timed
                      ? const LyricHandOverCurve(0.9)
                      : const LyricArrivalCurve(
                          waiting: _mornyeWaitingOpacity,
                          pending: _mornyePendingOpacity,
                        ),
                  transitionBuilder: mornye
                      ? LyricBlur.fadeTransition
                      : AnimatedSwitcher.defaultTransitionBuilder,
                  child: KeyedSubtree(key: ValueKey(timed), child: content),
                );
              }
              if (mornye) {
                final blurContentKey = (
                  index,
                  line.text,
                  line.romanization,
                  line.translation,
                  timed,
                  visibility,
                  layoutWidth,
                  textAlign,
                  lineDirection,
                  _pronunciationLayouts[index],
                  _primaryLyricStyle(context, background: line.isBackground),
                );
                content = TweenAnimationBuilder<double>(
                  tween: Tween(end: sigma),
                  duration: emphasis,
                  // A word-timed line sharpens at once, as it brightens.
                  curve: timed ? Curves.easeOutCubic : Curves.easeInOutCubic,
                  child: content,
                  builder: (context, value, child) => LyricBlur(
                    sigma: value,
                    settled: value == sigma,
                    deferCapture: _previewMoving,
                    contentKey: blurContentKey,
                    child: child!,
                  ),
                );
                content = FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.topStart,
                  child: SizedBox(width: layoutWidth, child: content),
                );
              }

              final translation = LyricScrollTranslation();
              return _revealRow(
                index,
                textAlign,
                lineDirection,
                Padding(
                  padding: _linePadding(
                    index,
                  ).copyWith(bottom: _keptGap(index) > 0 ? 0 : null),
                  child: TvTapTarget(
                    onTap: () => ref
                        .read(musicPlayerControllerProvider)
                        .seek(_sungTime(index)),
                    onLongPress: widget.onLongPressLine == null
                        ? null
                        : () {
                            HapticFeedback.mediumImpact();
                            widget.onLongPressLine!(
                              LyricLine(
                                time: _sungTime(index),
                                text: line.text,
                              ),
                            );
                          },
                    child: _LyricFocusScale(
                      // Focus changes paint scale, never font metrics or
                      // wrapping shared by the plain and word-timed line.
                      scale: isActive ? 1.0 : 0.96,
                      alignment:
                          (textAlign == TextAlign.end
                                  ? AlignmentDirectional.centerEnd
                                  : AlignmentDirectional.centerStart)
                              .resolve(lineDirection),
                      duration: motion,
                      curve: Curves.easeOutCubic,
                      // The fade sits above the scroll motion, whose shape
                      // changes as focus moves, so the fade keeps its state.
                      child: AnimatedOpacity(
                        opacity: mornye
                            ? (isActive || highContrast
                                  ? 1
                                  : _mornyeWaitingOpacity)
                            : (isActive ? 1.0 : (isPast ? 0.55 : 0.85)),
                        duration: emphasis,
                        // A word-timed line brightens at once for the same
                        // reason; other lines brighten as they arrive.
                        curve: timed
                            ? Curves.easeOutCubic
                            : Curves.easeInOutCubic,
                        child: ValueListenableBuilder(
                          valueListenable: _staggerTarget,
                          child: RepaintBoundary(child: content),
                          builder: (context, stagger, child) =>
                              LyricScrollMotion(
                                enabled: _animateRows,
                                progress: _scrollMotion,
                                translation: translation,
                                distance: stagger.distance,
                                rowsAfterFocus: row - stagger.focus,
                                motionRevision: stagger.revision,
                                previousProgress: stagger.previous,
                                child: child!,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
                translation: translation,
              );
            },
          );
          // Laid out but not painted while it finds the playing line.
          return Opacity(opacity: _awaitingFirstScroll ? 0 : 1, child: list);
        },
      ),
    );
  }

  /// [child] and its reveal, laid out in [direction], the line's own.
  Widget _revealRow(
    int index,
    TextAlign align,
    TextDirection direction,
    Padding child, {
    LyricScrollTranslation? translation,
  }) {
    final AlignmentGeometry alignment = align == TextAlign.end
        ? AlignmentDirectional.topEnd
        : align == TextAlign.center
        ? Alignment.topCenter
        : AlignmentDirectional.topStart;
    // A fixed-extent row is already shrinking. Measure its contents at full
    // height so fitting does not scale it twice.
    final fullHeight = OverflowBox(
      minHeight: 0,
      maxHeight: double.infinity,
      fit: OverflowBoxFit.deferToChild,
      alignment: Alignment.topCenter,
      child: child,
    );
    final padding = _lines[index].isBackground || _lines[index].text.isEmpty
        ? EdgeInsets.zero
        : child.padding.resolve(direction);
    return LyricEdgeFade(
      key: _keyFor(index),
      motion: _scrollMotion,
      padding: padding,
      translation: translation,
      child: Directionality(
        textDirection: direction,
        child: !_lines[index].isBackground && _lines[index].text.isNotEmpty
            ? child
            // Only these rows open and close. They follow the reveal clock
            // themselves, so the other rows are not rebuilt on its frames.
            : ListenableBuilder(
                listenable: _rowReveal,
                child: fullHeight,
                builder: (context, fullHeight) {
                  final visibility = _rowVisibility[index];
                  return IgnorePointer(
                    ignoring: visibility < 1,
                    child: _lines[index].isBackground
                        ? Padding(
                            padding: EdgeInsets.only(bottom: _keptGap(index)),
                            child: LyricBackingTransition(
                              visibility: visibility,
                              alignment: alignment,
                              child: fullHeight!,
                            ),
                          )
                        : LyricSupplementTransition(
                            visibility: visibility,
                            alignment: alignment,
                            child: fullHeight!,
                          ),
                  );
                },
              ),
      ),
    );
  }

  EdgeInsets _linePadding(int index) {
    final row = _displayLayout.rowForLine[index];
    final order = _displayLayout.lineOrder;
    final hasBackingBelow =
        row + 1 < order.length &&
        _lines[order[row + 1]].isBackground &&
        _displayLayout.leadForLine[order[row + 1]] ==
            _displayLayout.leadForLine[index];
    return EdgeInsets.only(
      top: _lines[index].isBackground ? 6 : context.tokens.lyricsLinePaddingV,
      bottom: hasBackingBelow ? 0 : context.tokens.lyricsLinePaddingV,
    );
  }

  /// The gap a closed backing row keeps below its lead, which leaves its own
  /// to the row: every line stands as far from the next, sung or not.
  double _keptGap(int index) => _displayLayout.leadForLine[index] == index
      ? 0
      : _linePadding(index).bottom;
}

/// A list whose built rows stay as they are until [revision]
/// changes. Rows that scroll into view are still built on demand.
ScrollView _lyricList({
  required int revision,
  required ScrollController controller,
  required ({Key key, int row})? anchor,
  required double height,
  required _LyricExtentSnapshot? extents,
  required double? creditsHeight,
  required EdgeInsets padding,
  required int itemCount,
  required NullableIndexedWidgetBuilder itemBuilder,
}) {
  if (anchor != null) {
    final start = anchor.row;
    const centre = ValueKey('following');
    return CustomScrollView(
      key: anchor.key,
      controller: controller,
      center: centre,
      // The scroll range always includes zero. Put it at the focus area,
      // so the last line cannot disappear behind the player's header.
      anchor: height > 0 ? (padding.top / height).clamp(0.0, 1.0) : 0,
      semanticChildCount: itemCount,
      paintOrder: SliverPaintOrder.lastIsTop,
      slivers: [
        _AnchoredLyricPadding(
          padding: padding.copyWith(bottom: 0),
          sliver: _EarlierLyrics(
            delegate: _LyricRowsDelegate(
              (context, i) => itemBuilder(context, start - 1 - i),
              childCount: start,
              revision: revision,
              semanticIndexCallback: (_, i) => start - 1 - i,
            ),
          ),
        ),
        _AnchoredLyricPadding(
          key: centre,
          padding: padding.copyWith(top: 0),
          sliver: SliverList(
            delegate: _LyricRowsDelegate(
              (context, i) => itemBuilder(context, start + i),
              childCount: itemCount - start,
              revision: revision,
              semanticIndexOffset: start,
            ),
          ),
        ),
      ],
    );
  }
  final rows = _LyricRowsDelegate(
    itemBuilder,
    childCount: itemCount,
    revision: revision,
  );
  if (extents == null) {
    return ListView.custom(
      controller: controller,
      padding: padding,
      childrenDelegate: rows,
    );
  }
  return _MeasuredLyricList(
    controller: controller,
    padding: padding,
    sliver: _MeasuredLyricSliver(
      delegate: rows,
      extents: extents,
      creditsHeight: creditsHeight,
    ),
  );
}

/// Follows a row whose offset and available scroll range change as backing
/// parts unfold. A real drag or the next preview cancels it like animateTo.
class _LyricSeek extends DrivenScrollActivity {
  _LyricSeek(
    ScrollPositionWithSingleContext super.position, {
    required this.target,
    required super.duration,
    required super.curve,
  }) : start = position.pixels,
       super(from: 0, to: 1, vsync: position.context.vsync);

  final double start;
  final ValueGetter<double> target;
  double progress = 0;

  @override
  bool applyMoveTo(double value) {
    progress = value;
    return super.applyMoveTo(start + (target() - start) * value);
  }
}

/// Flutter's varied-extent list sums every preceding height for each child
/// on every scroll frame. Mornye already keeps those sums for auto-scroll.
class _MeasuredLyricList extends ListView {
  _MeasuredLyricList({
    required super.controller,
    required super.padding,
    required this.sliver,
  }) : super.custom(childrenDelegate: sliver.delegate);

  final _MeasuredLyricSliver sliver;

  @override
  Widget buildChildLayout(BuildContext context) => sliver;
}

class _MeasuredLyricSliver extends SliverVariedExtentList {
  _MeasuredLyricSliver({
    required super.delegate,
    required this.extents,
    required this.creditsHeight,
  }) : super(
         itemExtentBuilder: (index, _) => index < extents.length
             ? extents[index]
             : index == extents.length
             ? creditsHeight
             : null,
       );

  final _LyricExtentSnapshot extents;
  final double? creditsHeight;

  @override
  _RenderMeasuredLyricSliver createRenderObject(BuildContext context) =>
      _RenderMeasuredLyricSliver(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtentBuilder: itemExtentBuilder,
        extents: extents,
        creditsHeight: creditsHeight,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderMeasuredLyricSliver renderObject,
  ) {
    renderObject
      ..extents = extents
      ..creditsHeight = creditsHeight;
    super.updateRenderObject(context, renderObject);
  }
}

class _RenderMeasuredLyricSliver extends RenderSliverVariedExtentList {
  _RenderMeasuredLyricSliver({
    required super.childManager,
    required super.itemExtentBuilder,
    required this.extents,
    required this.creditsHeight,
  });

  _LyricExtentSnapshot extents;
  double? creditsHeight;

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      index <= extents.length ? extents.offsetForRow(index) : _height;

  // Like RenderSliverVariedExtentList, include the line ending exactly at
  // the boundary. Several hidden backing rows can share that offset.
  int _rowAt(double scrollOffset) {
    final row = extents.rowAtOffset(scrollOffset, includeBoundary: false);
    if (row == extents.length && creditsHeight == null && row > 0) {
      return row - 1;
    }
    return row;
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _rowAt(scrollOffset);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _rowAt(scrollOffset);

  double get _height =>
      extents.offsetForRow(extents.length) + (creditsHeight ?? 0);

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => _height;

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => _height;
}

// Flutter lays out from the viewport's anchor but getOffsetToReveal counts
// from the top. Include that distance for both playback and focus requests
// from a remote or screen reader, without changing the layout or painting.
class _AnchoredLyricPadding extends SliverPadding {
  const _AnchoredLyricPadding({
    super.key,
    required super.padding,
    required super.sliver,
  });

  @override
  RenderSliverPadding createRenderObject(BuildContext context) =>
      _RenderAnchoredLyricPadding(
        padding: padding,
        textDirection: Directionality.of(context),
      );
}

class _RenderAnchoredLyricPadding extends RenderSliverPadding {
  _RenderAnchoredLyricPadding({required super.padding, super.textDirection});

  @override
  double childScrollOffset(RenderObject child) {
    final offset = super.childScrollOffset(child)!;
    final viewport = parent;
    if (viewport is! RenderViewport) return offset;
    final origin = viewport.anchor * constraints.viewportMainAxisExtent;
    return constraints.growthDirection == GrowthDirection.forward
        ? offset + origin
        : offset - origin;
  }
}

// The rows before the centre are laid out bottom to top. Scrollable
// announces the index of the first visible child visited for semantics.
class _EarlierLyrics extends SliverList {
  const _EarlierLyrics({required super.delegate});

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderEarlierLyrics(
        childManager: context as SliverMultiBoxAdaptorElement,
      );
}

class _RenderEarlierLyrics extends RenderSliverList {
  _RenderEarlierLyrics({required super.childManager});

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (var row = lastChild; row != null; row = childBefore(row)) {
      visitor(row);
    }
  }
}

class _LyricRowsDelegate extends SliverChildBuilderDelegate {
  _LyricRowsDelegate(
    super.builder, {
    required super.childCount,
    required this.revision,
    super.semanticIndexCallback,
    super.semanticIndexOffset,
  }) : super(addRepaintBoundaries: false);

  final int revision;

  @override
  bool shouldRebuild(covariant _LyricRowsDelegate oldDelegate) =>
      oldDelegate.revision != revision;
}

/// Fades a lyric row out at the top and bottom of the list it is in; the top
/// follows [LyricsRoomAbove].
///
/// Keep the row's repaint boundary inside the fade. The list viewport paints
/// the fade at its scroll offset while word sweeps repaint independently.
class LyricEdgeFade extends SingleChildRenderObjectWidget {
  LyricEdgeFade({
    super.key,
    this.topFade,
    this.padding = EdgeInsets.zero,
    this.translation,
    this.motion,
    required Widget child,
  }) : super(child: RepaintBoundary(child: child));

  /// The top's fade outside a [LyricsRoomAbove]; null follows the bottom's.
  final LyricsTopFade? topFade;
  final EdgeInsets padding;
  final LyricScrollTranslation? translation;
  final AnimationController? motion;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLyricEdgeFade((padding, translation), motion)
        ..topFade = LyricsRoomAbove.fadeOf(context) ?? topFade;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLyricEdgeFade)
        ..bounds = (padding, translation)
        ..topFade = LyricsRoomAbove.fadeOf(context) ?? topFade;
}

class _RenderLyricEdgeFade extends RenderProxyBox {
  _RenderLyricEdgeFade(this._bounds, this._motion);

  // The viewport stops scrolling before the stagger has settled. Keep the
  // fade in step until then without rebuilding the list or repainting text.
  final AnimationController? _motion;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _motion?.removeListener(markNeedsPaint);
    super.detach();
  }

  (EdgeInsets, LyricScrollTranslation?) _bounds;
  set bounds((EdgeInsets, LyricScrollTranslation?) value) {
    if (value == _bounds) return;
    _bounds = value;
    markNeedsPaint();
  }

  LyricsTopFade? _topFade;
  set topFade(LyricsTopFade? value) {
    if (value == _topFade) return;
    _topFade = value;
    layer = null;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    final viewport = RenderAbstractViewport.of(this).paintBounds;
    final edge = (viewport.height * 0.2).clamp(0.0, 28.0);
    final (:clear, :whole) = _topFade ?? (clear: edge / 3, whole: edge);
    // The stagger translates text inside its row without moving the row.
    // Leave a little extra room for word lift and blur even after it stops.
    final (padding, translation) = _bounds;
    final y = offset.dy + (translation?.offset ?? 0);
    final start = y + padding.top - 4;
    final end = y + size.height - padding.bottom + 4;
    if (size.isEmpty || end <= clear || start >= viewport.height - edge / 3) {
      layer = null;
      return;
    }
    final top = whole > 0 && start < whole;
    final bottom = end > viewport.height - edge;
    if ((!top && !bottom) || edge == 0) {
      layer = null;
      super.paint(context, offset);
      return;
    }

    // Fade only the rows touching an edge. A mask over the whole viewport
    // would composite all the lyrics on every frame of a word highlight.
    final band = Rect.fromLTRB(
      0,
      top ? -1 : viewport.height - edge,
      viewport.width,
      bottom ? viewport.height + 1 : whole,
    );
    final fraction = edge / viewport.height;
    const none = Color(0x00FFFFFF);
    const ink = Colors.white;
    final mask = layer ?? ShaderMaskLayer();
    if (mask.maskRect != band) {
      mask
        ..maskRect = band
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [if (top) none, ink, ink, none],
          stops: [
            if (top) clear / viewport.height,
            top ? (whole / viewport.height).clamp(0, 1 - fraction) : 0,
            1 - fraction,
            1 - fraction / 3,
          ],
        ).createShader(viewport.shift(-band.topLeft));
    }
    layer = mask;
    context.pushLayer(mask, super.paint, offset);
  }
}

class _LyricRowVisibility extends ListBase<double> {
  _LyricRowVisibility(this.from, this.to, this.progress);

  final List<double> from;
  final List<double> to;
  final double progress;

  @override
  int get length => from.length;

  @override
  set length(int value) => throw UnsupportedError('Immutable lyric visibility');

  @override
  double operator [](int index) =>
      from[index] + (to[index] - from[index]) * progress;

  @override
  void operator []=(int index, double value) =>
      throw UnsupportedError('Immutable lyric visibility');
}

/// Prefix coefficients separate text geometry from the three animation values.
/// Row reads are constant time; a Fenwick tree updates measured rows and finds
/// anchor offsets without copying the entire document on each frame/batch.
class _LyricExtentGeometry {
  _LyricExtentGeometry(
    List<(double, double, double)> measurements,
    this.order,
    this.revealFrom,
    this.revealTo,
    this.scaleForLine,
    this.paddingForLine,
    this.keptForLine,
  ) : starts = List.filled(measurements.length, (0, 0, 0)),
      changes = List.filled(measurements.length, (0, 0, 0)),
      prefixStarts = List.filled(measurements.length + 1, (0, 0, 0)),
      prefixChanges = List.filled(measurements.length + 1, (0, 0, 0)) {
    for (var row = 0; row < measurements.length; row++) {
      updateRow(row, measurements[row], updatePrefix: false);
      prefixStarts[row + 1] = starts[row];
      prefixChanges[row + 1] = changes[row];
    }
    for (var node = 1; node < prefixStarts.length; node++) {
      final parent = node + (node & -node);
      if (parent >= prefixStarts.length) continue;
      for (final tree in [prefixStarts, prefixChanges]) {
        final value = tree[node];
        final previous = tree[parent];
        tree[parent] = (
          previous.$1 + value.$1,
          previous.$2 + value.$2,
          previous.$3 + value.$3,
        );
      }
    }
  }

  final List<int> order;
  final List<double> revealFrom;
  final List<double> revealTo;
  final double Function(int) scaleForLine;
  final double Function(int) paddingForLine;

  /// The part of a line's padding that stays while its row is closed.
  final double Function(int) keptForLine;
  final List<(double, double, double)> starts;
  final List<(double, double, double)> changes;
  final List<(double, double, double)> prefixStarts;
  final List<(double, double, double)> prefixChanges;

  void updateRow(
    int row,
    (double, double, double) measurement, {
    bool updatePrefix = true,
  }) {
    final index = order[row];
    final (primary, pronunciation, translation) = measurement;
    final scale = scaleForLine(index);
    final padding = paddingForLine(index);
    final kept = keptForLine(index);
    final base = padding - kept + (primary - padding) * scale;
    final from = revealFrom[index];
    final delta = revealTo[index] - from;
    final start = (
      kept + base * from,
      pronunciation * scale * from,
      translation * scale * from,
    );
    final change = (
      base * delta,
      pronunciation * scale * delta,
      translation * scale * delta,
    );
    if (updatePrefix) {
      _updatePrefix(prefixStarts, row, starts[row], start);
      _updatePrefix(prefixChanges, row, changes[row], change);
    }
    starts[row] = start;
    changes[row] = change;
  }

  void _updatePrefix(
    List<(double, double, double)> tree,
    int row,
    (double, double, double) previous,
    (double, double, double) next,
  ) {
    for (var node = row + 1; node < tree.length; node += node & -node) {
      final value = tree[node];
      tree[node] = (
        value.$1 + next.$1 - previous.$1,
        value.$2 + next.$2 - previous.$2,
        value.$3 + next.$3 - previous.$3,
      );
    }
  }
}

class _LyricExtentSnapshot extends ListBase<double> {
  _LyricExtentSnapshot(this.geometry, this.visibility, this.progress);

  final _LyricExtentGeometry geometry;
  final Offset visibility;
  final double progress;

  double _value(
    (double, double, double) from,
    (double, double, double) change,
  ) =>
      from.$1 +
      change.$1 * progress +
      (from.$2 + change.$2 * progress) * visibility.dx +
      (from.$3 + change.$3 * progress) * visibility.dy;

  double _blockHeight(int node) =>
      _value(geometry.prefixStarts[node], geometry.prefixChanges[node]);

  // Sum the same Fenwick blocks in the same order as rowAtOffset so a
  // fractional offset still lands exactly on its own boundary.
  double offsetForRow(int row) {
    var end = 0;
    var offset = 0.0;
    while (end < row) {
      end += 1 << ((row - end).bitLength - 1);
      offset += _blockHeight(end);
    }
    return offset;
  }

  // Walk the tree once, without a second prefix sum at every search step.
  int rowAtOffset(double offset, {bool includeBoundary = true}) {
    var row = 0;
    var height = 0.0;
    for (var bit = length.bitLength - 1; bit >= 0; bit--) {
      final next = row + (1 << bit);
      if (next > length) continue;
      final start = height + _blockHeight(next);
      if (start < offset || (includeBoundary && start == offset)) {
        row = next;
        height = start;
      }
    }
    return row;
  }

  @override
  int get length => geometry.starts.length;

  @override
  set length(int value) => throw UnsupportedError('Immutable lyric extents');

  @override
  double operator [](int index) =>
      _value(geometry.starts[index], geometry.changes[index]);

  @override
  void operator []=(int index, double value) =>
      throw UnsupportedError('Immutable lyric extents');
}

class LyricsCredits extends StatelessWidget {
  const LyricsCredits({super.key, this.writers, this.provider});

  final String? writers;
  final String? provider;

  String _text(BuildContext context) => [
    if (writers != null) context.l10n.nowPlayingWrittenBy(writers!),
    if (provider != null) context.l10n.nowPlayingLyricsProvider(provider!),
  ].join('\n');

  TextStyle _style(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontSize: context.isMornye ? 17 : 14,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.48),
      );

  double heightFor(BuildContext context, double width) {
    final painter = TextPainter(
      text: TextSpan(text: _text(context), style: _style(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width.clamp(0, double.infinity));
    final height = painter.height + 32;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Text(_text(context), style: _style(context)),
  );
}

/// Wraps [AnimatedScale] so a lyric line scales as a cached picture during its
/// brief focus transition instead of re-rasterizing the glyph atlas at every
/// intermediate scale, then drops [filterQuality] at rest for zero extra
/// compositing passes and crisp native glyphs.
class _LyricFocusScale extends StatefulWidget {
  const _LyricFocusScale({
    required this.scale,
    required this.alignment,
    required this.duration,
    required this.curve,
    required this.child,
  });

  final double scale;
  final Alignment alignment;
  final Duration duration;
  final Curve curve;
  final Widget child;

  @override
  State<_LyricFocusScale> createState() => _LyricFocusScaleState();
}

class _LyricFocusScaleState extends State<_LyricFocusScale> {
  bool _scaling = false;

  @override
  void didUpdateWidget(covariant _LyricFocusScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scale != oldWidget.scale && widget.duration > Duration.zero) {
      _scaling = true;
    } else if (widget.duration == Duration.zero) {
      _scaling = false;
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedScale(
    // Setting duration to zero alone leaves the old scale, opacity and
    // blur running if their targets did not change. Keep the row itself.
    key: ValueKey(widget.duration == Duration.zero),
    scale: widget.scale,
    alignment: widget.alignment,
    duration: widget.duration,
    curve: widget.curve,
    filterQuality: _scaling ? FilterQuality.low : null,
    onEnd: () {
      if (_scaling && mounted) setState(() => _scaling = false);
    },
    child: widget.child,
  );
}
