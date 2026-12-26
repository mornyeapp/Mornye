import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/artist_concert.dart';
import 'package:mornye/screens/artist_concerts_screen.dart';
import 'package:mornye/screens/concert_detail_screen.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/top_bar_frost.dart' show FrostedBarSpace;

import 'support/tooltip_finder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const backend = MethodChannel('com.zarz.mornye/backend');
  const calendar = MethodChannel('com.zarz.mornye/concert_calendar');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  ArtistConcert event(String id, {bool details = true}) =>
      ArtistConcert.parseList([
        {
          'id': id,
          'location': 'Example City',
          'venue': 'Example Hall',
          'start_at': '2026-10-07T01:00:00Z',
          'time_zone': 'America/New_York',
          if (details) 'detail_id': id,
          'url': 'https://example.com/events/1',
        },
      ]).single;

  Widget app(Widget home, {Brightness brightness = Brightness.light}) =>
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      );

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    messenger.setMockMethodCallHandler(backend, null);
    messenger.setMockMethodCallHandler(calendar, null);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'schedule follows $brightness and a row opens an internal dark detail',
      (tester) async {
        await tester.pumpWidget(
          app(
            ArtistConcertsScreen(
              artistName: 'Example Artist',
              concerts: [event('basic-${brightness.name}', details: false)],
            ),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          Theme.of(
            tester.element(find.text('All Upcoming Concerts')),
          ).brightness,
          brightness,
        );
        await tester.tap(find.text('Example City'));
        await tester.pumpAndSettle();
        expect(find.byType(ConcertDetailScreen), findsOneWidget);
        expect(
          Theme.of(tester.element(find.text('Example Artist').last)).brightness,
          Brightness.dark,
        );
        expect(find.textContaining('21:00'), findsOneWidget);
        expect(find.text('Get Tickets'), findsNothing);
        await tester.tap(findByTooltip('Back').last);
        await tester.pumpAndSettle();
        expect(find.byType(ConcertDetailScreen), findsNothing);
      },
    );
  }

  for (final (label, theme) in [
    ('Mornye', MornyeTheme.build(Brightness.light)),
    ('Material', AppTheme.light()),
  ]) {
    testWidgets('a $label concert keeps its date and place where they are '
        'while the details come in', (tester) async {
      // Wide enough for both actions beside each other in the test font.
      tester.view.physicalSize = const Size(590, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final answer = Completer<Object?>();
      messenger.setMockMethodCallHandler(
        backend,
        (call) async =>
            call.method == 'getProviderMetadata' ? answer.future : null,
      );
      await PlatformBridge.clearTrackCache();
      addTearDown(PlatformBridge.clearTrackCache);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ConcertDetailScreen(
              artistName: 'Example Artist',
              providerId: 'example.metadata',
              concert: event('still-$label'),
            ),
          ),
        ),
      );
      await tester.pump();
      final place = find.text('Example Hall');
      final before = tester.getRect(place);
      final day = tester.getRect(find.textContaining('October 6, 2026'));
      expect(find.byType(ShimmerLoading), findsOneWidget);
      expect(find.byTooltip('Open in Maps').hitTestable(), findsNothing);

      answer.complete({
        'concert': {
          'id': 'still',
          'address': '123 Example Street',
          'start_at': '2026-10-07T01:00:00Z',
          'ticket_url': 'https://example.com/tickets/1',
          'map_url': 'https://example.com/map',
          'set_list': {'id': 'list-1', 'name': 'Example Set List'},
        },
      });
      var both = 0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getRect(place).left, before.left);
        expect(tester.getRect(place).top, closeTo(before.top, 1));
        expect(
          tester.getRect(find.textContaining('October 6, 2026')).top,
          closeTo(day.top, 1),
        );
        if (find.byType(ShimmerLoading).evaluate().isNotEmpty &&
            find.text('Get Tickets').evaluate().isNotEmpty) {
          both++;
        }
      }
      expect(both, greaterThan(2));
      await tester.pumpAndSettle();
      expect(find.byType(ShimmerLoading), findsNothing);
      expect(find.text('Example Set List'), findsOneWidget);
    });
  }

  testWidgets(
    'details load on demand with skeleton, retry and calendar action',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final pending = Completer<Object?>();
      var requests = 0;
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method != 'getProviderMetadata') return null;
        expect(call.arguments, containsPair('resource_type', 'concert'));
        expect(call.arguments, containsPair('provider_id', 'example.metadata'));
        requests++;
        if (requests == 1) return pending.future;
        return {
          'concert': {
            'id': 'load',
            'address': '123 Example Street',
            'start_at': '2026-10-07T01:00:00Z',
            'end_at': '2026-10-07T04:00:00Z',
            'ticket_url': 'https://example.com/tickets/1',
            'set_list': {'id': 'list-1', 'name': 'Example Set List'},
          },
        };
      });
      final calendarCalls = <MethodCall>[];
      messenger.setMockMethodCallHandler(calendar, (call) async {
        calendarCalls.add(call);
        return true;
      });
      await tester.pumpWidget(
        app(
          ConcertDetailScreen(
            artistName: 'Example Artist',
            providerId: 'example.metadata',
            concert: event('load'),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(ShimmerLoading), findsOneWidget);
      pending.completeError(PlatformException(code: 'offline'));
      await tester.pumpAndSettle();
      expect(
        find.text('Concert details are currently unavailable.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Get Tickets'), findsOneWidget);
      expect(find.text('Example Set List'), findsOneWidget);
      expect(find.text('123 Example Street'), findsOneWidget);
      await tester.tap(findByTooltip('Add to Calendar'));
      await tester.pumpAndSettle();
      expect(
        calendarCalls.single.arguments,
        containsPair(
          'start',
          DateTime.utc(2026, 10, 7, 1).millisecondsSinceEpoch,
        ),
      );
      expect(
        calendarCalls.single.arguments,
        containsPair(
          'end',
          DateTime.utc(2026, 10, 7, 4).millisecondsSinceEpoch,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    },
  );

  for (final mornye in [true, false]) {
    testWidgets(
      'a concert without a venue shows its place alone (mornye: $mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        messenger.setMockMethodCallHandler(backend, (call) async {
          if (call.method != 'getProviderMetadata') return null;
          return {
            'concert': {'start_at': '2026-10-07T01:00:00Z'},
          };
        });
        final calendarCalls = <MethodCall>[];
        messenger.setMockMethodCallHandler(calendar, (call) async {
          calendarCalls.add(call);
          return true;
        });
        // The lookup cache would otherwise wait in an earlier test's zone.
        await PlatformBridge.clearTrackCache();
        final concert = ArtistConcert.parseList([
          {
            'id': 'no-venue',
            'location': 'Example City',
            'start_at': '2026-10-07T01:00:00Z',
            'detail_id': 'no-venue',
          },
        ]).single;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ConcertDetailScreen(
                artistName: 'Example Artist',
                providerId: 'example.metadata',
                concert: concert,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Example City'), findsOneWidget);
        expect(find.text(''), findsNothing);
        await tester.tap(findByTooltip('Add to Calendar'));
        await tester.pumpAndSettle();
        expect(
          calendarCalls.single.arguments,
          containsPair('location', 'Example City'),
        );
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }

  testWidgets(
    'a Mornye computer keeps the app theme and every concert action',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method == 'getProviderMetadata') {
          return {
            'concert': {
              'venue': 'Example Hall',
              'address': '123 Example Street',
              'start_at': '2026-10-07T01:00:00Z',
              'ticket_url': 'https://example.com/tickets/1',
              'map_url': 'https://example.com/map/1',
              'set_list': {'id': 'list-1', 'name': 'Example Set List'},
            },
          };
        }
        return null;
      });
      // A computer calls the native backend; the lookup cache answers it.
      await tester.runAsync(() async {
        await PlatformBridge.clearTrackCache();
        await PlatformBridge.getProviderMetadata(
          'example.metadata',
          'concert',
          'desktop',
        );
      });
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await tester.pumpWidget(
        app(
          ConcertDetailScreen(
            artistName: 'Example Artist',
            providerId: 'example.metadata',
            concert: event('desktop'),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      // The page follows the app's light theme instead of a dark cover wash.
      expect(
        Theme.of(tester.element(find.text('Example Artist').last)).brightness,
        Brightness.light,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).gradient != null,
        ),
        findsNothing,
      );
      expect(find.text('Example Hall'), findsOneWidget);
      expect(find.text('123 Example Street'), findsOneWidget);
      expect(find.text('Get Tickets'), findsOneWidget);
      expect(find.text('Set List'), findsOneWidget);
      expect(find.text('Example Set List'), findsOneWidget);
      // A computer has no calendar for the app to add to.
      expect(findByTooltip('Add to Calendar'), findsNothing);
      expect(findByTooltip('Open Maps'), findsOneWidget);
      expect(findByTooltip('Share'), findsOneWidget);
      // Only the play glyph sits tight to its label in the inverse pill.
      final ticketIcon = find.descendant(
        of: find.ancestor(
          of: find.text('Get Tickets'),
          matching: find.byType(Row),
        ),
        matching: find.byType(Icon),
      );
      expect(
        tester.getTopLeft(find.text('Get Tickets')).dx -
            tester.getTopRight(ticketIcon.first).dx,
        6,
      );
      final title = tester.widget<Text>(find.text('Example Set List'));
      expect(title.style?.fontSize, 13);
      expect(find.text('Oct'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'optional fields and unsafe links cannot create bogus detail actions',
    () {
      final detail = ConcertDetail.fromJson({
        'ticket_url': 'javascript:alert(1)',
        'map_url': 'file:///private',
        'set_list': <Object?>[],
        'start_at': 'bad date',
        'artist_name': 42,
      });
      expect(detail.ticketUrl, isNull);
      expect(detail.mapUrl, isNull);
      expect(detail.start, isNull);
      expect(detail.setListId, isNull);
      expect(detail.artistName, isNull);
    },
  );

  for (final (label, size, computer) in [
    ('phone', const Size(390, 1000), false),
    ('tablet', const Size(1000, 900), false),
    ('computer', const Size(1200, 900), true),
  ]) {
    testWidgets('a Material $label frosts the bar and, from 840, sets the '
        'facts beside the header', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        tester.view.reset();
      });
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method != 'getProviderMetadata') return null;
        return {
          'concert': {
            'venue': 'Example Hall',
            'address': '123 Example Street',
            'start_at': '2026-10-07T01:00:00Z',
            'set_list': {'id': 'list-1', 'name': 'Example Set List'},
          },
        };
      });
      // The lookup cache would otherwise wait in an earlier test's zone. A
      // computer calls the native backend, so the cache answers it there.
      await tester.runAsync(() async {
        await PlatformBridge.clearTrackCache();
        await PlatformBridge.getProviderMetadata(
          'example.metadata',
          'concert',
          'wide-$label',
        );
      });
      debugDesktopPlatformOverride = computer ? true : null;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ConcertDetailScreen(
              artistName: 'Example Artist',
              providerId: 'example.metadata',
              concert: event('wide-$label'),
            ),
          ),
        ),
      );
      // The cached answer comes back outside the test's fake clock.
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.pumpAndSettle();
      expect(find.byType(FrostedBarSpace), findsOneWidget);
      final artist = tester.getRect(find.text('Example Artist'));
      final venue = tester.getRect(find.text('Example Hall'));
      final list = tester.getRect(find.text('Example Set List'));
      if (label == 'phone') {
        expect(venue.top, greaterThan(artist.bottom));
      } else {
        // The facts and the set list start at the photo's height, beside
        // the header.
        expect(artist.right, lessThan(size.width / 2));
        expect(venue.left, greaterThan(size.width / 2));
        expect(venue.top, lessThan(artist.top));
        expect(list.left, greaterThan(size.width / 2));
      }
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('a Material tablet keeps the failure row on the facts group\'s '
      'edges', (tester) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method != 'getProviderMetadata') return null;
      throw PlatformException(code: 'offline');
    });
    await tester.runAsync(PlatformBridge.clearTrackCache);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ConcertDetailScreen(
            artistName: 'Example Artist',
            providerId: 'example.metadata',
            concert: event('failed-edges'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The tonal row has no margin of its own, so it lines up with the
    // connected rows above it; a margin on it would pull it inside.
    final facts = tester.getRect(
      find
          .ancestor(
            of: find.text('Example Hall').last,
            matching: find.byType(Material),
          )
          .first,
    );
    final row = tester.getRect(
      find
          .descendant(
            of: find.byType(ErrorCard),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(row.top, greaterThan(facts.bottom));
    expect((row.left, row.right), (facts.left, facts.right));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  for (final (width, stacked) in [(277.0, true), (600.0, false)]) {
    testWidgets('a ${width.round()} dp Mornye phone sets the concert actions '
        '${stacked ? 'one over the other' : 'side by side'}', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method != 'getProviderMetadata') return null;
        return {
          'concert': {
            'start_at': '2026-10-07T01:00:00Z',
            'ticket_url': 'https://example.com/tickets/1',
            'set_list': {'id': 'list-1', 'name': 'Example Set List'},
          },
        };
      });
      await PlatformBridge.clearTrackCache();
      await tester.pumpWidget(
        app(
          ConcertDetailScreen(
            artistName: 'Example Artist',
            providerId: 'example.metadata',
            concert: event('mornye-actions-${width.round()}'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tickets = tester.getRect(find.text('Get Tickets'));
      final setList = tester.getRect(find.text('Set List'));
      if (stacked) {
        expect(setList.top, greaterThan(tickets.bottom));
      } else {
        expect(setList.center.dy, closeTo(tickets.center.dy, 1));
      }
      // Each label on one line.
      expect(tickets.height, setList.height);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('a narrow Material phone sets the concert actions one over '
      'the other', (tester) async {
    tester.view.physicalSize = const Size(277, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method != 'getProviderMetadata') return null;
      return {
        'concert': {
          'start_at': '2026-10-07T01:00:00Z',
          'ticket_url': 'https://example.com/tickets/1',
          'set_list': {'id': 'list-1', 'name': 'Example Set List'},
        },
      };
    });
    await PlatformBridge.clearTrackCache();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ConcertDetailScreen(
            artistName: 'Example Artist',
            providerId: 'example.metadata',
            concert: event('narrow-actions'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tickets = tester.getRect(find.text('Get Tickets'));
    final setList = tester.getRect(find.text('Set List'));
    expect(setList.top, greaterThan(tickets.bottom));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });
}
