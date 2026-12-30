import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/routes/now_playing_route.dart'
    show NowPlayingRoute, kNowPlayingArtworkHeroTag;
import 'package:mornye/routes/player_morph.dart'
    show PlayerMorphCopy, playerMorphTitleStyle;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show wideCollection;
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopSoftwareRenderingFor;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart'
    show audiobookLength;
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_kinds/player_chapters_sheet.dart'
    show playerChapterTitle;
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart'
    show SkipSecondsIcon, watchSkipSeconds;
import 'package:mornye/widgets/progress_wave.dart';
import 'package:mornye/widgets/spoken/spoken_now.dart';

/// Corner of the player in a song row.
const double rowPlayerRadius = 28;

/// Corners of the floating mini player and of the cover in it.
const double floatingCardRadius = 20;
const double floatingCoverRadius = 10;

const double _height = 84;
const double _coverSide = 58;
const double _coverStart = 17;
const double _textStart = 90;
const double _buttonSide = 48;
const double _buttonEnd = 14;
const double _buttonGap = 8;
const double _textEnd = _buttonEnd + _buttonSide + 14;
const double _waveHeight = 20;
const double _lineGap = 3;

/// The player of an episode or a book: its lines beside the cover, and under
/// them the wave with a skip on either side of pause.
const double _spokenCover = 56;
const double _spokenCoverStart = 18;
const double _spokenTextStart = 86;
const double _spokenTop = 14;
const double _spokenFoot = 13;
const double _spokenPauseWidth = 56;

TextStyle rowPlayerTitleStyle(TextTheme theme) =>
    theme.titleMedium!.copyWith(fontSize: 18, fontWeight: FontWeight.w700);

TextStyle _timeStyle(TextTheme theme) => theme.labelLarge!.copyWith(
  fontFeatures: const [FontFeature.tabularFigures()],
);

double _lineHeight(TextStyle style, TextScaler scaler) =>
    scaler.scale(style.fontSize!) * (style.height ?? 1.3);

TextStyle _leftStyle(TextTheme theme) => theme.bodyMedium!.copyWith(
  fontWeight: FontWeight.w500,
  fontFeatures: const [FontFeature.tabularFigures()],
);

double _spokenHead(TextTheme theme, TextScaler scaler) => math.max(
  _spokenCover,
  _lineHeight(rowPlayerTitleStyle(theme), scaler) +
      _lineHeight(_leftStyle(theme), scaler) +
      2,
);

/// How tall the player is in a song row, or in one of an episode or a
/// chapter while [spoken].
double rowPlayerHeight(BuildContext context, {bool spoken = false}) {
  final theme = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);
  if (spoken) {
    return _spokenTop +
        _spokenHead(theme, scaler) +
        // On a wide page the buttons stand clear of the lines.
        (wideCollection(context) ? -4 : 8) +
        _buttonSide +
        _spokenFoot;
  }
  return math.max(
    _height,
    _lineHeight(rowPlayerTitleStyle(theme), scaler) +
        _lineGap +
        math.max(_waveHeight, _lineHeight(_timeStyle(theme), scaler)) +
        28,
  );
}

/// What the player shows in a song row: the song's cover in a turning soft
/// shape, its title, how far it is, and pause. Toward [look] 1 the cover and
/// title take their places in the floating mini player.
class RowPlayerFace extends ConsumerStatefulWidget {
  const RowPlayerFace({
    super.key,
    required this.item,
    this.live = false,
    this.look = 0,
    this.dockTitles,
    this.dockWidth,
    this.coverKey,
    this.titleKey,
    this.coverFlies = false,
    this.showsCover = true,
  });

  /// The cover is the end of its flight to a tablet's full player.
  final bool coverFlies;

  /// False where that flight draws the cover.
  final bool showsCover;

  final MediaItem item;

  /// Takes touches and scrolls a long title; a copy on its way does not.
  final bool live;
  final double look;

  /// The two lines of the floating card, from its corner, and its width.
  final Rect? dockTitles;
  final double? dockWidth;

  final Key? coverKey;
  final Key? titleKey;

  @override
  ConsumerState<RowPlayerFace> createState() => _RowPlayerFaceState();
}

class _RowPlayerFaceState extends ConsumerState<RowPlayerFace> {
  /// Where a finger drags an episode or a chapter to, in seconds.
  final _scrub = ValueNotifier<int?>(null);

