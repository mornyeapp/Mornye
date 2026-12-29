import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_icon_button.dart';

/// Only a local AVPlayer can be routed. The exclusive output uses libmpv,
/// and controlling a paired phone must not change this Mac's output.
final desktopAirPlayPlayerProvider = Provider.autoDispose<String?>((ref) {
  final runtime = ref.watch(musicPlayerRuntimeProvider);
  if (!runtime.dependencies.isMacOS) return null;
  if (ref.watch(activeRemotePlaybackProvider) != null &&
      !ref.watch(soundsBesideRemoteProvider)) {
    return null;
  }
  final player = runtime.airPlayPlayerId;
  void refresh() => ref.invalidateSelf();
  player.addListener(refresh);
  ref.onDispose(() => player.removeListener(refresh));
  return player.value;
});

/// A name Apple does not translate.
const desktopAirPlayLabel = 'AirPlay';

/// Opens the system's list of AirPlay speakers from a control of the app,
/// at the [DesktopAirPlayAnchor] that holds this.
class DesktopAirPlayMenu {
  _DesktopAirPlayAnchorState? _anchor;

  /// Whether the list shows.
  bool get showing => _anchor?._presenting ?? false;

  void open() => _anchor?._call('open');
}

/// The Mornye capsule's button, which is the system's own.
class DesktopAirPlayButton extends StatelessWidget {
  const DesktopAirPlayButton({super.key, required this.playerId});

  final String playerId;

  @override
  Widget build(BuildContext context) =>
      _AirPlayGlyph(child: DesktopAirPlayAnchor.system(playerId: playerId));
}

/// The Material island's button: the system's glyph, which shows whether a
/// speaker plays, in the island's colours on a button of the app.
class DesktopAirPlayIconButton extends StatefulWidget {
  const DesktopAirPlayIconButton({
    super.key,
    required this.playerId,
    required this.menu,
    required this.ready,
    required this.onMenu,
  });

  final String playerId;
  final DesktopAirPlayMenu menu;

  /// Whether the system's view is wanted yet.
  final bool ready;
  final ValueChanged<bool> onMenu;

  @override
  State<DesktopAirPlayIconButton> createState() =>
      _DesktopAirPlayIconButtonState();
}

class _DesktopAirPlayIconButtonState extends State<DesktopAirPlayIconButton> {
  static const double _glyph = 22;

  /// The list closes on the press that lands outside it, so a click on this
  /// button while it shows must not open it again.
  bool _closes = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      alignment: Alignment.center,
      children: [
        Listener(
          onPointerDown: (_) => _closes = widget.menu.showing,
          child: AppIconButton(
            key: const ValueKey('desktop-player-airplay'),
            tooltip: desktopAirPlayLabel,
            color: scheme.onSurfaceVariant,
            iconSize: _glyph,
            icon: const SizedBox.square(dimension: _glyph),
            onPressed: () {
              if (!_closes) widget.menu.open();
              _closes = false;
            },
          ),
        ),
        if (widget.ready)
          _AirPlayGlyph(
            child: DesktopAirPlayAnchor(
              playerId: widget.playerId,
              menu: widget.menu,
              color: scheme.onSurfaceVariant,
              active: scheme.primary,
              onMenu: widget.onMenu,
            ),
          ),
      ],
    );
  }
}

/// The view's size at which its glyph matches the ones beside it.
class _AirPlayGlyph extends StatelessWidget {
  const _AirPlayGlyph({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 37, height: 32, child: child);
}

/// An actual AVRoutePickerView, which the list opens from. Unless it is the
/// [DesktopAirPlayAnchor.system] one it takes no pointer, keyboard focus or
/// semantics: those are the business of the control over it.
class DesktopAirPlayAnchor extends StatefulWidget {
  const DesktopAirPlayAnchor({
    super.key,
    required this.playerId,
    required DesktopAirPlayMenu this.menu,
    required ValueChanged<bool> this.onMenu,
    Color this.color = Colors.transparent,
    this.active = Colors.transparent,
  });

  /// Looks and behaves as in every Mac app.
  const DesktopAirPlayAnchor.system({super.key, required this.playerId})
    : menu = null,
      onMenu = null,
      color = null,
      active = null;

  final String playerId;
  final DesktopAirPlayMenu? menu;

  /// The glyph's colour, transparent for none.
  final Color? color;

  /// Its colour while a speaker plays.
  final Color? active;

  /// Called as the list opens and closes. The Material island stays expanded
  /// while the pointer visits the native popover, which is outside Flutter's
  /// mouse region.
  final ValueChanged<bool>? onMenu;

  @override
  State<DesktopAirPlayAnchor> createState() => _DesktopAirPlayAnchorState();
}

class _DesktopAirPlayAnchorState extends State<DesktopAirPlayAnchor> {
  static const _viewType = 'com.zarz.mornye/airplay';
  MethodChannel? _channel;
  bool _presenting = false;

  /// What the view was last given. The arguments it is created with never
  /// reach it again, and a new view would blink on every song.
  Map<String, Object?>? _given;

  @override
  void initState() {
    super.initState();
    widget.menu?._anchor = this;
  }

  @override
  void didUpdateWidget(DesktopAirPlayAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.menu != widget.menu) {
      _leave(oldWidget.menu);
      widget.menu?._anchor = this;
    }
  }

  void _leave(DesktopAirPlayMenu? menu) {
    if (identical(menu?._anchor, this)) menu!._anchor = null;
  }

  void _created(int id) {
    if (!mounted) return;
    _channel = MethodChannel('$_viewType/$id')
      ..setMethodCallHandler((call) async {
        if (!mounted || call.method != 'presenting') return;
        _presenting = call.arguments == true;
        widget.onMenu?.call(_presenting);
      });
    _give(_arguments(context));
  }

  Map<String, Object?> _arguments(BuildContext context) => {
    'playerId': widget.playerId,
    'dark': Theme.of(context).brightness == Brightness.dark,
    if (widget.color case final color?) 'color': color.toARGB32(),
    if (widget.active case final active?) 'active': active.toARGB32(),
  };

  void _give(Map<String, Object?> arguments) {
    if (_channel == null || mapEquals(arguments, _given)) return;
    _given = arguments;
    _call('update', arguments);
  }

  void _call(String method, [Object? arguments]) {
    final channel = _channel;
    if (channel != null) {
      unawaited(channel.invokeMethod<void>(method, arguments));
    }
  }

  @override
  void dispose() {
    _leave(widget.menu);
    _channel?.setMethodCallHandler(null);
    if (_presenting) {
      final onMenu = widget.onMenu;
      WidgetsBinding.instance.addPostFrameCallback((_) => onMenu?.call(false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final arguments = _arguments(context);
    _given ??= arguments;
    _give(arguments);
    final view = AppKitView(
      viewType: _viewType,
      creationParams: arguments,
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: _created,
    );
    if (widget.menu == null) return view;
    return ExcludeFocus(
      child: ExcludeSemantics(child: IgnorePointer(child: view)),
    );
  }
}
