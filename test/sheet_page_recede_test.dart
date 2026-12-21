import 'dart:async' show unawaited;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart' show RenderTransform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _page = Key('page');
const _pushed = Key('pushed');
const _inner = Key('inner');

/// A phone: 392.7 by 850.9 logical pixels.
const _phone = Size(1080, 2340);
const _ratio = 2.75;

late BuildContext _home;

class _Controller implements MusicPlayerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

Future<void> _pumpShell(
  WidgetTester tester, {
  Size size = _phone,
  bool still = false,
  bool nested = false,
  bool live = false,
  FilterQuality? filter,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  Widget page(Key key) => Builder(
    builder: (context) {
      _home = context;
      return SizedBox.expand(
        key: key,
        child: const ColoredBox(color: Colors.teal),
      );
    },
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) =>
              Stream.value(const MediaItem(id: 'a', title: 'Song')),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState()),
        ),
        musicPlayerControllerProvider.overrideWithValue(_Controller()),
        systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
        systemVolumeWriterProvider.overrideWithValue((value) async {}),
        playerCollectionTrackProvider.overrideWith(
          (ref, item) async => Track(
            id: item.id,
            name: item.title,
            artistName: '',
            albumName: '',
            duration: 0,
            source: 'local',
          ),
        ),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        playQueueProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        // The shell recedes as under the player; a tab pushes inside it.
        home: PlayerUnderlay(
          enabled: !live,
          motionFilterQuality: filter,
          child: Stack(
            children: [
              SizedBox.expand(key: _page),
              if (nested)
                Navigator(
                  onGenerateRoute: (_) =>
                      SteadyPageRoute<void>(builder: (_) => page(_inner)),
                )
              else
                page(const Key('home')),
            ],
          ),
        ),
      ),
    ),
  );
}

/// How much smaller [key]'s box is drawn than laid out: 0 at rest.
double _depth(WidgetTester tester, Key key) =>
    _depthOf(tester, find.byKey(key, skipOffstage: false));

double _depthOf(WidgetTester tester, Finder finder) =>
    1 - tester.getRect(finder).width / tester.getSize(finder).width;

Future<void> _show(BuildContext context, double share) =>
    showAppModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SizedBox(
        width: double.infinity,
        height: MediaQuery.sizeOf(context).height * share,
      ),
    );

Future<void> _open(WidgetTester tester, double share) async {
  unawaited(_show(_home, share));
  await tester.pumpAndSettle();
}