  /// The parts that a flight, which only changes [RowPlayerFace.look], shows
  /// again in every frame, each with what else it was built from.
  final _parts = <_Part, (Object?, Widget)>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _parts.clear();
  }

  @override
  void didUpdateWidget(RowPlayerFace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.item, oldWidget.item) ||
        widget.live != oldWidget.live) {
      _parts.clear();
    }
  }

  @override
  void dispose() {
    _scrub.dispose();
    super.dispose();
  }

  Widget _part(_Part part, Object? of, Widget Function() build) {
    final kept = _parts[part];
    if (kept != null && kept.$1 == of) return kept.$2;
    final widget = build();
    _parts[part] = (of, widget);
    return widget;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final look = widget.look;
    final spoken = mediaKindOf(item).isSpoken;
    final window = spoken ? ref.watch(spokenWindowProvider) : null;
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ink = scheme.onPrimaryContainer;
    final copy = PlayerMorphCopy.maybeOf(context);
    final held = copy?.lines ?? 1.0;
    final own = (copy?.fading ?? 1) * (1 - segment(look, 0, .45));
    final dockTitle = textTheme.bodyLarge!.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    );
    // Over a growing player its letters turn into the page's.
    final rowTitle = playerMorphTitleStyle(
      textTheme,
      rowPlayerTitleStyle(textTheme),
      copy?.fading ?? 1,
    ).copyWith(color: ink);
    // A row names the chapter, the floating card the file it is in.
    final chapter = window == null || window.chapter < 0
        ? null
        : playerChapterTitle(
            context.l10n,
            ref.watch(playerChaptersProvider)[window.chapter],
            window.chapter,
          );
    final renamed = chapter != null && chapter != item.title;
    Widget title = ExplicitTrackTitle(
      title: renamed && look < .5 ? chapter : item.title,
      explicit: parseExplicitFlag(item.extras?['explicit']) == true,
      style: look == 0 ? rowTitle : TextStyle.lerp(rowTitle, dockTitle, look),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (widget.live) {
      title = OverflowMarquee(
        resetKey: (item.id, chapter ?? item.title),
        playing: playing,
        maxCycles:
            MaterialMotionScope.of(context).atLeast(MaterialMotionTier.high)
            ? null
            : 2,
        child: title,
      );
    }
    Widget seen(double opacity, Widget child) =>
        Opacity(opacity: opacity, child: child);
    Widget cover = _RowCover(
      coverKey: widget.coverKey,
      look: look,
      playing: playing && !loading && widget.showsCover && held > 0,
      child: _part(
        _Part.cover,
        null,
        () => PlayerArtwork(
          artUri: item.artUri?.toString(),
          colorScheme: scheme,
          cacheWidth: PlayerArtwork.miniCacheWidth,
          iconSize: 24,
          crossfade: widget.live ? _coverFade(context) : null,
        ),
      ),
    );
    if (widget.coverFlies) {
      cover = Hero(
        tag: kNowPlayingArtworkHeroTag,
        createRectTween: NowPlayingRoute.landingFlight,
        flightShuttleBuilder: NowPlayingRoute.coverShuttle,
        transitionOnUserGestures: true,
        child: cover,
      );
    }
    // A tablet's row has the room for both buttons of the floating card.
    final wide = wideCollection(context);
    final artist = look > 0 ? playerSubtitle(context, ref, item) : null;

    return CustomMultiChildLayout(
      delegate: _FaceLayout(
        wide: wide,
        head: spoken
            ? _spokenHead(textTheme, MediaQuery.textScalerOf(context))
            : null,
        look: look,
        coverMini: context.tokens.coverMini,
        dockTitles: widget.dockTitles,
        dockWidth: widget.dockWidth,
        textDirection: Directionality.of(context),
      ),
      children: [
        LayoutId(
          id: _Part.cover,
          child: seen(widget.showsCover ? held : 0, cover),
        ),
        LayoutId(
          id: _Part.title,
          child: seen(
            renamed && look > 0 ? held * (look * 2 - 1).abs() : held,
            KeyedSubtree(key: widget.titleKey, child: title),
          ),
        ),
        if (artist != null)
          LayoutId(
            id: _Part.artist,
            child: seen(
              segment(look, .4, 1),
              _part(
                _Part.artist,
                artist,
                () => Text(
                  artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        if (own > 0) ...[
          LayoutId(
            id: _Part.progress,
            child: seen(
              own,
              _part(
                _Part.progress,
                (playing && !loading, window),
                () => _RowProgress(
                  item: item,
                  live: widget.live,
                  playing: playing && !loading,
                  color: ink,
                  timeStyle: _timeStyle(textTheme).copyWith(color: ink),
                  window: window,
                  scrub: spoken ? _scrub : null,
                ),
              ),
            ),
          ),
          LayoutId(
            id: _Part.button,
            child: seen(
              own,
              _part(
                _Part.button,
                (playing, loading),
                () => _PauseButton(
                  live: widget.live,
                  playing: playing,
                  loading: loading,
                  width: spoken ? _spokenPauseWidth : _buttonSide,
                ),
              ),
            ),
          ),
          if (spoken) ...[
            LayoutId(
              id: _Part.left,
              child: seen(
                own,
                _part(
                  _Part.left,
                  null,
                  () => _SpokenLeft(
                    scrub: _scrub,
                    style: _leftStyle(
                      textTheme,
                    ).copyWith(color: ink.withValues(alpha: 0.86)),
                  ),
                ),
              ),
            ),
            for (final (part, forward) in const [
              (_Part.back, false),
              (_Part.next, true),
            ])
              LayoutId(
                id: part,
                child: seen(
                  own,
                  _part(
                    part,
                    null,
                    () => _SkipButton(
                      live: widget.live,
                      forward: forward,
                      color: ink,
                    ),
                  ),
                ),
              ),
          ] else if (wide)
            LayoutId(
              id: _Part.next,
              child: seen(
                own,
                _part(_Part.next, null, () => _NextButton(live: widget.live)),
              ),
            ),
        ],
      ],
    );
  }

  static AppMotionSpec _coverFade(BuildContext context) => AppMotion.effects(
    context,
    const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
  );
}

enum _Part { cover, title, artist, left, progress, back, button, next }

class _FaceLayout extends MultiChildLayoutDelegate {
  _FaceLayout({
    required this.wide,
    required this.head,
    required this.look,
    required this.coverMini,
    required this.dockTitles,
    required this.dockWidth,
    required this.textDirection,
  });

  final bool wide;

  /// How tall the cover and the lines are over the wave of an episode or a
  /// book; null for a song, whose parts share one row.
  final double? head;
  final double look;
  final double coverMini;
  final Rect? dockTitles;
  final double? dockWidth;
  final TextDirection textDirection;

  /// How much further from the end pause is where next follows it.
  double get _nextRoom => wide && head == null ? _buttonSide + _buttonGap : 0;

  @override
  void performLayout(Size size) {
    final textEnd = _textEnd + _nextRoom;
    final rtl = textDirection == TextDirection.rtl;
    void put(_Part part, double start, double top, Size child) => positionChild(
      part,
      Offset(rtl ? size.width - start - child.width : start, top),
    );

    final middle = size.height / 2;
    final head = this.head;
    final spoken = head != null;
    final side = mix(spoken ? _spokenCover : _coverSide, coverMini, look);
    final headMiddle = spoken ? _spokenTop + head / 2 : middle;
    put(
      _Part.cover,
      mix(spoken ? _spokenCoverStart : _coverStart, 10, look),
      mix(headMiddle, middle, look) - side / 2,
      layoutChild(_Part.cover, BoxConstraints.tight(Size.square(side))),
    );

    // The floating card's own lines, wherever its text size puts them.
    final lines = dockTitles;
    final width = dockWidth ?? size.width;
    final dockStart = lines == null
        ? coverMini + 22
        : rtl
        ? width - lines.right
        : lines.left;
    final dockEnd = lines == null
        ? textEnd
        : rtl
        ? lines.left
        : width - lines.right;
    final start = mix(spoken ? _spokenTextStart : _textStart, dockStart, look);
    final end = mix(spoken ? 20 : textEnd, dockEnd, look);
    final room = math.max(0.0, size.width - start - end);
    final title = layoutChild(_Part.title, BoxConstraints(maxWidth: room));
    if (spoken) {
      _layoutSpoken(size, title, start, headMiddle, put);
      if (hasChild(_Part.artist)) {
        final artist = layoutChild(
          _Part.artist,
          BoxConstraints(maxWidth: room),
        );
        put(
          _Part.artist,
          start,
          lines == null ? middle : lines.bottom - artist.height,
          artist,
        );
      }
      return;
    }
    final progress = hasChild(_Part.progress)
        ? layoutChild(
            _Part.progress,
            BoxConstraints.tightFor(
              width: math.max(0, size.width - _textStart - textEnd),
            ),
          )
        : const Size(0, _waveHeight);
    final rowTop = middle - (title.height + _lineGap + progress.height) / 2;
    final dockTop = lines?.top ?? middle - title.height;
    put(_Part.title, start, mix(rowTop, dockTop, look), title);
    if (hasChild(_Part.progress)) {
      put(
        _Part.progress,
        _textStart,
        rowTop + title.height + _lineGap,
        progress,
      );
    }
    if (hasChild(_Part.artist)) {
      final artist = layoutChild(_Part.artist, BoxConstraints(maxWidth: room));
      put(
        _Part.artist,
        start,
        lines == null ? middle : lines.bottom - artist.height,
        artist,
      );
    }
    for (final (part, end) in [
      (_Part.button, _buttonEnd + _nextRoom),
      (_Part.next, _buttonEnd),
    ]) {
      if (!hasChild(part)) continue;
      final button = layoutChild(part, const BoxConstraints());
      put(
        part,
        size.width - end - button.width,
        middle - button.height / 2,
        button,
      );
    }
  }

  void _layoutSpoken(
    Size size,
    Size title,
    double start,
    double headMiddle,
    void Function(_Part part, double start, double top, Size child) put,
  ) {
    final left = hasChild(_Part.left)
        ? layoutChild(
            _Part.left,
            BoxConstraints(
              maxWidth: math.max(0, size.width - _spokenTextStart - 20),
            ),
          )
        : Size.zero;
    final top = headMiddle - (title.height + 2 + left.height) / 2;
    final dockTop = dockTitles?.top ?? size.height / 2 - title.height;
    put(_Part.title, start, mix(top, dockTop, look), title);
    if (hasChild(_Part.left)) {
      put(_Part.left, _spokenTextStart, top + title.height + 2, left);
    }
    if (!hasChild(_Part.progress)) return;
    final middle = size.height - _spokenFoot - _buttonSide / 2;
    var end = 14.0;
    for (final part in const [_Part.next, _Part.button, _Part.back]) {
      final button = layoutChild(part, const BoxConstraints());
      put(
        part,
        size.width - end - button.width,
        middle - button.height / 2,
        button,
      );
      end += button.width + 2;
    }
    const from = 24.0;
    final wave = layoutChild(
      _Part.progress,
      BoxConstraints.tightFor(width: math.max(0, size.width - from - end - 8)),
    );
    put(_Part.progress, from, middle - wave.height / 2, wave);
  }

  @override
  bool shouldRelayout(_FaceLayout oldDelegate) =>
      wide != oldDelegate.wide ||
      head != oldDelegate.head ||
      look != oldDelegate.look ||
      coverMini != oldDelegate.coverMini ||
      dockTitles != oldDelegate.dockTitles ||
      dockWidth != oldDelegate.dockWidth ||
      textDirection != oldDelegate.textDirection;
}

/// A row may show a moving wave while its cover is still or in a flight.
class _RowCover extends StatefulWidget {
  const _RowCover({
    required this.playing,
    required this.child,
    this.look = 0,
    this.coverKey,
  });

  final bool playing;
  final Widget child;
  final double look;
  final Key? coverKey;

  @override
  State<_RowCover> createState() => _RowCoverState();
}

class _RowCoverState extends State<_RowCover> {
  bool _turns = false;

  void _setTurns(bool turns) {
    if (_turns == turns) return;
    _turns = turns;
    turns
        ? PlayingPhase.retain(wave: false)
        : PlayingPhase.release(wave: false);
  }

  @override
  void dispose() {
    _setTurns(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _setTurns(
      widget.playing &&
          widget.look < 1 &&
          TickerMode.valuesOf(context).enabled &&
          MaterialMotionScope.allows(context, MaterialMotionTier.high) &&
          !desktopSoftwareRenderingFor(context),
    );
    return ClipPath(
      key: widget.coverKey,
      clipper: _CoverClipper(widget.look, moving: _turns),
      child: widget.child,
    );
  }
}

/// The cover's outline, from the turning soft shape of a row to the floating
/// card's square.
class _CoverClipper extends CustomClipper<Path> {
  _CoverClipper(this.look, {required bool moving})
    : _held = moving ? null : PlayingPhase.turn.value,
      super(reclip: moving ? PlayingPhase.turn : null);

  final double look;
  final double? _held;

  @override
  Path getClip(Size size) {
    final half = size.shortestSide / 2;
    final angle = (_held ?? PlayingPhase.turn.value) * math.pi * 2;
    if (look == 0) {
      return placePath(
        SoftShape.cookie9.path,
        size.width / 2,
        size.height / 2,
        half,
        angle,
      );
    }
    return heroOutline(
      center: size.center(Offset.zero),
      half: half,
      top: floatingCoverRadius,
      bottom: floatingCoverRadius,
      melt: 1 - look,
      shape: SoftShape.cookie9.radii,
      turn: angle,
    );
  }

  @override
  bool shouldReclip(_CoverClipper oldClipper) =>
      look != oldClipper.look || _held != oldClipper._held;
}

class _PauseButton extends ConsumerWidget {
  const _PauseButton({
    required this.live,
    required this.playing,
    required this.loading,
    this.width = _buttonSide,
  });

  final bool live;
  final bool playing;
  final bool loading;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final label = playing ? context.l10n.actionPause : context.l10n.tooltipPlay;
    final morph = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final button = TweenAnimationBuilder<double>(
      tween: Tween(end: playing ? 15 : _buttonSide / 2),
      duration: morph.duration,
      curve: morph.curve,
      builder: (context, radius, child) => Material(
        animationDuration: Duration.zero,
        color: scheme.primary,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            radius.clamp(0.0, _buttonSide / 2),
          ),
        ),
        child: child,
      ),
      child: InkWell(
        key: live ? const ValueKey('row-player-play-pause') : null,
        onTap: !live || loading
            ? null
            : () => ref
                  .read(musicPlayerControllerProvider)
                  .togglePlayPause(playing),
        child: SizedBox(
          width: width,
          height: _buttonSide,
          child: Center(
            child: loading
                ? AppLoadingIndicator(
                    size: 22,
                    strokeWidth: 2.5,
                    color: scheme.onPrimary,
                  )
                : GlyphSwap(
                    value: playing,
                    child: AppIcon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 26,
                      color: scheme.onPrimary,
                    ),
                  ),
          ),
        ),
      ),
    );
    if (!live) return button;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        child: ExpressivePressable.tracking(enabled: !loading, child: button),
      ),
    );
  }
}

