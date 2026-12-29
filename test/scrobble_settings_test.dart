import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/lastfm/lastfm_service.dart';
import 'package:mornye/services/listenbrainz/listenbrainz_api.dart';
import 'package:mornye/services/listenbrainz/listenbrainz_service.dart';
import 'package:mornye/services/scrobbling/scrobbler.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/account_logo.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/discord_presence_settings.dart';
import 'package:mornye/widgets/lastfm_settings.dart';
import 'package:mornye/widgets/scrobble_settings.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/lastfm_fakes.dart';
import 'support/scrobble_fakes.dart';

Future<void> _pump(WidgetTester tester, Widget child, {required bool mornye}) =>
    tester.pumpWidget(
      // Mornye sheets read the appearance settings.
      ProviderScope(
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: MornyeSettingsTheme(child: child),
            ),
          ),
        ),
      ),
    );

Future<void> _close(WidgetTester tester, Scrobbler service) async {
  await tester.pumpWidget(const SizedBox.shrink());
  final closing = service.close();
  await tester.pump();
  await closing;
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets('accounts show their logos in Material only ($mornye)', (
      tester,
    ) async {
      final service = LastfmService(
        api: FakeLastfmApi(),
        store: MemoryLastfmStore(),
        openBrowser: (_) async => true,
      );
      try {
        await _pump(tester, LastfmSettings(service: service), mornye: mornye);
        await tester.pumpAndSettle();
        expect(
          find.byType(AccountLogoTile),
          mornye ? findsNothing : findsOneWidget,
        );
        if (mornye) return;
        // The options under a connected account start where its name does.
        expect(
          tester.getTopLeft(find.text('Scrobbling')).dx,
          tester.getTopLeft(find.text(lastfmTestSession.username)).dx,
        );
      } finally {
        await _close(tester, service);
      }
    });
  }

  testWidgets('an account with a switch is as tall as one without', (
    tester,
  ) async {
    final service = LastfmService(
      api: FakeLastfmApi(),
      store: MemoryLastfmStore()..session = null,
      openBrowser: (_) async => true,
    );
    try {
      await _pump(
        tester,
        Column(
          children: [
            const DiscordPresenceSettings(
              brief: true,
              run: (first: true, last: false),
            ),
            LastfmSettings(service: service, run: (first: false, last: true)),
          ],
        ),
        mornye: false,
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(SettingsSwitchItem)).height,
        tester.getSize(find.byType(SettingsItem)).height,
      );
    } finally {
      await _close(tester, service);
    }
  });

  for (final (device, size) in [
    ('phone', const Size(400, 900)),
    ('tablet', const Size(1000, 900)),
  ]) {
    testWidgets('the form keeps its actions in order on a $device', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = ListenBrainzService(
        api: FakeListenBrainzServer().api(),
        store: MemoryScrobbleStore<ListenBrainzAccount>(enabled: false),
      );
      try {
        await _pump(
          tester,
          ListenBrainzSettings(service: service),
          mornye: false,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect ListenBrainz'));
        await tester.pumpAndSettle();
        Rect of(String label) =>
            tester.getRect(find.widgetWithText(AppDialogAction, label));
        final connect = of('Connect ListenBrainz');
        final help = of('Open ListenBrainz settings');
        final cancel = of('Cancel');
        if (device == 'phone') {
          // Stacked at full width, the safe one where the thumb rests.
          expect(connect.width, 400 - 48);
          expect(help.top, greaterThan(connect.bottom));
          expect(cancel.top, greaterThan(help.bottom));
        } else {
          expect(cancel.left, greaterThan(help.right));
          expect(cancel.center.dy, help.center.dy);
          expect(connect.width, lessThan(400));
        }
        expect(tester.takeException(), isNull);
      } finally {
        await _close(tester, service);
      }
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('ListenBrainz signs in with a pasted token ($mornye)', (
      tester,
    ) async {
      final server = FakeListenBrainzServer();
      final store = MemoryScrobbleStore<ListenBrainzAccount>(enabled: false);
      final service = ListenBrainzService(api: server.api(), store: store);
      final opened = <Uri>[];
      try {
        await _pump(
          tester,
          ListenBrainzSettings(
            service: service,
            openBrowser: (url) async {
              opened.add(url);
              return true;
            },
          ),
          mornye: mornye,
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Track your listening and show what is playing on ListenBrainz.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Connect ListenBrainz'));
        await tester.pumpAndSettle();
        final connect = find.widgetWithText(
          AppDialogAction,
          'Connect ListenBrainz',
        );
        final fields = find.byType(EditableText);
        expect(fields, findsNWidgets(2));
        expect(
          tester.widget<EditableText>(fields.first).obscureText,
          isTrue,
          reason: 'the token is a secret',
        );
        await tester.tap(find.text('Open ListenBrainz settings'));
        expect(opened.single.host, 'listenbrainz.org');

        await tester.enterText(fields.first, 'test-token');
        await tester.enterText(fields.last, 'music.example.test');
        await tester.pump();
        await tester.tap(connect);
        await tester.pumpAndSettle();
        expect(
          find.text('Enter an address that starts with http:// or https://.'),
          findsOneWidget,
        );
        expect(server.urls, isEmpty);

        await tester.enterText(fields.last, 'http://music.example.test');
        await tester.tap(connect);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Use an https:// address. Plain http:// works only for a server '
            'on this device or your local network.',
          ),
          findsOneWidget,
        );
        expect(server.urls, isEmpty);

        await tester.enterText(fields.last, 'https://music.example.test');
        await tester.tap(connect);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);
        expect(find.text('listener'), findsOneWidget);
        expect(find.text('Server: https://music.example.test'), findsOneWidget);
        expect(store.session?.token, 'test-token');
        final switches = tester
            .widgetList<SettingsSwitchItem>(find.byType(SettingsSwitchItem))
            .map((widget) => widget.title);
        expect(switches, ['Scrobbling', 'Show Now Playing']);
        await tester.tap(find.text('Disconnect ListenBrainz'));
        await tester.pumpAndSettle();
        expect(find.text('Connect ListenBrainz'), findsOneWidget);
        expect(store.session, isNull);
        expect(tester.takeException(), isNull);
      } finally {
        await _close(tester, service);
      }
    });

    testWidgets('a settings link that cannot open says so in the sheet '
        '($mornye)', (tester) async {
      final service = ListenBrainzService(
        api: FakeListenBrainzServer().api(),
        store: MemoryScrobbleStore<ListenBrainzAccount>(),
      );
      try {
        await _pump(
          tester,
          ListenBrainzSettings(
            service: service,
            openBrowser: (_) async => false,
          ),
          mornye: mornye,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect ListenBrainz'));
        await tester.pumpAndSettle();
        expect(
          find.text('Unable to open link. Please try again.'),
          findsNothing,
        );
        await tester.tap(find.text('Open ListenBrainz settings'));
        await tester.pumpAndSettle();
        expect(
          find.text('Unable to open link. Please try again.'),
          findsOneWidget,
        );
        expect(find.byType(EditableText), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      } finally {
        await _close(tester, service);
      }
    });

    testWidgets('a refused token is reported ($mornye)', (tester) async {
      final server = FakeListenBrainzServer()..tokenValid = false;
      final service = ListenBrainzService(
        api: server.api(),
        store: MemoryScrobbleStore<ListenBrainzAccount>(),
      );
      try {
        await _pump(
          tester,
          ListenBrainzSettings(service: service),
          mornye: mornye,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect ListenBrainz'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).first, 'test-token');
        await tester.pump();
        await tester.tap(
          find.widgetWithText(AppDialogAction, 'Connect ListenBrainz'),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('This token was not accepted. Check it and try again.'),
          findsOneWidget,
        );
        expect(service.connected, isFalse);
      } finally {
        await _close(tester, service);
      }
    });

    testWidgets('a rejected server address loses its error when edited '
        '($mornye)', (tester) async {
      final service = ListenBrainzService(
        api: FakeListenBrainzServer().api(),
        store: MemoryScrobbleStore<ListenBrainzAccount>(),
      );
      try {
        await _pump(
          tester,
          ListenBrainzSettings(service: service),
          mornye: mornye,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect ListenBrainz'));
        await tester.pumpAndSettle();
        const invalid =
            'Enter an address that starts with http:// or https://.';
        await tester.enterText(find.byType(EditableText).first, 'test-token');
        await tester.enterText(find.byType(EditableText).last, 'ftp://example');
        await tester.pump();
        await tester.tap(
          find.widgetWithText(AppDialogAction, 'Connect ListenBrainz'),
        );
        await tester.pumpAndSettle();
        expect(find.text(invalid), findsOneWidget);

        await tester.enterText(
          find.byType(EditableText).last,
          'https://example',
        );
        await tester.pump();
        expect(find.text(invalid), findsNothing);
        expect(service.connected, isFalse);
      } finally {
        await _close(tester, service);
      }
    });

    testWidgets('Libre.fm uses the browser approval with its own name '
        '($mornye)', (tester) async {
      final opened = <Uri>[];
      final service = LastfmService(
        api: FakeLastfmApi(),
        store: MemoryLastfmStore()..session = null,
        openBrowser: (url) async {
          opened.add(url);
          return true;
        },
      );
      try {
        await _pump(
          tester,
          LastfmSettings(service: service, serviceName: 'Libre.fm'),
          mornye: mornye,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Last.fm'), findsNothing);
        await tester.tap(find.text('Connect Libre.fm'));
        await tester.pumpAndSettle();
        expect(opened, hasLength(1));
        await tester.tap(find.text('Finish connecting'));
        await tester.pumpAndSettle();
        expect(find.text('listener'), findsOneWidget);
        expect(find.text('Disconnect Libre.fm'), findsOneWidget);
        expect(
          find.text(
            'Send songs you listen to in the built-in player to '
            'Libre.fm.',
          ),
          findsOneWidget,
        );
      } finally {
        await _close(tester, service);
      }
    });
  }
}
