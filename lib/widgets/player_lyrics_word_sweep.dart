part of 'player_lyrics.dart';

/// A compact timed line using the full player's word sweep and playback clock.
/// Supplements stay in the full lyrics view.
class WordTimedLyricLine extends StatelessWidget {
  const WordTimedLyricLine({
    super.key,
    required this.line,
    required this.initialPosition,
    required this.seekPreview,
    required this.style,
    this.maxLines,
    this.textAlign = TextAlign.start,
  });

  final LyricLine line;
  final Duration initialPosition;
  final ValueListenable<Duration?> seekPreview;
  final TextStyle style;
  final int? maxLines;
  final TextAlign textAlign;

  /// The line reads and sweeps in its own direction.
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: strongTextDirection(line.text) ?? Directionality.of(context),
    child: _WordHighlightedLyricLine(
      line: line,
      colorScheme: Theme.of(context).colorScheme,
      animate: true,
      initialPosition: initialPosition,
      seekPreview: seekPreview,
      supplementVisibility: Offset.zero,
      pronunciationLayout: null,
      textAlign: textAlign,
      textStyle: style,
      maxLines: maxLines,
    ),
  );
}

class _WordHighlightedLyricLine extends ConsumerStatefulWidget {
  final LyricLine line;
  final ColorScheme colorScheme;
  final bool animate;
  final Duration initialPosition;
  final ValueListenable<Duration?> seekPreview;
  final Offset supplementVisibility;
  final LyricPronunciationLayout? pronunciationLayout;
  final TextAlign textAlign;
  final TextStyle? textStyle;
  final int? maxLines;

  const _WordHighlightedLyricLine({
    required this.line,
    required this.colorScheme,
    required this.animate,
    required this.initialPosition,
    required this.seekPreview,
    required this.supplementVisibility,
    required this.pronunciationLayout,
    required this.textAlign,
    this.textStyle,
    this.maxLines,
  });

  @override
  ConsumerState<_WordHighlightedLyricLine> createState() =>
      _WordHighlightedLyricLineState();
}

