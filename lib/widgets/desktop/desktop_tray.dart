import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/widgets/desktop/desktop_downloads_button.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

typedef DesktopTrayState = ({
  DesktopCloseBehavior behavior,
  bool playing,
  bool downloading,
  bool remote,
  String title,
  String artist,
});

/// Keep position ticks and download progress off the window channel.
final desktopTrayProvider = Provider.autoDispose<DesktopTrayState?>((ref) {
  final behavior = ref.watch(
    settingsProvider.select((s) => s.desktopCloseBehavior),
  );
  // Keep the tray available before the player or download queue starts.
  final song = ref.watch(currentMediaItemProvider.exists)
      ? ref.watch(
          currentMediaItemProvider.select(
            (item) => (item.value?.title ?? '', item.value?.artist ?? ''),
          ),
        )
      : ('', '');
  final whileActive = behavior == DesktopCloseBehavior.whileActive;
  return (
    behavior: behavior,
    playing:
        (whileActive || song.$1.isNotEmpty) &&
        ref.watch(playbackPlayingProvider),
    downloading:
        whileActive &&
        ref.watch(
          downloadQueueProvider.select(
            (queue) =>
                !queue.isPaused &&
                (queue.isProcessing ||
                    queue.activeDownloadsCount > 0 ||
                    queue.lookup.finalizingCount > 0),
          ),
        ),
    remote:
        song.$1.isNotEmpty &&
        ref.watch(activeRemotePlaybackProvider.select((p) => p != null)),
    title: song.$1,
    artist: song.$2,
  );
});

/// Whether the player plays, null while nothing is loaded.
final desktopDockPlayingProvider = Provider.autoDispose<bool?>((ref) {
  if (!ref.watch(currentMediaItemProvider.exists)) return null;
  final loaded = ref.watch(
    currentMediaItemProvider.select((item) => item.value != null),
  );
  return loaded ? ref.watch(playbackPlayingProvider) : null;
});

/// The player's controls above the app's actions in the macOS Dock menu.
Map<String, String> desktopDockMenu(bool? playing, AppLocalizations l10n) =>
    playing == null
    ? const {}
    : {
        'previous': l10n.nowPlayingPreviousTrack,
        'playPause': playing ? l10n.actionPause : l10n.tooltipPlay,
        'next': l10n.nowPlayingNextTrack,
      };

/// The icon stays available for all three window close policies.
Map<String, Object> desktopTrayMenu(
  DesktopTrayState? state,
  AppLocalizations l10n,
) {
  if (state == null) {
    return const {};
  }
  final title = [state.title, state.artist]
      .where((text) => text.isNotEmpty)
      .join(' • ')
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ');
  return {
    'hide':
        state.behavior == DesktopCloseBehavior.always ||
        (state.behavior == DesktopCloseBehavior.whileActive &&
            (state.playing || state.downloading)),
    'show': l10n.desktopShowMornye,
    if (state.title.isNotEmpty) ...{
      'title': String.fromCharCodes(title.runes.take(120)),
      'previous': l10n.nowPlayingPreviousTrack,
      'playPause': state.playing ? l10n.actionPause : l10n.tooltipPlay,
      'next': l10n.nowPlayingNextTrack,
      if (!state.remote) 'stop': l10n.actionStop,
    },
    'downloads': l10n.libraryDownloads,
    'quit': l10n.updateQuitApp,
  };
}

class DesktopTray extends ConsumerStatefulWidget {
  const DesktopTray({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DesktopTray> createState() => _DesktopTrayState();
}

class _DesktopTrayState extends ConsumerState<DesktopTray> {
  late AppLocalizations _l10n;
  Map<String, Object> _last = const {};
  Map<String, String> _dock = const {};

  /// Windows has these buttons on the taskbar preview, Linux in its own
  /// media controls.
  final _hasDock = defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    onDesktopTrayAction = _perform;
    ref.listenManual(desktopTrayProvider, (_, next) => _update(next));
    if (_hasDock) {
      ref.listenManual(
        desktopDockPlayingProvider,
        (_, next) => _updateDock(next),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _l10n = context.l10n;
    _update(ref.read(desktopTrayProvider));
    if (_hasDock) _updateDock(ref.read(desktopDockPlayingProvider));
  }

  void _updateDock(bool? playing) {
    final menu = desktopDockMenu(playing, _l10n);
    if (mapEquals(_dock, menu)) return;
    _dock = menu;
    unawaited(setDesktopDockMenu(menu));
  }

  void _update(DesktopTrayState? state) {
    final menu = desktopTrayMenu(state, _l10n);
    if (mapEquals(_last, menu)) return;
    _last = menu;
    unawaited(setDesktopTrayMenu(menu));
  }

  Future<void> _perform(String action) async {
    if (!_last.containsKey(action) && !_dock.containsKey(action)) return;
    if (action == 'downloads') {
      if (desktopMiniPlayerOpen.value) await setDesktopMiniPlayer(open: false);
      if (mounted) showDesktopDownloads();
      return;
    }
    final player = ref.read(musicPlayerControllerProvider);
    switch (action) {
      case 'playPause':
        await player.togglePlayPause(ref.read(playbackPlayingProvider));
      case 'previous':
        await player.previous();
      case 'next':
        await player.next();
      case 'stop':
        await player.stopForResume();
    }
  }

  @override
  void dispose() {
    if (onDesktopTrayAction == _perform) {
      onDesktopTrayAction = null;
      if (_last.isNotEmpty) unawaited(setDesktopTrayMenu(const {}));
      if (_dock.isNotEmpty) unawaited(setDesktopDockMenu(const {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
