import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/screens/outside_page.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/verification_notification.dart';

class _Notifications extends Fake implements FlutterLocalNotificationsPlugin {
  final payloads = <int, String?>{};
  late DidReceiveNotificationResponseCallback onResponse;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    onResponse = onDidReceiveNotificationResponse!;
    return true;
  }

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async => payloads[id] = payload;

  void tap(String? payload) => onResponse(
    NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: payload,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only the payload of a page is read as a link', () {
    const link = NotificationLink(
      NotificationPage.episodes,
      feedUrl: 'https://example.com/feed.xml',
    );
    final read = NotificationLink.parse(link.encode());
    expect(read?.page, NotificationPage.episodes);
    expect(read?.feedUrl, link.feedUrl);
    const verification = VerificationNotification(
      extensionId: 'example-provider',
      itemId: 'example-track',
      tapId: 'tap',
    );
    for (final other in [
      null,
      '',
      'text',
      '[]',
      '{"kind":"page","page":"elsewhere"}',
      verification.encode(),
    ]) {
      expect(NotificationLink.parse(other), isNull, reason: '$other');
    }
    expect(VerificationNotification.parse(link.encode()), isNull);
  });

  test('downloads and new episodes say which page they are about', () async {
    // Linux needs no permission and no launch details.
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final notifications = _Notifications();
    final service = NotificationService.forTesting(notifications);
    await service.showQueueComplete(completedCount: 2, failedCount: 1);
    const feed = 'https://example.com/feed.xml';
    await service.showNewEpisodes([
      (showTitle: 'Example show', episodeTitle: 'One'),
    ], feedUrl: feed);
    await service.showLibraryScanComplete(totalTracks: 3);

    final opened = <NotificationLink>[];
    // Tapped before the app can open pages, it waits.
    notifications.tap(
      notifications.payloads[NotificationService.downloadProgressId],
    );
    service.onOpen = opened.add;
    expect(opened.single.page, NotificationPage.downloads);
    notifications
      ..tap(notifications.payloads[NotificationService.newEpisodesId])
      ..tap(notifications.payloads[NotificationService.libraryScanId]);
    expect(opened, hasLength(2));
    expect(opened.last.page, NotificationPage.episodes);
    expect(opened.last.feedUrl, feed);
    // The waiting tap is delivered once.
    service.onOpen = opened.add;
    expect(opened, hasLength(2));
  });

  testWidgets('a link waits for the shell and shows the tab it needs', (
    tester,
  ) async {
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        navigatorKey: AppNavigationService.rootNavigatorKey,
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        home: const Text('Shell'),
      ),
    );
    final owner = Object();
    final tabs = <ShellTab>[];
    final links = <String>[];
    addTearDown(() {
      ShellNavigationService.unregisterTabSelectionHandler(owner);
      radioTabPage.value = RadioTabPage.stations;
    });

    final opening = openNotificationLink(
      const NotificationLink(NotificationPage.downloads),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tabs, isEmpty);
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: tabs.add,
      libraryLinkHandler: (id) {
        links.add(id);
        return true;
      },
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(await opening, isTrue);
    expect(tabs, [ShellTab.library]);
    expect(links, ['downloads']);
  });
}