class _WordHighlightedLyricLineState
    extends ConsumerState<_WordHighlightedLyricLine>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _animationClock;

  /// Repaints the sweep instead of [_animationClock] on a low-end device, 30
  /// times a second. Only when it draws differs: every frame still reads the
  /// position from the song.
  final _sharedClock = DecorativePhase(const Duration(seconds: 1));
  late final _repaint = Listenable.merge([_animationClock, _sharedClock]);
  bool _useSharedClock = false;
  final Stopwatch _elapsedClock = Stopwatch();
  ProviderSubscription<Duration>? _positionSubscription;
  ProviderSubscription<bool>? _playingSubscription;
  ProviderSubscription<bool>? _loadingSubscription;
  ProviderSubscription<double>? _speedSubscription;

  late Duration _anchorPosition;
  Duration _anchorElapsed = Duration.zero;
  bool _playing = false;
  bool _loading = false;
  double _speed = 1;

  /// Runs the clock a little fast or slow toward the reported position;
  /// see [_follow].
  double _catchUp = 1;
  bool _tickerEnabled = true;
  bool _useInitialPosition = true;
  Duration _visualEnd = Duration.zero;
  ({bool lift, bool glow})? _effects;
  Duration _displayLead = Duration.zero;

  // An inactive app is still on screen, as in [SyncedLyricsView]: the sweep
  // keeps pace with the lines behind another app's window.
  bool get _visible =>
      widget.animate &&
      _tickerEnabled &&
      switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };

  bool get _advancing =>
      _visible &&
      _playing &&
      !_loading &&
      _speed > 0 &&
      widget.seekPreview.value == null;

  bool get _shouldAnimate => _advancing && _currentPosition() < _visualEnd;

  Duration _positionAt({required bool advance}) {
    final elapsed = (_elapsedClock.elapsed - _anchorElapsed).inMicroseconds;
    // The catch-up pace has closed its gap after the window. Reports come
    // every half second; without one the clock keeps playback's pace.
    final paced = elapsed.clamp(0, syncedLyricsCatchUpWindow.inMicroseconds);
    return interpolatedSyncedLyricsPosition(
      anchorPosition: _anchorPosition,
      elapsedSinceAnchor: Duration(
        microseconds: ((elapsed + paced * (_catchUp - 1)) * _speed).round(),
      ),
      isPlaying: advance,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _elapsedClock.start();
    _anchorElapsed = _elapsedClock.elapsed;
    _anchorPosition = widget.initialPosition;
    _playing = ref.read(playbackPlayingProvider);
    _loading = ref.read(playbackLoadingProvider);
    _animationClock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(_animationTick);
    _sharedClock.addListener(_animationTick);
    widget.seekPreview.addListener(_previewChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _displayLead = lyricsDisplayLead(
      displayOf(View.maybeOf(context))?.refreshRate,
    );
    _useSharedClock =
        !context.isMornye &&
        MaterialMotionScope.of(context, MotionArea.lyrics) ==
            MaterialMotionTier.low;
    _syncSubscriptions();
  }

  void _syncSubscriptions() {
    if (!_visible) {
      _useInitialPosition = false;
      _positionSubscription?.close();
      _playingSubscription?.close();
      _loadingSubscription?.close();
      _speedSubscription?.close();
      _positionSubscription = null;
      _playingSubscription = null;
      _loadingSubscription = null;
      _speedSubscription = null;
      _stopClocks();
      return;
    }
    if (_positionSubscription != null) {
      _syncAnimationClock();
      return;
    }
    _playing = ref.read(playbackPlayingProvider);
    _loading = ref.read(playbackLoadingProvider);
    final playback = ref.read(playbackStateProvider).value;
    final speed = playback?.speed ?? 1;
    _speed = speed.isFinite && speed > 0 ? speed : 0;
    if (!_useInitialPosition) {
      // On returning to a cached line the previous report may be hundreds
      // of milliseconds old. PlaybackState advances it to the current time.
      _anchorAt(
        widget.seekPreview.value ?? playback?.position ?? Duration.zero,
      );
    }
    _useInitialPosition = false;
    _positionSubscription = ref.listenManual<Duration>(
      playbackPositionProvider,
      (previous, next) => _updateReportedPosition(next),
    );
    _playingSubscription = ref.listenManual<bool>(
      playbackPlayingProvider,
      (previous, next) => _updateTransportState(playing: next),
    );
    _loadingSubscription = ref.listenManual<bool>(
      playbackLoadingProvider,
      (previous, next) => _updateTransportState(loading: next),
    );
    _speedSubscription = ref.listenManual<double>(
      playbackStateProvider.select((state) => state.value?.speed ?? 1),
      (previous, next) => _updateTransportState(speed: next),
    );
    _syncAnimationClock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncSubscriptions();
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _WordHighlightedLyricLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seekPreview != widget.seekPreview) {
      oldWidget.seekPreview.removeListener(_previewChanged);
      widget.seekPreview.addListener(_previewChanged);
      _previewChanged();
    }
    // The sweep hears every report itself. A parent rebuilt for another
    // reason still holds an older position, which must not count as one.
    if (oldWidget.line != widget.line) _anchorAt(widget.initialPosition);
    final before = oldWidget.supplementVisibility;
    final after = widget.supplementVisibility;
    final timingChanged =
        oldWidget.line != widget.line ||
        (before.dx > 0) != (after.dx > 0) ||
        (before.dy > 0) != (after.dy > 0);
    if (timingChanged) _effects = null;
    if (oldWidget.animate != widget.animate) {
      _syncSubscriptions();
    }
  }

  /// The audio position, which anchors and playback reports are kept in.
  Duration _audioPosition() =>
      widget.seekPreview.value ?? _positionAt(advance: _advancing);

  /// The position the sweep is drawn for: while it advances, the audio
  /// position plus the time a frame takes to reach the screen.
  Duration _currentPosition() {
    final position = _audioPosition();
    return _advancing ? position + _displayLead * _speed : position;
  }

  void _previewChanged() {
    if (!mounted || !_visible) return;
    _anchorAt(
      widget.seekPreview.value ??
          ref.read(playbackStateProvider).value?.position ??
          Duration.zero,
    );
    _syncAnimationClock();
    setState(() {});
  }

  void _anchorAt(Duration position) {
    _anchorPosition = position;
    _anchorElapsed = _elapsedClock.elapsed;
    _catchUp = 1;
  }

  /// Brings the clock to [reported]: at once for a seek or while it stands
  /// still, else from where it is at a slightly different pace, so the
  /// sweep never steps back.
  void _follow(Duration reported) {
    final predicted = _audioPosition();
    final rate = _advancing
        ? syncedLyricsCatchUpRate(
            predictedPosition: predicted,
            reportedPosition: reported,
          )
        : null;
    _anchorAt(rate == null ? reported : predicted);
    if (rate != null) _catchUp = rate;
  }

  void _updateReportedPosition(Duration position) {
    if (!mounted || widget.seekPreview.value != null) return;
    final predicted = _currentPosition();
    _follow(position);
    _syncAnimationClock();
    // A held line stays visible through an instrumental/outro. Once every
    // envelope has settled, later position reports cannot change its pixels.
    if (!_animationClock.isAnimating &&
        !_sharedClock.isRunning &&
        (predicted < _visualEnd || _currentPosition() < _visualEnd)) {
      setState(() {});
    }
  }

  void _updateTransportState({bool? playing, bool? loading, double? speed}) {
    if (!mounted) return;
    final position = _audioPosition();
    if (playing != null) _playing = playing;
    if (loading != null) _loading = loading;
    if (speed != null) _speed = speed.isFinite && speed > 0 ? speed : 0;
    _anchorAt(
      widget.seekPreview.value ??
          (_advancing ? position : ref.read(playbackPositionProvider)),
    );
    _syncAnimationClock();
    setState(() {});
  }

  void _syncAnimationClock() {
    if (!_shouldAnimate) {
      _stopClocks();
    } else if (_useSharedClock) {
      _animationClock.stop();
      _sharedClock.start();
    } else {
      _sharedClock.stop();
      if (!_animationClock.isAnimating) _animationClock.repeat();
    }
  }

  void _stopClocks() {
    _animationClock.stop();
    _sharedClock.stop();
  }

  void _animationTick() {
    if (_currentPosition() >= _visualEnd) _stopClocks();
  }

  // The color sweep follows the playback clock on every tier. Only the
  // extra paintings of the raised words depend on the motion budget.
  bool get _canLift =>
      !MaterialMotionScope.reduced(context) &&
      (context.isMornye ||
          MaterialMotionScope.of(
            context,
            MotionArea.lyrics,
          ).atLeast(MaterialMotionTier.high));

  void _updateVisualEnd({required bool lift, required bool glow}) {
    var end = Duration.zero;
    // A hidden pronunciation or translation can have longer timings than
    // the sung line. Only visible words need to keep the frame clock alive.
    final visibility = widget.supplementVisibility;
    for (final words in [
      widget.line.words,
      if (visibility.dx > 0 &&
          widget.line.romanization?.trim().isNotEmpty == true)
        widget.line.romanizationWords,
      if (visibility.dy > 0 &&
          widget.line.translation?.trim().isNotEmpty == true)
        widget.line.translationWords,
    ]) {
      for (var index = 0; index < words.length; index++) {
        var wordEnd = _segmentEnd(words, index);
        if (lift && identical(words, widget.line.words)) {
          // Glow fades for 500ms after a held word; short-word lift may finish
          // later than the color sweep (start + 540ms).
          if (glow &&
              syncedLyricSegmentGlow(
                    position: wordEnd,
                    start: words[index].time,
                    end: wordEnd,
                  ) >
                  0) {
            wordEnd += const Duration(milliseconds: 500);
          }
          final liftEnd = words[index].time + const Duration(milliseconds: 540);
          if (liftEnd > wordEnd) wordEnd = liftEnd;
        }
        if (wordEnd > end) end = wordEnd;
      }
    }
    _visualEnd = end;
  }

  Duration _segmentEnd(List<LyricWord> words, int index) {
    final word = words[index];
    final start = word.time;
    if (word.end != null && word.end! >= start) return word.end!;
    if (index + 1 < words.length) {
      final next = words[index + 1].time;
      if (next > start) return next;
    }
    final lineEnd = widget.line.end;
    if (lineEnd != null && lineEnd > start) return lineEnd;
    return start + const Duration(milliseconds: 650);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.seekPreview.removeListener(_previewChanged);
    _positionSubscription?.close();
    _playingSubscription?.close();
    _loadingSubscription?.close();
    _speedSubscription?.close();
    _animationClock.dispose();
    _sharedClock.dispose();
    _elapsedClock.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The painter and the clock must agree about the last visible effect.
    // A settings change can end a lift without replacing the line.
    final lift =
        _canLift && !ref.watch(calmAnimationsProvider(MotionArea.lyrics));
    final glow =
        lift && context.isMornye && ref.watch(mornyeLiquidGlassProvider);
    final effects = (lift: lift, glow: glow);
    if (_effects != effects) {
      _effects = effects;
      _updateVisualEnd(lift: lift, glow: glow);
      _syncAnimationClock();
    }
    // The line's own direction, which its row is laid out in.
    final lineDirection = Directionality.of(context);
    final style =
        widget.textStyle ??
        _primaryLyricStyle(context, background: widget.line.isBackground);
    final primary = widget.line.hasWordTiming
        ? _buildTimedText(widget.line.text, widget.line.words, style)
        : Text(
            widget.line.text,
            textAlign: widget.textAlign,
            style: style.copyWith(color: widget.colorScheme.onSurface),
            maxLines: widget.maxLines,
            overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
          );
    // Both scripts share this state's position interpolation and animation
    // clock, including pause, seek and track changes.
    return _withLyricSupplements(
      context,
      widget.line,
      primary,
      widget.colorScheme.onSurface,
      direction: lineDirection,
      timedText: _buildTimedText,
      timedSupplementText: (text, words, style) {
        final direction = strongTextDirection(text) ?? lineDirection;
        return _buildTimedText(
          text,
          words,
          style,
          lift: false,
          textDirection: direction,
          textAlign: _supplementTextAlign(
            widget.textAlign,
            lineDirection,
            direction,
          ),
        );
      },
      visibility: widget.supplementVisibility,
      pronunciationLayout: widget.pronunciationLayout,
      textAlign: widget.textAlign,
    );
  }

  Widget _buildTimedText(
    String text,
    List<LyricWord> words,
    TextStyle style, {
    bool lift = true,
    TextDirection? textDirection,
    TextAlign? textAlign,
  }) {
    final highlightedColor = widget.colorScheme.onSurface;
    final mornye = context.isMornye;
    final pendingColor = mornye
        ? _mornyeLyricInk(
            widget.colorScheme,
          ).withValues(alpha: _mornyePendingOpacity)
        : widget.colorScheme.onSurfaceVariant.withValues(alpha: 0.6);
    return _SweepingTimedLyricText(
      segments: [for (final word in words) word.text],
      starts: [for (final word in words) word.time],
      ends: [
        for (var index = 0; index < words.length; index++)
          _segmentEnd(words, index),
      ],
      currentPosition: _currentPosition,
      repaint: _repaint,
      style: style,
      textDirection: textDirection,
      textAlign: textAlign ?? widget.textAlign,
      pendingColor: pendingColor,
      highlightedColor: highlightedColor,
      semanticsLabel: text,
      // Sung words rise in both styles; the glow behind held words belongs
      // to Mornye's look. Each risen word paints the line again on every
      // frame and the glow filters it, so a low-end device skips the rise,
      // and the glow needs a device that draws filtered lyrics (like the
      // blur of the lines around the current one).
      liftEnabled: lift && _effects!.lift,
      glowEnabled: lift && _effects!.glow,
      maxLines: widget.maxLines,
    );
  }
}

