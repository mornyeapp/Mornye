import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/lock_player_wiring.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lock_player_feed.dart';
import 'package:mornye/services/lock_player_service.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/lock_player/lock_player_stage.dart';

/// Shows the playing song over the whole window once nobody has touched the
/// computer for the minutes that are set. Any movement closes it.
class DesktopIdlePage extends ConsumerStatefulWidget {
  const DesktopIdlePage({super.key, this.feed, required this.child});

  /// For a test; else the player's own.
  final LockPlayerFeed? feed;
  final Widget child;

  @override
  ConsumerState<DesktopIdlePage> createState() => _DesktopIdlePageState();
}

class _DesktopIdlePageState extends ConsumerState<DesktopIdlePage>
    with WidgetsBindingObserver {
  static const _comes = Duration(milliseconds: 700);
  static const _goes = Duration(milliseconds: 220);

  /// While the time is up and no song plays, how often to look again.
  static const _again = Duration(seconds: 15);

  late final _feed = widget.feed ?? LockPlayerService.instance.feed;
  late final ProviderSubscription<LockPlayerLook> _settings;
  late final ProviderSubscription<PlayerLook?> _own;
  Timer? _timer;

  /// Whether the page is up, and whether it is still on screen.
  bool _up = false;
  bool _there = false;
  Offset? _pointer;

  LockPlayerLook get _look => _settings.read();

  @override
  void initState() {
    super.initState();
    _settings = ref.listenManual(
      settingsProvider.select((settings) => settings.lockPlayer),
      (_, _) => _follow(),
    );
    _own = ref.listenManual(
      ownLockLookProvider,
      (_, look) => _feed.listFor(look),
      fireImmediately: true,
    );
    _follow();
  }

  bool _follows = false;

  void _follow() {
    final wanted = _look.enabled;
    if (wanted != _follows) {
      _follows = wanted;
      final binding = WidgetsBinding.instance;
      if (wanted) {
        binding.addObserver(this);
        binding.pointerRouter.addGlobalRoute(_pointed);
        HardwareKeyboard.instance.addHandler(_typed);
      } else {
        _stopFollowing();
      }
    }
    if (wanted) {
      _used();
    } else {
      _close();
    }
  }

  void _stopFollowing() {
    final binding = WidgetsBinding.instance;
    binding.removeObserver(this);
    binding.pointerRouter.removeGlobalRoute(_pointed);
    HardwareKeyboard.instance.removeHandler(_typed);
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    if (_follows) _stopFollowing();
    _settings.close();
    _own.close();
    super.dispose();
  }

  // ---- what counts as use

  void _pointed(PointerEvent event) {
    if (event is PointerAddedEvent || event is PointerRemovedEvent) return;
    if (event is PointerHoverEvent) {
      // A nudged table is no movement.
      final from = _pointer;
      if (_up && from != null && (event.position - from).distance < 4) return;
      _pointer = event.position;
    }
    _used();
  }

  bool _typed(KeyEvent event) {
    _used();
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _used();

  void _used() {
    _timer?.cancel();
    _timer = Timer(Duration(minutes: _look.idleMinutes), _check);
    _close();
  }

  void _check() {
    final state = _feed.state.value;
    final front = switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed => true,
      _ => false,
    };
    final size = MediaQuery.sizeOf(context);
    // The small player has no room for a page.
    final fits = size.width >= 560 && size.height >= 360;
    if (front && fits && state.song != null && state.playing) {
      setState(() => _up = _there = true);
    } else {
      _timer = Timer(_again, _check);
    }
  }

  void _close() {
    if (!_up) return;
    setState(() => _up = false);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        if (_there)
          Positioned.fill(
            child: _Fade(
              shown: _up,
              comes: still ? Duration.zero : _comes,
              goes: still ? Duration.zero : _goes,
              onGone: () => setState(() => _there = false),
              child: MouseRegion(
                cursor: _up ? SystemMouseCursors.none : MouseCursor.defer,
                // A click that closes the page does nothing under it.
                child: AbsorbPointer(
                  child: _Page(feed: _feed, look: _look),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Page extends ConsumerWidget {
  const _Page({required this.feed, required this.look});

  final LockPlayerFeed feed;
  final LockPlayerLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final film = ref.watch(lockPlayerFilmProvider);
    final mornye = ref.watch(lockPlayerIsMornyeProvider);
    final own = ref.watch(ownLockLookProvider);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([feed.state, feed.lyrics]),
      builder: (context, _) => LockPlayerStage(
        state: feed.state.value,
        lyrics: feed.lyrics.value,
        look: look,
        light: theme.brightness == Brightness.light,
        own: own == null ? null : (own, theme),
        mornye: mornye,
        film: film,
        leftAlone: true,
        calm:
            MaterialMotionScope.of(context, MotionArea.player) ==
            MaterialMotionTier.low,
      ),
    );
  }
}

/// Fades the page in once it is there, and out before it goes.
class _Fade extends StatefulWidget {
  const _Fade({
    required this.shown,
    required this.comes,
    required this.goes,
    required this.onGone,
    required this.child,
  });

  final bool shown;
  final Duration comes;
  final Duration goes;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_Fade> createState() => _FadeState();
}

class _FadeState extends State<_Fade> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: widget.comes,
    reverseDuration: widget.goes,
  )..addStatusListener(_changed);

  @override
  void initState() {
    super.initState();
    unawaited(_fade.forward());
  }

  void _changed(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.shown) widget.onGone();
  }

  @override
  void didUpdateWidget(_Fade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shown == widget.shown) return;
    unawaited(widget.shown ? _fade.forward() : _fade.reverse());
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _fade.drive(CurveTween(curve: Curves.easeOutCubic)),
    child: widget.child,
  );
}