/// How long the episode or chapter still takes, or the place a finger drags
/// it to.
class _SpokenLeft extends ConsumerWidget {
  const _SpokenLeft({this.scrub, required this.style});

  final ValueNotifier<int?>? scrub;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = ref.watch(spokenLeftProvider);
    Widget line(int? seconds) => RollingCountText(
      seconds != null
          ? formatPlayerClock(seconds)
          : left == null
          ? ''
          : context.l10n.audiobookTimeLeft(audiobookLength(context, left)),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final scrub = this.scrub;
    return scrub == null
        ? line(null)
        : ValueListenableBuilder(
            valueListenable: scrub,
            builder: (context, seconds, _) => line(seconds),
          );
  }
}

/// Jumps back or ahead by the seconds of the settings.
class _SkipButton extends ConsumerWidget {
  const _SkipButton({
    required this.live,
    required this.forward,
    required this.color,
  });

  final bool live;
  final bool forward;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skip = watchSkipSeconds(ref);
    final seconds = forward ? skip.forward : skip.back;
    final button = Material(
      type: MaterialType.transparency,
      child: InkResponse(
        key: live ? ValueKey('row-player-skip-$forward') : null,
        radius: _buttonSide / 2,
        onTap: !live
            ? null
            : () {
                final controller = ref.read(musicPlayerControllerProvider);
                forward ? controller.skipForward() : controller.skipBack();
              },
        child: SizedBox.square(
          dimension: _buttonSide,
          child: Center(
            child: SkipSecondsIcon(
              seconds: seconds,
              forward: forward,
              size: 29,
              color: color,
            ),
          ),
        ),
      ),
    );
    if (!live) return button;
    final label = forward
        ? context.l10n.playerSkipForward(seconds)
        : context.l10n.playerSkipBack(seconds);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: () {
          final controller = ref.read(musicPlayerControllerProvider);
          forward ? controller.skipForward() : controller.skipBack();
        },
        child: ExpressivePressable.tracking(child: button),
      ),
    );
  }
}