class _SweepingTimedLyricText extends StatefulWidget {
  final List<String> segments;
  final List<Duration> starts;
  final List<Duration> ends;
  final Duration Function() currentPosition;
  final Listenable repaint;
  final TextStyle style;

  /// The text's direction when it differs from its row's: a translation
  /// under a line in another script.
  final TextDirection? textDirection;
  final TextAlign textAlign;
  final Color pendingColor;
  final Color highlightedColor;
  final String semanticsLabel;
  final bool liftEnabled;

  /// Glows behind held words while [liftEnabled].
  final bool glowEnabled;
  final int? maxLines;

  const _SweepingTimedLyricText({
    required this.segments,
    required this.starts,
    required this.ends,
    required this.currentPosition,
    required this.repaint,
    required this.style,
    this.textDirection,
    required this.textAlign,
    required this.pendingColor,
    required this.highlightedColor,
    required this.semanticsLabel,
    required this.liftEnabled,
    required this.glowEnabled,
    this.maxLines,
  });

  @override
  State<_SweepingTimedLyricText> createState() =>
      _SweepingTimedLyricTextState();
}

class _SweepingTimedLyricTextState extends State<_SweepingTimedLyricText> {
  TextPainter? _pendingPainter;
  TextPainter? _highlightedPainter;
  String? _cachedText;
  TextStyle? _cachedStyle;
  TextAlign? _cachedAlignment;
  TextDirection? _cachedDirection;
  TextScaler? _cachedScaler;
  Locale? _cachedLocale;
  Color? _cachedPendingColor;
  Color? _cachedHighlightedColor;
  int? _cachedMaxLines;
  List<String>? _cachedSegments;
  List<List<Rect>>? _cachedSegmentBoxes;
  List<List<TextDirection>>? _cachedSegmentDirections;

