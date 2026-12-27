import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';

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

/// An actual AVRoutePickerView. Flutter creates a fresh view when the
/// playing deck changes because AppKit creation parameters are immutable.
class DesktopAirPlayButton extends StatelessWidget {
  const DesktopAirPlayButton({super.key, required this.playerId, this.onMenu});

  final String playerId;
  final ValueChanged<bool>? onMenu;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 37,
      height: 32,
      child: _RoutePicker(
        key: ValueKey((playerId, dark)),
        playerId: playerId,
        dark: dark,
        onMenu: onMenu,
      ),
    );
  }
}

class _RoutePicker extends StatefulWidget {
  const _RoutePicker({
    super.key,
    required this.playerId,
    required this.dark,
    required this.onMenu,
  });

  final String playerId;
  final bool dark;
  final ValueChanged<bool>? onMenu;

  @override
  State<_RoutePicker> createState() => _RoutePickerState();
}

class _RoutePickerState extends State<_RoutePicker> {
  static const _viewType = 'com.zarz.mornye/airplay';
  MethodChannel? _channel;
  bool _presenting = false;

  // The Material island stays expanded while the pointer visits the
  // native popover, which is outside Flutter's mouse region.
  void _created(int id) {
    if (!mounted || widget.onMenu == null) return;
    _channel = MethodChannel('$_viewType/$id')
      ..setMethodCallHandler((call) async {
        if (!mounted || call.method != 'presenting') return;
        _presenting = call.arguments == true;
        widget.onMenu?.call(_presenting);
      });
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    if (_presenting) {
      final onMenu = widget.onMenu;
      WidgetsBinding.instance.addPostFrameCallback((_) => onMenu?.call(false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppKitView(
    viewType: _viewType,
    creationParams: {'playerId': widget.playerId, 'dark': widget.dark},
    creationParamsCodec: const StandardMessageCodec(),
    onPlatformViewCreated: _created,
  );
}