class _NextButton extends ConsumerWidget {
  const _NextButton({required this.live});

  final bool live;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = Theme.of(context).colorScheme.onPrimaryContainer;
    final button = Material(
      color: ink.withValues(alpha: 0.14),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      child: InkWell(
        key: live ? const ValueKey('row-player-next') : null,
        onTap: live ? ref.read(musicPlayerControllerProvider).next : null,
        child: SizedBox.square(
          dimension: _buttonSide,
          child: Center(
            child: AppIcon(Icons.skip_next_rounded, size: 24, color: ink),
          ),
        ),
      ),
    );
    if (!live) return button;
    final label = context.l10n.nowPlayingNextTrack;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        child: ExpressivePressable.tracking(child: button),
      ),
    );
  }
}

/// The player in a row of a computer's song table: the turning cover with
/// play or pause under the pointer, the song, and its wave up to the time,
/// which stands where the other rows have their length.
class TableRowPlayer extends ConsumerStatefulWidget {
  const TableRowPlayer({
    super.key,
    required this.title,
    required this.artist,
    required this.color,
    required this.hovered,
    required this.isLive,
    required this.trailing,
  });

  /// How tall the row is at the usual text size.
  static double heightFor(BuildContext context) => math.max(
    68,
    MediaQuery.textScalerOf(context).scale(_titleSize + _artistSize) * 1.4 + 20,
  );