  /// Letter boxes of held words, by segment; null where the word moves whole.
  final _cachedLetterBoxes = <int, List<Rect>?>{};

  /// Where each of those letters is in the text, by segment.
  final _letterRanges = <int, List<TextRange>>{};

  /// The line with only every other letter of its held words showing.
  final _letterPainters = <(int, bool), TextPainter>{};
  double? _cachedMinWidth;
  double? _cachedMaxWidth;

  void _ensurePainters(
    String text,
    TextDirection textDirection,
    TextScaler textScaler,
    Locale? locale,
  ) {
    if (_cachedText == text &&
        _cachedStyle == widget.style &&
        _cachedAlignment == widget.textAlign &&
        _cachedDirection == textDirection &&
        _cachedScaler == textScaler &&
        _cachedLocale == locale &&
        _cachedMaxLines == widget.maxLines &&
        _cachedPendingColor == widget.pendingColor &&
        _cachedHighlightedColor == widget.highlightedColor) {
      return;
    }

    _pendingPainter?.dispose();
    _highlightedPainter?.dispose();
    _dropLetterPainters();
    _cachedSegmentBoxes = null;
    _cachedSegmentDirections = null;
    _cachedText = text;
    _cachedStyle = widget.style;
    _cachedAlignment = widget.textAlign;
    _cachedDirection = textDirection;
    _cachedScaler = textScaler;
    _cachedLocale = locale;
    _cachedMaxLines = widget.maxLines;
    _cachedPendingColor = widget.pendingColor;
    _cachedHighlightedColor = widget.highlightedColor;
    _pendingPainter = _linePainter(
      TextSpan(
        text: text,
        style: widget.style.copyWith(color: widget.pendingColor),
      ),
    );
    _highlightedPainter = _linePainter(
      TextSpan(
        text: text,
        style: widget.style.copyWith(color: widget.highlightedColor),
      ),
    );
  }

  TextPainter _linePainter(TextSpan text) => TextPainter(
    text: text,
    textAlign: _cachedAlignment!,
    textDirection: _cachedDirection,
    textScaler: _cachedScaler!,
    locale: _cachedLocale,
    maxLines: _cachedMaxLines,
    ellipsis: _cachedMaxLines == null ? null : '\u2026',
  );

  /// Draws every other letter of the held words, so one that reaches into its
  /// neighbor's space is not cut where the two stand at different heights.
  /// The rest is there but clear: shaping and kerning stay those of the line.
  TextPainter _letterPainter(int parity, bool sung) =>
      _letterPainters.putIfAbsent((parity, sung), () {
        final text = _cachedText!;
        final ink = TextStyle(
          color: sung ? _cachedHighlightedColor : _cachedPendingColor,
        );
        final spans = <TextSpan>[];
        var at = 0;
        for (final index in _letterRanges.keys.toList()..sort()) {
          for (final (letter, range) in _letterRanges[index]!.indexed) {
            if (letter % 2 != parity) continue;
            spans
              ..add(TextSpan(text: text.substring(at, range.start)))
              ..add(TextSpan(text: range.textInside(text), style: ink));
            at = range.end;
          }
        }
        spans.add(TextSpan(text: text.substring(at)));
        return _linePainter(
          TextSpan(
            style: _cachedStyle!.copyWith(color: Colors.transparent),
            children: spans,
          ),
        )..layout(minWidth: _cachedMinWidth!, maxWidth: _cachedMaxWidth!);
      });

  void _dropLetterPainters() {
    for (final painter in _letterPainters.values) {
      painter.dispose();
    }
    _letterPainters.clear();
  }

