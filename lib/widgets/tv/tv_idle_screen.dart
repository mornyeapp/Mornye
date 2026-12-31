import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/tv_idle_provider.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

/// Turns the television black, with the time and the song, once nobody has
/// used the remote for a while and music plays. The first key only closes it.
class TvIdleScreen extends ConsumerStatefulWidget {
  const TvIdleScreen({super.key, required this.active, required this.child});

  /// Off in the Cupertino style.
  final bool active;
  final Widget child;

  @override
  ConsumerState<TvIdleScreen> createState() => _TvIdleScreenState();
}

class _TvIdleScreenState extends ConsumerState<TvIdleScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// While the time is up and nothing plays, how often to look again.
  static const _again = Duration(seconds: 15);

  late final _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    reverseDuration: const Duration(milliseconds: 220),
  )..addStatusListener((_) => setState(() {}));
  Timer? _timer;
  bool _up = false;

  /// The key that closed the screen, until it is let go.
  LogicalKeyboardKey? _closing;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_sawKey);
    WidgetsBinding.instance
      ..addObserver(this)
      ..pointerRouter.addGlobalRoute(_pointed);
    ref
      ..listenManual(tvIdleMinutesProvider, (_, _) => _used())
      // Kept up to date for [_check], which only reads them.
      ..listenManual(playbackPlayingProvider, (_, _) {})
      ..listenManual(currentMediaItemProvider, (_, _) {});
    _used();
  }

  @override
  void didUpdateWidget(TvIdleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _used();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_sawKey);
    WidgetsBinding.instance
      ..removeObserver(this)
      ..pointerRouter.removeGlobalRoute(_pointed);
    _timer?.cancel();
    _shown.dispose();
    super.dispose();
  }

  KeyEventResult _sawKey(KeyEvent event) {
    final closing = _closing;
    if (closing != null && event.logicalKey == closing) {
      if (event is KeyDownEvent) {
        _closing = null;
      } else {
        if (event is KeyUpEvent) _closing = null;
        return KeyEventResult.handled;
      }
    }
    final up = _up;
    _used();
    if (!up) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) _closing = event.logicalKey;
    return KeyEventResult.handled;
  }

  void _pointed(PointerEvent event) => _used();

  /// Back reaches the app without a key on newer versions of Android.
  @override
  Future<bool> didPopRoute() async {
    final up = _up;
    _used();
    return up;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _used();

  void _used() {
    _timer?.cancel();
    if (_up) {
      setState(() => _up = false);
      unawaited(_shown.reverse());
    }
    final minutes = ref.read(tvIdleMinutesProvider);
    if (!widget.active || minutes == 0) return;
    _timer = Timer(Duration(minutes: minutes), _check);
  }

  void _check() {
    final front = switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed => true,
      _ => false,
    };
    if (front &&
        ref.read(playbackPlayingProvider) &&
        ref.read(currentMediaItemProvider).value != null) {
      setState(() => _up = true);
      unawaited(_shown.forward());
    } else {
      _timer = Timer(_again, _check);
    }
  }

  @override
  Widget build(BuildContext context) {
    // What is covered rests until the screen goes.
    final covered = _shown.isCompleted;
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        TickerMode(
          enabled: !covered,
          child: Offstage(offstage: covered, child: widget.child),
        ),
        if (!_shown.isDismissed)
          Positioned.fill(
            child: AbsorbPointer(
              child: FadeTransition(
                opacity: _shown.drive(CurveTween(curve: Curves.easeInOut)),
                child: const TvIdlePage(),
              ),
            ),
          ),
      ],
    );
  }
}

/// The time and the song on black. They move slowly, so that nothing stays
/// in one place of the panel.
class TvIdlePage extends StatefulWidget {
  const TvIdlePage({super.key});

  @override
  State<TvIdlePage> createState() => _TvIdlePageState();
}

class _TvIdlePageState extends State<TvIdlePage> {
  final _since = Stopwatch()..start();
  final _place = ValueNotifier(_placeAt(0));
  final _now = ValueNotifier(DateTime.now());
  Timer? _move;
  bool? _still;

  static Offset _placeAt(double seconds) {
    final t = seconds / 46;
    return Offset(230 - 150 * math.cos(t), 110 + 62 * math.sin(1.37 * t));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still == _still) return;
    _still = still;
    _move?.cancel();
    _move = Timer.periodic(
      // A pixel or less at a time looks like one slow movement.
      still ? const Duration(seconds: 20) : const Duration(milliseconds: 100),
      (_) {
        _place.value = _placeAt(_since.elapsedMilliseconds / 1000);
        final now = DateTime.now();
        if (now.minute != _now.value.minute || now.hour != _now.value.hour) {
          _now.value = now;
        }
      },
    );
  }

  @override
  void dispose() {
    _move?.cancel();
    _place.dispose();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: ValueListenableBuilder(
      valueListenable: _place,
      builder: (context, place, child) => Stack(
        children: [
          Positioned(
            left: place.dx,
            top: place.dy,
            width: math.max(0, MediaQuery.sizeOf(context).width - place.dx),
            child: child!,
          ),
        ],
      ),
      child: RepaintBoundary(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder(
              valueListenable: _now,
              builder: (context, now, _) => _Clock(now: now),
            ),
            const SizedBox(height: 22),
            const _Song(),
          ],
        ),
      ),
    ),
  );
}

const _ink = Color(0xFFD9D6D0);
const _quietInk = Color(0xFF8C8984);

class _Clock extends StatelessWidget {
  const _Clock({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final whole = MediaQuery.alwaysUse24HourFormatOf(context);
    final locale = context.l10n.localeName;
    final minute = '${now.minute}'.padLeft(2, '0');
    final hour = whole
        ? '${now.hour}'.padLeft(2, '0')
        : '${(now.hour + 11) % 12 + 1}';
    return Semantics(
      label: (whole ? DateFormat.Hm(locale) : DateFormat.jm(locale)).format(
        now,
      ),
      child: ExcludeSemantics(
        child: Text(
          '$hour:$minute',
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          softWrap: false,
          style: tvText(
            context,
            176,
            height: 176,
            weight: FontWeight.w300,
            color: _ink,
            figures: true,
          ).copyWith(letterSpacing: -4),
        ),
      ),
    );
  }
}

class _Song extends ConsumerWidget {
  const _Song();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(
      currentMediaItemProvider.select((state) => state.value),
    );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topLeft,
        children: [...previous, ?current],
      ),
      child: item == null
          ? const SizedBox(height: 76)
          : Row(
              key: ValueKey(item.id),
              children: [
                ColorFiltered(
                  colorFilter: const ColorFilter.mode(
                    Color(0x29000000),
                    BlendMode.srcATop,
                  ),
                  child: TvPicture(
                    size: 76,
                    radius: 14,
                    child: PlayerArtwork(
                      artUri: item.artUri?.toString(),
                      colorScheme: Theme.of(context).colorScheme,
                      cacheWidth: PlayerArtwork.miniCacheWidth * 2,
                      iconSize: 32,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tvText(
                          context,
                          26,
                          height: 32,
                          weight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                      Text(
                        item.artist ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tvText(
                          context,
                          19,
                          height: 26,
                          color: _quietInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
