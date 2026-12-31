import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_color_utilities/hct/hct.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// Whether the television shows the Material pages made for a remote. The
/// Mornye style keeps the older ones.
bool tvRoom(BuildContext context) => isAndroidTv && !context.isMornye;

/// The height the television's pages are drawn for, at an Interface size
/// of 1. The interface scales to it on every screen.
const double tvCanvasHeight = 540;

/// The rail beside the pages, closed and open.
const double tvRailWidth = 88;
const double tvRailOpenWidth = 272;

/// Where a page's content starts after the rail, and the edges a television
/// may cut off.
const double tvContentStart = 32;
const EdgeInsets tvSafeInsets = EdgeInsets.fromLTRB(48, 27, 48, 27);

/// The colours of a room lit by one cover.
@immutable
class TvTone {
  const TvTone({
    required this.background,
    required this.rail,
    required this.accent,
  });

  /// The app's own colours, for a page without a cover.
  factory TvTone.plain(ColorScheme scheme) => TvTone(
    background: scheme.surface,
    rail: scheme.surfaceContainerLow,
    accent: scheme.primary,
  );

  /// The hue of a cover's [scheme]. A page about that one cover goes
  /// [deep]. An AMOLED [app] stays black.
  factory TvTone.of(
    ColorScheme scheme, {
    required ColorScheme app,
    bool deep = false,
  }) {
    final dark = scheme.brightness == Brightness.dark;
    if (dark && app.surface == Colors.black) {
      return TvTone(
        background: Colors.black,
        rail: const Color(0xFF0C0C0D),
        accent: scheme.primary,
      );
    }
    final source = Hct.fromInt(scheme.primary.toARGB32());
    // Orange and yellow turn to mud in the dark and to peach in the light.
    final strength = source.hue > 35 && source.hue < 115 ? 0.5 : 1.0;
    Color shade(double most, double tone) => Color(
      Hct.from(
        source.hue,
        math.min(source.chroma * 0.8, most) * strength,
        tone,
      ).toInt(),
    );
    return TvTone(
      background: dark
          ? shade(deep ? 26 : 20, deep ? 14 : 8.5)
          : shade(deep ? 16 : 10, deep ? 89 : 93),
      rail: dark ? shade(12, 5) : shade(4, 97),
      accent: scheme.primary,
    );
  }

  static TvTone lerp(TvTone a, TvTone b, double t) => TvTone(
    background: Color.lerp(a.background, b.background, t)!,
    rail: Color.lerp(a.rail, b.rail, t)!,
    accent: Color.lerp(a.accent, b.accent, t)!,
  );

  final Color background;
  final Color rail;
  final Color accent;

  @override
  bool operator ==(Object other) =>
      other is TvTone &&
      other.background == background &&
      other.rail == rail &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(background, rail, accent);
}

/// What stands in the room. Nearly neutral, so that a new cover repaints
/// the background and leaves the page alone.
@immutable
class TvInk {
  const TvInk._({
    required this.on,
    required this.fill,
    required this.selected,
    required this.focus,
    required this.onFocus,
  });

  static const _dark = TvInk._(
    on: Color(0xFFF8F4F5),
    fill: Color(0x1CFFFFFF),
    selected: Color(0x2BFFFFFF),
    focus: Color(0xFFF6F0F1),
    onFocus: Color(0xFF1F1719),
  );
  static const _light = TvInk._(
    on: Color(0xFF1E1A1B),
    fill: Color(0x14000000),
    selected: Color(0x1F000000),
    focus: Color(0xFF2A2326),
    onFocus: Color(0xFFFBF7F8),
  );

  static TvInk of(BuildContext context) =>
      Theme.brightnessOf(context) == Brightness.dark ? _dark : _light;

  final Color on;

  /// Controls and rows, the chosen one, and the one the remote is on.
  final Color fill;
  final Color selected;
  final Color focus;
  final Color onFocus;

  Color get quiet => on.withValues(alpha: 0.72);
  Color get onFocusQuiet => onFocus.withValues(alpha: 0.78);
}

/// The text of the television's pages, in the app's own family.
TextStyle tvText(
  BuildContext context,
  double size, {
  double? height,
  FontWeight weight = FontWeight.w500,
  Color? color,
  bool figures = false,
}) => (Theme.of(context).textTheme.bodyLarge ?? const TextStyle()).copyWith(
  fontSize: size,
  height: (height ?? size * 1.28) / size,
  fontWeight: weight,
  letterSpacing: 0,
  color: color ?? TvInk.of(context).on,
  fontFeatures: figures ? const [FontFeature.tabularFigures()] : null,
);

/// The move of a cover, a rail or a list to its place.
AppMotionSpec tvMove(BuildContext context) => AppMotion.spatial(
  context,
  const AppMotionSpec(Duration.zero, Curves.linear),
);

/// The move of what follows a held arrow: a highlight, a list.
AppMotionSpec tvMoveFast(BuildContext context) => AppMotion.spatialFast(
  context,
  const AppMotionSpec(Duration.zero, Curves.linear),
);

AppMotionSpec tvFade(BuildContext context) => AppMotion.effectsFast(
  context,
  const AppMotionSpec(Duration.zero, Curves.linear),
);

/// Lights everything under it in the colour of the cover a [TvRoomTint]
/// names.
class TvRoom extends StatefulWidget {
  const TvRoom({super.key, this.initial, required this.child});

  /// What the room starts in, for a page that opens over another room.
  final TvTone? initial;
  final Widget child;

  static ValueListenable<TvTone> toneOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TvRoomScope>()!.tone;

