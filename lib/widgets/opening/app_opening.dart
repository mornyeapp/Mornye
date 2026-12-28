import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon_mark.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/opening/opening_beat.dart';
import 'package:mornye/widgets/opening/opening_keep.dart';
import 'package:mornye/widgets/opening/opening_places.dart';
import 'package:mornye/widgets/page_ground.dart';

part 'mornye_opening.dart';

/// The icon in whose colours the system started the app, for [AppOpening] to
/// go on in. `main` sets it; without it the app is there at once.
final openingIconProvider = Provider<AppIconVariant?>((ref) => null);

/// Done once the system's splash screen no longer hides [AppOpening]. Null
/// where nothing tells.
final openingShownProvider = Provider<Future<void>?>((ref) => null);

/// How the app opens. The splash screen's field and mark stay while Home
/// loads and its covers, kept from the last start, come out from behind the
/// mark. Once Home has them too the field opens around them, and all of them
/// go to their places on the page.
///
/// A Home without covers, and any other tab the app starts on, opens through
/// a soft shape that grows from behind the mark. The Mornye style has a way of
/// its own ([_MornyeOpening]). The first run, a TV, a slow device and reduced
/// motion only fade.
class AppOpening extends ConsumerStatefulWidget {
  const AppOpening({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppOpening> createState() => _AppOpeningState();
}

class _AppOpeningState extends ConsumerState<AppOpening>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // The splash screen's own fade is over by then.
  static const _least = 0.12;

  /// How long the opening stays still for a splash screen that may be gone.
  static const _hidden = 0.5;

  /// How long the opening waits for Home's covers, with some of them there
  /// and at the most, and at the most while kept ones circle.
  static const _patience = 0.45;
  static const _limit = 0.75;
  static const _circling = 1.2;
  static const _checkEvery = .05;
  static const _fewest = 3;
  static const _keepsAfter = Duration(seconds: 3);

  /// The longest step of a frame: a late one slows the opening, but does not
  /// skip a part of it.
  static const _longestStep = 0.032;

  _Opening? _opening;
  bool _wrapped = false;
  bool _decided = false;
  bool _fetching = false;
  bool _overBar = true;
  late final bool _mornye;
  late final MaterialMotionTier _tier;
  final _pageMove = ValueNotifier<_PageMove>(_pageRests);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _shown = false;
  double? _shownAt;
  double _nextCheck = 0;
  OpeningKeep? _pendingKeep;
  Timer? _keeping;

  bool get _flies => _tier.atLeast(MaterialMotionTier.high);
  int get _coverLimit => _tier == MaterialMotionTier.flagship ? 12 : 6;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_decided) {
      _decided = true;
      final icon = ref.read(openingIconProvider);
      if (icon == null) return;
      final settings = ref.read(settingsProvider);
      _wrapped = true;
      _tier = MaterialMotionScope.of(context, MotionArea.pictures);
      _mornye = context.isMornye;
      final quiet =
          isAndroidTv ||
          settings.isFirstLaunch ||
          !settings.hasCompletedTutorial ||
          ref.read(calmAnimationsProvider(MotionArea.pictures)) ||
          _tier == MaterialMotionTier.low ||
          MaterialMotionScope.reduced(context);
      final opening = _opening = _mornye && !quiet
          ? _MornyeOpening(icon)
          : _Opening(icon, quiet: quiet);
      if (!opening.quiet && _flies && settings.startupTab == StartupTab.home) {
        unawaited(_fetchKept(opening));
      }
      OpeningCard.awaited = !quiet && _flies;
      if (ref.read(openingShownProvider) case final shown?) {
        unawaited(shown.then((_) => _shown = true));
      } else {
        _shownAt = 0;
      }
      _ticker.start();
    } else if ((_opening != null || _pendingKeep != null) &&
        (context.isMornye != _mornye ||
            MaterialMotionScope.reduced(context) ||
            !MaterialMotionScope.of(
              context,
              MotionArea.pictures,
            ).atLeast(_tier))) {
      // A late software rendering report can arrive during the flight or
      // after it, while we are still waiting for covers to save.
      _cancelKeep();
      if (_opening case final opening? when !opening.quiet) {
        _finish(opening);
        return;
      }
    }
    _opening?.scheme = Theme.of(context).colorScheme;
    _syncKeep();
  }

  @override
  void dispose() {
    OpeningCard.awaited = false;
    _ticker.dispose();
    _pageMove.dispose();
    _cancelKeep();
    _opening?.dispose();
    super.dispose();
  }

  Future<void> _fetchKept(_Opening opening) async {
    _fetching = true;
    final kept = await ref
        .read(openingKeepProvider)
        .load(maxPictures: _mornye ? math.min(_coverLimit, 8) : _coverLimit);
    _fetching = false;
    if (_opening == opening && opening.time == null && kept.length >= _fewest) {
      opening.kept = kept;
      return;
    }
    for (final picture in kept) {
      picture.dispose();
    }
  }

  void _tick(Duration elapsed) {
    final opening = _opening!;
    final step = math.min(
      _longestStep,
      (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond,
    );
    _last = elapsed;
    opening.advance(step);
    final root = context.findRenderObject();
    if (root is! RenderBox || !root.hasSize) return;
    final waited = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (_shown || waited >= _hidden) _shownAt ??= waited;
    if (opening.released) {
      opening.follow(root);
    } else if (waited - (_shownAt ?? waited) >= _least) {
      if (_ready(root, waited)) {
        OpeningCard.awaited = false;
        opening.release(opening.quiet ? null : openingLanding(root));
      } else if (opening.kept.isNotEmpty) {
        opening.begin();
      }
    }
    if (opening.isOver) {
      setState(() => _finish(opening));
      _keep(opening);
      return;
    }
    if (_flies) {
      _pageMove.value = opening.move(root.size, _OpeningPainter._markHeight);
    }
    final overBar = opening.coversBar(root.size);
    if (overBar != _overBar) setState(() => _overBar = overBar);
    opening.changed();
  }

  void _finish(_Opening opening) {
    OpeningCard.awaited = false;
    _ticker.stop();
    _opening = null;
    _pageMove.value = _pageRests;
    // The painter still holds the pictures until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => opening.dispose());
  }

  /// Whether the page is ready to be shown, after [waited] seconds.
  bool _ready(RenderBox root, double waited) {
    final opening = _opening!;
    if (opening.quiet || !_flies) return true;
    final home = OpeningSpot.of(OpeningPlace.home);
    final pages = AppNavigationService.rootNavigatorKey.currentState;
    // Another page may come first: a different start tab, or a search from
    // outside.
    if (home == null || !home.hasMusic || (pages?.canPop() ?? false)) {
      return true;
    }
    final kept = opening.kept.length;
    final limit = kept == 0 && !_fetching ? _limit : _circling;
    // Searching the element tree is independent of the display refresh rate.
    // Always make the last check at the deadline.
    if (waited < _nextCheck && waited < limit) return false;
    _nextCheck = waited + _checkEvery;
    final (:covers, :waiting) = _look(home.context, root);
    final count = covers.length;
    // The large cards of the Mornye style leave a phone room for four covers.
    final some = count >= (_mornye ? _fewest : _fewest + 2);
    final enough =
        count == _most(root) ||
        // As many as last time will do: an album may have no cover at all.
        some && count >= kept && waited >= _patience * (kept == 0 ? 1 : 2) ||
        some &&
            waiting == 0 &&
            (count >= kept || waited >= _patience * 2) &&
            waited >= _patience / 2;
    if (!enough && waited < limit) return false;
    if (count >= _fewest) opening.take(covers);
    return true;
  }

  static bool _isPhone(RenderBox root) => root.size.shortestSide < 600;
  int _most(RenderBox root) => math.min(_coverLimit, switch (_isPhone(root)) {
    true => _mornye ? 6 : 8,
    false => _mornye ? 8 : 12,
  });

  ({List<OpeningCover> covers, int waiting}) _look(
    BuildContext home,
    RenderBox root,
  ) => openingCovers(
    home,
    root,
    most: _most(root),
    stage: _isPhone(root) ? 2 : 3,
  );

  /// Keeps Home's covers for the next start, a little later if it did not
  /// have them in time.
  void _keep(_Opening opening) {
    if (opening.quiet || !_flies) return;
    final keep = ref.read(openingKeepProvider);
    if (opening.covers.isNotEmpty) {
      final home = OpeningSpot.of(OpeningPlace.home);
      final root = context.findRenderObject();
      final now = home == null || root is! RenderBox || !root.hasSize
          ? const <OpeningCover>[]
          : _look(home.context, root).covers;
      unawaited(
        keep.save([
          // The next start then waits for one that was late this time.
          if (now.length > opening.covers.length)
            for (final cover in now) (cover..take()).image
          else
            for (final cover in opening.covers) cover.image.clone(),
        ]),
      );
      return;
    }
    _pendingKeep = keep;
    WidgetsBinding.instance.addObserver(this);
    _syncKeep();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncKeep();

  void _cancelKeep() {
    if (_pendingKeep == null) return;
    WidgetsBinding.instance.removeObserver(this);
    _pendingKeep = null;
    _keeping?.cancel();
    _keeping = null;
  }

  // Home can still look current when the app has stopped drawing frames.
  // Give it time to settle on return before looking for covers.
  void _syncKeep() {
    final keep = _pendingKeep;
    if (keep == null) return;
    if (!WidgetsBinding.instance.framesEnabled ||
        !TickerMode.valuesOf(context).enabled) {
      _keeping?.cancel();
      _keeping = null;
      return;
    }
    _keeping ??= Timer(_keepsAfter, () {
      _cancelKeep();
      final home = OpeningSpot.of(OpeningPlace.home);
      final root = context.findRenderObject();
      if (home == null || root is! RenderBox || !root.hasSize) return;
      final covers = _look(home.context, root).covers;
      if (covers.length < _fewest) return;
      unawaited(keep.save([for (final cover in covers) (cover..take()).image]));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_wrapped) return widget.child;
    final opening = _opening;
    Widget? field;
    if (opening != null) {
      field = CustomPaint(
        painter: opening is _MornyeOpening
            ? _MornyeOpeningPainter(opening)
            : _OpeningPainter(opening),
      );
      if (_overBar) {
        field = AnnotatedRegion<SystemUiOverlayStyle>(
          value: opening.barStyle,
          child: field,
        );
      }
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        // Through the shape the page comes to rest from a little closer, or
        // from far away in the Mornye style.
        ValueListenableBuilder<_PageMove>(
          valueListenable: _pageMove,
          builder: (context, move, page) => Transform(
            alignment: Alignment.center,
            // As one picture: drawing its words at a new size in every frame
            // is slow.
            filterQuality: move == _pageRests ? null : FilterQuality.medium,
            transform: Matrix4.diagonal3Values(move.scale, move.scale, 1)
              ..setEntry(1, 3, move.down),
            child: page,
          ),
          child: RepaintBoundary(child: widget.child),
        ),
        if (field != null)
          RepaintBoundary(
            key: const ValueKey('app-opening'),
            child: ExcludeSemantics(child: field),
          ),
      ],
    );
  }
}

/// How large the page is drawn, and how far below its place.
typedef _PageMove = ({double scale, double down});

const _PageMove _pageRests = (scale: 1, down: 0);

/// The state of the opening at one moment.
class _Opening extends ChangeNotifier {
  _Opening(this.icon, {required this.quiet});

  static const _quietLength = 0.22;

  /// Where the covers circle until Home has them too.
  double get _circle => 0.34;

  final AppIconVariant icon;

  /// Whether it only fades.
  final bool quiet;
  late ColorScheme scheme;

  /// Seconds the bars have played.
  double beat = 0;

  /// The moment of the opening in seconds, null while only the bars play.
  double? time;

  /// Seconds the covers have circled the mark.
  double circled = 0;

  /// Whether the page is ready to be shown, and for how many seconds.
  bool released = false;
  double ready = 0;

  /// The covers of the last start, and those of the page once it is ready.
  List<ui.Image> kept = const [];
  List<OpeningCover> covers = const [];

  /// Which cover lies on which: the largest at the bottom.
  List<int> _stacked = const [];
  OpeningLanding? landing;

  double get at => time ?? 0;
  bool get _opens => !quiet && time != null;
  bool get _bare => released && covers.isEmpty;

  double get _end => quiet
      ? _quietLength
      : _bare
      ? 1.3
      : 1.5;
  bool get isOver => released && at >= _end;

  double get opacity =>
      quiet && time != null ? 1 - smooth(time! / _quietLength) : 1;

  void advance(double step) {
    beat += step;
    final time = this.time;
    if (time == null) return;
    final paced = step / MotionPace.timeScale;
    circled += paced;
    if (released) ready += paced;
    this.time = released ? time + paced : math.min(_circle, time + paced);
  }

  /// Lets the kept covers come out while the page gets ready.
  void begin() {
    if (time != null) return;
    time = 0;
    _stack();
  }

  /// Opens the page: around its covers, or through the shape without any.
  void release(OpeningLanding? landing) {
    this.landing = landing;
    released = true;
    if (time == null || covers.isEmpty) time = 0;
    _stack();
  }

  void take(List<OpeningCover> found) {
    covers = found;
    for (final cover in covers) {
      cover.take();
    }
  }

  void _stack() {
    double width(int index) =>
        index < covers.length ? covers[index].rect.width : 0;
    _stacked = List.generate(math.max(kept.length, covers.length), (i) => i)
      ..sort((a, b) {
        final larger = width(b).compareTo(width(a));
        return larger != 0 ? larger : a - b;
      });
  }

  void follow(RenderBox root) {
    for (final cover in covers) {
      cover.follow(root);
    }
    landing?.follow(root);
  }

  void changed() => notifyListeners();

  /// How far a soft hole in the middle reaches, from when it starts to open
  /// until it is past the corners.
  double _hole(Size size, double start, double end) {
    final x = segment(at, start, end);
    return _reach(size) *
        (_bare
            ? .3 * x + .7 * math.pow(x, 2.6)
            : .35 * x + .65 * math.pow(x, 2.2));
  }

  static double _reach(Size size) =>
      size.bottomRight(Offset.zero).distance / 2 / .82;

  /// The hole in the field. Without covers it first becomes a shape around
  /// the mark, which is [mark] tall.
  double fieldHole(Size size, double mark) => !_opens
      ? 0
      : _bare
      ? mark * .98 * springAt(at, stiffness: 330, damping: .56) +
            _hole(size, .2, .68)
      : _hole(size, .34, .9);

  /// The hole in the tone that follows the field.
  double toneHole(Size size) => !_opens
      ? 0
      : _bare
      ? _hole(size, .25, .78)
      : _hole(size, .4, .98);

  double get fieldTurn => at * (_bare ? .7 : .6);
  double get toneTurn => -.35 + at * (_bare ? .9 : .8);

  /// Where the page is drawn, around a mark [mark] tall.
  _PageMove move(Size size, double mark) => _opens && _bare
      ? (scale: 1 + .07 * (1 - easeOut(segment(at, .25, .95))), down: 0)
      : _pageRests;

  /// When the mark leaves the middle, and how far it is on its way.
  double get leaves => _bare ? .24 : .4;
  double get flown => springAt(
    at - leaves,
    stiffness: _bare ? 130 : 110,
    damping: _bare ? .8 : .84,
  );

  /// How much of the page is still under its plain ground, on which the
  /// covers fly.
  double get ground => _bare ? 0 : 1 - smooth(segment(at, .84, 1.12));

  bool coversBar(Size size) =>
      quiet ? opacity > .5 : fieldHole(size, 0) * .84 < size.height / 2;

  /// The page takes a finger as soon as it can be seen.
  bool holdsBack(Size size, Offset position) {
    if (time == null) return true;
    if (quiet) return false;
    if (!_bare) return at < .7;
    return (position - size.center(Offset.zero)).distance >
        toneHole(size) * .84;
  }

  SystemUiOverlayStyle get barStyle {
    final light =
        ThemeData.estimateBrightnessForColor(icon.background) ==
        Brightness.light;
    final icons = light ? Brightness.dark : Brightness.light;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: light ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  @override
  void dispose() {
    for (final cover in covers) {
      cover.dispose();
    }
    for (final picture in kept) {
      picture.dispose();
    }
    covers = const [];
    kept = const [];
    _stacked = const [];
    super.dispose();
  }
}

class _OpeningPainter extends CustomPainter {
  _OpeningPainter(this.opening) : super(repaint: opening);

  final _Opening opening;

  /// The mark's height, as on Android's and iOS's own first screen
  /// (`opening_mark.xml`, LaunchImage). A computer has none.
  static final double _markHeight = isDesktopPlatform ? 112 : 96;

  static const _kinds = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.cookie4,
    SoftShape.flower,
    SoftShape.cookie6,
    SoftShape.puff,
    SoftShape.sun,
    SoftShape.cookie12,
  ];

  @override
  bool? hitTest(Offset position) => opening.holdsBack(_size, position);
  Size _size = Size.zero;

  @override
  void paint(Canvas canvas, Size size) {
    _size = size;
    final field = opening.icon.background;
    final page = Offset.zero & size;
    final middle = page.center;
    final opacity = opening.opacity;
    if (opening.quiet || opening.time == null) {
      canvas.drawRect(page, Paint()..color = field.withValues(alpha: opacity));
      paintPlayingMark(
        canvas,
        middle,
        _markHeight,
        opening.icon.mark.withValues(alpha: opacity),
        OpeningBeat.at(opening.beat),
      );
      return;
    }
    final surface = PageGround.shown.value?.color ?? opening.scheme.surface;
    final tone = opening.toneHole(size);
    final flown = opening.flown;
    if (opening.ground > 0) {
      canvas.drawRect(
        page,
        Paint()..color = surface.withValues(alpha: opening.ground),
      );
    }
    _hideMark(canvas, surface, flown);
    _holed(
      canvas,
      page,
      tone,
      opening.toneTurn,
      Color.lerp(field, opening.icon.mark, .36)!,
    );
    _holed(
      canvas,
      page,
      opening.fieldHole(size, _markHeight),
      opening.fieldTurn,
      field,
    );
    final small = math.min(1.0, size.shortestSide / 393);
    final wide = size.shortestSide >= 600;
    for (final index in opening._stacked) {
      _paintCover(
        canvas,
        index,
        middle,
        ring: wide ? 176 : 122 * small,
        half: wide ? 46 : 34 * small,
      );
    }
    _paintMark(canvas, middle, tone, flown);
  }

  /// [page] in [color], with a soft hole in its middle.
  void _holed(Canvas canvas, Rect page, double hole, double turn, Color color) {
    if (hole >= _Opening._reach(page.size)) return;
    final path = Path()..addRect(page);
    if (hole > .5) {
      path
        ..fillType = PathFillType.evenOdd
        ..addPath(
          placePath(
            SoftShape.cookie9.path,
            page.center.dx,
            page.center.dy,
            hole,
            turn,
          ),
          Offset.zero,
        );
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  void _paintCover(
    Canvas canvas,
    int index,
    Offset middle, {
    required double ring,
    required double half,
  }) {
    final t = opening.at;
    final kept = opening.kept.elementAtOrNull(index);
    final cover = opening.covers.elementAtOrNull(index);
    // One that was not kept comes out once the page is ready.
    final circled = kept != null || opening.kept.isEmpty
        ? opening.circled
        : opening.ready;
    final late = index * .014;
    final out = springAt(circled - .02 - late, stiffness: 260, damping: .6);
    // One that lands under the bar goes as the bar comes.
    final gone = cover?.underBar ?? false
        ? segment(t, .84, 1)
        : segment(t, 1.06, 1.24);
    final shown = (out * 3).clamp(0.0, 1.0) * (1 - smooth(gone));
    if (shown < .01) return;
    final many = opening.kept.isEmpty
        ? opening.covers.length
        : opening.kept.length;
    final angle = index / many * math.pi * 2 - .6 + circled * .7;
    final kind = _kinds[index % _kinds.length].radii;
    // One that the page does not have goes back behind the mark.
    final stays = cover == null
        ? 1 - smooth(segment(opening.ready, 0, .28))
        : 1;
    final from =
        middle +
        Offset(math.sin(angle), -math.cos(angle)) * (ring * out * stays);
    final turn = angle * .3 + 1.2 * (1 - out);
    if (cover == null) {
      final side = half * math.max(0.0, out) * stays;
      if (kept == null || side < .5) return;
      canvas.save();
      canvas.clipPath(
        heroOutline(
          center: from,
          half: side,
          top: 0,
          bottom: 0,
          melt: 1,
          shape: kind,
          turn: turn,
        ),
      );
      _paintPicture(canvas, kept, from, side * 1.06, shown);
      canvas.restore();
      return;
    }
    final flown = springAt(
      t - opening.leaves - late,
      stiffness: 165,
      damping: .86,
    );
    final there = flown.clamp(0.0, 1.0);
    final to = cover.rect;
    final side = math.max(
      0.0,
      mix(half * out, to.shortestSide / 2, math.min(flown, 1.04)),
    );
    final center = Offset(
      mix(from.dx, to.center.dx, flown),
      mix(from.dy, to.center.dy, mix(flown, flown * flown.abs(), .4)),
    );
    final turned = smooth(segment(flown, .25, .95));
    final shape = cover.shape?.radii;
    final outline = heroOutline(
      center: center,
      half: side,
      top: cover.frame == null ? cover.corner : 0,
      bottom: cover.frame == null ? cover.corner : 0,
      melt: shape == null ? 1 - turned : 1,
      shape: shape == null
          ? kind
          : [
              for (final (i, radius) in kind.indexed)
                mix(radius, shape[i], turned),
            ],
      turn: (1 - there) * turn,
    );
    canvas.save();
    // A picture of the stage shows no more than its strip lets through.
    if (cover.frame case final frame?) {
      final across = mix(side * 1.3, frame.width / 2, there);
      canvas.clipRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(
              mix(from.dx, frame.center.dx, flown),
              center.dy + (frame.center.dy - to.center.dy) * there,
            ),
            width: across * 2,
            height: mix(side * 1.3, frame.height / 2, there) * 2,
          ),
          Radius.circular(math.min(across, mix(60, 30, there))),
        ),
      );
    }
    canvas.clipPath(outline);
    // A soft shape reaches a little beyond its square.
    final reach = side * (shape == null ? 1 + .06 * (1 - turned) : 1.06);
    // The page's own picture takes over from the small kept one on the way.
    final own = kept == null ? 1.0 : smooth(segment(flown, .05, .5));
    if (kept != null && own < 1) {
      _paintPicture(canvas, kept, center, reach, shown);
    }
    if (own > 0) {
      _paintPicture(canvas, cover.image, center, reach, shown * own);
    }
    canvas.restore();
  }

  void _paintPicture(
    Canvas canvas,
    ui.Image picture,
    Offset center,
    double reach,
    double opacity,
  ) => paintImage(
    canvas: canvas,
    rect: Rect.fromCircle(center: center, radius: reach),
    image: picture,
    fit: BoxFit.cover,
    opacity: opacity,
    filterQuality: FilterQuality.medium,
  );

  /// The page's own mark waits for the one that comes.
  void _hideMark(Canvas canvas, Color surface, double flown) {
    final landing = opening.landing;
    if (landing == null || flown > .997 && opening.at > 1) return;
    switch (landing.place) {
      case OpeningPlace.home:
        canvas.drawRect(landing.rect.inflate(3), Paint()..color = surface);
      case OpeningPlace.icon:
        canvas.drawRect(
          Rect.fromCenter(
            center: landing.rect.center,
            width: landing.height,
            height: landing.height * 1.1,
          ),
          Paint()..color = AppIconVariant.brand.background,
        );
      case OpeningPlace.tab:
    }
  }

  void _paintMark(Canvas canvas, Offset middle, double tone, double flown) {
    final t = opening.at;
    final landing = opening.landing;
    final there = flown.clamp(0.0, 1.0);
    final rest = 1 - smooth(opening.ready / .2);
    final dip = math.sin(segment(t, 0, opening.leaves + .06) * math.pi);
    var center = middle;
    var height = _markHeight * (1 - .09 * dip);
    if (landing != null) {
      final to = landing.rect.center;
      center = Offset(
        mix(middle.dx, to.dx, flown),
        mix(middle.dy, to.dy, mix(flown, there * there, .35)),
      );
      height = mix(height, landing.height, there);
    }
    // It takes the page's colour once the field has opened behind it.
    final passed =
        smooth(segment(tone - (center - middle).distance, -30, 34)) *
        smooth(segment(tone, 60, 130));
    var color = Color.lerp(
      opening.icon.mark,
      landing?.color ?? opening.scheme.onSurface,
      passed,
    )!;
    switch (landing?.place) {
      case null:
        color = color.withValues(alpha: 1 - smooth(segment(t, .4, .7)));
      case OpeningPlace.tab:
        color = color.withValues(
          alpha: color.a * (1 - smooth(segment(flown, .7, .92)) * passed),
        );
      case OpeningPlace.icon:
        final tile = smooth(segment(flown, .35, .85)) * passed;
        final side = height / AppIconMark.markHeight * (.7 + .3 * tile);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: center, width: side, height: side),
            Radius.circular(AppIconMark.cornerRadius(side)),
          ),
          Paint()
            ..color = AppIconVariant.brand.background.withValues(alpha: tile),
        );
        color = Color.lerp(color, AppIconVariant.brand.mark, tile)!;
      case OpeningPlace.home:
    }
    paintPlayingMark(
      canvas,
      center,
      height,
      color,
      OpeningBeat.at(opening.beat, rest),
    );
  }

  @override
  bool shouldRepaint(_OpeningPainter oldDelegate) =>
      opening != oldDelegate.opening;
}
