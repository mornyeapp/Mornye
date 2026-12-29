import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_progress.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/app_actions.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/outside/notice_pictures.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/desktop/desktop_downloads_button.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_tray_card.dart';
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
    'recognize': l10n.appActionRecognize,
    'quit': l10n.updateQuitApp,
  };
}

/// The song on the tray's card, null while nothing is loaded.
TraySong? desktopTraySong(
  MediaItem? item,
  PlaybackState? state, {
  OutsideCover? cover,
  bool? loved,
}) {
  if (item == null) return null;
  final total = item.duration?.inMilliseconds ?? 0;
  return (
    title: item.title,
    artist: item.artist ?? '',
    cover: cover,
    playing: state?.playing ?? false,
    shuffled: mediaKindOf(item).isSong
        ? (state?.shuffleMode ?? AudioServiceShuffleMode.none) !=
              AudioServiceShuffleMode.none
        : null,
    loved: loved,
    part: total <= 0 || state == null
        ? null
        : (state.position.inMilliseconds / total).clamp(0.0, 1.0),
  );
}

/// The words on the card for a run of downloads: what it does, and how far
/// it is.
({String title, String count}) desktopTrayRunWords(
  DownloadRun run,
  AppLocalizations l10n, {
  required bool paused,
  Duration? left,
}) => (
  title: paused ? l10n.homeDownloadsPaused : l10n.linkDownloadStatusDownloading,
  count: [
    if (run.total > 1)
      l10n.liveActivityOf('${min(run.done + 1, run.total)}', '${run.total}')
    else
      '${run.percent}%',
    if (!paused && left != null)
      l10n.spokenTimeLeft(formatClock(left.inSeconds)),
  ].join(' • '),
);

class DesktopTray extends ConsumerStatefulWidget {
  const DesktopTray({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DesktopTray> createState() => _DesktopTrayState();
}

class _DesktopTrayState extends ConsumerState<DesktopTray> {
  /// A run of up to this many songs has a part of the bar for each.
  static const _parts = 9;

  late AppLocalizations _l10n;
  Map<String, Object> _last = const {};
  Map<String, String> _dock = const {};

  /// Windows has these buttons on the taskbar preview, Linux in its own
  /// media controls.
  final _hasDock = defaultTargetPlatform == TargetPlatform.macOS;

  final _covers = TrayCovers();
  ({String id, Track track})? _collected;

  @override
  void initState() {
    super.initState();
    onDesktopTrayAction = _perform;
    onDesktopTrayCard = _card;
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

  Future<Map<String, Object>?> _card(double scale) async {
    if (_last.isEmpty) return null;
    final song = await _song();
    final run = await _run();
    if (!mounted || song == null && run == null) return null;
    return TrayCard(
      song: song,
      run: run,
      look: ref.read(settingsProvider).outsideLook,
    ).toNative(
      scale,
      labels: {
        if (song != null) ...{
          'shuffle': song.shuffled ?? false
              ? _l10n.nowPlayingPlayInOrder
              : _l10n.nowPlayingShuffleOn,
          'previous': _l10n.nowPlayingPreviousTrack,
          'playPause': song.playing ? _l10n.actionPause : _l10n.tooltipPlay,
          'next': _l10n.nowPlayingNextTrack,
          'favorite': song.loved ?? false
              ? _l10n.trackOptionRemoveFromLoved
              : _l10n.trackOptionAddToLoved,
        },
        if (run != null) 'downloads': '${run.title}, ${run.count}',
      },
    );
  }

  /// Opening the menu starts neither the player nor the queue.
  Future<TraySong?> _song() async {
    if (!ref.read(currentMediaItemProvider.exists)) return null;
    final item = ref.read(currentMediaItemProvider).value;
    if (item == null) return null;
    final cover = await _covers.cover('${item.artUri ?? ''}');
    final track = mediaKindOf(item).isSong ? await _trackOf(item) : null;
    if (!mounted) return null;
    return desktopTraySong(
      item,
      ref.read(playbackStateProvider).value,
      cover: cover,
      loved: track == null
          ? null
          : ref.read(libraryCollectionsProvider).isLoved(track),
    );
  }

  /// [item] as Loved knows it, or null when that takes too long to find out.
  Future<Track?> _trackOf(MediaItem item) async {
    if (_collected case (:final id, :final track) when id == item.id) {
      return track;
    }
    try {
      final track = await ref
          .read(playerCollectionTrackProvider(item).future)
          .timeout(TrayCovers.patience);
      _collected = (id: item.id, track: track);
      return track;
    } catch (_) {
      return null;
    }
  }

  Future<TrayRun?> _run() async {
    if (!ref.read(downloadQueueProvider.exists)) return null;
    final queue = ref.read(downloadQueueProvider);
    if (queue.queuedCount == 0 &&
        queue.activeDownloadsCount == 0 &&
        queue.lookup.finalizingCount == 0) {
      return null;
    }
    final downloads = ref.read(downloadQueueProvider.notifier);
    final (:completed, :failed) = downloads.runResults();
    final run = downloadRun(finished: completed + failed, items: queue.items);
    final short = run.total > 1 && run.total <= _parts;
    final songs = downloads.runSongs(limit: short ? _parts : 1);
    final covers = await Future.wait([
      for (final song in songs) _covers.cover(song.cover),
    ]);
    final (:parts, :current) = trayParts(songs, covers, run.percent);
    final words = desktopTrayRunWords(
      run,
      _l10n,
      paused: queue.isPaused,
      left: downloadPace(queue.items).left,
    );
    return (
      title: words.title,
      count: words.count,
      part: run.percent / 100,
      parts: short ? parts : const <TrayPart>[],
      current: current,
      cover: covers.elementAtOrNull(current),
    );
  }

  Future<void> _perform(String action) async {
    final song = _last.containsKey('title') || _dock.isNotEmpty;
    final known = switch (action) {
      'shuffle' || 'favorite' => song,
      _ => _last.containsKey(action) || _dock.containsKey(action),
    };
    if (!known) return;
    if (action == 'downloads') {
      if (desktopMiniPlayerOpen.value) await setDesktopMiniPlayer(open: false);
      if (mounted) showDesktopDownloads();
      return;
    }
    if (action == 'recognize') {
      if (desktopMiniPlayerOpen.value) await setDesktopMiniPlayer(open: false);
      await AppActionService.instance.run(AppAction.recognize);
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
      case 'shuffle':
        final state = ref.read(playbackStateProvider).value;
        await player.setShuffle(
          state?.shuffleMode != AudioServiceShuffleMode.all,
        );
      case 'favorite':
        final item = ref.read(currentMediaItemProvider).value;
        final track = item == null ? null : await _trackOf(item);
        if (track == null || !mounted) return;
        await ref.read(libraryCollectionsProvider.notifier).toggleLoved(track);
    }
  }

  @override
  void dispose() {
    if (onDesktopTrayAction == _perform) {
      onDesktopTrayAction = null;
      onDesktopTrayCard = null;
      if (_last.isNotEmpty) unawaited(setDesktopTrayMenu(const {}));
      if (_dock.isNotEmpty) unawaited(setDesktopDockMenu(const {}));
    }
    _covers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