  (List<List<Rect>>, List<List<TextDirection>>) _segmentBoxes(
    double minWidth,
    double maxWidth,
  ) {
    if (_cachedSegmentBoxes != null &&
        _cachedSegmentDirections != null &&
        _cachedMinWidth == minWidth &&
        _cachedMaxWidth == maxWidth &&
        listEquals(_cachedSegments, widget.segments)) {
      return (_cachedSegmentBoxes!, _cachedSegmentDirections!);
    }

    final segmentBoxes = <List<Rect>>[];
    final segmentDirections = <List<TextDirection>>[];
    // Each run sweeps in the direction it is laid out in: a Latin word or a
    // number in an Arabic line reads left to right, an Arabic word in a
    // Latin line right to left. A word split into several runs on one row
    // (a font change) takes them in its own reading order, else in the
    // line's.
    final lineRightToLeft = _cachedDirection == TextDirection.rtl;
    var segmentOffset = 0;
    for (final segment in widget.segments) {
      final segmentEnd = segmentOffset + segment.length;
      // Select the whole timed word, keeping paragraph shaping and wrapping
      // intact. All of its text runs share the same vertical movement.
      final textBoxes = _highlightedPainter!
          .getBoxesForSelection(
            TextSelection(baseOffset: segmentOffset, extentOffset: segmentEnd),
            boxHeightStyle: BoxHeightStyle.max,
          )
          .toList();
      final direction = textBoxes.firstOrNull?.direction;
      final rightToLeft = textBoxes.every((box) => box.direction == direction)
          ? direction == TextDirection.rtl
          : lineRightToLeft;
      textBoxes.sort((a, b) {
        final row = a.top.compareTo(b.top);
        if (row != 0) return row;
        return rightToLeft
            ? b.left.compareTo(a.left)
            : a.left.compareTo(b.left);
      });
      segmentBoxes.add([for (final box in textBoxes) box.toRect()]);
      segmentDirections.add([for (final box in textBoxes) box.direction]);
      segmentOffset = segmentEnd;
    }
    // Snapshot contents: callers can rebuild equal lists or mutate boundaries
    // without changing the joined text. Timing is supplied separately below.
    _cachedSegments = List<String>.of(widget.segments);
    _cachedMinWidth = minWidth;
    _cachedMaxWidth = maxWidth;
    _cachedSegmentBoxes = segmentBoxes;
    _cachedSegmentDirections = segmentDirections;
    _cachedLetterBoxes.clear();
    _letterRanges.clear();
    _dropLetterPainters();
    return (segmentBoxes, segmentDirections);
  }

  /// Scripts whose letters join, or hang from a shared line, move as words.
  static final _joinedLetters = RegExp(
    r'[\u0600-\u07FF\u0840-\u0DFF\u0F00-\u109F\u1780-\u18AF'
    r'\uFB50-\uFDFF\uFE70-\uFEFF]',
  );

  /// The letter boxes of each held word, in reading order. Shaping and
  /// wrapping stay those of the whole paragraph.
  List<List<Rect>?> _heldLetterBoxes(
    List<List<TextDirection>> segmentDirections,
  ) {
    if (!widget.liftEnabled) return const [];
    final letters = <List<Rect>?>[];
    var offset = 0;
    for (final (index, segment) in widget.segments.indexed) {
      final start = offset;
      offset += segment.length;
      final held =
          index < widget.starts.length &&
          index < widget.ends.length &&
          syncedLyricWordHeld(widget.starts[index], widget.ends[index]);
      letters.add(
        held
            ? _cachedLetterBoxes.putIfAbsent(
                index,
                () => segmentDirections[index].toSet().length == 1
                    ? _letterBoxes(index, segment, start)
                    : null,
              )
            : null,
      );
    }
    return letters;
  }

  List<Rect>? _letterBoxes(int index, String segment, int offset) {
    if (_joinedLetters.hasMatch(segment)) return null;
    final ranges = <TextRange>[];
    var from = 0;
    var to = 0;
    for (final letter in segment.characters) {
      // A space belongs to the letter beside it.
      if (letter.trim().isNotEmpty &&
          segment.substring(from, to).trim().isNotEmpty) {
        ranges.add(TextRange(start: offset + from, end: offset + to));
        from = to;
      }
      to += letter.length;
    }
    if (ranges.isEmpty) return null;
    ranges.add(TextRange(start: offset + from, end: offset + to));
    final boxes = <Rect>[];
    for (final range in ranges) {
      final parts = [
        for (final box in _highlightedPainter!.getBoxesForSelection(
          TextSelection(baseOffset: range.start, extentOffset: range.end),
          boxHeightStyle: BoxHeightStyle.max,
        ))
          if (box.right > box.left) box.toRect(),
      ];
      // Hidden behind an ellipsis, or a letter and its space on two rows.
      if (parts.isEmpty || parts.any((box) => box.top != parts.first.top)) {
        return null;
      }
      boxes.add(parts.reduce((a, b) => a.expandToInclude(b)));
    }
    _letterRanges[index] = ranges;
    _dropLetterPainters();
    return boxes;
  }

