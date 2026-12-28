import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/screens/link_pairing/link_code_step.dart';
import 'package:mornye/screens/link_pairing/link_connected_step.dart';
import 'package:mornye/screens/link_pairing/link_look_step.dart';
import 'package:mornye/screens/link_pairing/link_pairing_session.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';
import 'package:mornye/screens/settings/link_pairing_dialogs.dart';
import 'package:mornye/services/code_scanner.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/features/link_paired_songs.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';

/// Opens the pairing flow over everything, at [place] when the device is
/// chosen already.
Future<void> showLinkPairing(BuildContext context, {LinkPairingPlace? place}) =>
    Navigator.of(context, rootNavigator: true).push(
      SteadyPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => LinkPairingFlow(place: place),
      ),
    );

/// Connects another device in three pages: finding it, comparing six shapes
/// or typing its PIN, and its covers joining the Library. Each page grows
/// out of what was touched on the one before.
class LinkPairingFlow extends ConsumerStatefulWidget {
  const LinkPairingFlow({super.key, this.place});

  /// A device to go to right away.
  final LinkPairingPlace? place;

  @override
  ConsumerState<LinkPairingFlow> createState() => _LinkPairingFlowState();
}

class _LinkPairingFlowState extends ConsumerState<LinkPairingFlow>
    with SingleTickerProviderStateMixin
    implements LinkPairingHost {
  /// As between the steps of the first run after a button.
  static const _speed = 1.3;

  @override
  final stage = OnboardingStage();
  @override
  late final LinkPairingSession session;
  @override
  AppLocalizations get l10n => context.l10n;

  late final LinkLookStep _look = LinkLookStep(
    this,
    onScan: _scan,
    onAddress: _typeAddress,
    onAllow: _allowNetwork,
  );
  late final LinkCodeStep _code = LinkCodeStep(
    this,
    device: () => _look.chosen,
  );
  late final LinkConnectedStep _connected = LinkConnectedStep(
    this,
    from: _code,
    onDone: _finish,
    images: () => createLocalImageConfiguration(context),
  );

  late final _clock = StageClock(this, _tick);
  late final VoidCallback _releaseDiscovery;
  ProviderSubscription<Object?>? _songs;
  bool _started = false;

  /// The page below and the one that comes in over it or goes again.
  late StageStep _lower = _look;
  StageStep? _upper;
  final _arrival = StageSpring(0, stiffness: 90, damping: .95);

  LinkClientController get _link =>
      ref.read(linkClientControllerProvider.notifier);

  /// The page of the session's phase.
  LinkPairingStep get _wanted => switch (session.phase) {
    LinkPairingPhase.look || LinkPairingPhase.reach => _look,
    LinkPairingPhase.connected => _connected,
    _ => _code,
  };

  /// The page that covers most of the screen; the bars take its colours.
  StageStep get _covering =>
      _upper != null && _arrival.value > .5 ? _upper! : _lower;

  /// The page that is there to stay.
  StageStep get _current =>
      _upper != null && _arrival.target == 1 ? _upper! : _lower;

  @override
  void initState() {
    super.initState();
    session = LinkPairingSession(
      _link,
      () => ref.read(linkClientControllerProvider).servers,
    )..addListener(_onSession);
    _releaseDiscovery = _link.acquireDiscovery();
    if (widget.place case final place?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(session.reach(place));
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    stage
      ..tier = MaterialMotionScope.of(context, MotionArea.pictures)
      ..still = MediaQuery.disableAnimationsOf(context)
      ..isRead = MediaQuery.accessibleNavigationOf(context)
      ..textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3)
      ..font = Theme.of(context).textTheme.titleLarge ?? const TextStyle();
    if (_started) return;
    _started = true;
    _look.open();
  }

  @override
  void dispose() {
    _songs?.close();
    _clock.dispose();
    session
      ..removeListener(_onSession)
      ..dispose();
    _releaseDiscovery();
    for (final step in [_look, _code, _connected]) {
      step.dispose();
    }
    stage.dispose();
    super.dispose();
  }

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

  void _onSession() {
    if (session.phase == LinkPairingPhase.connected) _watchSongs();
    refresh();
  }

  void _watchSongs() {
    final record = session.record;
    if (_songs != null || record == null) return;
    final shows = ref.read(linkPhoneOptionsProvider).showComputerSongs;
    if (!shows) {
      _connected.take(const LinkPairedSongs(reading: false), showsSongs: false);
      return;
    }
    _songs = ref.listenManual<AsyncValue<LinkPairedSongs>>(
      linkPairedSongsProvider(record.connectionId),
      (_, songs) {
        if (songs.value case final songs?) {
          _connected.take(songs, showsSongs: true);
          refresh();
        }
      },
      fireImmediately: true,
    );
  }

  // ---- the clock

  StagePace _tick(double seconds) {
    stage.advance(seconds);
    _movePages();
    _lower.update();
    _upper?.update();
    stage.repaint();
    if (_upper != null || _wanted != _lower) return StagePace.moving;
    if (stage.still) {
      return _lower.waitingWhileStill ? StagePace.waiting : StagePace.still;
    }
    return _lower.time < 1.6 ? StagePace.moving : StagePace.idle;
  }

  void _movePages() {
    final upper = _upper;
    if (upper != null) {
      final covering = _covering;
      _arrival.step(stage.frame);
      final arrived = _arrival.value;
      if (_arrival.target == 1 && arrived > .998) {
        setState(() {
          _lower.close();
          _lower = upper;
          _upper = null;
        });
      } else if (_arrival.target == 0 && arrived < .002) {
        setState(() {
          upper.close();
          _upper = null;
        });
      } else if (covering != _covering) {
        setState(() {});
      }
      _lower.push = _upper == null ? 0 : -arrived.clamp(0.0, 1.0) * 70;
      return;
    }
    final wanted = _wanted;
    if (wanted == _lower) return;
    // A device that was chosen elsewhere is seen here first.
    if (_lower == _look && widget.place != null && _look.time < .75) {
      if (!stage.still) return;
    }
    _arrival.topSpeed = _speed;
    setState(() {
      if (wanted == _look) {
        // Back shrinks the page into the device it came from.
        _upper = _lower;
        _lower = _look..rewind(20);
        _arrival
          ..jump(1)
          ..target = 0;
      } else {
        _upper = wanted..open();
        _arrival
          ..jump(0)
          ..target = 1;
      }
    });
  }

  (StageStep, double)? _arriving() => switch (_upper) {
    final step? => (step, _arrival.value.clamp(0.0, 1.0)),
    null => null,
  };

  // ---- what the pages ask for

  Future<void> _scan() async {
    final texts = l10n;
    try {
      final text = await ref
          .read(codeScannerProvider)
          .scan(hint: texts.linkScanHint, close: texts.dialogClose);
      if (text != null && mounted) await session.reachScanned(text);
    } on CodeScannerException catch (error) {
      if (!mounted) return;
      session.report(switch (error.error) {
        CodeScannerError.permission => (l10n) => l10n.linkScanPermission,
        CodeScannerError.failed => (l10n) => l10n.linkScanFailed,
      });
    }
  }

  Future<void> _typeAddress() async {
    final address = await showAppDialog<({String host, int port})>(
      context: context,
      // A stray tap beside the dialog would drop the typed address.
      barrierDismissible: false,
      builder: (_) => const LinkManualAddDialog(),
    );
    if (address == null || !mounted) return;
    await session.reach(
      LinkPairingPlace(
        host: address.host,
        port: address.port,
        typed: true,
        reusePairing: true,
      ),
    );
  }

  Future<void> _allowNetwork() async {
    try {
      await _link.requestLocalNetworkAccess();
    } on LocalNetworkPermissionException {
      if (mounted) session.report((l10n) => l10n.networkErrorLocalPermission);
    }
  }

  bool get _leaves => switch (session.phase) {
    LinkPairingPhase.look || LinkPairingPhase.connected => true,
    // It came to one device only: back leads to where that was chosen.
    LinkPairingPhase.reach => widget.place != null,
    _ => false,
  };

  void _back() => _leaves ? _finish() : session.leave();

  void _finish() => Navigator.of(context).pop();

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (session.phase != LinkPairingPhase.pin || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      session.erase();
      return KeyEventResult.handled;
    }
    final digit = int.tryParse(event.character ?? '');
    if (digit == null) return KeyEventResult.ignored;
    session.type(digit);
    return KeyEventResult.handled;
  }

  // ---- the screen

  @override
  Widget build(BuildContext context) {
    _clock.sync(context);
    final state = ref.watch(linkClientControllerProvider);
    // A shared phone finds itself on the network; leave it out.
    final ownServerId = ref.watch(
      linkDesktopHostProvider.select((host) => host.server?.serverId),
    );
    _look.show(state, [
      for (final server in state.unpaired)
        if (server.serverId != ownServerId) server,
    ], canScan: ref.watch(codeScannerAvailableProvider).value ?? false);
    final step = _covering;
    final dark = step.background.computeLuminance() < .3;
    final icons = dark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: icons,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: icons,
        systemNavigationBarContrastEnforced: false,
      ),
      child: PopScope(
        canPop: _leaves,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: _onKey,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: step.background,
            body: SizedBox.expand(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  stage.layout(
                    constraints.biggest,
                    MediaQuery.viewPaddingOf(context),
                  );
                  // The next page grows out of the one before, so both know
                  // where they are.
                  _look.layOut();
                  _code.layOut();
                  _connected.layOut();
                  return MediaQuery.withNoTextScaling(
                    child: FittedBox(
                      fit: BoxFit.fill,
                      child: SizedBox.fromSize(
                        size: stage.size,
                        child: _buildStage(context),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context) {
    final upper = _upper;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.hardEdge,
      children: [
        _buildPage(context, _lower),
        if (upper != null) ...[
          CustomPaint(painter: StageEchoPainter(stage, _arriving)),
          ClipPath(
            clipper: StageEntranceClipper(stage, _arriving),
            child: _buildPage(context, upper),
          ),
        ],
        _buildTop(context),
      ],
    );
  }

  Widget _buildPage(BuildContext context, StageStep step) {
    final isCurrent = step == _current;
    return KeyedSubtree(
      key: ValueKey(step.runtimeType),
      child: IgnorePointer(
        ignoring: !isCurrent,
        child: ExcludeSemantics(
          excluding: !isCurrent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _PagePainter(this, step)),
              Positioned(
                left: stage.wordsLeft,
                top: stage.wordsTop,
                width: stage.wordsWidth,
                height: step.words.height,
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  label: '${step.title.replaceAll('\n', ' ')}. ${step.message}',
                ),
              ),
              step.build(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTop(BuildContext context) {
    final step = _covering;
    final usesPin = session.canUsePin;
    // The last page has Done.
    final canGoBack = step != _connected;
    return Positioned(
      left: stage.sideBySide ? stage.wordsLeft - 14 : 12,
      right: stage.sideBySide
          ? stage.width - stage.barLeft - stage.barWidth - 14
          : 12,
      top: stage.safeTop,
      height: 48,
      child: Row(
        children: [
          IgnorePointer(
            ignoring: !canGoBack,
            child: ExcludeSemantics(
              excluding: !canGoBack,
              child: AnimatedOpacity(
                opacity: canGoBack ? 1 : 0,
                duration: Duration(milliseconds: stage.still ? 0 : 220),
                child: IconButton(
                  onPressed: canGoBack ? _back : null,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  color: step.ink,
                  disabledColor: step.ink,
                  iconSize: 25,
                  icon: Icon(context.adaptiveIcon(Icons.arrow_back)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: IgnorePointer(
                ignoring: !usesPin,
                child: ExcludeSemantics(
                  excluding: !usesPin,
                  child: AnimatedOpacity(
                    opacity: usesPin ? 1 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: TextButton(
                      onPressed: session.usePin,
                      style: TextButton.styleFrom(
                        foregroundColor: step.ink,
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        textStyle: stage.buttonFont(15.5),
                      ),
                      child: Text(
                        l10n.linkPairUsePin,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The colours, picture and words of one page.
class _PagePainter extends CustomPainter {
  _PagePainter(this.flow, this.step) : super(repaint: flow.stage);

  final _LinkPairingFlowState flow;
  final StageStep step;

  @override
  void paint(Canvas canvas, Size size) {
    final leaves = flow._upper != null && step == flow._lower;
    final leaving = leaves ? flow._arrival.value.clamp(0.0, 1.0) : 0.0;
    final frame = step.frame;
    step.paintBackground(canvas);
    canvas
      ..save()
      ..translate(frame.x(0) + step.push, frame.y(0))
      ..scale(frame.scale);
    step.paintScene(ShapeBrush(canvas, flow.stage, loose: false));
    canvas.restore();
    step.words.paint(
      canvas,
      step.wordsTime,
      leaving: leaving,
      push: step.push,
      entering: !leaves,
    );
  }

  @override
  bool shouldRepaint(_PagePainter oldDelegate) => true;
}