Future<void> _pumpFor(WidgetTester tester, int milliseconds) async {
  while (milliseconds > 0) {
    final step = milliseconds.clamp(1, 16);
    await tester.pump(Duration(milliseconds: step));
    milliseconds -= step;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final filter in [null, FilterQuality.low]) {
    testWidgets(
      'a moving sheet scales the live shell at its chosen quality ($filter)',
      (tester) async {
        await _pumpShell(tester, live: true, filter: filter);
        final shell = tester.renderObject<RenderTransform>(
          find.byType(PlayerUnderlay),
        );
        Future<void> check(double share, {required bool recedes}) async {
          final done = _show(_home, share);
          await tester.pump();
          await _pumpFor(tester, 72);
          expect(_depth(tester, _page) > 0, recedes);
          expect(shell.filterQuality, recedes ? filter : null);
          await tester.pumpAndSettle();
          expect(shell.filterQuality, isNull);
          expect(_depth(tester, _page) > 0, recedes);
          Navigator.of(_home).pop();
          await tester.pump();
          await _pumpFor(tester, 48);
          expect(shell.filterQuality, recedes ? filter : null);
          await tester.pumpAndSettle();
          await done;
          expect(shell.filterQuality, isNull);
          expect(_depth(tester, _page), 0);
        }

        await check(0.7, recedes: true);
        await check(0.15, recedes: false);
      },
    );
  }

  testWidgets('under a sheet from the full player the player recedes', (
    tester,
  ) async {
    const backend = MethodChannel('com.zarz.mornye/backend');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backend,
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backend,
        null,
      ),
    );
    await _pumpShell(tester);
    unawaited(
      Navigator.of(
        _home,
        rootNavigator: true,
      ).push(NowPlayingRoute(child: const NowPlayingScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final player = find.descendant(
      of: find.byType(NowPlayingScreen),
      matching: find.byType(Scaffold),
    );
    _home = tester.element(player.first);
    unawaited(_show(_home, 0.95));
    await tester.pump();
    await _pumpFor(tester, 1000);
    expect(_depthOf(tester, player.first), closeTo(0.06, 0.001));
    // The sheet moves the player, not the shell under it.
    expect(_depth(tester, _page), 0);
    Navigator.of(_home).pop();
    await tester.pump();
    await _pumpFor(tester, 1000);
    expect(_depthOf(tester, player.first), 0);
  });
  testWidgets('a taller sheet makes the page under it recede further', (
    tester,
  ) async {
    await _pumpShell(tester);
    final depths = <double>[];
    for (final share in [0.15, 0.3, 0.55, 0.95]) {
      await _open(tester, share);
      depths.add(_depth(tester, _page));
      Navigator.of(_home).pop();
      await tester.pumpAndSettle();
      expect(_depth(tester, _page), 0, reason: 'back at rest after $share');
    }
    // None below a fifth of the screen, all of it from nine tenths up.
    expect(depths[0], 0);
    expect(depths[1], closeTo(0.06 / 7, 0.001));
    expect(depths[2], closeTo(0.03, 0.001));
    expect(depths[3], closeTo(0.06, 0.001));
  });

  testWidgets('a slow first frame does not skip the sheet opening', (
    tester,
  ) async {
    await _pumpShell(tester);
    final sheet = find.byType(BottomSheet);
    Future<double> firstTop(Duration elapsed) async {
      unawaited(_show(_home, 0.9));
      await tester.pump();
      await tester.pump(elapsed);
      final top = tester.getTopLeft(sheet).dy;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(sheet).dy, lessThan(top));
      Navigator.of(_home).pop();
      await tester.pumpAndSettle();
      return top;
    }

    // One frame on the test display at 60 Hz.
    final normal = await firstTop(const Duration(microseconds: 16667));
    expect(normal, lessThan(_phone.height / _ratio));
    final late = await firstTop(const Duration(milliseconds: 120));
    expect(late, closeTo(normal, 0.01));
  });

  testWidgets('the depth follows the sheet opening, a drag and leaving', (
    tester,
  ) async {
    await _pumpShell(tester);
    unawaited(_show(_home, 0.9));
    await tester.pump();
    await _pumpFor(tester, 120);
    final opening = _depth(tester, _page);
    expect(opening, greaterThan(0.005));
    expect(opening, lessThan(0.055));
    await tester.pumpAndSettle();
    expect(_depth(tester, _page), closeTo(0.06, 0.001));

    // Half way down under the finger, half the depth.
    final sheet = find.byType(BottomSheet);
    final height = tester.getSize(sheet).height;
    final gesture = await tester.startGesture(tester.getCenter(sheet));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, height / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final screen = _phone.height / _ratio;
    final shown = (screen - tester.getTopLeft(sheet).dy) / height;
    expect(shown, inInclusiveRange(0.4, 0.6));
    expect(_depth(tester, _page), closeTo(0.06 * shown, 0.001));
    await gesture.moveBy(Offset(0, -height / 2));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_depth(tester, _page), closeTo(0.06, 0.001));
    await gesture.up();
    await tester.pumpAndSettle();

    Navigator.of(_home).pop();
    await tester.pump();
    await _pumpFor(tester, 80);
    final leaving = _depth(tester, _page);
    expect(leaving, greaterThan(0));
    expect(leaving, lessThan(0.06));
    await tester.pumpAndSettle();
    expect(_depth(tester, _page), 0);
  });

  testWidgets('nothing recedes with reduced motion', (tester) async {
    for (final still in [false, true]) {
      await _pumpShell(tester, still: still);
      await _open(tester, 0.95);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_depth(tester, _page), still ? 0 : greaterThan(0.05));
      Navigator.of(_home).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('nothing recedes on a tablet', (tester) async {
    for (final size in [_phone, const Size(2200, 3000)]) {
      await _pumpShell(tester, size: size);
      await _open(tester, 0.95);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_depth(tester, _page), size == _phone ? greaterThan(0.05) : 0);
      Navigator.of(_home).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a page pushed over the shell recedes, not the shell', (
    tester,
  ) async {
    await _pumpShell(tester);
    Navigator.of(_home).push(
      SteadyPageRoute<void>(
        builder: (context) {
          _home = context;
          return const Scaffold(body: SizedBox.expand(key: _pushed));
        },
      ),
    );
    await tester.pumpAndSettle();
    await _open(tester, 0.95);
    expect(_depth(tester, _pushed), closeTo(0.06, 0.001));
    expect(_depth(tester, _page), 0);
    Navigator.of(_home).pop();
    await tester.pumpAndSettle();
    expect(_depth(tester, _pushed), 0);
  });

  testWidgets('a page inside the shell recedes with the whole shell', (
    tester,
  ) async {
    await _pumpShell(tester, nested: true);
    await _open(tester, 0.95);
    expect(_depth(tester, _page), closeTo(0.06, 0.001));
    // Drawn once smaller, not twice.
    expect(_depth(tester, _inner), closeTo(0.06, 0.001));
  });

  testWidgets('a sheet over a sheet leaves the page at the lower one', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _open(tester, 0.55);
    final lower = _depth(tester, _page);
    expect(lower, closeTo(0.03, 0.001));
    final sheet = tester.element(find.byType(BottomSheet));
    unawaited(_show(sheet, 0.95));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNWidgets(2));
    expect(_depth(tester, _page), lower);
  });
}