  static const _titleSize = 15.5;
  static const _artistSize = 13.5;
  static const _side = 50.0;
  static const _coverStart = 9.0;
  static const _titleStart = 74.0;
  static const _timeWidth = 52.0;

  final String title;
  final String? artist;

  /// The color of what stands on the row's fill.
  final Color color;
  final ValueListenable<bool> hovered;

  /// Whether the row still has the song. While it fades out after a change
  /// it keeps showing the one it had.
  final ValueGetter<bool> isLive;

  /// The room after the time.
  final double trailing;

  @override
  ConsumerState<TableRowPlayer> createState() => _TableRowPlayerState();
}

class _TableRowPlayerState extends ConsumerState<TableRowPlayer> {
  static const _hour = Duration(hours: 1);

  MediaItem? _item;
  bool _live = true;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(currentMediaItemProvider).value;
    final live = _live = widget.isLive() && now != null;
    final item = live ? _item = now : _item;
    final playing = ref.watch(playbackPlayingProvider);
    final loading = live && ref.watch(playbackLoadingProvider);
    if (item == null) return const SizedBox.shrink();
    final color = widget.color;
    final textTheme = Theme.of(context).textTheme;
    final artist = widget.artist;
    final spoken = live && mediaKindOf(item).isSpoken;
    final window = spoken ? ref.watch(spokenWindowProvider) : null;
    final long = window != null && window.to - window.from >= _hour;
    final second = textTheme.bodyMedium?.copyWith(
      fontSize: TableRowPlayer._artistSize,
      color: color,
    );
    final row = Padding(
      padding: EdgeInsetsDirectional.only(
        start: TableRowPlayer._coverStart,
        end: widget.trailing,
      ),
      child: Row(
        children: [
          RepaintBoundary(
            child: _cover(context, item, playing: playing, loading: loading),
          ),
          const SizedBox(
            width:
                TableRowPlayer._titleStart -
                TableRowPlayer._coverStart -
                TableRowPlayer._side,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  SizedBox(
                    width: math.min(230, constraints.maxWidth * 0.4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodyMedium?.copyWith(
                            fontSize: TableRowPlayer._titleSize,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                        if (spoken)
                          _SpokenLeft(style: second!)
                        else if (artist != null && artist.isNotEmpty)
                          Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: second,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _RowProgress(
                      item: item,
                      live: live,
                      pointer: true,
                      playing: playing && !loading,
                      color: color,
                      timeStyle: _timeStyle(textTheme).copyWith(color: color),
                      timeWidth: TableRowPlayer._timeWidth + (long ? 14 : 0),
                      window: window,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return PlayingInView(child: row);
  }

  Widget _cover(
    BuildContext context,
    MediaItem item, {
    required bool playing,
    required bool loading,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 120), Curves.linear),
    );
    final toggle = loading || !_live
        ? null
        : () =>
              ref.read(musicPlayerControllerProvider).togglePlayPause(playing);
    return Semantics(
      button: true,
      label: playing ? context.l10n.actionPause : context.l10n.tooltipPlay,
      onTap: toggle,
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('table-player-play-pause'),
        onTap: toggle,
        child: SizedBox.square(
          dimension: TableRowPlayer._side,
          child: _RowCover(
            playing: _live && playing && !loading,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PlayerArtwork(
                  artUri: item.artUri?.toString(),
                  colorScheme: scheme,
                  cacheWidth: PlayerArtwork.miniCacheWidth,
                  iconSize: 22,
                  crossfade: _RowPlayerFaceState._coverFade(context),
                ),
                ValueListenableBuilder(
                  valueListenable: widget.hovered,
                  builder: (context, hovered, child) => AnimatedOpacity(
                    opacity: hovered || loading ? 1 : 0,
                    duration: fade.duration,
                    curve: fade.curve,
                    child: child,
                  ),
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.45),
                    child: Center(
                      child: loading
                          ? const AppLoadingIndicator(
                              size: 20,
                              strokeWidth: 2.5,
                              color: Colors.white,
                            )
                          : GlyphSwap(
                              value: playing,
                              child: AppIcon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 26,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How far the song is, as a wave that moves while it plays, and the time.
/// A sideways drag along the wave moves through the song.
class _RowProgress extends ConsumerStatefulWidget {
  const _RowProgress({
    required this.item,
    required this.live,
    required this.playing,
    required this.color,
    required this.timeStyle,
    this.pointer = false,
    this.timeWidth,
    this.window,
    this.scrub,
  });

  final MediaItem item;

  /// The stretch of the item the wave shows, as a chapter; all of it when
  /// null.
  final SpokenWindow? window;

  /// Takes the place a finger drags to, in seconds, in place of the time
  /// after the wave.
  final ValueNotifier<int?>? scrub;

  final bool live;
  final bool playing;
  final Color color;
  final TextStyle timeStyle;

  /// A mouse also clicks the wave, and sees the time it drags to over it.
  final bool pointer;

  /// The time ends its own column of this width.
  final double? timeWidth;

  @override
  ConsumerState<_RowProgress> createState() => _RowProgressState();
}

class _RowProgressState extends ConsumerState<_RowProgress> {
  final _shown = ValueNotifier(0.0);
  final _seconds = ValueNotifier(0);
  final _waveKey = GlobalKey();
  bool _moves = false;

  /// Where a finger has dragged the song to, kept until playback is there.
  double? _dragged;
  // Only the pointer's moves change the tooltip. A playback report doesn't.
  final _preview = ValueNotifier<double?>(null);
  bool get _dragging => _preview.value != null;
  Timer? _wait;

  void _move(bool moves) {
    if (_moves == moves) return;
    _moves = moves;
    moves
        ? PlayingPhase.retain(turn: false)
        : PlayingPhase.release(turn: false);
  }

  Duration get _from => widget.window?.from ?? Duration.zero;

  /// An episode or a book can take hours, which a song's clock leaves out.
  String _clock(num seconds) =>
      widget.window == null ? formatClock(seconds) : formatPlayerClock(seconds);

  double get _length =>
      ((widget.window?.to ?? widget.item.duration ?? Duration.zero) - _from)
          .inMilliseconds /
      1000;

  void _show(Duration position) {
    final length = _length;
    final at = math.max(0, (position - _from).inMilliseconds) / 1000;
    if (_dragged case final dragged?) {
      final there = length > 0 && (at - dragged * length).abs() < 1.5;
      if (_dragging || !there) {
        _publish(dragged, dragged * length);
        return;
      }
      _dragged = null;
    }
    _publish(length > 0 ? (at / length).clamp(0.0, 1.0) : 0, at);
  }

  void _publish(double progress, double seconds) {
    _shown.value = progress;
    _seconds.value = seconds.floor();
  }

  void _drag(Offset at) {
    final wave = _waveKey.currentContext?.findRenderObject() as RenderBox?;
    final width = wave?.size.width ?? 0;
    if (width <= 0 || _length <= 0) return;
    final x = wave!.globalToLocal(at).dx;
    final along = Directionality.of(context) == TextDirection.rtl
        ? 1 - x / width
        : x / width;
    _dragged = along.clamp(0.0, 1.0);
    _publish(_dragged!, _dragged! * _length);
    _preview.value = _dragged;
    widget.scrub?.value = _seconds.value;
  }

  void _drop({required bool seeks}) {
    _preview.value = null;
    widget.scrub?.value = null;
    final to = _dragged;
    if (!seeks ||
        to == null ||
        ref.read(currentMediaItemProvider).value?.id != widget.item.id) {
      _dragged = null;
      _show(ref.read(playbackPositionProvider));
      return;
    }
    ref
        .read(musicPlayerControllerProvider)
        .seek(_from + Duration(milliseconds: (to * _length * 1000).round()));
    // A seek the player turns down does not hold the wave.
    _wait?.cancel();
    _wait = Timer(const Duration(seconds: 2), () {
      if (!mounted || _dragging || _dragged != to) return;
      _dragged = null;
      _show(ref.read(playbackPositionProvider));
    });
  }

  @override
  void didUpdateWidget(_RowProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.window?.from != widget.window?.from) {
      _dragged = null;
      _preview.value = null;
    }
  }

  @override
  void dispose() {
    _move(false);
    _wait?.cancel();
    _preview.dispose();
    _shown.dispose();
    _seconds.dispose();
    super.dispose();
  }

  Widget _gestures({required Widget child}) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    onTapUp: widget.pointer
        ? (details) {
            _drag(details.globalPosition);
            _drop(seeks: true);
          }
        : null,
    onHorizontalDragStart: (details) => _drag(details.globalPosition),
    onHorizontalDragUpdate: (details) => _drag(details.globalPosition),
    onHorizontalDragEnd: (_) => _drop(seeks: true),
    onHorizontalDragCancel: () => _drop(seeks: false),
    child: child,
  );

  /// The wave with room around it for the pointer.
  Widget _pointerWave(BuildContext context, Widget wave) {
    final scheme = Theme.of(context).colorScheme;
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 100), Curves.linear),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: _gestures(
        child: SizedBox(
          height: 44,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(child: wave),
              Positioned(
                left: 0,
                right: 0,
                top: -11,
                child: ValueListenableBuilder(
                  valueListenable: _preview,
                  builder: (context, preview, _) => AnimatedOpacity(
                    opacity: preview == null ? 0 : 1,
                    duration: fade.duration,
                    curve: fade.curve,
                    child: Align(
                      alignment: AlignmentDirectional(_shown.value * 2 - 1, 0),
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: scheme.inverseSurface,
                          shape: const StadiumBorder(),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          child: Text(
                            _clock(_seconds.value),
                            style: widget.timeStyle.copyWith(
                              fontSize: 12,
                              color: scheme.onInverseSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _show(ref.read(playbackPositionProvider));
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (!widget.pointer || widget.live);
    if (visible) {
      ref.listen(playbackPositionProvider, (_, next) => _show(next));
    }
    final still = MediaQuery.disableAnimationsOf(context);
    _move(
      visible &&
          widget.playing &&
          _length > 0 &&
          MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
          !desktopSoftwareRenderingFor(context),
    );
    final painted = TweenAnimationBuilder<double>(
      tween: Tween(end: widget.playing && !still ? 1 : 0),
      duration: still
          ? Duration.zero
          : MotionPace.duration(const Duration(milliseconds: 260)),
      curve: Curves.easeInOut,
      builder: (context, swell, _) => CustomPaint(
        size: const Size(double.infinity, _waveHeight),
        painter: ProgressWavePainter(
          progress: _shown,
          phase: PlayingPhase.wave,
          moving: _moves,
          swell: swell,
          color: widget.color,
          textDirection: Directionality.of(context),
        ),
      ),
    );
    final Widget wave = RepaintBoundary(key: _waveKey, child: painted);
    // A finger gets the height of a button to drag it by.
    if (widget.scrub != null) {
      return _spoken(
        SizedBox(
          height: _buttonSide,
          child: Center(child: wave),
        ),
      );
    }
    final line = Row(
      children: [
        Expanded(
          child: widget.pointer && widget.live
              ? _pointerWave(context, wave)
              : wave,
        ),
        const SizedBox(width: 10),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: widget.timeWidth ?? 0),
          child: ValueListenableBuilder(
            valueListenable: _seconds,
            builder: (context, seconds, _) => Text(
              _clock(seconds),
              style: widget.timeStyle,
              maxLines: 1,
              textAlign: TextAlign.end,
            ),
          ),
        ),
      ],
    );
    return _spoken(line);
  }

  /// [line] with its gestures and what a screen reader says of it.
  Widget _spoken(Widget line) {
    if (!widget.live) return line;
    final spoken = ValueListenableBuilder(
      valueListenable: _seconds,
      child: line,
      builder: (context, _, line) => Semantics(
        role: SemanticsRole.progressBar,
        minValue: '0',
        maxValue: '100',
        value: '${(_shown.value * 100).round()}%',
        child: ExcludeSemantics(child: line),
      ),
    );
    return widget.pointer ? spoken : _gestures(child: spoken);
  }
}