  static ValueListenable<TvTone>? maybeToneOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_TvRoomScope>()?.tone;

  static TvRoomState? _maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_TvRoomScope>()?.room;

  @override
  State<TvRoom> createState() => TvRoomState();
}

class TvRoomState extends State<TvRoom> with SingleTickerProviderStateMixin {
  /// A remote held down passes covers quicker than the room should follow.
  static const _settle = Duration(milliseconds: 130);

  late final _motion = AnimationController(vsync: this, value: 1)
    ..addListener(_paint);
  late final ValueNotifier<TvTone> _tone;
  late TvTone _from;
  late TvTone _to;
  Curve _curve = Curves.linear;
  Timer? _wait;
  int _request = 0;
  (String?, bool)? _shown;
  ColorScheme? _app;
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = Theme.of(context).colorScheme;
    if (!_ready) {
      _ready = true;
      _app = app;
      _from = _to = widget.initial ?? TvTone.plain(app);
      _tone = ValueNotifier(_to);
      return;
    }
    if (app == _app) return;
    _app = app;
    final shown = _shown;
    _shown = null;
    if (shown == null) {
      _moveTo(TvTone.plain(app));
    } else {
      show(shown.$1, deep: shown.$2);
    }
  }

  void _paint() => _tone.value = TvTone.lerp(
    _from,
    _to,
    _curve.transform(_motion.value).clamp(0, 1),
  );

  /// Lights the room with [cover], or with the app's own colours.
  void show(String? cover, {bool deep = false}) {
    if (_shown == (cover, deep)) return;
    _shown = (cover, deep);
    _wait?.cancel();
    final request = ++_request;
    final source = coverImageSource(cover);
    final app = _app!;
    if (source == null) {
      _wait = Timer(_settle, () => _moveTo(TvTone.plain(app)));
      return;
    }
    void light(ColorScheme? scheme) {
      if (!mounted || request != _request) return;
      _moveTo(
        scheme == null
            ? TvTone.plain(app)
            : TvTone.of(scheme, app: app, deep: deep),
      );
    }

    _wait = Timer(_settle, () {
      final known = CoverPalette.peek(
        source,
        app.brightness,
        neutralGrayscale: true,
      );
      if (known != null) return light(known);
      CoverPalette.resolve(
        source,
        app.brightness,
        neutralGrayscale: true,
      ).then(light, onError: (Object _) => light(null));
    });
  }

  void _moveTo(TvTone tone) {
    if (!mounted || tone == _to && _motion.isCompleted) return;
    _from = _tone.value;
    _to = tone;
    if (MaterialMotionScope.reduced(context)) {
      _motion.value = 1;
      _paint();
      return;
    }
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 320), Curves.easeOut),
    );
    _curve = motion.curve;
    _motion
      ..duration = motion.duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _motion.dispose();
    if (_ready) _tone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _TvRoomScope(room: this, tone: _tone, child: widget.child);
}

class _TvRoomScope extends InheritedWidget {
  const _TvRoomScope({
    required this.room,
    required this.tone,
    required super.child,
  });

  final TvRoomState room;
  final ValueListenable<TvTone> tone;

  @override
  bool updateShouldNotify(_TvRoomScope oldWidget) => tone != oldWidget.tone;
}

/// The room's wall. It repaints alone while the colour moves.
class TvRoomWall extends StatelessWidget {
  const TvRoomWall({super.key});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ValueListenableBuilder(
      valueListenable: TvRoom.toneOf(context),
      builder: (context, tone, _) =>
          ColoredBox(color: tone.background, child: const SizedBox.expand()),
    ),
  );
}

/// Text in the colour of the cover, such as the name of a section.
class TvAccentText extends StatelessWidget {
  const TvAccentText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: TvRoom.toneOf(context),
    builder: (context, tone, _) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: tone.accent),
    ),
  );
}

/// Asks the room for the colour of [cover] while its page is the one in
/// sight.
class TvRoomTint extends StatefulWidget {
  const TvRoomTint({
    super.key,
    required this.cover,
    this.deep = false,
    required this.child,
  });

  final String? cover;
  final bool deep;
  final Widget child;

  @override
  State<TvRoomTint> createState() => _TvRoomTintState();
}

class _TvRoomTintState extends State<TvRoomTint> {
  bool _inSight = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inSight =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (inSight == _inSight) return;
    _inSight = inSight;
    _ask();
  }

  @override
  void didUpdateWidget(TvRoomTint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cover != oldWidget.cover || widget.deep != oldWidget.deep) {
      _ask();
    }
  }

  void _ask() {
    if (_inSight) {
      TvRoom._maybeOf(context)?.show(widget.cover, deep: widget.deep);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Keeps a page that was not made for the television inside the picture's
/// safe area, on the app's own page colour.
class TvPageFrame extends StatelessWidget {
  const TvPageFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final insets = TvFrameInsets.of(context);
    return TvRoomTint(
      cover: null,
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Padding(
          padding: insets,
          child: MediaQuery(
            data: media.copyWith(
              size: insets.deflateSize(media.size),
              padding: EdgeInsets.zero,
              viewPadding: EdgeInsets.zero,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// How far [TvPageFrame]s stay from the edges of what holds them.
class TvFrameInsets extends InheritedWidget {
  const TvFrameInsets({super.key, required this.insets, required super.child});

  final EdgeInsets insets;

  static EdgeInsets of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvFrameInsets>()?.insets ??
      tvSafeInsets;

  @override
  bool updateShouldNotify(TvFrameInsets oldWidget) =>
      insets != oldWidget.insets;
}
