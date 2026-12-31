import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/player_look/app_look_picture.dart';
import 'package:mornye/screens/player_look/lock_look_song.dart';
import 'package:mornye/screens/player_look/look_edit_layer.dart';
import 'package:mornye/screens/player_look/look_editor_chrome.dart';
import 'package:mornye/screens/player_look/look_options.dart';
import 'package:mornye/screens/player_look/look_share.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_first_run.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/player_hold.dart';
import 'package:mornye/widgets/player_look/look_arrival.dart';
import 'package:mornye/widgets/player_look/look_names.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_preview.dart';
import 'package:mornye/widgets/player_look/look_sticker.dart';
import 'package:mornye/widgets/transition_snapshot.dart';

/// Opens the players, or the lock screens, to choose from. From the player
/// itself it shrinks into its card, also from where a finger [held] it;
/// [customize] opens the one in use to change it. [show] is the id of the
/// one in the middle. [onGone] is called once the page has left the screen.
Future<void> openPlayerLooks(
  BuildContext context, {
  LookKind kind = LookKind.player,
  bool fromPlayer = false,
  bool held = false,
  bool customize = false,
  String? show,
  VoidCallback? onGone,
}) {
  const still = AppMotionSpec(Duration.zero, Curves.linear);
  final reduced = MaterialMotionScope.reduced(context);
  final route = fromPlayer
      ? PlayerLooksRoute(
          motion: reduced
              ? still
              : AppMotion.spatialSlow(
                  context,
                  const AppMotionSpec(
                    Duration(milliseconds: 460),
                    Curves.easeInOutCubicEmphasized,
                  ),
                ),
          closing: reduced ? still : AppMotion.materialPage,
          kind: kind,
          held: held && !reduced,
          customize: customize,
          show: show,
        )
      : _pageOf(kind, customize: customize, show: show);
  if (onGone != null) unawaited(route.completed.then((_) => onGone()));
  return Navigator.of(context, rootNavigator: true).push(route);
}

/// The players, or the lock screens, as one more page of the app.
SteadyPageRoute<void> _pageOf(
  LookKind kind, {
  bool customize = false,
  String? show,
}) {
  late final SteadyPageRoute<void> route;
  return route = SteadyPageRoute(
    builder: (_) => PlayerLooksPage(
      kind: kind,
      arrival: route.entranceAnimation!,
      customize: customize,
      show: show,
    ),
  );
}

/// Keeps the player or the lock screen in the file at [path] and shows it
/// among the others.
Future<void> openPlayerLookFile(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  final look = await takeLookFile(context, ref, path: path);
  if (look == null || !context.mounted) return;
  if (context.isMornye) {
    final l10n = context.l10n;
    showAppSnackBar(
      context,
      content: Text(l10n.playerLookKept(l10n.lookName(look))),
    );
  } else if (_PlayerLooksPageState._open case final page?) {
    page._showAny(look);
  } else {
    unawaited(openPlayerLooks(context, kind: LookKind.of(look), show: look.id));
    // Another file goes on from the page.
    await WidgetsBinding.instance.endOfFrame;
  }
}

/// The player that fills the window goes over into its card.
class PlayerLooksRoute extends PageRoute<void> with SteadyStartRoute<void> {
  PlayerLooksRoute({
    required this.motion,
    required this.closing,
    this.kind = LookKind.player,
    this.held = false,
    this.customize = false,
    this.show,
  });

  final AppMotionSpec motion;
  final AppMotionSpec closing;
  final LookKind kind;
  final bool held;
  final bool customize;
  final String? show;

  /// The page takes the player's place while both look the same and stand
  /// still. Faded while its card moves, everything on it was seen twice.
  static const _swap = Duration(milliseconds: 60);

  static Duration _with(Duration moves) =>
      moves == Duration.zero ? moves : moves + _swap;

  /// How much of [spec]'s time the swap takes.
  static double _share(AppMotionSpec spec) => spec.duration == Duration.zero
      ? 1
      : _swap.inMicroseconds / _with(spec.duration).inMicroseconds;

  static Curve _moves(AppMotionSpec spec, Curve curve) =>
      spec.duration == Duration.zero
      ? curve
      : Interval(_share(spec), 1, curve: curve);

  // [animation] reads as finished while the page is measured for a Hero.
  late final _entrance = CurvedAnimation(
    parent: entranceAnimation!,
    curve: _moves(motion, motion.curve),
    reverseCurve: _moves(closing, closing.leaving),
  );
  late final _shown = CurvedAnimation(
    parent: entranceAnimation!,
    curve: Interval(0, _share(motion)),
    reverseCurve: Interval(0, _share(closing)),
  );

  @override
  bool get smoothFrameGaps => true;

