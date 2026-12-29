import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/screens/podcasts/podcast_list_screens.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/screens/settings/lock_player_settings_page.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/outside/notice.dart';
import 'package:mornye/services/playable_media.dart' show playableFromLibrary;
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/version_memory.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart'
    show desktopMiniPlayerOpen, setDesktopMiniPlayer;
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/update_dialog.dart'
    show installReadyUpdate, showUpdateDialog;

/// Shows [tab] for a request from outside the app and closes what covers it.
/// Waits up to [patience] for the shell while the app starts.
Future<bool> _reachTab(ShellTab tab, Duration patience) async {
  const step = Duration(milliseconds: 100);
  for (var waited = Duration.zero; ; waited += step) {
    if (ShellNavigationService.requestTab(tab)) break;
    if (waited >= patience) return false;
    await Future<void>.delayed(step);
  }
  // Now Playing or another page over the shell would cover it.
  AppNavigationService.rootNavigatorKey.currentState?.popUntil(
    (route) => route.isFirst,
  );
  await WidgetsBinding.instance.endOfFrame;
  return true;
}

/// Shows [page] over [tab], or over the open tab where [tab] is hidden, for a
/// request from outside the app.
Future<bool> openPageOverTab(
  ShellTab tab,
  WidgetBuilder page, {
  Duration patience = const Duration(seconds: 40),
}) async => await _reachTab(tab, patience) && _pushPage(page);

bool _pushPage(WidgetBuilder page) {
  final navigator =
      ShellNavigationService.activeTabNavigator() ??
      AppNavigationService.rootNavigatorKey.currentState;
  if (navigator == null) return false;
  navigator.popUntil((route) => route.isFirst);
  navigator.push(SteadyPageRoute<void>(builder: page)).ignore();
  return true;
}

/// The app's own context once its shell is up, waiting up to [patience].
Future<BuildContext?> _shellContext(Duration patience) async {
  const step = Duration(milliseconds: 100);
  for (var waited = Duration.zero; ; waited += step) {
    final context = AppNavigationService.rootNavigatorKey.currentContext;
    if (context != null &&
        ShellNavigationService.activeTabNavigator() != null) {
      return context;
    }
    if (waited >= patience) return null;
    await Future<void>.delayed(step);
  }
}

/// Opens what a tapped notification is about, or does what its button says.
Future<bool> openNotificationLink(
  NotificationLink link, {
  Duration patience = const Duration(seconds: 40),
}) async {
  if (link.button == NoticeButton.skip.name) {
    if (link.version case final version?) await VersionMemory.skip(version);
    return true;
  }
  final plays = link.button == NoticeButton.play.name;
  // Music starts on a computer without its window coming up.
  if (isDesktopPlatform && !plays) {
    await showDesktopWindow();
    if (desktopMiniPlayerOpen.value) await setDesktopMiniPlayer(open: false);
  }
  if (link.button.isNotEmpty) {
    final context = await _shellContext(patience);
    if (context == null || !context.mounted) return false;
    final container = ProviderScope.containerOf(context, listen: false);
    if (plays && await _playFromNotice(container, link)) return true;
    if (link.button == NoticeButton.retry.name &&
        link.page == NotificationPage.downloads) {
      unawaited(
        container.read(downloadQueueProvider.notifier).retryAllFailed(),
      );
    }
    if (link.button == NoticeButton.download.name) {
      await _downloadEpisode(container, link);
    }
  }
  switch (link.page) {
    case NotificationPage.update:
      return _openUpdate(link, patience);
    case NotificationPage.library:
      return _reachTab(ShellTab.library, patience);
    case NotificationPage.downloads:
      if (!await _reachTab(ShellTab.library, patience)) return false;
      return ShellNavigationService.requestLibraryLink('downloads') ||
          _pushPage(
            (_) => const Scaffold(body: QueueTab(librarySection: 'downloads')),
          );
    case NotificationPage.episodes:
      radioTabPage.value = RadioTabPage.podcasts;
      final feedUrl = link.feedUrl;
      return openPageOverTab(
        ShellTab.radio,
        (_) => feedUrl == null
            ? const PodcastLatestScreen()
            : PodcastShowScreen(feedUrl: feedUrl),
        patience: patience,
      );
    case NotificationPage.lockLook:
      return _openLockLooks(patience);
  }
}

/// The lock screens to choose from, over whatever page the app was left at.
Future<bool> _openLockLooks(Duration patience) async {
  final context = await _shellContext(patience);
  if (context == null || !context.mounted) return false;
  if (context.isMornye) return _pushPage((_) => const LockPlayerSettingsPage());
  AppNavigationService.rootNavigatorKey.currentState!.popUntil(
    (route) => route.isFirst,
  );
  unawaited(openPlayerLooks(context, kind: LookKind.lock));
  return true;
}

/// Plays the episode or the newest songs [link] is about. False when they are
/// not there any more.
Future<bool> _playFromNotice(
  ProviderContainer container,
  NotificationLink link,
) async {
  if (link.page == NotificationPage.episodes) {
    final found = await _episodeOf(container, link);
    if (found == null) return false;
    await container
        .read(podcastActionsProvider)
        .playEpisode(found.episode, found.show);
    return true;
  }
  if (link.count <= 0) return false;
  final songs = await _newestSongs(
    container,
    link.count,
    downloaded: link.page == NotificationPage.downloads,
  );
  if (songs.isEmpty) return false;
  await container
      .read(playbackProvider.notifier)
      .playMappedQueue(songs, playableFromLibrary, startIndex: 0);
  return true;
}

Future<List<UnifiedLibraryItem>> _newestSongs(
  ProviderContainer container,
  int count, {
  required bool downloaded,
}) async {
  final rows = await LibraryDatabase.instance.getQueueTrackPage(
    QueueLibraryDbQuery(
      source: downloaded ? 'downloaded' : 'local',
      includeLocal: container.read(settingsProvider).localLibraryEnabled,
      limit: min(count, 500),
    ),
  );
  return [for (final row in rows) ?UnifiedLibraryItem.fromQueueRow(row)];
}

Future<({PodcastEpisode episode, PodcastShow show})?> _episodeOf(
  ProviderContainer container,
  NotificationLink link,
) async {
  final (id, feedUrl) = (link.episode, link.feedUrl);
  if (id == null || feedUrl == null) return null;
  final repository = container.read(podcastRepositoryProvider);
  final show = await repository.followedShowFor(feedUrl);
  final episode = await repository.findEpisode(id);
  if (show == null || episode == null) return null;
  return (episode: episode, show: show);
}

Future<void> _downloadEpisode(
  ProviderContainer container,
  NotificationLink link,
) async {
  if (await _episodeOf(container, link) case (:final episode, show: _)) {
    await container.read(podcastActionsProvider).download(episode);
  }
}

/// Shows the new version, and goes on with it for a button.
Future<bool> _openUpdate(NotificationLink link, Duration patience) async {
  if (link.button == NoticeButton.install.name &&
      await installReadyUpdate(link.version)) {
    return true;
  }
  final context = await _shellContext(patience);
  if (context == null || !context.mounted) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final update = await UpdateChecker().checkForUpdate(
    channel: container.read(settingsProvider).updateChannel,
  );
  if (update == null || !context.mounted) return false;
  unawaited(
    showUpdateDialog(
      context,
      updateInfo: update,
      forced: update.releasesBehind >= UpdateChecker.forceUpdateThreshold,
      startNow: link.button.isNotEmpty,
      onDisableUpdates: () =>
          container.read(settingsProvider.notifier).setCheckForUpdates(false),
    ),
  );
  return true;
}