  @override
  void dispose() {
    _pendingPainter?.dispose();
    _highlightedPainter?.dispose();
    _dropLetterPainters();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = widget.textDirection ?? Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final text = widget.segments.join();
    _ensurePainters(text, textDirection, textScaler, locale);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : double.infinity;
        final minWidth = constraints.hasBoundedWidth ? maxWidth : 0.0;
        final pendingPainter = _pendingPainter!
          ..layout(minWidth: minWidth, maxWidth: maxWidth);
        final highlightedPainter = _highlightedPainter!
          ..layout(minWidth: minWidth, maxWidth: maxWidth);
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : pendingPainter.width;
        final height = pendingPainter.height;
        final (segmentBoxes, segmentDirections) = _segmentBoxes(
          minWidth,
          maxWidth,
        );

        return RepaintBoundary(
          child: Semantics(
            label: widget.semanticsLabel,
            child: CustomPaint(
              size: Size(width, height),
              painter: _TimedLyricSweepPainter(
                segmentBoxes: segmentBoxes,
                segmentDirections: segmentDirections,
                letterBoxes: _heldLetterBoxes(segmentDirections),
                starts: widget.starts,
                ends: widget.ends,
                currentPosition: widget.currentPosition,
                repaint: widget.repaint,
                pendingPainter: pendingPainter,
                highlightedPainter: highlightedPainter,
                letterPainter: _letterPainter,
                highlightLift: widget.liftEnabled
                    ? (textScaler.scale(widget.style.fontSize ?? 24) * 0.05)
                          .clamp(0.0, 2.0)
                    : 0,
                glowSigma: widget.liftEnabled && widget.glowEnabled
                    ? textScaler.scale(widget.style.fontSize ?? 24) * 0.2
                    : 0,
              ),
            ),
          ),
        );
      },
    );
  }
}

// Words at the same height usually cover a single span. Keep that span in
// Dart and build a native path only for wrapping or gaps between words.
class _WordSweepClip {
  Rect? _span;
  Path? _path;

  void addRect(Rect box) {
    final path = _path;
    if (path != null) {
      path.addRect(box);
      return;
    }
    final span = _span;
    if (span == null) {
      _span = box;
    } else if (span.top == box.top &&
        span.bottom == box.bottom &&
        span.left <= box.right &&
        span.right >= box.left) {
      _span = span.expandToInclude(box);
    } else {
      _path = Path()
        ..addRect(span)
        ..addRect(box);
    }
  }

  void apply(Canvas canvas) {
    final path = _path;
    if (path == null) {
      canvas.clipRect(_span!, doAntiAlias: false);
    } else {
      canvas.clipPath(path, doAntiAlias: false);
    }
  }
}

class _TimedLyricSweepPainter extends CustomPainter {
  final List<List<Rect>> segmentBoxes;
  final List<List<TextDirection>> segmentDirections;

  /// The letters of the held words, which rise one by one; null for a word
  /// that rises whole. Empty when nothing rises.
  final List<List<Rect>?> letterBoxes;
  final List<Duration> starts;
  final List<Duration> ends;
  final Duration Function() currentPosition;
  final TextPainter pendingPainter;
  final TextPainter highlightedPainter;

  /// The line with only the even (0) or odd (1) letters of its held words,
  /// in the pending or the sung color.
  final TextPainter Function(int parity, bool sung) letterPainter;
  final double highlightLift;

  /// Blur radius of the glow behind held words; 0 disables it.
  final double glowSigma;
  late final ImageFilter? _glowFilter = glowSigma > 0
      ? ImageFilter.blur(sigmaX: glowSigma, sigmaY: glowSigma)
      : null;

  _TimedLyricSweepPainter({
    required this.segmentBoxes,
    required this.segmentDirections,
    required this.letterBoxes,
    required this.starts,
    required this.ends,
    required this.currentPosition,
    required Listenable repaint,
    required this.pendingPainter,
    required this.highlightedPainter,
    required this.letterPainter,
    required this.highlightLift,
    required this.glowSigma,
  }) : super(repaint: repaint);

  static final Paint _layerPaint = Paint();

  /// The left and right end of each row, by its top.
  late final Map<double, (double, double)> _rows = () {
    final rows = <double, (double, double)>{};
    for (final box in segmentBoxes.expand((boxes) => boxes)) {
      rows.update(
        box.top,
        (row) => (math.min(row.$1, box.left), math.max(row.$2, box.right)),
        ifAbsent: () => (box.left, box.right),
      );
    }
    return rows;
  }();

  /// Where [box] may draw. A letter such as "f" reaches out of its box: free
  /// at the ends of a row, and over half of its [neighbors], which another
  /// [letterPainter] draws.
  Rect _inkOf(Rect box, [List<Rect?> neighbors = const []]) {
    var left = box.left;
    var right = box.right;
    final row = _rows[box.top];
    final room = box.height / 4;
    if (row == null || left <= row.$1 + 0.5) left -= room;
    if (row == null || right >= row.$2 - 0.5) right += room;
    for (final neighbor in neighbors) {
      if (neighbor == null || neighbor.top != box.top) continue;
      if (neighbor.center.dx < box.center.dx) {
        left = neighbor.center.dx;
      } else {
        right = neighbor.center.dx;
      }
    }
    return Rect.fromLTRB(left, box.top, right, box.bottom);
  }

  /// The painter for one [part]: the whole line, or its even or odd letters.
  TextPainter _painterOf(int part, {required bool sung}) => part == _whole
      ? sung
            ? highlightedPainter
            : pendingPainter
      : letterPainter(part, sung);

  static const _whole = -1;

  /// The letters of word [index] while they move or glow. Before and after
  /// that the word is drawn whole, like any other.
  List<Rect>? _movingLetters(int index, Duration position) {
    if (index >= letterBoxes.length) return null;
    final letters = letterBoxes[index];
    if (letters == null) return null;
    const anticipation = Duration(milliseconds: 180);
    final tail = Duration(milliseconds: glowSigma > 0 ? 500 : 0);
    return position > starts[index] - anticipation &&
            position < ends[index] + tail
        ? letters
        : null;
  }

