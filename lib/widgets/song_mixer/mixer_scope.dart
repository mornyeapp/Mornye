import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_player_background.dart'
    show mornyePlayerPanelMotion;

/// Whether a player shows its mixer. The player's screen owns one. The mixer
/// closes with the lyrics that hold its button.
class SongMixerController extends ChangeNotifier {
  static final _shown = <SongMixerController>[];

  /// Whether a mixer is open anywhere, for Escape and Back on a computer.
  static bool get anyOpen => _shown.isNotEmpty;

  /// Closes the mixer opened last and returns whether there was one.
  static bool closeLast() {
    if (_shown.isEmpty) return false;
    _shown.last.close();
    return true;
  }

  bool _open = false;
  bool get open => _open;
  int _buttons = 0;
  bool _disposed = false;

  void toggle() => _show(!_open);
  void close() => _show(false);

  /// Opens it if its button is still there after what came in between.
  void openFromButton() {
    if (_buttons > 0) _show(true);
  }

  void _show(bool open) {
    if (_open == open || _disposed) return;
    _open = open;
    open ? _shown.add(this) : _shown.remove(this);
    notifyListeners();
  }

  void attach() => _buttons++;

  void detach() {
    if (--_buttons > 0 || !_open) return;
    // A button that only moved to another place is back by then.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (_buttons == 0) close();
      })
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    _disposed = true;
    _shown.remove(this);
    super.dispose();
  }
}

/// Gives a player's parts its mixer.
class SongMixerScope extends StatelessWidget {
  const SongMixerScope({
    super.key,
    required this.controller,
    required this.child,
  });

  /// Null for parts that leave the mixer to others.
  final SongMixerController? controller;
  final Widget child;

  /// Null where there is no mixer.
  static SongMixerController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedMixer>()?.notifier;

  @override
  Widget build(BuildContext context) =>
      _InheritedMixer(notifier: controller, child: child);
}

class _InheritedMixer extends InheritedNotifier<SongMixerController> {
  const _InheritedMixer({required super.notifier, required super.child});
}

/// A drag changes the selected preset only at its ends, and leaves the
/// spoken levels of the other sliders alone.
class MixerLevelBuilder<T> extends StatefulWidget {
  const MixerLevelBuilder({
    super.key,
    required this.select,
    required this.builder,
    this.child,
  });

  final T Function(SongLevels levels) select;
  final ValueWidgetBuilder<T> builder;
  final Widget? child;

  @override
  State<MixerLevelBuilder<T>> createState() => _MixerLevelBuilderState<T>();
}

class _MixerLevelBuilderState<T> extends State<MixerLevelBuilder<T>> {
  late T _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.select(playbackSongLevels.value);
    playbackSongLevels.addListener(_changed);
  }

  void _changed() {
    final next = widget.select(playbackSongLevels.value);
    if (next != _shown) setState(() => _shown = next);
  }

  @override
  void didUpdateWidget(MixerLevelBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shown = widget.select(playbackSongLevels.value);
  }

  @override
  void dispose() {
    playbackSongLevels.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _shown, widget.child);
}

/// Stands around a button that opens [mixer], which closes with the last one.
class SongMixerAnchor extends StatefulWidget {
  const SongMixerAnchor({super.key, required this.mixer, required this.child});

  /// Null while there is nothing to open.
  final SongMixerController? mixer;
  final Widget child;

  @override
  State<SongMixerAnchor> createState() => _SongMixerAnchorState();
}

class _SongMixerAnchorState extends State<SongMixerAnchor> {
  @override
  void initState() {
    super.initState();
    widget.mixer?.attach();
  }

  @override
  void didUpdateWidget(SongMixerAnchor old) {
    super.didUpdateWidget(old);
    if (old.mixer == widget.mixer) return;
    old.mixer?.detach();
    widget.mixer?.attach();
  }

  @override
  void dispose() {
    widget.mixer?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Runs from 0 to 1 as the mixer opens, on the style's own spring.
class SongMixerMotion extends StatelessWidget {
  const SongMixerMotion({super.key, required this.builder});

  final Widget Function(BuildContext context, double open) builder;

  static final _spring = SpringCurve.of(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 150, ratio: 0.92),
  );

  @override
  Widget build(BuildContext context) {
    final open = SongMixerScope.maybeOf(context)?.open ?? false;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? const AppMotionSpec(Duration.zero, Curves.linear)
        : context.isMornye
        ? mornyePlayerPanelMotion(context)
        : AppMotionSpec(MotionPace.duration(_spring.duration), _spring);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: open ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, open, _) => builder(context, open),
    );
  }
}

/// Controls of the player that the mixer takes along.
enum SongMixerPartRole { play, seek }

/// Marks such a control, which hides while its counterpart in the mixer is
/// on its way or in place.
class SongMixerPart extends StatefulWidget {
  const SongMixerPart({super.key, required this.role, required this.child});

  final SongMixerPartRole role;
  final Widget child;

  @override
  State<SongMixerPart> createState() => _SongMixerPartState();
}

class _SongMixerPartState extends State<SongMixerPart> {
  SongMixerParts? _parts;
  bool _away = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = context
        .dependOnInheritedWidgetOfExactType<SongMixerPartsScope>();
    _away = scope?.away ?? false;
    final parts = scope?.parts;
    if (identical(parts, _parts)) return;
    _parts?._forget(widget.role, this);
    _parts = parts?.._origins[widget.role] = this;
  }

  @override
  void dispose() {
    _parts?._forget(widget.role, this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _parts == null
      ? widget.child
      : Visibility(
          visible: !_away,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: widget.child,
        );
}

/// Where the player's own controls stand, for the mixer's to leave from.
class SongMixerParts {
  final _origins = <SongMixerPartRole, State>{};

  RenderBox? originOf(SongMixerPartRole role) {
    final origin = _origins[role];
    if (origin == null || !origin.mounted) return null;
    final box = origin.context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  void _forget(SongMixerPartRole role, State state) {
    if (identical(_origins[role], state)) _origins.remove(role);
  }
}

class SongMixerPartsScope extends InheritedWidget {
  const SongMixerPartsScope({
    super.key,
    required this.parts,
    required this.away,
    required super.child,
  });

  final SongMixerParts parts;

  /// The mixer has its own in their place, from the very same frame.
  final bool away;

  @override
  bool updateShouldNotify(SongMixerPartsScope old) =>
      old.parts != parts || old.away != away;
}
