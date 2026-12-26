import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/settings_places_root.dart';
import 'package:mornye/screens/settings/places/settings_profile_card.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_goals.dart';
import 'package:mornye/screens/settings/profile/profile_page.dart';
import 'package:mornye/screens/settings/profile/profile_stage.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

class _Cache extends CacheOverviewNotifier {
  @override
  Future<void> ensure() async {}
}

class _Profile extends UserProfileNotifier {
  @override
  UserProfile build() => const UserProfile(name: 'Listener', shape: 'clover');
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

/// Enough history for all six faces and a full crowd. No files, audio,
/// accounts, network lookups or wall-clock data enter the fixture.
ProfileOverview _overview() {
  const minute = Duration.millisecondsPerMinute;
  final now = DateTime(2026, 11, 21);
  final summary = ListeningSummary(
    milliseconds: 8000 * minute,
    plays: 8015,
    tracks: [
      for (var i = 0; i < 8000; i++)
        ListeningTotal(
          ListeningTrack(
            key: 'track-$i',
            title: 'Track $i',
            artist: 'Artist ${i % 16}',
            album: 'Record ${i ~/ 10}',
          ),
          minute,
          i < 5 ? 6 - i : 1,
        ),
    ],
    artists: {for (var i = 0; i < 16; i++) 'Artist $i': 500 * minute},
    days: {for (var i = 10; i < 20; i++) '2026-11-$i': 800 * minute},
  );
  final history = ListeningRewind.compute(
    range: ListeningRewindRange(
      start: DateTime(2026, 11),
      end: now,
      previousStart: DateTime(2026, 10),
      previousEnd: DateTime(2026, 11),
    ),
    summary: summary,
    previousMilliseconds: 0,
    newArtistNames: const {},
  );
  return ProfileOverview(
    allTime: history,
    month: history,
    habits: ProfileHabits.of(summary.days, now),
    genres: const [
      (name: 'Jazz', milliseconds: 5000 * minute),
      (name: 'Folk', milliseconds: 3000 * minute),
    ],
    genreMilliseconds: summary.milliseconds,
    sound: const ProfileSound(
      decades: [
        (decade: 1990, milliseconds: 2000 * minute),
        (decade: 2010, milliseconds: 6000 * minute),
      ],
      decadeMilliseconds: 8000 * minute,
      quality: {ProfileQuality.lossless: 8000 * minute},
      qualityMilliseconds: 8000 * minute,
      formats: [(name: 'FLAC', milliseconds: 8000 * minute)],
    ),
  );
}

void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  const requested = String.fromEnvironment(
    'MORNYE_MOTION_TIERS',
    defaultValue: 'flagship',
  );
  for (final name in requested.split(',')) {
    final tier = MaterialMotionTier.values.byName(name);
    testWidgets('Material profile on a phone ($name)', (tester) async {
      final probe = PerformanceProbe(binding, tester, suite: 'profile_$name');
      SharedPreferences.setMockInitialValues({});
      final overview = _overview();
      Completer<ProfileOverview>? pending;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            userProfileProvider.overrideWith(_Profile.new),
            settingsLinkInUseProvider.overrideWithValue(false),
            pictureFactsProvider.overrideWithValue(const PictureFacts()),
            cacheOverviewProvider.overrideWith(_Cache.new),
            profileOverviewProvider.overrideWith(
              (ref) async => pending == null ? overview : await pending!.future,
            ),
            profileRhythmProvider.overrideWith(
              (ref) async => ProfileRhythm(
                hours: List.generate(24, (hour) => 25 - hour),
                playedThrough: 324,
              ),
            ),
            listeningRewindPeriodsProvider.overrideWith(
              (ref) async => [ListeningRewindPeriod.year],
            ),
            libraryCountsProvider.overrideWith(
              (ref, request) async => const QueueLibraryCounts(
                allTrackCount: 8000,
                albumCount: 800,
                singleTrackCount: 0,
              ),
            ),
            downloadHistoryProvider.overrideWith(_History.new),
            libraryCollectionsProvider.overrideWith(_Collections.new),
            libraryBrowsePageLoaderProvider.overrideWithValue(
              (request) async => const LibraryBrowsePage([]),
            ),
            libraryArtistPictureProvider.overrideWith(
              (ref, artist) async => null,
            ),
            shownSongsInLibraryProvider.overrideWith((ref, shown) async => []),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) =>
                MaterialMotionScope(tier: tier, child: child!),
            home: const Scaffold(body: SafeArea(child: SettingsPlacesRoot())),
          ),
        ),
      );
      await probe.wait(const Duration(milliseconds: 1500));
      final stage = find.byType(ProfileStage);
      List<ProfileFace> faces() =>
          tester.widget<ProfileStage>(stage).motion.ring.figures.faces;

      Future<void> open() async {
        await tester.tap(find.byTooltip('Profile'));
        await probe.wait(const Duration(milliseconds: 1400));
        expect(stage, findsOneWidget);
        expect(faces(), pending == null ? ProfileFace.values : isEmpty);
      }

      Future<void> close() async {
        Navigator.of(tester.element(stage)).pop();
        await probe.wait(const Duration(milliseconds: 950));
        expect(stage, findsNothing);
      }

      if (const bool.fromEnvironment('MORNYE_PROFILE_PHASES')) {
        // Release the same history only after the entrance has finished.
        // This separates route work from building and animating the charts.
        Future<void> waitForHistory() async {
          pending = Completer<ProfileOverview>();
          await open();
        }

        Future<void> showHistory() async {
          pending!.complete(overview);
          pending = null;
          await probe.wait(const Duration(milliseconds: 1450));
          expect(faces(), ProfileFace.values);
        }

        await probe.measure(
          'profile_entrance',
          waitForHistory,
          afterRun: () async {
            await showHistory();
            await close();
          },
        );
        await probe.measure(
          'profile_history',
          showHistory,
          beforeRun: waitForHistory,
          afterRun: close,
        );
        await probe.measure('profile_exit', close, beforeRun: open);
        await tester.pumpWidget(const SizedBox.shrink());
        await probe.finish(metadata: {'tier': name, 'tracks': 8000});
        return;
      }
      await probe.measure('profile_open_close', () async {
        await open();
        await close();
      });
      await open();
      await probe.wait(const Duration(milliseconds: 1000));
      await probe.measure(
        'profile_idle',
        () => probe.wait(const Duration(milliseconds: 1300)),
        allowIdle: true,
      );
      final motion = tester.widget<ProfileStage>(stage).motion;
      await probe.measure('profile_face', () async {
        final face = motion.ring.face == ProfileFace.day
            ? ProfileFace.genres
            : ProfileFace.day;
        motion.look((ring) => ring.show(face));
        await probe.wait(const Duration(milliseconds: 1450));
        expect(motion.ring.face, face);
      });
      final scroll = Scrollable.of(
        tester.element(find.byType(ProfileGoals)),
      ).position;
      expect(scroll.maxScrollExtent, greaterThan(0));
      await probe.measure('profile_scroll', () async {
        for (final destination in [scroll.maxScrollExtent, 0.0]) {
          await scroll.animateTo(
            destination,
            duration: const Duration(milliseconds: 950),
            curve: Curves.linear,
          );
        }
      });
      // Exercise the actual hit target on Android after the timed runs. A
      // fixed delay could tap an already closed profile on a slow device.
      final returns = <double>[];
      if (const bool.fromEnvironment('MORNYE_PROFILE_RETAP') &&
          tier.atLeast(MaterialMotionTier.mid)) {
        final page = find.byType(ProfilePage);
        for (final fraction in [.2, .04]) {
          final old = tester.widget<ProfilePage>(page).route!;
          old.navigator!.pop();
          final clock = Stopwatch()..start();
          while (old.opening.value > fraction) {
            await binding.endOfFrame.timeout(const Duration(seconds: 2));
            expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
          }
          expect(old.opening.value, greaterThan(0));
          returns.add(old.opening.value);
          await tester.tap(find.byType(SettingsProfileCard));
          await probe.wait(const Duration(milliseconds: 1100));
          expect(page, findsOneWidget);
          final next = tester.widget<ProfilePage>(page).route!;
          expect(next.isCurrent, isTrue);
          expect(next.resume?.opening, closeTo(returns.last, .001));
          expect(next.opening.value, 1);
        }
        await close();
        final card = find.byType(SettingsProfileCard).hitTestable();
        expect(tester.widget<SettingsProfileCard>(card).hidden, isFalse);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish(
        metadata: {
          'tier': name,
          'tracks': 8000,
          if (returns.isNotEmpty) 'reopened_at': returns,
        },
      );
    });
  }
}