  /// Quarter-pixel steps let words at matching heights share one draw pass.
  static double _quantized(double lift) =>
      lift == 0 ? 0.0 : (lift * 4).round() * 0.25;

  @override
  void paint(Canvas canvas, Size size) {
    // By lift and by painter, see [_painterOf].
    final pendingClips = <(double, int), _WordSweepClip>{};
    final completedClips = <(double, int), _WordSweepClip>{};
    final partialBoxes = <(Rect, double, double, double, bool, int)>[];
    // One entry per glowing word: its parts with their lift and strength.
    final glows = <List<(Path, double, double)>>[];
    final position = currentPosition();
    var hasLift = false;
    for (var index = 0; index < segmentBoxes.length; index++) {
      final timed = index < starts.length && index < ends.length;
      final value = timed
          ? syncedLyricSegmentProgress(
              position: position,
              start: starts[index],
              end: ends[index],
            )
          : 0.0;
      final letters = timed ? _movingLetters(index, position) : null;
      final boxes = letters ?? segmentBoxes[index];
      final rawLift = highlightLift > 0 && timed
          ? highlightLift *
                syncedLyricSegmentLift(
                  position: position,
                  start: starts[index],
                  end: ends[index],
                )
          : 0.0;
      final lift = _quantized(rawLift);
      if (lift != 0) hasLift = true;
      final glow = glowSigma > 0 && timed && value > 0
          ? syncedLyricSegmentGlow(
              position: position,
              start: starts[index],
              end: ends[index],
            )
          : 0.0;
      final glowPath = letters == null && glow > 0.01 ? Path() : null;
      final glowParts = <(Path, double, double)>[];
      // Only the advancing edge and its glow need the widths and reading
      // order of the runs. Most words are fully pending or fully sung.
      if (letters == null && (value == 0 || (value == 1 && glowPath == null))) {
        if (highlightLift == 0 && value == 0) continue;
        for (final box in boxes) {
          if (box.width <= 0) continue;
          final ink = _inkOf(box);
          final key = (lift, _whole);
          if (highlightLift > 0) {
            pendingClips.putIfAbsent(key, _WordSweepClip.new).addRect(ink);
          }
          if (value == 1) {
            completedClips.putIfAbsent(key, _WordSweepClip.new).addRect(ink);
          }
        }
        continue;
      }
      final directions = index < segmentDirections.length
          ? segmentDirections[index]
          : const <TextDirection>[];
      final width = boxes.fold<double>(0, (sum, box) => sum + box.width);
      final last = letters == null ? 0.0 : 1 - boxes.last.width / width;
      var consumed = 0.0;
      for (var boxIndex = 0; boxIndex < boxes.length; boxIndex++) {
        final box = boxes[boxIndex];
        if (box.width <= 0) continue;
        // The letters of a word share its one direction.
        final run = letters == null ? boxIndex : 0;
        final rtl =
            run < directions.length && directions[run] == TextDirection.rtl;
        final at = consumed / width;
        final boxLift = letters == null
            ? lift
            : _quantized(
                highlightLift *
                    syncedLyricLetterLift(
                      position: position,
                      start: starts[index],
                      end: ends[index],
                      at: at,
                      last: last,
                    ),
              );
        if (boxLift != 0) hasLift = true;
        final part = letters == null ? _whole : boxIndex % 2;
        final ink = letters == null
            ? _inkOf(box)
            : _inkOf(box, [
                boxes.elementAtOrNull(boxIndex + 1),
                if (boxIndex > 0) boxes[boxIndex - 1],
              ]);
        final key = (boxLift, part);
        if (highlightLift > 0) {
          pendingClips.putIfAbsent(key, _WordSweepClip.new).addRect(ink);
        }
        // Keep the color sweep continuous across wrapping and font fallback,
        // independently of the movement shared by the whole word.
        final revealWidth = width * value - consumed;
        // A wide, soft leading edge reads as a smooth flow, not a wipe.
        final feather = ((highlightLift > 0 ? width : box.width) * 0.3).clamp(
          4.0,
          16.0,
        );
        // Only the sung part glows, so unsung letters never light up early.
        if (glowSigma > 0 &&
            revealWidth > 0 &&
            (glowPath != null || letters != null)) {
          final clampedReveal = revealWidth.clamp(0.0, box.width);
          final sung = rtl
              ? Rect.fromLTRB(
                  box.right - clampedReveal,
                  box.top,
                  box.right,
                  box.bottom,
                )
              : Rect.fromLTRB(
                  box.left,
                  box.top,
                  box.left + clampedReveal,
                  box.bottom,
                );
          if (glowPath != null) {
            glowPath.addRect(sung);
          } else {
            // In steps too fine to see, so letters that shine alike at one
            // height share a draw pass.
            final strength =
                (syncedLyricLetterGlow(
                          position: position,
                          start: starts[index],
                          end: ends[index],
                          at: at,
                        ) *
                        32)
                    .round() /
                32;
            if (strength > 0) {
              final previous = glowParts.lastOrNull;
              if (previous?.$2 == boxLift && previous?.$3 == strength) {
                previous!.$1.addRect(sung);
              } else {
                glowParts.add((Path()..addRect(sung), boxLift, strength));
              }
            }
          }
        }
        // How far the sweep is into the part's ink, and how much is left.
        final boundary = rtl ? box.right - revealWidth : box.left + revealWidth;
        final entered = rtl ? ink.right - boundary : boundary - ink.left;
        if (value == 1 || (value > 0 && entered >= ink.width)) {
          completedClips.putIfAbsent(key, _WordSweepClip.new).addRect(ink);
        } else if (value > 0 && entered > -feather) {
          partialBoxes.add((ink, boundary, boxLift, feather, rtl, part));
        }
        consumed += box.width;
      }
      if (glowPath != null) glowParts.add((glowPath, lift, glow));
      if (glowParts.isNotEmpty) glows.add(glowParts);
    }

    // Move both colors together, so a raised highlight never leaves a dim
    // duplicate behind. Most words share the resting or completed position.
    if (highlightLift > 0 && hasLift) {
      for (final MapEntry(key: (lift, part), value: clip)
          in pendingClips.entries) {
        _paintLiftedText(canvas, _painterOf(part, sung: false), clip, lift);
      }
    } else {
      pendingPainter.paint(canvas, Offset.zero);
    }

    // A blurred copy of the sung letters behind them. Usually at most one
    // held word glows, so the extra layer stays cheap.
    final glowFilter = _glowFilter;
    if (glowFilter != null) {
      for (final parts in glows) {
        var bounds = Rect.zero;
        var brightest = 0.0;
        for (final (clip, lift, glow) in parts) {
          final box = clip.getBounds().translate(0, -lift);
          bounds = brightest == 0 ? box : bounds.expandToInclude(box);
          brightest = math.max(brightest, glow);
        }
        canvas.saveLayer(
          bounds.inflate(glowSigma * 3),
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, 0.55 * brightest)
            ..imageFilter = glowFilter,
        );
        for (final (clip, lift, glow) in parts) {
          canvas.save();
          canvas.translate(0, -lift);
          canvas.clipPath(clip, doAntiAlias: false);
          highlightedPainter.paint(canvas, Offset.zero);
          if (glow < brightest) {
            // The letters share one blur; dim the ones that shine less.
            canvas.drawRect(
              clip.getBounds(),
              Paint()
                ..blendMode = BlendMode.dstIn
                ..color = Color.fromRGBO(0, 0, 0, glow / brightest),
            );
          }
          canvas.restore();
        }
        canvas.restore();
      }
    }

