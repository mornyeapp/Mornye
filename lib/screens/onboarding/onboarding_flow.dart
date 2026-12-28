import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/home_first_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/onboarding/desk/desk_extensions_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_find_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_folder_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_keyboard_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_language_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_library_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_look_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_ready_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_save_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/desk/desk_welcome_step.dart';
import 'package:mornye/screens/onboarding/onboarding_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_opening.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';
import 'package:mornye/screens/onboarding/steps/extensions_step.dart';
import 'package:mornye/screens/onboarding/steps/find_step.dart';
import 'package:mornye/screens/onboarding/steps/folder_step.dart';
import 'package:mornye/screens/onboarding/steps/language_step.dart';
import 'package:mornye/screens/onboarding/steps/library_step.dart';
import 'package:mornye/screens/onboarding/steps/look_step.dart';
import 'package:mornye/screens/onboarding/steps/permissions_step.dart';
import 'package:mornye/screens/onboarding/steps/ready_step.dart';
import 'package:mornye/screens/onboarding/steps/save_step.dart';
import 'package:mornye/screens/onboarding/steps/welcome_step.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_first_run.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

part 'desk/desk_flow.dart';

/// The first run: setup and a short tour as one flow. Each step floods in
/// over the one before as a group of growing shapes and follows the finger
/// on the way. A computer has steps of its own, laid out for a window, with
/// the mouse, the keyboard and a folder dragged in from outside.
class OnboardingFlow extends ConsumerStatefulWidget {
  const OnboardingFlow({
    super.key,
    this.setup,
    this.firstPage,
    required this.onDone,
  });

  /// The colour of the first page, for the moment before it.
  static const firstBackground = Color(0xFF231650);

  /// Without it only the tour is shown.
  final OnboardingSetup? setup;

  /// Where an interrupted run goes on.
  final OnboardingPage? firstPage;

  /// Leaves for the app. False when that failed.
  final Future<bool> Function() onDone;

  @override
  ConsumerState<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends ConsumerState<OnboardingFlow>
    with SingleTickerProviderStateMixin
    implements OnboardingHost {
  /// A drag this long turns a whole step.
  static const _dragWidth = 360.0;

  /// Steps a second after a button: slow enough to see the shapes and the
  /// bands of color go by.
  static const _buttonSpeed = 1.3;

  @override
  final stage = OnboardingStage();
  @override
  late final OnboardingLook look;
  @override
  OnboardingSetup? get setup => widget.setup;
  @override
  AppLocalizations get l10n => context.l10n;

  late final _clock = StageClock(this, _tick);

  /// Null on phones and tablets.
  final _desk = isDesktopPlatform ? _Desk() : null;
  final _screen = GlobalKey();
  final _made = <OnboardingPage, OnboardingStep>{};
  final _position = StageSpring(0, stiffness: 90, damping: .95);

  /// Changes when the foot has something to move.
  final _foot = _Pulse();
  final _wide = StageSpring(1, stiffness: 280, damping: .78);
  final _nextWidth = StageSpring(128, stiffness: 280, damping: .78);
  final _progress = StageSpring(0, stiffness: 120, damping: .8);

  int _index = 0;

  /// The step that covers most of the screen. The bars take its colours.
  int _open = -1;

  /// The steps on screen: the lower one and the one that comes in.
  int _lower = 0;
  int _upper = 0;
  double _arrived = 0;

  OnboardingStep? _inkFrom;
  double _inkAt = -9;
  double? _dragFrom;
  bool _leaving = false;
  bool _finishing = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    unawaited(stage.loadCovers());
    if (_desk == null) return;
    DesktopFirstRun.onCommand = _command;
    DesktopFirstRun.takesFolders = widget.setup != null;
  }

