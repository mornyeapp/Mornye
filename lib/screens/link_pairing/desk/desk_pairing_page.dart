import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_layout.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_route.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_scene.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart'
    show linkHostAddressesProvider;
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/features/link_paired_songs.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/link/desk/desk_pairing_qr.dart';
import 'package:mornye/widgets/link/link_digit_shapes.dart';

part 'desk_pairing_parts.dart';

final _log = AppLogger('MornyeLink');

/// How a code can end before a phone used it.
enum _Phase { opening, code, expired, attempts, cancelled, failed, connected }

/// Shows the code for a phone, and the phone once it is connected.
class DeskPairingPage extends ConsumerStatefulWidget {
  const DeskPairingPage({super.key, required this.route, this.nowMs});

  final DeskPairingRoute route;

  /// Overrides the clock in tests.
  final int Function()? nowMs;

  @override
  ConsumerState<DeskPairingPage> createState() => _DeskPairingPageState();
}

class _DeskPairingPageState extends ConsumerState<DeskPairingPage>
    with SingleTickerProviderStateMixin {
  /// The connected page has said everything by then.
  static const _staysFor = Duration(milliseconds: 5600);

  late final _clock = StageClock(this, _tick, settleSeconds: 0);
  final _scene = DeskPairingScene();
  late final LinkDesktopHost _host = ref.read(linkDesktopHostProvider.notifier);
  late final StreamSubscription<LinkPairingEvent> _events;
  final _back = FocusNode(debugLabel: 'leave pairing');
  final _done = FocusNode(debugLabel: 'done');
  final _left = ValueNotifier(0);
  final _count = ValueNotifier(0);

  _Phase _phase = _Phase.opening;
  LinkPairingWindow? _window;
  String? _scanText;
  Timer? _countdown;
  Timer? _pairedFallback;
  Timer? _doneFocus;
  Timer? _autoClose;
  ProviderSubscription<AsyncValue<LinkPairedSongs>>? _songs;
  int _songCount = 0;
  int _modules = 53;
  String _name = '';
  String? _phoneId;
  String? _family;
  bool _closing = false;

  DeskPairingRoute get _route => widget.route;

  @override
  void initState() {
    super.initState();
    _events = _host.pairingEvents().listen(_onEvent);
    _scene
      ..open = (() => _route.left)
      ..goesTo = _goesTo;
    _route.animation!.addStatusListener(_onRoute);
    unawaited(_begin());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scene.still = MediaQuery.disableAnimationsOf(context);
    final font = Theme.of(context).textTheme.titleLarge ?? const TextStyle();
    if (_scene.digitPainter == null || font.fontFamily != _family) {
      _scene.digitPainter?.dispose();
      _scene.digitPainter = LinkDigitPainter(font);
      _family = font.fontFamily;
    }
    // Another part of the app was opened, so nobody reads the code.
    if (!TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _route.isActive) {
          _route.navigator?.removeRoute(_route);
        }
      });
    }
  }

  @override
  void dispose() {
    _route.animation?.removeStatusListener(_onRoute);
    unawaited(_events.cancel());
    _countdown?.cancel();
    _pairedFallback?.cancel();
    _doneFocus?.cancel();
    _autoClose?.cancel();
    _songs?.close();
    if (_phase != _Phase.connected) unawaited(_host.endPairing());
    final devices = _route.devices;
    WidgetsBinding.instance.addPostFrameCallback((_) => devices.arrive());
    _clock.dispose();
    _scene.dispose();
    _back.dispose();
    _done.dispose();
    _left.dispose();
    _count.dispose();
    super.dispose();
  }

  // ---- the code

  int _now() => widget.nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;

  Future<void> _begin() async {
    _countdown?.cancel();
    _pairedFallback?.cancel();
    _pairedFallback = null;
    _window = null;
    final LinkPairingWindow window;
    try {
      window = await _host.beginPairing();
    } on Object catch (error) {
      _log.w('Could not start pairing: $error');
      if (mounted) _end(_Phase.failed);
      return;
    }
    if (!mounted) return _host.endPairing();
    if (_phase == _Phase.connected) return;
    _window = window;
    _left.value = _remaining();
    setState(() => _phase = _Phase.code);
    _scanText = window.scanText;
    _scene.show([
      for (final digit in window.pin.split('')) ?int.tryParse(digit),
    ], _qrOf(_scanText));
    _clock.wake();
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      _left.value = _remaining();
      if (_left.value == 0) _end(_Phase.expired);
    });
  }

  DeskPairingQr? _qrOf(String? text) {
    if (text == null) return null;
    final qr = DeskPairingQr(text);
    _modules = qr.count;
    return qr;
  }

  /// Seconds the code still works.
  int _remaining() {
    final window = _window;
    if (window == null) return 0;
    return math.max(0, ((window.expiresMs - _now()) / 1000).ceil());
  }

  void _onEvent(LinkPairingEvent event) {
    if (_phase == _Phase.connected || _closing) return;
    switch (event) {
      case LinkPairedEvent():
        _join(event);
      case LinkPairingEndedEvent(:final reason):
        // An earlier code can still end while a new one is on its way.
        if (_window == null || _phase != _Phase.code) return;
        switch (reason) {
          // The name of the phone comes with the other event.
          case LinkPairingEndReason.paired:
            _pairedFallback ??= Timer(
              const Duration(seconds: 2),
              () => _join(null),
            );
          case LinkPairingEndReason.expired:
            _end(_Phase.expired);
          case LinkPairingEndReason.attempts:
            _end(_Phase.attempts);
          case LinkPairingEndReason.cancelled:
            _end(_Phase.cancelled);
        }
    }
  }

  void _end(_Phase phase) {
    if (!mounted || _phase == _Phase.connected) return;
    // Paired, and only its name is still missing.
    if (_pairedFallback?.isActive ?? false) return;
    _countdown?.cancel();
    setState(() => _phase = phase);
    _scene.fade();
    _clock.wake();
  }

  void _again() {
    setState(() => _phase = _Phase.opening);
    _back.requestFocus();
    unawaited(_begin());
  }

  void _onServer(LinkHostServer? server) {
    final window = _window;
    if (window == null || _phase != _Phase.code) return;
    if (server == null) return _end(_Phase.cancelled);
    final text =
        server.serverId == window.serverId &&
            server.fingerprint == window.fingerprint
        ? window.scanTextFor(server.urls)
        : null;
    if (text == _scanText) return;
    setState(() => _scanText = text);
    _scene.scan(_qrOf(text));
  }

  // ---- the phone

  void _join(LinkPairedEvent? event) {
    if (!mounted || _phase == _Phase.connected) return;
    _countdown?.cancel();
    _pairedFallback?.cancel();
    final l10n = context.l10n;
    final id = _phoneId = event?.deviceId;
    _name = deskDeviceName(event?.name ?? '', l10n);
    final phones = deskPhones(ref.read(linkDesktopHostProvider), l10n);
    final look =
        phones.where((phone) => phone.id == id).firstOrNull?.look ??
        deskPhoneLook(phones.length);
    if (id != null) {
      _route.devices
        ..expect(id)
        ..pick(id);
      _songs = ref.listenManual(
        linkPairedSongsProvider(linkPhoneSourceId(id)),
        (_, songs) => _onSongs(songs.value),
        fireImmediately: true,
      );
    }
    _route.shape = look.shape;
    setState(() => _phase = _Phase.connected);
    _scene.join(look);
    _clock.wake();
    _doneFocus = Timer(
      _scene.still ? Duration.zero : const Duration(milliseconds: 900),
      () {
        if (mounted && (_route.isCurrent)) _done.requestFocus();
      },
    );
    if (!MediaQuery.accessibleNavigationOf(context)) {
      _autoClose = Timer(_staysFor, _leave);
    }
  }

  void _onSongs(LinkPairedSongs? songs) {
    if (songs == null) return;
    _songCount = songs.count;
    for (final (i, cover) in songs.covers.indexed) {
      if (i >= _scene.covers.length) break;
      _scene.covers[i].art.load(
        context,
        cover,
        // A cover from the cache answers while the page builds.
        () => scheduleMicrotask(() {
          if (!mounted) return;
          _scene.changed();
          _clock.wake();
        }),
      );
    }
    _scene.coversKnown = !songs.reading && songs.covers.isEmpty;
    _countUp();
    _clock.wake();
  }

  /// Counts to the songs that are there, once the page has opened.
  void _countUp() {
    if (!_scene.isJoined) return;
    final along = easeOut(segment(_scene.joined, 1.15, 3));
    final count = (_songCount * along).round();
    if (count != _count.value) {
      scheduleMicrotask(() {
        if (mounted) _count.value = count;
      });
    }
  }

  // ---- the page

  ({Offset center, double radius})? _goesTo() {
    final from = _route.from;
    final box = context.findRenderObject();
    if (from == null || box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    return (center: box.globalToLocal(from.center), radius: from.radius);
  }

  void _onRoute(AnimationStatus status) {
    if (status != AnimationStatus.reverse || _closing || !mounted) return;
    _closing = true;
    if (_phase == _Phase.connected) {
      final place = _phoneId == null
          ? null
          : _route.devices.placeOf?.call(_phoneId!);
      final layout = _scene.layout;
      if (place != null && layout != null) {
        _route
          ..from = place
          ..phone = (
            center: layout.code.center * layout.scale,
            turn: _scene.turn,
          );
      }
      _scene.close();
    }
    _clock
      ..sync(context, leaving: true)
      ..wake();
  }

  StagePace _tick(double seconds) {
    final moving = _scene.step(seconds);
    if (_phase == _Phase.connected) {
      _countUp();
      if (_closing && _route.left <= 0) _route.devices.arrive();
    }
    return moving ? StagePace.moving : StagePace.still;
  }

  void _leave() {
    if (!mounted || !_route.isActive || _closing) return;
    if (_route.isCurrent) {
      _route.navigator?.pop();
    } else {
      // A question about another phone lies over the page.
      _route.navigator?.removeRoute(_route);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(linkHostAddressesProvider)
      ..listen(
        linkDesktopHostProvider.select((state) => state.server),
        (_, server) => _onServer(server),
      );
    _clock.sync(context, leaving: _closing);
    final l10n = context.l10n;
    final says = switch (_phase) {
      _Phase.opening ||
      _Phase.code ||
      _Phase.connected => l10n.linkDesktopPairInstructions,
      _Phase.expired => l10n.linkDesktopPairExpired,
      _Phase.attempts => l10n.linkDesktopPairAttempts,
      _Phase.cancelled => l10n.linkPairRequestCancelled,
      _Phase.failed => l10n.linkDesktopPairFailed,
    };
    final code = linkGroupedCode(
      linkShortFingerprint(_window?.fingerprint ?? ''),
    );
    final words = DeskPairingWords(
      title: l10n.linkDesktopPairPhone,
      says: [
        l10n.linkDesktopPairInstructions,
        l10n.linkDesktopPairExpired,
        l10n.linkDesktopPairAttempts,
      ],
      connected: l10n.linkPairConnectedTitle.replaceAll('\n', ' '),
      joined: l10n.linkPairSongs(88888),
      foot: [
        l10n.linkDesktopPairCheckCode('8888 8888'),
        l10n.linkDesktopPairExpires('8:88'),
      ],
      scan: l10n.linkDesktopPairScan,
      style: DefaultTextStyle.of(context).style.merge(
        (Theme.of(context).textTheme.bodyLarge ?? const TextStyle()).copyWith(
          color: null,
        ),
      ),
      scaler: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
    );
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: _route.label,
      child: ValueListenableBuilder(
        valueListenable: _scene.covered,
        builder: (context, covered, child) {
          final theme = Theme.of(context);
          return Theme(
            // The ring around what has the focus is seen on either ground.
            data: theme.copyWith(
              colorScheme: theme.colorScheme.copyWith(
                secondary: covered ? deskPairedInk : const Color(0xFF7B4B2C),
              ),
            ),
            child: Material(
              color: covered ? deskPairedGround : linkCodePaper,
              animateColor: false,
              child: child,
            ),
          );
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = DeskPairingLayout(
              constraints.biggest,
              words,
              modules: _modules,
              pixelRatio: MediaQuery.devicePixelRatioOf(context),
            );
            _scene.layout = layout;
            return Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(painter: DeskPairingCodePainter(_scene)),
                ),
                RepaintBoundary(
                  child: CustomPaint(painter: DeskPairingFrontPainter(_scene)),
                ),
                FittedBox(
                  fit: BoxFit.fill,
                  child: SizedBox.fromSize(
                    size: layout.size,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: _FadeAway(
                            scene: _scene,
                            leaving: _phase == _Phase.connected,
                            child: _code(l10n, words, layout, says, code),
                          ),
                        ),
                        if (_phase == _Phase.connected)
                          Positioned.fill(
                            child: _connected(l10n, words, layout),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned(left: 16, top: 16, right: 16, child: _backButton()),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _backButton() => Align(
    alignment: AlignmentDirectional.topStart,
    child: ValueListenableBuilder(
      valueListenable: _scene.green,
      builder: (context, green, _) {
        final ink = green ? deskPairedInk : deskPairingInk;
        return IconButton(
          key: const ValueKey('desk-pairing-back'),
          focusNode: _back,
          autofocus: true,
          tooltip: desktopTooltip(
            context,
            _phase == _Phase.connected
                ? context.l10n.dialogDone
                : context.l10n.dialogCancel,
            DesktopCommand.dismiss,
          ),
          onPressed: _leave,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(40),
            foregroundColor: ink,
            backgroundColor: ink.withValues(alpha: .09),
            hoverColor: ink.withValues(alpha: .08),
          ),
          icon: const AppIcon(Icons.arrow_back),
        );
      },
    ),
  );

  Widget _code(
    AppLocalizations l10n,
    DeskPairingWords words,
    DeskPairingLayout layout,
    String says,
    String fingerprint,
  ) {
    final style = words.style.copyWith(color: deskPairingInk);
    final shows = _phase == _Phase.code || _phase == _Phase.connected;
    final waits = shows || _phase == _Phase.opening;
    final first = layout.digit(0);
    final last = layout.digit(5);
    return Stack(
      children: [
        if (shows)
          Positioned.fromRect(
            rect: Rect.fromPoints(first, last).inflate(layout.radius),
            child: Semantics(
              key: const ValueKey('link-pairing-pin'),
              label: _scene.digits.join(' '),
            ),
          ),
        if (shows && _scanText != null)
          Positioned.fromRect(
            rect: layout.code,
            child: Semantics(
              key: const ValueKey('link-pairing-qr'),
              image: true,
              label: l10n.linkDesktopPairQrLabel,
            ),
          ),
        Positioned(
          left: layout.words.left,
          top: layout.words.top,
          width: layout.words.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Rise(
                scene: _scene,
                at: .2,
                child: Semantics(
                  header: true,
                  child: Text(words.title, style: style.merge(layout.title)),
                ),
              ),
              SizedBox(height: layout.narrow ? 6 : 14),
              _Rise(
                scene: _scene,
                at: .27,
                child: _Turning(
                  text: says,
                  width: layout.narrow ? double.infinity : 390,
                  style: style.merge(layout.text),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: layout.words.left,
          top: layout.footTop,
          width: layout.words.width,
          height: layout.words.bottom - layout.footTop,
          child: _Rise(
            scene: _scene,
            at: .34,
            child: _Swap(
              child: waits
                  ? shows
                        ? _foot(l10n, style.merge(layout.foot), fingerprint)
                        : const SizedBox.expand()
                  : _PageButton(
                      buttonKey: const ValueKey('link-pair-again'),
                      label: l10n.linkPairAgain,
                      color: deskPairingInk,
                      ink: linkCodePaper,
                      style: style,
                      onPressed: _again,
                    ),
            ),
          ),
        ),
        if (!layout.narrow)
          Positioned.fromRect(
            rect: layout.scan,
            child: _Rise(
              scene: _scene,
              at: .41,
              child: _Swap(
                child: shows && _scanText != null
                    ? SizedBox.expand(
                        key: const ValueKey('scan'),
                        child: Text(
                          l10n.linkDesktopPairScan,
                          style: style.merge(layout.foot),
                        ),
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),
      ],
    );
  }

  Widget _foot(AppLocalizations l10n, TextStyle style, String fingerprint) =>
      Column(
        key: const ValueKey('foot'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Stressed(
            l10n.linkDesktopPairCheckCode(fingerprint),
            fingerprint,
            style,
          ),
          const SizedBox(height: 4),
          ValueListenableBuilder(
            valueListenable: _left,
            builder: (context, left, _) {
              final time =
                  '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
              return _Stressed(l10n.linkDesktopPairExpires(time), time, style);
            },
          ),
        ],
      );

  Widget _connected(
    AppLocalizations l10n,
    DeskPairingWords words,
    DeskPairingLayout layout,
  ) {
    final style = words.style.copyWith(color: deskPairedInk);
    return Stack(
      children: [
        Positioned(
          left: layout.words.left,
          top: layout.words.top,
          width: layout.words.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Rise(
                scene: _scene,
                joined: true,
                at: .85,
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    words.connected,
                    maxLines: 1,
                    style: style.merge(layout.connected),
                  ),
                ),
              ),
              SizedBox(height: layout.narrow ? 6 : 14),
              _Rise(
                scene: _scene,
                joined: true,
                at: .92,
                child: ValueListenableBuilder(
                  valueListenable: _count,
                  builder: (context, count, _) => count == 0
                      ? Text(
                          l10n.linkDesktopPaired(_name),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: style.merge(layout.text),
                        )
                      : _Stressed(
                          l10n.linkPairSongs(count),
                          NumberFormat.decimalPattern(
                            l10n.localeName,
                          ).format(count),
                          style.merge(layout.text),
                        ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: layout.words.left,
          top: layout.footTop,
          width: layout.words.width,
          height: layout.words.bottom - layout.footTop,
          child: _Rise(
            scene: _scene,
            joined: true,
            at: .99,
            child: _PageButton(
              buttonKey: const ValueKey('link-pairing-done'),
              label: l10n.dialogDone,
              color: deskPairedInk,
              ink: deskPairedGround,
              style: style,
              focusNode: _done,
              onPressed: _leave,
            ),
          ),
        ),
      ],
    );
  }
}