  @override
  void dispose() {
    _entrance.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => _with(motion.duration);

  @override
  Duration get reverseTransitionDuration => _with(closing.duration);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => PlayerLooksPage(
    kind: kind,
    entrance: _entrance,
    arrival: _entrance,
    held: held,
    customize: customize,
    show: show,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(opacity: _shown, child: child);
}

/// Where everything stands in a window.
@immutable
class _Room {
  _Room({
    required this.window,
    required this.padding,
    required this.form,
    required this.leading,
    required this.trailing,
  });

  final Size window;
  final EdgeInsets padding;
  final LookForm form;

  /// What the window's own buttons take of the bar.
  final double leading;
  final double trailing;

  double get w => window.width;
  double get h => window.height;

  /// Room for the player and all its choices side by side.
  bool get wide => w >= 840 || w > h;
  bool get _short => h < 560;

  static const bar = 56.0;
  double get barTop => padding.top + (isDesktopPlatform ? 4 : 0);

  double get _aspect => LookPreview.aspectOf(form);
  double get small => form == LookForm.phone && !wide ? 36 : 80;
  double get gap => wide ? 12 : 8;
  static const cardRadius = 28.0;
  double get editRadius => wide ? 20 : 24;

  // The chooser, from the bottom up.
  double get buttons => _short ? 48 : 56;
  double get buttonsBottom => padding.bottom + (_short ? 10 : 28);
  double get nameHeight => _short ? 40 : 64;
  double get _nameGap => _short ? 8 : 24;
  double get nameTop => h - buttonsBottom - buttons - _nameGap - nameHeight;

  Rect _fit(Rect room) {
    final height = math.max(40.0, math.min(room.height, room.width / _aspect));
    return Rect.fromCenter(
      center: room.center,
      width: height * _aspect,
      height: height,
    );
  }

  late final Rect hero = _fit(
    Rect.fromLTRB(
      w * .17,
      barTop + bar + (_short ? 0 : 8),
      w * .83,
      nameTop - (_short ? 6 : 18),
    ),
  );

  // The editor.
  double get sheetTop => math.max(h * .6, 300);
  double get paneWidth => (w * .34).clamp(320.0, 464.0);
  Rect get pane => Rect.fromLTRB(
    w - padding.right - paneWidth - 20,
    barTop + bar + 8,
    w - padding.right - 20,
    h - padding.bottom - 20,
  );

  bool get hint => wide && !_short;
  static const toolbar = 68.0;

  late final Rect edited = wide
      ? _fit(
          Rect.fromLTRB(
            padding.left + 28,
            pane.top + 8,
            pane.left - 28,
            h -
                padding.bottom -
                (_short ? 10 : 20) -
                toolbar -
                (hint ? 60 : 12),
          ),
        )
      : _fit(Rect.fromLTRB(56, barTop + bar + 6, w - 56, sheetTop - 16));

  /// The player while its parts are moved on a phone.
  late final Rect arranged = _fit(
    Rect.fromLTRB(12, barTop + bar + 4, w - 12, toolbarTop - 16),
  );

  double get toolbarTop =>
      wide ? edited.bottom + 16 : h - padding.bottom - 16 - toolbar;

  /// How far a finger goes from one card to the next.
  late final double step = hero.width / 2 + gap + small / 2;

  /// Whether a card [away] places from the middle is on the screen at rest,
  /// with two more for the next swipe.
  bool shows(num away) => card(away.toDouble()).left <= w + small * 2;

  /// The card [away] places from the middle while the chooser is shown.
  Rect card(double away) {
    final far = away.abs();
    final width = far <= 1 ? lerpDouble(hero.width, small, far)! : small;
    final x = far <= 1 ? far * step : step + (far - 1) * (small + gap);
    return Rect.fromCenter(
      center: hero.center.translate(away.sign * x, 0),
      width: width,
      height: hero.height,
    );
  }
}

class PlayerLooksPage extends ConsumerStatefulWidget {
  const PlayerLooksPage({
    super.key,
    this.kind = LookKind.player,
    this.entrance = kAlwaysCompleteAnimation,
    this.arrival = kAlwaysCompleteAnimation,
    this.held = false,
    this.customize = false,
    this.show,
  });

  final LookKind kind;

  /// From the player filling the window, at 0, to its card.
  final Animation<double> entrance;

  /// Until the page is there, at 1.
  final Animation<double> arrival;

  /// Whether a finger already made the player smaller ([PlayerHoldStage]).
  final bool held;
  final bool customize;

  /// The player in the middle at first, in place of the one in use.
  final String? show;

  @override
  ConsumerState<PlayerLooksPage> createState() => _PlayerLooksPageState();
}

class _PlayerLooksPageState extends ConsumerState<PlayerLooksPage>
    with TickerProviderStateMixin, LookAddedPictures {
  late final _place = AnimationController.unbounded(vsync: this);
  // These begin with a frame that builds a lot, which must not eat them.
  late final _steady = SteadyStartTicks(this, smoothGaps: true);
  late final _edit = AnimationController.unbounded(vsync: _steady);
  late final _arrange = AnimationController.unbounded(vsync: _steady);
  late final _sides = AnimationController.unbounded(vsync: _steady);

  /// Whether the app's own page on a card changes its size. Drawing it whole
  /// takes longer than a frame on a tablet, or over the one made of parts.
  late final _scales = ValueNotifier(widget.entrance.isAnimating);
  void _scaling(AnimationStatus _) =>
      _scales.value = _edit.isAnimating || widget.entrance.isAnimating;
  late final Listenable _moves = Listenable.merge([
    widget.entrance,
    _place,
    _edit,
    _arrange,
    _sides,
  ]);
  final _focus = FocusNode();
  late final ProviderContainer _container;
  static final _never = ValueNotifier(0);

  /// The page on the screen, for a player that is opened from a file.
  static _PlayerLooksPageState? _open;

  late final _store = looksProviderOf(widget.kind);

  /// The player in the middle.
  late String _id =
      widget.show ??
      switch (widget.kind) {
        LookKind.player => ref.read(_store).look,
        LookKind.lock => ref.read(lockLookProvider),
      }.id;

  /// A changed ready player goes on as its copy: the card stays the same.
  final _cards = <String, Key>{};

  /// How many of the players beside it are built, the nearest first. They
  /// wait until nothing moves, one a frame, and then come in together.
  int _beside = 0;
  static const _all = 1 << 20;

  /// Too little to see. What comes in next is drawn like this first, so its
  /// pictures and letters are ready when it moves.
  static const _faint = 1 / 255;
  late _Room _room;

  /// Whether the card has been in its place, and closes from there.
  bool _entered = false;

  /// Whether the player was taken from the editor, and the page closes.
  bool _taken = false;

  PlayerLookEditor? _editor;
  bool _editing = false;

  /// Whether [_editor] waits under a finger on the button that opens it.
  bool _prepared = false;

  bool _arranging = false;
  bool _still = false;
  late LookSection _section = _first;
  LookPictureUse _use = LookPictureUse.background;
  LookForm? _form;

  LookSection get _first => _look.fromBlank
      ? LookSection.parts
      : widget.kind == LookKind.lock
      ? LookSection.clock
      : LookSection.layout;

  @override
  void initState() {
    super.initState();
    _open = this;
    _container = ProviderScope.containerOf(context, listen: false);
    _place
      ..value = _indexOf(_id).toDouble()
      ..addListener(_slid);
    widget.arrival.addListener(_arrived);
    _edit.addStatusListener(_scaling);
    widget.entrance.addStatusListener(_scaling);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.customize) _customize();
      _arrived();
    });
  }

  void _arrived() {
    if (widget.arrival.value < .98 || _beside > 0) return;
    widget.arrival.removeListener(_arrived);
    unawaited(_bringSides());
  }

  Future<void> _bringSides() async {
    if (!_still) {
      var seen = 0;
      while (_room.shows(seen + 1)) {
        seen++;
      }
      while (mounted && _beside < seen * 2) {
        if (!_edit.isAnimating) setState(() => _beside++);
        await WidgetsBinding.instance.endOfFrame;
      }
      // They come in as one picture each, so with their covers on it.
      final covers = PaintingBinding.instance.imageCache;
      for (
        var frames = 0;
        mounted && covers.pendingImageCount > 0 && frames < 20;
        frames++
      ) {
        await WidgetsBinding.instance.endOfFrame;
      }
    }
    if (mounted) _showSides();
  }

  void _showSides({bool now = false}) {
    if (_beside == _all) return;
    setState(() => _beside = _all);
    if (now) {
      _sides.value = 1;
    } else {
      _spring(_sides, 1, stiffness: 380, ratio: 1);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MaterialMotionScope.reduced(context);
    if (_still) {
      if (_sides.isAnimating) _sides.value = 1;
      if (_place.isAnimating) _arrive();
      if (_arrange.isAnimating) _arrange.value = _arranging ? 1 : 0;
      if (_edit.isAnimating) {
        _edit.value = _editing ? 1 : 0;
        if (!_editing) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _finishLeaving());
        }
      }
    }
    final form = lookFormFor(
      MediaQuery.sizeOf(context),
      computer: isDesktopPlatform,
    );
    if (form == _form) return;
    _form = form;
    _source = null;
    // Every form has a page of its own, with its own parts.
    if (_editor case final editor?) {
      editor
        ..cancelHold()
        ..endRun();
      _editor = _editorOf(editor.look);
      WidgetsBinding.instance.addPostFrameCallback((_) => editor.dispose());
    }
  }

  @override
  void dispose() {
    if (_open == this) _open = null;
    if (isDesktopPlatform) DesktopFirstRun.takesFolders = false;
    LookPictures.instance.keepOnly({
      ..._container.read(playerLooksProvider).look.pictures,
      ..._container.read(lockLookProvider).pictures,
    });
    widget.arrival.removeListener(_arrived);
    _place.dispose();
    _edit.dispose();
    _arrange.dispose();
    _sides.dispose();
    widget.entrance.removeStatusListener(_scaling);
    _scales.dispose();
    _editor?.dispose();
    _focus.dispose();
    super.dispose();
  }

  // Which player

  // The empty page comes first, and the order includes the user's copies.
  // Keep it for the whole swipe, including the spring, but pick up an edit
  // immediately, before a rebuild.
  PlayerLooks? _source;
  late List<PlayerLook> _ordered;
  final _previews = <String, LookPreview>{};
  final _ownPages = <String, AppLookPicture>{};

  List<PlayerLook> _orderOf(PlayerLooks source) {
    if (!identical(source, _source)) {
      _source = source;
      _ordered = [widget.kind.blank(_form ?? LookForm.phone), ...source.all];
      // A change to one leaves the pictures of the others as they are.
      bool gone(String id, PlayerLook look) =>
          !_ordered.any((other) => identical(other, look));
      _previews.removeWhere((id, picture) => gone(id, picture.look));
      _ownPages.removeWhere((id, picture) => gone(id, picture.look));
    }
    return _ordered;
  }

  List<PlayerLook> get _looks => _orderOf(ref.read(_store));
  PlayerLook get _look => _looks[_indexOf(_id)];

  int _indexOf(String id) {
    final looks = _looks;
    final at = looks.indexWhere((look) => look.id == id);
    return at < 0 ? looks.indexOf(widget.kind.ready.first) : at;
  }

  void _spring(
    AnimationController controller,
    double to, {
    double velocity = 0,
    double stiffness = 190,
    double ratio = .92,
    VoidCallback? then,
  }) {
    if (_still || controller.value == to && velocity == 0) {
      controller.value = to;
      then?.call();
      return;
    }
    controller
        .animateWith(
          SpringSimulation(
            MotionPace.spring(
              SpringDescription.withDampingRatio(
                mass: 1,
                stiffness: stiffness,
                ratio: ratio,
              ),
            ),
            controller.value,
            to,
            velocity,
            snapToEnd: true,
          ),
        )
        .whenComplete(() => then?.call());
  }

  void _slid() {
    final looks = _looks;
    final id = looks[_place.value.round().clamp(0, looks.length - 1)].id;
    if (id == _id || _editing) return;
    if (!isDesktopPlatform) unawaited(HapticFeedback.selectionClick());
    setState(() => _id = id);
  }

  /// Where the cards come to rest.
  int _goal = 0;

  void _go(int to, {double velocity = 0, VoidCallback? then}) {
    _dragFrom = null;
    if (to != _place.value) _showSides(now: true);
    _goal = to.clamp(0, _looks.length - 1);
    _spring(_place, _goal.toDouble(), velocity: velocity, then: then);
  }

  /// Goes to the empty page and opens it.
  void _startNew() => _go(0, then: _customize);

  /// Goes on from where the cards are heading, so that every press counts.
  void _step(int by) => _go(
    (_place.isAnimating ? _goal : _indexOf(_id)) + by,
    velocity: _place.velocity,
  );

  void _arrive() {
    _dragFrom = null;
    if (_place.isAnimating) _place.value = _goal.toDouble();
  }

  int? _dragFrom;
  double _unresisted = 0;

  void _catchCards() {
    // Hold an incoming card right on contact, even while the recognizer
    // still has to decide whether this will be a tap or a swipe.
    _place.stop();
    final at = _place.value;
    _dragFrom = at.round();
    final edge = at.clamp(0.0, _looks.length - 1.0);
    _unresisted = edge + (at - edge) * 4;
  }

  void _dragStart() {
    if (_dragFrom != null) _showSides(now: true);
  }

  void _dragCards(DragUpdateDetails details, _Room room) {
    if (_dragFrom == null) return;
    // Keep the full distance so reversing across an end retraces the
    // same quarter-speed stretch, regardless of pointer sample spacing.
    _unresisted -= details.primaryDelta! / room.step;
    final edge = _unresisted.clamp(0.0, _looks.length - 1.0);
    _place.value = edge + (_unresisted - edge) * .25;
  }

  void _cancelSwipe() {
    if (_dragFrom != null) _go(_place.value.round());
  }

  void _dragEnd(DragEndDetails details, _Room room) {
    final from = _dragFrom;
    if (from == null) return;
    final speed = -(details.primaryVelocity ?? 0) / room.step;
    final to = (_place.value + speed * .16).round();
    _go(to.clamp(from - 1, from + 1), velocity: speed);
  }

  double _wheel = 0;
  DateTime _wheeled = DateTime(0);

  void _scrolled(PointerScrollEvent event) {
    final now = DateTime.now();
    if (now.difference(_wheeled).inMilliseconds < 260) return;
    final delta = event.scrollDelta;
    _wheel += delta.dx.abs() > delta.dy.abs() ? delta.dx : delta.dy;
    if (_wheel.abs() < 30) return;
    _step(_wheel.sign.toInt());
    _wheel = 0;
    _wheeled = now;
  }

  void _tapped(Offset at, _Room room) {
    final looks = _looks;
    for (var i = 0; i < looks.length; i++) {
      final card = room.card(i - _place.value);
      if (!card.inflate(room.gap / 2).contains(at)) continue;
      if (looks[i].id == PlayerLook.blankId) return _startNew();
      final middle = looks[i].id == _id;
      _go(i);
      return middle ? _take() : null;
    }
  }

  /// Uses the player in the middle. An empty page is none yet.
  void _take() {
    if (_id == PlayerLook.blankId) return _editing ? _leave() : _customize();
    _arrive();
    _editor
      ?..letGo()
      ..endRun();
    ref.read(_store.notifier).choose(_id);
    if (_editing) {
      _taken = true;
      _leave();
    }
    Navigator.of(context).pop();
  }

  /// The player to go to once the one being changed is back in its card.
  String? _next;

  /// Goes to [look], or to the page of its own kind.
  void _showAny(PlayerLook look) {
    final kind = LookKind.of(look);
    if (kind == widget.kind) return _show(look.id);
    final route = ModalRoute.of(context);
    _editor?.endRun();
    unawaited(
      (Navigator.of(context)..popUntil((other) => other == route))
          .pushReplacement(_pageOf(kind, show: look.id)),
    );
  }

  /// Goes to a player that was just added.
  void _show(String id) {
    final route = ModalRoute.of(context);
    Navigator.of(context).popUntil((other) => other == route);
    if (_editing) _leave();
    if (_editor != null) {
      _next = id;
      return;
    }
    // It took a place of its own among the others.
    _place.value = _indexOf(_id).toDouble();
    _go(_indexOf(id));
  }

  Future<void> _openFile() async {
    final look = await takeLookFile(context, ref);
    if (look != null && mounted) _showAny(look);
  }

  void _share(BuildContext button, ColorScheme app) =>
      unawaited(shareLook(button, ref, _look, form: _form!, app: app));

  void _remove() {
    final notifier = ref.read(_store.notifier);
    final look = _look;
    final l10n = context.l10n;
    final chosen = ref.read(_store).chosen == look.id;
    // The one before it slides into its place, or the next one where that is
    // the empty page.
    final at = _indexOf(look.id);
    final to = math.max(1, at - 1);
    _id = _looks[at > 1 ? to : at + 1].id;
    notifier.remove(look);
    _place.value = at > 1 ? to + .49 : to - .49;
    _go(to);
    showAppSnackBar(
      context,
      content: Text(l10n.playerLookGone(l10n.lookName(look))),
      action: SnackBarAction(
        label: l10n.queueUndo,
        onPressed: () {
          notifier.keep(look);
          if (chosen) notifier.choose(look.id);
          if (mounted && !_editing) _go(_indexOf(look.id));
        },
      ),
    );
  }

  // Changing it

  PlayerLookEditor _editorOf(PlayerLook look) => PlayerLookEditor(
    look: look,
    form: _form!,
    keep: _keep,
    onCrowded: _crowded,
  );

  void _crowded() {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    showAppSnackBar(context, content: Text(context.l10n.lockLookCrowded));
  }

  PlayerLook _keep(PlayerLook look) {
    final notifier = ref.read(_store.notifier);
    final own = notifier.copyOf(look);
    if (own.id != look.id) {
      if (_cards.remove(look.id) case final card?) _cards[own.id] = card;
      _id = own.id;
    }
    notifier.keep(own);
    _place.value = _indexOf(own.id).toDouble();
    return own;
  }

  /// [look] as it was before people changed it.
  PlayerLook _fresh(PlayerLook look) {
    final fresh = ref.read(_store.notifier).fresh(look, _form!);
    return look.base == PlayerLook.classicId
        ? classicLookAsSet(fresh, ref.read(settingsProvider))
        : fresh;
  }

  bool _canReset(PlayerLook look) => look != _fresh(look);

  void _resetEdited() => _editor!
    ..select(null)
    ..change(_fresh);

  void _resetShown() {
    final notifier = ref.read(_store.notifier);
    final look = _look;
    final l10n = context.l10n;
    notifier.keep(_fresh(look));
    showAppSnackBar(
      context,
      content: Text(l10n.playerLookIsReset(l10n.lookName(look))),
      action: SnackBarAction(
        label: l10n.queueUndo,
        onPressed: () => _editor?.look.id == look.id
            ? _editor!.change((_) => look)
            : notifier.keep(look),
      ),
    );
  }

  PlayerLookEditor _editorOfShown() {
    final look = _look;
    return _editorOf(
      look.isClassic
          ? classicLookAsSet(look, ref.read(settingsProvider))
          : look,
    );
  }

  /// Builds the choices while the finger is still down: they take longer
  /// than a frame, and nothing moves yet.
  void _prepare() {
    if (_editor != null || _place.isAnimating) return;
    setState(() {
      _editor = _editorOfShown();
      _prepared = true;
      _section = _first;
    });
  }

  /// The finger left; its tap, if it was one, comes right after this.
  void _unprepare() => scheduleMicrotask(() {
    if (!_prepared) return;
    _prepared = false;
    _finishLeaving();
  });

  void _customize() {
    if (_editing) return;
    if (isDesktopPlatform) DesktopFirstRun.takesFolders = true;
    _arrive();
    _place.value = _indexOf(_id).toDouble();
    final prepared = _prepared;
    _prepared = false;
    if (!prepared) _editor?.dispose();
    setState(() {
      if (!prepared) _editor = _editorOfShown();
      _editing = true;
      _section = _first;
    });
    _spring(_edit, 1, velocity: _edit.velocity, stiffness: 170, ratio: .94);
  }

  void _leave() {
    if (isDesktopPlatform) DesktopFirstRun.takesFolders = false;
    _editor!
      ..endRun()
      ..select(null);
    setState(() => _editing = false);
    _spring(
      _edit,
      0,
      velocity: _edit.velocity,
      stiffness: 170,
      ratio: .94,
      then: _finishLeaving,
    );
  }

  void _finishLeaving() {
    if (!mounted || _editing) return;
    final editor = _editor;
    setState(() => _editor = null);
    editor?.dispose();
    if (_next case final next?) {
      _next = null;
      _show(next);
    }
  }

  /// On a phone the player grows while its parts are moved.
  void _setArranging(bool on) {
    if (_arranging == on) return;
    _editor!.cancelHold();
    if (!on && LookSection.ofPart(_editor!.selected) == null) {
      _editor!.select(null);
    }
    setState(() => _arranging = on);
    _spring(_arrange, on ? 1 : 0, ratio: .94);
  }

  void _doneArranging() {
    _editor!.select(null);
    _setArranging(false);
  }

  void _back() {
    if (_arranging) {
      _doneArranging();
    } else if (_editing) {
      _leave();
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  void _picked(String? name) {
    final section = LookSection.ofPart(name);
    if (section == null && _arranging) return;
    setState(() {
      _section = section ?? _first;
      if (_editor!.isSticker(name)) _use = LookPictureUse.sticker;
      if (name == PlayerLookEditor.background) {
        _use = LookPictureUse.background;
      }
    });
  }

  void _setSection(LookSection section) {
    setState(() => _section = section);
    final editor = _editor!;
    if (LookSection.ofPart(editor.selected) != section) editor.select(null);
  }

  void _setUse(LookPictureUse use) {
    setState(() => _use = use);
    final editor = _editor!;
    if (use == LookPictureUse.background && editor.look.background != null) {
      editor.select(PlayerLookEditor.background);
    } else if (use != LookPictureUse.sticker || editor.sticker == null) {
      editor.select(null);
    }
  }

  void _fixed() {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    showAppSnackBar(
      context,
      content: Text(context.l10n.playerLookFreeHint),
      action: SnackBarAction(
        label: context.l10n.playerLookLayoutFree,
        onPressed: () => _editor?.setLayout(LookLayout.free),
      ),
    );
  }

  // Pictures and words

  Future<void> _addPicture() async {
    final picked = await FilePicker.pickFile(
      type: FileType.image,
      darwinOptions: const DarwinOptions(
        assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
      ),
    );
    if (picked == null || !mounted) return;
    await _takePicture(() async {
      if ((await picked.length() ?? 0) > LookPictures.largestFile) {
        throw const FormatException('Picture too large');
      }
      return picked.readAsBytes();
    });
  }

  Future<void> _takePicture(Future<Uint8List> Function() read) async {
    try {
      final id = await LookPictures.instance.add(await read());
      await readAddedPictures();
      if (mounted) await _usePicture(id);
    } catch (error) {
      debugPrint('PlayerLooksPage: ${error.runtimeType}');
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.playerLookPictureFailed),
      );
    }
  }

  Future<void> _usePicture(String id) async {
    final editor = _editor;
    if (editor == null) return;
    switch (_use) {
      case LookPictureUse.background:
        editor.setBackground(id);
      case LookPictureUse.cover:
        editor.setCover(id);
      case LookPictureUse.sticker:
        final picture = await LookPictures.instance.load(id);
        if (!mounted || editor != _editor || picture == null) return;
        editor.addPicture(id, cutOut: picture.cutOut);
    }
  }

  Future<void> _forgetPicture(String id) async {
    final l10n = context.l10n;
    final sure = await showAppConfirmDialog(
      context,
      title: l10n.libraryArtistRemovePicture,
      confirmLabel: l10n.dialogRemove,
      destructive: true,
    );
    if (!sure || !mounted) return;
    await LookPictures.instance.remove(id);
    await readAddedPictures();
  }

  Future<void> _dropped(DropDoneDetails details) async {
    for (final file in details.files) {
      if (!mounted || !_editing) return;
      if (PlayerLookFile.isNamed(file.path)) {
        await openPlayerLookFile(context, ref, file.path);
        continue;
      }
      await _takePicture(() async {
        if (await File(file.path).length() > LookPictures.largestFile) {
          throw const FormatException('Picture too large');
        }
        return file.readAsBytes();
      });
    }
  }

  /// [themed] has the player's colors, which the dialog takes over.
  Future<void> _askWords(BuildContext themed, {required bool edit}) async {
    final editor = _editor!;
    final sticker = edit ? editor.sticker : null;
    final words = await askLookWords(themed, words: sticker?.words);
    if (words == null || !mounted || editor != _editor) return;
    if (sticker == null) {
      editor.addWords(words);
      _picked(editor.selected);
    } else {
      editor.changeWords(
        sticker.id,
        words: words,
        tall: (sticker) => lookStickerTall(context, sticker, editor.look.title),
      );
    }
  }

  // Keys

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final editor = _editor;
    if (key == LogicalKeyboardKey.escape) {
      if (editor != null && _editing && editor.selected != null) {
        editor.select(null);
      } else {
        _back();
      }
      return KeyEventResult.handled;
    }
    final command = keys.isMetaPressed || keys.isControlPressed;
    if (_editing && command && key == LogicalKeyboardKey.keyZ) {
      editor!.undo();
      return KeyEventResult.handled;
    }
    // The rest belongs to a control that has the focus.
    if (command || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    final (dx, dy) = switch (key) {
      LogicalKeyboardKey.arrowLeft => (-1, 0),
      LogicalKeyboardKey.arrowRight => (1, 0),
      LogicalKeyboardKey.arrowUp => (0, -1),
      LogicalKeyboardKey.arrowDown => (0, 1),
      _ => (0, 0),
    };
    if (!_editing) {
      if (dx != 0) {
        _step(dx);
      } else if (key == LogicalKeyboardKey.enter) {
        _take();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (dx != 0 || dy != 0) {
      if (editor!.selected == null) return KeyEventResult.ignored;
      final by = keys.isShiftPressed ? 10 : 2;
      editor.nudge(dx * by.toDouble(), dy * by.toDouble());
    } else if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (editor!.selected == null) return KeyEventResult.ignored;
      editor.removeSelected();
    } else if (key == LogicalKeyboardKey.enter) {
      _arranging ? _doneArranging() : _take();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // The page

  @override
  Widget build(BuildContext context) {
    final app = Theme.of(context);
    final artUri = ref.watch(
      currentMediaItemProvider.select((item) => item.value?.artUri?.toString()),
    );
    final page = Builder(
      builder: (context) => _page(context, Theme.of(context), app),
    );
    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: PlayerArtworkTheme(
          artUri: artUri,
          child: switch (widget.kind) {
            LookKind.player => LookPlaybackScope(child: page),
            LookKind.lock => LockLookSong(child: page),
          },
        ),
      ),
    );
  }

  Widget _page(BuildContext context, ThemeData base, ThemeData theme) {
    final app = theme.colorScheme;
    final looks = _orderOf(ref.watch(_store));
    final media = MediaQuery.of(context);
    final inTitleBar = desktopTitleBarInContentFor(context);
    final room = _room = _Room(
      window: media.size,
      padding: media.padding,
      form: _form!,
      leading: math.max(
        inTitleBar ? desktopWindowControlsWidthFor(context) + 4 : 0,
        DesktopWindowButtonRoom.leadingOf(context),
      ),
      trailing: DesktopWindowButtonRoom.trailingOf(context),
    );
    final cards = <int, Widget>{};
    Widget card(int i) =>
        cards.putIfAbsent(i, () => _card(looks[i], room, base, theme));
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 220), Curves.easeOut),
    );
    Widget page = Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      body: LookThemed(
        look: _look,
        app: app,
        builder: (context, cover) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: lookBars(Theme.of(context)),
          child: AnimatedTheme(
            data: Theme.of(context),
            duration: fade.duration,
            child: Builder(
              builder: (context) => ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: _stage(context, room, looks, card, app, cover),
              ),
            ),
          ),
        ),
      ),
    );
    if (isDesktopPlatform) {
      page = DropTarget(
        enable: _editing,
        onDragDone: (details) => unawaited(_dropped(details)),
        child: page,
      );
    }
    return page;
  }

  // The card's frame, color and focus change at the halfway point. Its
  // contents stay mounted, and still follow playback and inherited themes.
  LookPreview _preview(PlayerLook look, LookForm form, ColorScheme app) {
    final existing = _previews[look.id];
    if (existing != null &&
        identical(existing.look, look) &&
        existing.form == form &&
        existing.app == app) {
      return existing;
    }
    return _previews[look.id] = LookPreview(
      key: const ValueKey('look'),
      look: look,
      form: form,
      app: app,
    );
  }

  /// The app's own page over the one that is put together like it, or the
  /// plus over an empty one. It [gives] way as that one opens to be changed.
  Widget _over(Widget child, {required bool gives}) => IgnorePointer(
    key: const ValueKey('own'),
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: Listenable.merge([_edit, widget.entrance]),
        builder: (context, child) => Opacity(
          opacity: !gives
              ? 1
              : math.max(
                  _givesWay.transform(_edit.value),
                  // Done leads to the page itself, not to the one of parts.
                  _taken
                      ? ((1 - widget.entrance.value) / .3).clamp(0.0, 1.0)
                      : 0,
                ),
          child: child,
        ),
        child: child,
      ),
    ),
  );

  AppLookPicture _ownPage(
    PlayerLook look,
    LookForm form,
    ThemeData app, {
    required bool moves,
  }) {
    final existing = _ownPages[look.id];
    if (existing != null &&
        identical(existing.look, look) &&
        existing.form == form &&
        existing.app == app &&
        existing.moves == moves) {
      return existing;
    }
    return _ownPages[look.id] = AppLookPicture(
      look: look,
      form: form,
      app: app,
      moves: moves,
      pictured: _scales,
    );
  }

  // Their titles and covers stand in different places. A quick change while
  // the card is fastest, both ways, is not seen as two pages.
  static final _givesWay = Animatable<double>.fromCallback(
    (e) => 1 - ((e - .32) / .28).clamp(0.0, 1.0),
  );

  /// One player; the one in the middle can be changed.
  Widget _card(PlayerLook look, _Room room, ThemeData base, ThemeData theme) {
    final app = theme.colorScheme;
    final me = look.id == _id;
    final editor = me ? _editor : null;
    final editing = editor != null && _editing;
    late final scale =
        (_arranging ? room.arranged : room.edited).width / room.form.width;
    final bar = isDesktopPlatform ? 48.0 : _Room.bar;
    return LookArrival(
      entrance: me ? widget.entrance : kAlwaysCompleteAnimation,
      window: room.window,
      top:
          bar +
          (isDesktopPlatform
              ? math.max(0, (desktopTitleBarHeightFor(context) - bar) / 2)
              : room.padding.top),
      bottom: isDesktopPlatform ? 0 : room.padding.bottom,
      child: Theme(
        data: base,
        child: LookStill(
          still: !me,
          child: IgnorePointer(
            ignoring: !editing,
            child: ExcludeFocus(
              child: ExcludeSemantics(
                excluding: !editing,
                child: ListenableBuilder(
                  listenable: editor ?? _never,
                  builder: (context, _) => Stack(
                    fit: StackFit.expand,
                    children: [
                      if (editor != null)
                        LookPreview(
                          key: const ValueKey('look'),
                          look: editor.look,
                          form: room.form,
                          app: app,
                          held: editor.held,
                          overlay: !editing
                              ? null
                              : (context, frame) => LookEditLayer(
                                  editor: editor,
                                  frame: frame,
                                  scale: scale,
                                  radius: room.editRadius,
                                  shown:
                                      editor.selected ??
                                      (_arranging ? null : _section.slot),
                                  onPick: _picked,
                                  onFixed: _fixed,
                                ),
                        )
                      // Under the plus, its buttons would show along the edge.
                      else if (!isAppLook(look) &&
                          look.id != PlayerLook.blankId)
                        _preview(look, room.form, app),
                      if (isAppLook(editor?.look ?? look))
                        _over(
                          _ownPage(
                            look,
                            room.form,
                            theme,
                            moves: me && !_editing,
                          ),
                          gives: me,
                        )
                      else if ((editor?.look ?? look).id == PlayerLook.blankId)
                        _over(const _NewCard(), gives: me),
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

  Widget _stage(
    BuildContext context,
    _Room room,
    List<PlayerLook> looks,
    Widget Function(int) card,
    ColorScheme app,
    ColorScheme cover,
  ) {
    final at = _indexOf(_id);
    // Paint from the outermost cards in. Allow for two cards off each
    // edge, their width and the half-step before the middle changes.
    final reach = (room.w * .5 / (room.small + room.gap)).ceil() + 4;
    final order = [
      for (var distance = reach; distance > 0; distance--) ...[
        if (at >= distance && _beside >= distance * 2) at - distance,
        if (at + distance < looks.length && _beside > distance * 2 - 2)
          at + distance,
      ],
      at,
    ];
    final chooser = _chooser(context, room, looks, at, app);
    final editor = _editor == null
        ? null
        : _editorParts(context, room, _editor!, app, cover);
    final window = Offset.zero & room.window;
    final held = PlayerHoldStage.heldIn(window);
    return AnimatedBuilder(
      animation: _moves,
      builder: (context, _) {
        final p = _still ? 1.0 : widget.entrance.value;
        final open = p.clamp(0.0, 1.0);
        if (p >= 1) _entered = true;
        final fromHold = widget.held && !_entered;
        final e = _edit.value;
        final e1 = e.clamp(0.0, 1.0);
        final waits = _beside < _all && !_editing && !_taken;
        final sides = waits ? 1.0 : _sides.value.clamp(0.0, 1.0);
        final pictured =
            !_place.isAnimating &&
            _dragFrom == null &&
            (_prepared ||
                _sides.isAnimating ||
                _edit.isAnimating ||
                widget.entrance.isAnimating);
        final edited = _editor == null
            ? room.hero
            : Rect.lerp(room.edited, room.arranged, _arrange.value)!;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final i in order)
              () {
                final away = i - _place.value;
                final me = i == at;
                if (!me && !room.shows(away.abs())) return null;
                var rect = room.card(away);
                var shown = 1.0;
                if (me) {
                  rect = Rect.lerp(
                    fromHold ? held : window,
                    Rect.lerp(rect, edited, e),
                    p,
                  )!;
                } else {
                  shown = _taken
                      ? 0
                      : waits
                      ? _faint
                      : (1 - e1) * sides;
                  final out = (e1 * .5 + (1 - open) * .7) * room.w;
                  rect = rect.shift(
                    Offset(
                      away.sign * (out + (1 - sides) * room.small * 1.5),
                      0,
                    ),
                  );
                }
                // They stay built while another one is changed: coming back,
                // all of them would be built again in the middle of a move.
                final hidden =
                    shown <= .02 && !waits ||
                    rect.right < 0 ||
                    rect.left > room.w;
                final id = looks[i].id;
                final radius = lerpDouble(
                  fromHold ? PlayerHoldStage.corner : 0,
                  lerpDouble(_Room.cardRadius, room.editRadius, me ? e1 : 0),
                  me ? open : 1,
                )!;
                return Positioned.fromRect(
                  key: _cards[id] ??= UniqueKey(),
                  rect: rect,
                  child: Offstage(
                    offstage: hidden,
                    child: Opacity(
                      opacity: hidden ? 1 : shown,
                      child: MovesAsPicture(
                        moving: !me && pictured,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(radius),
                          // Seen on OpenGL: parts beside a narrow card escaped
                          // the clip alone. A layer ends at the card's edge.
                          clipBehavior: me
                              ? Clip.antiAlias
                              : Clip.antiAliasWithSaveLayer,
                          // One in the page's own color still ends somewhere.
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(radius),
                              border: Border.all(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant
                                    .withValues(alpha: me ? open : 1),
                              ),
                            ),
                            child: card(i),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }(),
            ...chooser(
              _taken
                  ? 0
                  : ((open - .7) / .3).clamp(0.0, 1.0) *
                        (1 - (e1 * 2.4)).clamp(0, 1),
            ),
            if (editor != null)
              ...editor(
                (e * 1.6 - .6).clamp(0.0, 1.0) *
                    ((open - .7) / .3).clamp(0.0, 1.0),
                e - (1 - open),
                _arrange.value,
              ),
          ].nonNulls.toList(),
        );
      },
    );
  }

  Widget _bar(BuildContext context, _Room room, double shown, Widget child) {
    final drag =
        isDesktopPlatform && desktopTitleBarInContentFor(context) ||
        isDesktopPlatform && desktopOwnTitleBarFor(context);
    return Positioned(
      key: ValueKey(child.key),
      left: 0,
      right: 0,
      top: room.barTop,
      height: _Room.bar,
      child: _Shown(
        shown: shown,
        child: Stack(
          children: [
            if (drag)
              const Positioned.fill(
                child: DesktopWindowDragArea(zoomOnDoubleClick: true),
              ),
            Padding(
              padding: EdgeInsets.only(
                left: room.padding.left + math.max(8, room.leading),
                right: room.padding.right + math.max(16, room.trailing + 8),
              ),
              child: child,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> Function(double shown) _chooser(
    BuildContext context,
    _Room room,
    List<PlayerLook> looks,
    int at,
    ColorScheme app,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final look = looks[at];
    final lock = widget.kind == LookKind.lock;
    final title = !lock
        ? l10n.playerLookPlayers
        : isDesktopPlatform
        ? l10n.lockLooksIdle
        : l10n.lockLooks;
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 180), Curves.easeOut),
    );
    final head = Stack(
      key: const ValueKey('chooser bar'),
      alignment: Alignment.center,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppIconButton(
            icon: const Icon(Icons.close),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: _back,
          ),
        ),
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.titleLarge!.copyWith(
              color: scheme.onSurface,
            ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Shown.animated(
                shown: !look.ready,
                duration: fade.duration,
                child: Builder(
                  builder: (button) => AppIconButton(
                    icon: Icon(
                      isDesktopPlatform
                          ? Icons.save_alt_outlined
                          : Icons.share_outlined,
                    ),
                    tooltip: lock
                        ? l10n.lockLookShareTitle
                        : l10n.playerLookShareTitle,
                    onPressed: look.ready ? null : () => _share(button, app),
                  ),
                ),
              ),
              AppMenuButton<VoidCallback>(
                tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                icon: const Icon(Icons.more_vert),
                onSelected: (action) => action(),
                items: [
                  AppMenuItem(
                    value: _startNew,
                    label: l10n.lookName(looks.first),
                    leading: const Icon(Icons.add),
                  ),
                  AppMenuItem(
                    value: () => unawaited(_openFile()),
                    label: lock
                        ? l10n.lockLookOpenFile
                        : l10n.playerLookOpenFile,
                    leading: const Icon(Icons.file_open_outlined),
                  ),
                  if (_canReset(look))
                    AppMenuItem(
                      value: _resetShown,
                      label: l10n.playerLookReset,
                      leading: const Icon(Icons.restart_alt),
                    ),
                  if (!look.ready)
                    AppMenuItem(
                      value: _remove,
                      label: l10n.dialogDelete,
                      leading: const Icon(Icons.delete_outline),
                      destructive: true,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    final names = _Names(
      look: look,
      index: at,
      place: _place,
      about: room.nameHeight > 50,
    );
    final width = room.wide ? 194.0 : math.min((room.w - 56) / 2, 210.0);
    final blank = look.id == PlayerLook.blankId;
    Widget button(bool primary) {
      final round = Radius.circular(room.buttons / 2);
      const inner = Radius.circular(8);
      final style = ButtonStyle(
        fixedSize: WidgetStatePropertyAll(Size(width, room.buttons)),
        textStyle: WidgetStatePropertyAll(
          theme.textTheme.titleMedium!.copyWith(letterSpacing: 0),
        ),
        shape: WidgetStateProperty.resolveWith(
          (states) => RoundedRectangleBorder(
            borderRadius: BorderRadiusDirectional.horizontal(
              start: primary && !blank && !states.contains(WidgetState.pressed)
                  ? inner
                  : round,
              end: primary || states.contains(WidgetState.pressed)
                  ? round
                  : inner,
            ).resolve(Directionality.of(context)),
          ),
        ),
      );
      return primary
          ? FilledButton(
              style: style,
              onPressed: _take,
              child: Text(blank ? l10n.actionCreate : l10n.playerLookUse),
            )
          : Listener(
              onPointerDown: (_) => _prepare(),
              onPointerUp: (_) => _unprepare(),
              onPointerCancel: (_) => _unprepare(),
              child: FilledButton.tonal(
                style: style,
                onPressed: _customize,
                child: Text(l10n.playerLookCustomize),
              ),
            );
    }

    String nameAt(int i) => l10n.lookName(looks[i.clamp(0, looks.length - 1)]);
    final cards = Semantics(
      label: title,
      value: '${nameAt(at)}, ${l10n.lookAbout(look)}',
      increasedValue: nameAt(at + 1),
      decreasedValue: nameAt(at - 1),
      onIncrease: () => _go(at + 1),
      onDecrease: () => _go(at - 1),
      child: Listener(
        // A cancelled drag can still deliver an end with fling velocity.
        onPointerCancel: (_) => _cancelSwipe(),
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) _scrolled(event);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (details) => _tapped(
            details.localPosition.translate(0, room.barTop + _Room.bar),
            room,
          ),
          onHorizontalDragDown: (_) => _catchCards(),
          onHorizontalDragStart: (_) => _dragStart(),
          onHorizontalDragUpdate: (details) => _dragCards(details, room),
          onHorizontalDragCancel: _cancelSwipe,
          onHorizontalDragEnd: (details) => _dragEnd(details, room),
        ),
      ),
    );
    final buttons = AnimatedSwitcher(
      duration: fade.duration,
      child: Row(
        key: ValueKey(blank),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!blank) ...[button(false), const SizedBox(width: 4)],
          button(true),
        ],
      ),
    );
    return (shown) => shown <= .01
        ? const []
        : [
            Positioned(
              key: const ValueKey('cards'),
              left: 0,
              right: 0,
              top: room.barTop + _Room.bar,
              height: math.max(0, room.nameTop - room.barTop - _Room.bar),
              child: cards,
            ),
            _bar(context, room, shown, head),
            Positioned(
              key: const ValueKey('names'),
              left: 0,
              right: 0,
              top: room.nameTop,
              height: room.nameHeight,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Opacity(opacity: shown, child: names),
                ),
              ),
            ),
            Positioned(
              key: const ValueKey('use'),
              left: 0,
              right: 0,
              bottom: room.buttonsBottom,
              height: room.buttons,
              child: _Shown(shown: shown, child: buttons),
            ),
          ];
  }

  List<Widget> Function(double shown, double e, double moved) _editorParts(
    BuildContext context,
    _Room room,
    PlayerLookEditor editor,
    ColorScheme app,
    ColorScheme cover,
  ) {
    final l10n = context.l10n;
    final host = LookOptionsHost(
      use: _use,
      onUse: _setUse,
      pictures: addedPictures,
      onAddPicture: () => unawaited(_addPicture()),
      onPicture: (id) => unawaited(_usePicture(id)),
      onForget: (id) => unawaited(_forgetPicture(id)),
      onWords: ({required edit}) => unawaited(_askWords(context, edit: edit)),
      onSection: _setSection,
      onMove: room.wide ? null : () => _setArranging(true),
      canReset: _canReset,
      onReset: _resetEdited,
    );
    final head = LookEditorHeader(
      key: const ValueKey('editor bar'),
      editor: editor,
      arranging: _arranging,
      onClose: _back,
      onDone: _arranging ? _doneArranging : _take,
    );
    final options = room.wide
        ? LookOptionsPane(
            section: _section,
            editor: editor,
            host: host,
            app: app,
            cover: cover,
          )
        : LookOptionsSheet(
            section: _section,
            editor: editor,
            host: host,
            app: app,
            cover: cover,
          );
    final toolbar = Center(
      child: LookEditorToolbar(
        editor: editor,
        host: host,
        width: room.wide ? room.pane.left - 56 : room.w - 24,
        onStyle: room.wide ? null : () => _setArranging(false),
        onAddPicture: () {
          _setUse(LookPictureUse.sticker);
          _setSection(LookSection.pictures);
          _setArranging(false);
        },
        onParts: () {
          _setSection(LookSection.parts);
          _setArranging(false);
        },
        onFixed: _fixed,
      ),
    );
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final move = Column(
      children: [
        AppIconButton.filledTonal(
          icon: const Icon(Icons.open_with),
          tooltip: l10n.playerLookMoveParts,
          onPressed: () => _setArranging(true),
          style: IconButton.styleFrom(
            fixedSize: const Size(56, 56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
      ],
    );
    return (shown, e, moved) {
      if (_prepared) (shown, e) = (_faint, 1);
      final away = moved.clamp(0.0, 1.0);
      final down = 1 - e + moved;
      // It answers a finger before it stands quite still.
      final pictured =
          _prepared ||
          down > .03 && (_edit.isAnimating || _arrange.isAnimating);
      return [
        _bar(context, room, shown, head),
        if (room.wide) ...[
          Positioned.fromRect(
            key: const ValueKey('pane'),
            rect: room.pane.shift(Offset((1 - e) * 200, 0)),
            child: _Shown(
              shown: shown,
              child: MovesAsPicture(moving: pictured, child: options),
            ),
          ),
          Positioned(
            key: const ValueKey('toolbar'),
            left: 0,
            width: room.pane.left,
            top: room.toolbarTop,
            height: _Room.toolbar,
            child: _Shown(shown: shown, child: toolbar),
          ),
          if (room.hint)
            Positioned(
              key: const ValueKey('hint'),
              left: 24,
              width: room.pane.left - 48,
              top: room.toolbarTop + _Room.toolbar + 14,
              child: Opacity(
                opacity: shown,
                child: Text(
                  isDesktopPlatform
                      ? l10n.playerLookDragHintWheel
                      : l10n.playerLookDragHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium!.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ] else ...[
          Positioned(
            key: const ValueKey('move'),
            left: math.min(room.edited.right + 8, room.w - 66),
            width: 58,
            top: room.edited.bottom - 64,
            child: _Shown(shown: shown * (1 - away), child: move),
          ),
          // Built before it comes up, and kept while the parts are moved.
          Positioned(
            key: const ValueKey('sheet'),
            left: 0,
            right: 0,
            top: room.sheetTop + down * (room.h - room.sheetTop),
            height: room.h - room.sheetTop + 40,
            child: Offstage(
              offstage: down >= .99,
              child: ExcludeFocus(
                excluding: !_editing || _arranging,
                child: IgnorePointer(
                  ignoring: !_editing || _arranging,
                  child: Opacity(
                    opacity: _prepared ? _faint : 1,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 40),
                      child: MovesAsPicture(moving: pictured, child: options),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (away > .02)
            Positioned(
              key: const ValueKey('toolbar'),
              left: 0,
              right: 0,
              top: room.toolbarTop + (1 - moved) * 130,
              height: _Room.toolbar,
              child: _Shown(
                shown: (away * 2 - 1).clamp(0.0, 1.0) * shown,
                child: toolbar,
              ),
            ),
        ],
      ];
    };
  }
}

/// Fades, and takes no touches and is not read out while it is on its way.
class _Shown extends StatelessWidget {
  const _Shown({required this.shown, required this.child});

  final double shown;
  final Widget child;

  static Widget animated({
    required bool shown,
    required Duration duration,
    required Widget child,
  }) => TweenAnimationBuilder<double>(
    tween: Tween(end: shown ? 1 : 0),
    duration: duration,
    builder: (context, value, child) => _Shown(shown: value, child: child!),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final off = shown < .5;
    return IgnorePointer(
      ignoring: off,
      child: ExcludeFocus(
        excluding: off,
        child: ExcludeSemantics(
          excluding: off,
          child: Opacity(opacity: shown.clamp(0, 1), child: child),
        ),
      ),
    );
  }
}

/// The card that starts a new one, also as narrow as the cards at the sides.
class _NewCard extends StatelessWidget {
  const _NewCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: LayoutBuilder(
        builder: (context, room) {
          final size = math.min(96.0, room.maxWidth * .72);
          return Center(
            child: SizedBox.square(
              dimension: size,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(size * .3),
                ),
                child: Icon(
                  Icons.add,
                  size: size * .46,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The names of the players, which cross-fade as their cards pass.
class _Names extends StatelessWidget {
  const _Names({
    required this.look,
    required this.index,
    required this.place,
    required this.about,
  });

  final PlayerLook look;
  final int index;
  final Animation<double> place;
  final bool about;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: AnimatedBuilder(
        animation: place,
        builder: (context, child) {
          final away = index - place.value;
          return Transform.translate(
            offset: Offset(away * 80, 0),
            child: Opacity(
              opacity: away.abs() >= .45 ? 0 : 1 - away.abs() * 2.2,
              child: child,
            ),
          );
        },
        child: Column(
          children: [
            Text(
              l10n.lookName(look),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineMedium!.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.2,
                color: scheme.onSurface,
              ),
            ),
            if (about)
              Text(
                l10n.lookAbout(look),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge!.copyWith(
                  letterSpacing: 0,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
