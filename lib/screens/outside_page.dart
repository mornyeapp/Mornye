import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/podcasts/podcast_list_screens.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart'
    show desktopMiniPlayerOpen, setDesktopMiniPlayer;
import 'package:mornye/widgets/desktop/desktop_window.dart';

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

/// Opens what a tapped notification is about.
Future<bool> openNotificationLink(
  NotificationLink link, {
  Duration patience = const Duration(seconds: 40),
}) async {
  if (isDesktopPlatform) {
    await showDesktopWindow();
    if (desktopMiniPlayerOpen.value) await setDesktopMiniPlayer(open: false);
  }
  switch (link.page) {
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
  }
}