  late final void Function(DesktopCommand) _command = _onCommand;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    stage
      ..tier = MaterialMotionScope.of(context, MotionArea.pictures)
      ..still = MediaQuery.disableAnimationsOf(context)
      ..isRead = MediaQuery.accessibleNavigationOf(context)
      ..textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3)
      ..font = Theme.of(context).textTheme.titleLarge ?? const TextStyle();
    final platform = MediaQuery.platformBrightnessOf(context);
    if (_started) {
      look.followPlatform(platform);
      return;
    }
    _started = true;
    look = OnboardingLook(
      theme: ref.read(themeProvider),
      wallpaper: ref.read(initialDynamicColorsProvider)?.schemes,
      platform: platform,
    );
    final first = _pages.indexOf(widget.firstPage ?? _pages.first);
    _index = _lower = _upper = math.max(0, first);
    _position.jump(_index.toDouble());
    _open = _index;
    _current.open();
    _wide.jump(_isWide(_index) ? 1 : 0);
    _desk?.big.jump(_wide.value);
    _progress.jump(_index / math.max(1, _pages.length - 1));
  }

  @override
  void dispose() {
    if (_desk != null && DesktopFirstRun.onCommand == _command) {
      DesktopFirstRun.onCommand = null;
      DesktopFirstRun.takesFolders = false;
    }
    _desk?.dispose();
    _clock.dispose();
    _foot.dispose();
    for (final step in _made.values) {
      step.dispose();
    }
    stage.dispose();
    super.dispose();
  }

  // Inputs such as the restored backup change with the setup controls. Read
  // them once per build, not for every painted item of every frame.
  late List<OnboardingPage> _pages = _pageOrder();

  List<OnboardingPage> _pageOrder() {
    final setup = widget.setup;
    return [
      if (setup != null) ...[
        OnboardingPage.welcome,
        OnboardingPage.language,
        if (setup.tickets.isNotEmpty) OnboardingPage.permissions,
        OnboardingPage.folder,
      ],
      // Someone who restored a backup knows the app already.
      if (setup == null || !setup.backupRestored) ...[
        OnboardingPage.extensions,
        OnboardingPage.find,
        OnboardingPage.save,
        OnboardingPage.library,
        if (_desk != null) OnboardingPage.keyboard,
        if (ref.read(themeProvider).style == AppThemeStyle.material)
          OnboardingPage.look,
        OnboardingPage.ready,
      ],
    ];
  }

  OnboardingStep _stepAt(int index) {
    final page = _pages[index];
    return _made[page] ??= _desk == null ? _makeStep(page) : _makeDesk(page);
  }

  OnboardingStep _makeStep(OnboardingPage page) => switch (page) {
    OnboardingPage.welcome => WelcomeStep(this),
    OnboardingPage.language => LanguageStep(this),
    OnboardingPage.permissions => PermissionsStep(this, widget.setup!),
    OnboardingPage.folder => FolderStep(this, widget.setup!),
    OnboardingPage.extensions => ExtensionsStep(this),
    OnboardingPage.find => FindStep(this),
    OnboardingPage.save => SaveStep(this),
    OnboardingPage.library => LibraryStep(this),
    OnboardingPage.look => LookStep(this),
    OnboardingPage.ready => ReadyStep(this),
    OnboardingPage.keyboard => throw UnsupportedError('Only on a computer'),
  };

  OnboardingStep _makeDesk(OnboardingPage page) => switch (page) {
    OnboardingPage.welcome => DeskWelcomeStep(this),
    OnboardingPage.language => DeskLanguageStep(this),
    OnboardingPage.folder => DeskFolderStep(this, widget.setup!),
    OnboardingPage.extensions => DeskExtensionsStep(this),
    OnboardingPage.find => DeskFindStep(this),
    OnboardingPage.save => DeskSaveStep(this),
    OnboardingPage.library => DeskLibraryStep(this),
    OnboardingPage.keyboard => DeskKeyboardStep(this),
    OnboardingPage.look => DeskLookStep(this),
    OnboardingPage.ready => DeskReadyStep(this),
    OnboardingPage.permissions => throw UnsupportedError('Only on a phone'),
  };

  OnboardingStep get _current => _stepAt(_index);
  OnboardingStep get _covering => _stepAt(math.min(_open, _pages.length - 1));
  bool get _isLast => _index == _pages.length - 1;

  /// The first and the last step end in one wide button.
  bool _isWide(int index) => switch (_stepAt(index)) {
    final DeskStep step => step.isBig,
    _ => _pages[index] == OnboardingPage.welcome || index == _pages.length - 1,
  };

  @override
  void refresh() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return;
    }
    _clock.wake();
    setState(() {});
  }

  // ---- the clock

  StagePace _tick(double seconds) {
    if (_leaving) return StagePace.still;
    stage.advance(seconds);
    if (_dragFrom == null) {
      // A jump over several steps goes by faster and slows down at its end.
      if (_desk != null && _position.topSpeed.isFinite) {
        _position.topSpeed = math.max(
          _buttonSpeed,
          (_position.target - _position.value).abs() * 1.5,
        );
      }
      _position.step(stage.frame);
    }
    _place();
    final open = _position.value.round().clamp(0, _pages.length - 1);
    if (open != _open) {
      setState(() {
        _inkFrom = _covering;
        _inkAt = stage.now;
        _open = open;
      });
      _covering.open();
    }
    final lower = _stepAt(_lower);
    lower.update();
    if (_upper != _lower) _stepAt(_upper).update();
    final flooded = look.isFlooding;
    look.step(stage.frame);
    if (flooded) setState(() {});
    if (flooded && !look.isFlooding) {
      unawaited(look.store(ref.read(themeProvider.notifier)));
    }
    _moveFoot();
    stage.repaint();
    if (_dragFrom != null || !_position.isResting || look.isFlooding) {
      return StagePace.moving;
    }
    if (stage.still) {
      return lower.waitingWhileStill ? StagePace.waiting : StagePace.still;
    }
    return lower.time < 1.6 ? StagePace.moving : StagePace.idle;
  }

  /// Finds the two steps on screen from the position between them.
  void _place() {
    final end = _pages.length - 1;
    final at = _position.value.clamp(0.0, end.toDouble());
    // The last bit of the way shows nothing of the other step any more.
    final near = at.round();
    final rests = (at - near).abs() < .002;
    final lower = rests ? near : math.min(end, at.floor());
    final arrived = rests ? 0.0 : at - lower;
    final upper = rests ? lower : lower + 1;
    if (lower != _lower || upper != _upper) {
      for (final index in {_lower, _upper}) {
        if (index != lower && index != upper && index != _index) {
          if (index < _pages.length) _stepAt(index).close();
        }
      }
      setState(() {
        _lower = lower;
        _upper = upper;
      });
    }
    _arrived = arrived;
    _stepAt(lower)
      ..push = upper == lower ? 0 : -arrived * (_desk == null ? 70 : 90)
      ..leaving = arrived;
    if (upper != lower) {
      _stepAt(upper)
        ..push = 0
        ..leaving = 0;
    }
  }

  (StageStep, double)? _arriving() =>
      _upper == _lower ? null : (_stepAt(_upper), _arrived);

  void _moveFoot() {
    _wide
      ..target = _isWide(_open) ? 1 : 0
      ..step(stage.frame);
    _nextWidth.step(stage.frame);
    _progress
      ..target =
          _position.value.clamp(0.0, _pages.length - 1.0) /
          math.max(1, _pages.length - 1)
      ..step(stage.frame);
    if (!_wide.isResting ||
        !_nextWidth.isResting ||
        stage.now - _inkAt < .4 ||
        _lower != _upper ||
        stage.now < 3) {
      _foot.beat();
    }
    if (_desk != null) _moveDeskFoot();
  }

  // ---- moving between steps

  /// Whether the step at [index] may be left for the next one.
  bool _canPass(int index) =>
      index < _pages.length - 1 && _stepAt(index).isDone;

  void _go(int target) {
    _clock.wake();
    final from = _index;
    target = target.clamp(0, _pages.length - 1);
    // A jump ends at the first step that still asks for something.
    for (var i = from; i < target; i++) {
      if (!_canPass(i)) target = i;
    }
    _position
      ..topSpeed = _buttonSpeed
      ..target = target.toDouble();
    if (target == from) return;
    final step = _current;
    if (target > from) step.leave();
    HapticFeedback.selectionClick();
    setState(() => _index = target);
    final setup = widget.setup;
    if (setup == null) return;
    unawaited(setup.rememberPage(_pages[target]));
    final folder = _pages.indexOf(OnboardingPage.folder);
    if (from <= folder && folder < target) unawaited(_save(folder));
  }

  /// Setup is stored as soon as it is complete. If that fails its last step
  /// comes back.
  Future<void> _save(int folderStep) async {
    if (await widget.setup!.save() || !mounted) return;
    _go(folderStep);
  }

  void _next() {
    if (_leaving) return;
    if (!_current.isDone) return _current.complete();
    if (_isLast) {
      unawaited(_finish());
    } else {
      _go(_index + 1);
    }
  }

  void _back() {
    if (_index > 0) _go(_index - 1);
  }

  void _dragStart(DragStartDetails details) {
    if (_leaving) return;
    _dragFrom = _position.value;
    // A button can hold the gesture long enough for the stage to rest.
    _clock.wake();
  }

  void _dragUpdate(DragUpdateDetails details) {
    if (_dragFrom == null) return;
    final move = details.primaryDelta! / _dragWidth;
    final end = _index + (_canPass(_index) ? 1 : 0);
    var at = _position.value - move;
    // An end gives a little and holds.
    if (at < 0 || at > end) at = _position.value - move * .2;
    _position.jump(at.clamp(math.max(-.08, _index - 1.0), end + .08));
  }

  void _dragEnd([DragEndDetails? details]) {
    if (_dragFrom == null) return;
    _dragFrom = null;
    // A cancelled swipe returns to the current step even past halfway.
    final at = details == null ? _index.toDouble() : _position.value;
    final velocity = details?.primaryVelocity ?? 0;
    final to = velocity.abs() > 300
        ? (velocity < 0 ? at.ceil() : at.floor())
        : at.round();
    final end = _index + (_canPass(_index) ? 1 : 0);
    _go(to.clamp(math.max(0, _index - 1), math.min(end, _pages.length - 1)));
    _position
      ..topSpeed = double.infinity
      ..velocity = -velocity / _dragWidth;
  }

  // ---- leaving

  ui.Image? _lastPage() {
    if (stage.still ||
        !stage.tier.atLeast(MaterialMotionTier.high) ||
        !RasterSnapshots.ready ||
        !TickerMode.valuesOf(context).enabled) {
      return null;
    }
    final screen = _screen.currentContext?.findRenderObject();
    if (screen is! RenderRepaintBoundary ||
        !screen.attached ||
        !screen.hasSize ||
        screen.size.isEmpty) {
      return null;
    }
    try {
      return screen.toImageSync(
        pixelRatio: MaterialMotionScope.deviceOf(
          context,
        ).snapshotRatio(screen.size, View.of(context).devicePixelRatio),
      );
    } on Object {
      // A surface can go away between a folder picker and the return here.
      return null;
    }
  }

  /// The app opens out of the button, through the same kind of shapes.
  Future<void> _finish() async {
    if (_leaving || _finishing) return;
    _finishing = true;
    try {
      await _openApp();
    } finally {
      _finishing = false;
    }
  }

  Future<void> _openApp() async {
    HapticFeedback.mediumImpact();
    final setup = widget.setup;
    // A restored backup ends on the folder, which is not stored yet.
    if (_current.page == OnboardingPage.folder &&
        setup != null &&
        !await setup.save()) {
      return;
    }
    if (!mounted) return;
    await look.store(ref.read(themeProvider.notifier));
    if (!mounted) return;
    final overlay = Navigator.maybeOf(context, rootNavigator: true)?.overlay;
    final picture = overlay == null ? null : _lastPage();
    // Home greets a new person with what the setup brought.
    final home = setup == null ? null : ref.read(homeFirstRunProvider.notifier);
    home?.cover();
    if (overlay == null || picture == null) {
      await widget.onDone() ? home?.open() : home?.clear();
      return;
    }
    setState(() => _leaving = true);
    final opening = OnboardingOpening(
      picture: picture,
      from:
          (_desk?.button ??
              Offset(stage.barLeft + stage.barWidth / 2, stage.barTop + 32)) *
          stage.scale,
      echo: (look.scheme.primary, look.scheme.accentShape),
      onOpen: home?.open,
    );
    overlay.insert(opening.entry);
    if (await widget.onDone()) {
      opening.start();
    } else {
      home?.clear();
      opening.cancel();
      if (mounted) setState(() => _leaving = false);
    }
  }

  // ---- the screen

  @override
  Widget build(BuildContext context) {
    _clock.sync(context, enabled: !_leaving);
    _pages = _pageOrder();
    final step = _covering;
    final dark = step.background.computeLuminance() < .3;
    final icons = dark ? Brightness.light : Brightness.dark;
    final page = AnnotatedRegion(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: icons,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: icons,
        systemNavigationBarContrastEnforced: false,
      ),
      child: PopScope(
        canPop: _index == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: step.background,
          body: SizedBox.expand(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (_desk == null) {
                  stage.layout(
                    constraints.biggest,
                    MediaQuery.viewPaddingOf(context),
                  );
                } else {
                  stage.layoutDesk(
                    constraints.biggest,
                    desktopTitleBarInContentFor(context)
                        ? desktopTitleBarHeightFor(context)
                        : 0,
                  );
                }
                for (final index in {
                  _lower,
                  _upper,
                  _index,
                  // The button moves between the ends on a computer.
                  if (_desk != null) ...[0, _pages.length - 1],
                }) {
                  _stepAt(index).layOut();
                }
                return MediaQuery.withNoTextScaling(
                  child: FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox.fromSize(
                      size: stage.size,
                      child: _desk == null
                          ? _buildStage(context)
                          : _buildDesk(_buildStage(context)),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    if (_desk == null) return page;
    return DesktopTitleBarColor(
      layer: 3,
      ownTitleBarOnly: true,
      color: step.background,
      child: Stack(
        children: [
          page,
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: desktopTitleBarHeightFor(context),
            child: const DesktopWindowDragArea(zoomOnDoubleClick: true),
          ),
        ],
      ),
    );
  }

  /// A finger leaves the shapes as it lifts, a mouse only with the window.
  void _lift(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse) stage.point(null);
  }

  Widget _buildStage(BuildContext context) => RepaintBoundary(
    key: _screen,
    child: Listener(
      onPointerDown: (event) {
        _clock.wake();
        stage.point(event.localPosition);
      },
      onPointerMove: (event) => stage.point(event.localPosition),
      onPointerHover: _desk == null
          ? null
          : (event) {
              _clock.wake();
              stage.point(event.localPosition);
            },
      onPointerUp: _lift,
      onPointerCancel: (event) {
        _lift(event);
        // An accepted drag can still send onEnd after a pointer cancellation.
        _dragEnd();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragStart: _dragStart,
        onHorizontalDragUpdate: _dragUpdate,
        onHorizontalDragEnd: _dragEnd,
        onHorizontalDragCancel: _dragEnd,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            _buildPage(context, _lower),
            if (_upper != _lower) ...[
              CustomPaint(painter: StageEchoPainter(stage, _arriving)),
              ClipPath(
                clipper: StageEntranceClipper(stage, _arriving),
                child: _buildPage(context, _upper),
              ),
            ],
            IgnorePointer(child: CustomPaint(painter: _HeroPainter(this))),
            if (_desk == null) ...[
              _buildTop(context),
              _buildFoot(context),
            ] else
              Positioned.fill(child: _buildDeskFoot(context)),
          ],
        ),
      ),
    ),
  );

  Widget _buildPage(BuildContext context, int index) {
    final step = _stepAt(index);
    final isCurrent = index == _index;
    return KeyedSubtree(
      key: ValueKey(step.page),
      child: IgnorePointer(
        ignoring: !isCurrent,
        child: ExcludeSemantics(
          excluding: !isCurrent,
          child: ExcludeFocus(
            excluding: !isCurrent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _PagePainter(this, step)),
                Positioned(
                  left: stage.wordsLeft,
                  top: step.wordsTop,
                  width: step.wordsWidth,
                  height: step.words.height,
                  child: Semantics(
                    header: true,
                    label:
                        '${step.title.replaceAll('\n', ' ')}. ${step.message}',
                  ),
                ),
                step.build(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTop(BuildContext context) {
    final first = _index == 0;
    final skips = _pages[_index].isTour && !_isLast;
    final step = _covering;
    Widget fade(bool shown, Widget child) => IgnorePointer(
      ignoring: !shown,
      child: ExcludeSemantics(
        excluding: !shown,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: stage.still
              ? Duration.zero
              : const Duration(milliseconds: 220),
          child: child,
        ),
      ),
    );
    return Positioned(
      left: stage.sideBySide ? stage.wordsLeft - 14 : 12,
      // Beside a picture both buttons stay above the words.
      right: stage.sideBySide
          ? stage.width - stage.barLeft - stage.barWidth - 14
          : 12,
      top: stage.safeTop,
      height: 48,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          fade(
            !first,
            IconButton(
              onPressed: _back,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              color: step.ink,
              iconSize: 25,
              icon: const Icon(Icons.arrow_back),
            ),
          ),
          fade(
            skips,
            TextButton(
              onPressed: _finish,
              style: TextButton.styleFrom(
                foregroundColor: step.ink,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: stage.buttonFont(15.5),
              ),
              child: Text(l10n.onboardingSkip),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFoot(BuildContext context) {
    final setup = widget.setup;
    return Positioned(
      left: stage.barLeft,
      top: stage.barTop - 52,
      width: stage.barWidth,
      height: 116,
      child: ListenableBuilder(
        listenable: _foot,
        builder: (context, _) {
          final step = _covering;
          final last = _open >= _pages.length - 1;
          final blend = segment(stage.now, _inkAt, _inkAt + .28);
          final from = _inkFrom ?? step;
          final ink = Color.lerp(from.ink, step.ink, blend)!;
          final ground = Color.lerp(from.background, step.background, blend)!;
          // On the very first page the foot waits for the picture.
          final come = _index > 0 || _made[OnboardingPage.welcome] == null
              ? 1.0
              : stage.rise(stage.now, after: 1, stiffness: 150, damping: .7);
          final wide = _wide.value.clamp(0.0, 1.0);
          final label = last ? l10n.onboardingOpenApp : step.action;
          final restores = setup != null && step.page == OnboardingPage.welcome;
          return Opacity(
            opacity: (come * 2).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1 - come) * 90),
              child: Stack(
                children: [
                  if (restores)
                    Align(
                      alignment: Alignment.topCenter,
                      child: _buildRestore(setup, step.ink),
                    ),
                  if (wide < .5)
                    Positioned(
                      left: 0,
                      bottom: 20,
                      width: stage.barWidth - 170,
                      height: 24,
                      child: ExcludeSemantics(
                        child: CustomPaint(
                          painter: _ProgressPainter(
                            this,
                            ink.withValues(alpha: 1 - wide * 2),
                          ),
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: _buildNext(context, label, ink, ground, wide),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRestore(OnboardingSetup setup, Color ink, {double size = 16}) {
    final font = stage.buttonFont(size);
    if (setup.backupRestored) {
      return Semantics(
        liveRegion: true,
        child: Text(
          l10n.setupBackupRestored,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: font.copyWith(color: ink, fontSize: 14.5, height: 1.35),
        ),
      );
    }
    return TextButton(
      onPressed: setup.restoringBackup ? null : setup.restoreBackup,
      style: TextButton.styleFrom(
        foregroundColor: ink,
        disabledForegroundColor: ink.withValues(alpha: .6),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        textStyle: font,
      ),
      child: Text(l10n.setupRestoreBackup),
    );
  }

  Widget _buildNext(
    BuildContext context,
    String label,
    Color ink,
    Color ground,
    double wide,
  ) {
    final text = stage.text(
      label,
      size: 18,
      color: Colors.white,
      weight: FontWeight.w700,
      maxWidth: stage.barWidth - 80,
    );
    final narrow = math.min(
      stage.barWidth - 60,
      math.max(128.0, text.width + 72),
    );
    _nextWidth.target = narrow;
    if (_wide.value >= 1) _nextWidth.jump(narrow);
    return SizedBox(
      width: mix(_nextWidth.value, stage.barWidth, _wide.value),
      height: 64,
      child: StageButton(
        color: ink,
        ink: ground,
        radius: BorderRadius.circular(32),
        onPressed: _next,
        child: AnimatedSwitcher(
          duration: stage.still
              ? Duration.zero
              : const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: Offset(
                  0,
                  animation.status == AnimationStatus.reverse ? -.3 : .3,
                ),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: Center(
            key: ValueKey((label, _isWide(_open))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (!_isWide(_open)) ...[
                      const SizedBox(width: 9),
                      const Icon(Icons.arrow_forward, size: 21),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pulse extends ChangeNotifier {
  void beat() => notifyListeners();
}

/// The colours, shapes, picture and words of one step.
class _PagePainter extends CustomPainter {
  _PagePainter(this.flow, this.step) : super(repaint: flow.stage);

  final _OnboardingFlowState flow;
  final OnboardingStep step;

  @override
  void paint(Canvas canvas, Size size) {
    final stage = flow.stage;
    final page = step.page;
    final leaves =
        flow._lower != flow._upper && step == flow._stepAt(flow._lower);
    final leaving = leaves ? flow._arrived : 0.0;
    step.paintBackground(canvas);
    canvas
      ..save()
      ..translate(step.push * .5, 0);
    step.paintShapes(
      ShapeBrush(
        canvas,
        stage,
        // The town of the folder step stays standing.
        leaving: page == OnboardingPage.folder ? 0 : leaving,
        loose: page != OnboardingPage.language && page != OnboardingPage.folder,
      ),
    );
    canvas
      ..restore()
      ..save();
    _enterScene(canvas, step);
    step.paintScene(ShapeBrush(canvas, stage, loose: false));
    canvas.restore();
    step.words.paint(
      canvas,
      step.wordsTime,
      top: step.wordsTop,
      leaving: leaving,
      push: step.push,
      entering: !leaves,
    );
  }

  @override
  bool shouldRepaint(_PagePainter oldDelegate) => true;
}

void _enterScene(Canvas canvas, OnboardingStep step) {
  final frame = step.frame;
  canvas
    ..translate(frame.x(0) + step.push, frame.y(0))
    ..scale(frame.scale);
}

/// The cover of the sample song, on its way through the last steps.
class _HeroPainter extends CustomPainter {
  _HeroPainter(this.flow) : super(repaint: flow.stage);

  final _OnboardingFlowState flow;

  @override
  void paint(Canvas canvas, Size size) {
    final stage = flow.stage;
    final lower = flow._stepAt(flow._lower);
    final moving = flow._lower != flow._upper;
    final upper = moving ? flow._stepAt(flow._upper) : lower;
    final f = moving ? flow._arrived : 0.0;
    _paintCover(canvas, stage, lower, upper, f);
    if (moving) return;
    canvas.save();
    _enterScene(canvas, lower);
    lower.paintOver(ShapeBrush(canvas, stage, loose: false));
    canvas.restore();
  }

  void _paintCover(
    Canvas canvas,
    OnboardingStage stage,
    OnboardingStep lower,
    OnboardingStep upper,
    double f,
  ) {
    final from = lower.hero;
    final to = upper == lower ? from : upper.hero;
    if (to == null) return;
    // A song that is not there yet fades in at its place on the next step.
    final start = from == null ? (to, upper.frame) : (from, lower.frame);
    final along = smooth(f);
    final opacity =
        (from == null ? smooth(segment(f, .3, .8)) : 1.0) *
        mix(start.$1.opacity, to.opacity, along);
    if (opacity <= .01) return;
    final a = start.$1;
    final frame = start.$2;
    double between(double x, double y) => mix(x, y, along);
    final edge = between(a.size * frame.scale, to.size * upper.frame.scale);
    if (edge <= .5) return;
    final radius =
        between(a.radius * frame.scale, to.radius * upper.frame.scale) /
        edge *
        100;
    canvas
      ..save()
      ..translate(
        between(frame.x(a.x), upper.frame.x(to.x)),
        between(frame.y(a.y), upper.frame.y(to.y)) -
            math.sin(f * math.pi) * (stage.isDesk ? 34 : 26),
      )
      ..rotate(between(a.turn, to.turn))
      ..scale(edge / 100)
      ..translate(-50, -50);
    const cover = Rect.fromLTWH(0, 0, 100, 100);
    if (opacity < .99) {
      canvas.saveLayer(
        cover,
        Paint()..color = Colors.black.withValues(alpha: opacity),
      );
    }
    canvas.clipRRect(RRect.fromRectAndRadius(cover, Radius.circular(radius)));
    SampleCover.paint(
      canvas,
      stage.now,
      between(a.saved, to.saved),
      still: stage.still,
    );
    if (opacity < .99) canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeroPainter oldDelegate) => true;
}

/// How far the first run has come, as the progress line of the player.
class _ProgressPainter extends CustomPainter {
  _ProgressPainter(this.flow, this.color, {this.length = 25})
    : super(repaint: flow.stage);

  final _OnboardingFlowState flow;
  final Color color;
  final double length;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a <= .01) return;
    final speed = math.min(4.0, flow._position.velocity.abs() * 1.4);
    ShapeBrush(canvas, flow.stage, loose: false).wave(
      Offset.zero & size,
      flow._progress.value.clamp(.02, 1.0),
      3.8 + speed,
      color,
      color.withValues(alpha: color.a * .25),
      stroke: 5,
      length: length,
    );
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) =>
      oldDelegate.color != color;
}