    // Add each partial box's solid prefix into completedClips so saveLayer
    // only allocates an offscreen buffer for the narrow feather strip.
    final featherStrips = <(Rect, Rect, double, bool, int)>[];
    for (final (box, boundary, lift, feather, rtl, part) in partialBoxes) {
      final solidRect = rtl
          ? Rect.fromLTRB(
              boundary.clamp(box.left, box.right),
              box.top,
              box.right,
              box.bottom,
            )
          : Rect.fromLTRB(
              box.left,
              box.top,
              boundary.clamp(box.left, box.right),
              box.bottom,
            );
      if (solidRect.width > 0) {
        completedClips
            .putIfAbsent((lift, part), _WordSweepClip.new)
            .addRect(solidRect);
      }
      final shaderRect = rtl
          ? Rect.fromLTRB(boundary - feather, box.top, boundary, box.bottom)
          : Rect.fromLTRB(boundary, box.top, boundary + feather, box.bottom);
      // Half a pixel over the solid prefix, so no column falls between them.
      final featherRect =
          (rtl
                  ? Rect.fromLTRB(
                      shaderRect.left,
                      box.top,
                      boundary + 0.5,
                      box.bottom,
                    )
                  : Rect.fromLTRB(
                      boundary - 0.5,
                      box.top,
                      shaderRect.right,
                      box.bottom,
                    ))
              .intersect(box);
      if (featherRect.width > 0 && featherRect.height > 0) {
        featherStrips.add((featherRect, shaderRect, lift, rtl, part));
      }
    }

    for (final MapEntry(key: (lift, part), value: clip)
        in completedClips.entries) {
      _paintLiftedText(canvas, _painterOf(part, sung: true), clip, lift);
    }

    for (final (featherRect, shaderRect, lift, rtl, part) in featherStrips) {
      canvas.save();
      canvas.translate(0, -lift);
      canvas.clipRect(featherRect);
      canvas.saveLayer(featherRect, _layerPaint);
      _painterOf(part, sung: true).paint(canvas, Offset.zero);
      final mask = Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          colors: rtl
              ? const [Colors.transparent, Colors.white]
              : const [Colors.white, Colors.transparent],
        ).createShader(shaderRect);
      // Past the clip on every side: a mask ending on part of a pixel left a
      // bright column at the soft edge.
      canvas.drawRect(featherRect.inflate(1), mask);
      canvas.restore();
      canvas.restore();
    }
  }

  void _paintLiftedText(
    Canvas canvas,
    TextPainter painter,
    _WordSweepClip clip,
    double lift,
  ) {
    canvas.save();
    canvas.translate(0, -lift);
    clip.apply(canvas);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TimedLyricSweepPainter oldDelegate) {
    return oldDelegate.segmentBoxes != segmentBoxes ||
        oldDelegate.segmentDirections != segmentDirections ||
        oldDelegate.letterBoxes != letterBoxes ||
        oldDelegate.starts != starts ||
        oldDelegate.ends != ends ||
        oldDelegate.currentPosition != currentPosition ||
        oldDelegate.highlightLift != highlightLift ||
        oldDelegate.glowSigma != glowSigma ||
        oldDelegate.pendingPainter != pendingPainter ||
        oldDelegate.highlightedPainter != highlightedPainter;
  }
}
