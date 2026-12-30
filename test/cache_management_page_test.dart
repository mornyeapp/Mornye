import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/cache_management_page.dart';
import 'package:mornye/services/cache_maintenance_service.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/explore_cache_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_library.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _pathProvider = MethodChannel('plugins.flutter.io/path_provider');

class _History extends DownloadHistoryNotifier {
  _History(this.orphaned);

  final int orphaned;

  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<int> cleanupOrphanedDownloads() async => orphaned;
}

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();

  @override
  Future<int> cleanupMissingFiles({String? iosBookmark}) async => 0;
}

const _measured = CacheOverview(
  appCacheStats: DirectoryStats(fileCount: 2, totalSizeBytes: 1500),
  tempIsSameAsAppCache: true,
  coverStats: CacheStats(fileCount: 1, totalSizeBytes: 900),
  motionStats: DirectoryStats(fileCount: 1, totalSizeBytes: 4096),
  libraryCoverStats: DirectoryStats(fileCount: 1, totalSizeBytes: 700),
  audioAnalysisStats: DirectoryStats(fileCount: 1, totalSizeBytes: 300),
  exploreCacheBytes: 90,
  hasExploreCache: true,
  trackCacheEntries: 12,
);

/// Measures only when told to.
class _Overview extends CacheOverviewNotifier {
  _Overview(this.known);

  final CacheOverview? known;
  final measured = Completer<CacheOverview>();

  @override
  CacheOverview? build() => known;

  @override
  Future<CacheOverview> measure() async => state = await measured.future;
}

Future<void> _write(String path, int bytes) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(List.filled(bytes, 0));
}

void main() {
  late Directory root;
  late Map<String, String> dirs;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cache_page_test');
    dirs = {
      'getApplicationCacheDirectory': '${root.path}/cache',
      'getTemporaryDirectory': '${root.path}/tmp',
      'getApplicationSupportDirectory': '${root.path}/support',
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          _pathProvider,
          (call) async => dirs[call.method],
        );
    SharedPreferences.setMockInitialValues({});
    await _write('${root.path}/cache/a.bin', 1000);
    await _write('${root.path}/cache/nested/b.bin', 500);
    await _write('${root.path}/tmp/c.bin', 2048);
    await _write('${root.path}/support/audio_analysis_cache/d.bin', 300);
    await _write('${root.path}/support/motion_artwork/e.mp4', 4096);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProvider, null);
    await root.delete(recursive: true);
  });

  testWidgets('Settings entry and Storage share the same active scan', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sizes = container.read(cacheOverviewProvider.notifier);
    var scans = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProvider, (call) async {
          if (call.method == 'getApplicationCacheDirectory') scans++;
          return dirs[call.method];
        });
    await tester.runAsync(() async {
      final warm = sizes.ensure();
      final results = await Future.wait([sizes.measure(), sizes.measure()]);
      await warm;
      await sizes.ensure();
      expect(scans, 1);
      expect(results[0].appCacheStats.totalSizeBytes, 1500);
      expect(results[0], same(results[1]));
      expect(container.read(cacheOverviewProvider), same(results[0]));

      // A later deliberate refresh must still go back to disk.
      await _write('${root.path}/cache/new.bin', 37);
      final next = await sizes.measure();
      expect(next.appCacheStats.totalSizeBytes, 1537);
      expect(scans, 2);
    });
  });

  for (final disappeared in [false, true]) {
    testWidgets('clearing during a scan publishes only the fresh size '
        '(old directory gone: $disappeared)', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sizes = container.read(cacheOverviewProvider.notifier);
      final published = <int>[];
      container.listen(cacheOverviewProvider, (_, value) {
        if (value != null) published.add(value.appCacheStats.totalSizeBytes);
      });
      await tester.runAsync(() async {
        final started = Completer<void>();
        final release = Completer<void>();
        var attempts = 0;
        await _write('${root.path}/after/new.bin', 37);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_pathProvider, (call) async {
              if (call.method != 'getApplicationCacheDirectory') {
                return dirs[call.method];
              }
              if (++attempts > 1) return '${root.path}/after';
              started.complete();
              await release.future;
              return disappeared ? null : dirs[call.method];
            });
        final first = sizes.measure();
        await started.future;
        sizes.filesChanged();
        final next = sizes.measure();
        release.complete();
        expect((await first).appCacheStats.totalSizeBytes, 37);
        expect(await first, same(await next));
        expect(attempts, 2);
        expect(published, [37]);
      });
    });
  }

  testWidgets('a scan can finish after the last reader leaves', (tester) async {
    final container = ProviderContainer();
    final sizes = container.read(cacheOverviewProvider.notifier);
    await tester.runAsync(() async {
      final reading = sizes.measure();
      container.dispose();
      expect((await reading).appCacheStats.totalSizeBytes, 1500);
    });
  });

  for (final mornye in [false, true]) {
    testWidgets('sizes measured before stand from the first frame '
        '(Mornye: $mornye)', (tester) async {
      for (final known in [true, false]) {
        final overview = _Overview(known ? _measured : null);
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(known),
            overrides: [cacheOverviewProvider.overrideWith(() => overview)],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const CacheManagementPage(),
            ),
          ),
        );
        final spinner = find.byType(AppLoadingIndicator);
        expect(find.byType(SettingsItem), known ? findsWidgets : findsNothing);
        expect(spinner, known ? findsNothing : findsOneWidget);

        overview.measured.complete(_measured);
        await tester.pump();
        await tester.pump();
        expect(find.byType(SettingsItem), findsWidgets);
        final fade = tester.widget<SliverFadeTransition>(
          find
              .descendant(
                of: find.byType(LoadedSliverFadeIn),
                matching: find.byType(SliverFadeTransition),
              )
              .last,
        );
        expect(fade.opacity.value, known ? 1 : lessThan(0.5));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('cache rows show sizes and confirm before clearing '
        '(Mornye: $mornye)', (tester) async {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const CacheManagementPage(),
            ),
          ),
        );
        for (var i = 0; i < 50; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
          if (find.byType(SettingsItem).evaluate().isNotEmpty) break;
        }
      });
      await tester.pump();

      final l10n = tester.element(find.byType(CacheManagementPage)).l10n;
      String sized(int bytes, int files) =>
          l10n.cacheSizeWithFiles(formatBytes(bytes), files);
      final all = tester
          .widgetList<SettingsItem>(find.byType(SettingsItem))
          .toList();
      // A phone opens on the total, then Clear all as a red row.
      final clearAll = all.first;
      final rows = all.skip(1).toList();
      final error = Theme.of(
        tester.element(find.byType(CacheManagementPage)),
      ).colorScheme.error;
      expect(
        (clearAll.title, clearAll.titleColor),
        (l10n.cacheClearAll, error),
      );
      if (!mornye) {
        expect(
          (
            clearAll.icon,
            clearAll.title,
            clearAll.subtitle,
            clearAll.showChevron,
          ),
          (
            Icons.delete_sweep_outlined,
            l10n.cacheClearAll,
            l10n.cacheSummarySubtitle,
            false,
          ),
        );
        expect(clearAll.iconColor, error);
      }
      expect(
        [
          for (final row in rows)
            (row.icon, row.title, row.subtitle, row.showDivider),
        ],
        [
          (
            Icons.folder_outlined,
            l10n.cacheAppDirectory,
            '${l10n.cacheAppDirectoryDesc}\n${sized(1500, 2)}',
            true,
          ),
          (
            Icons.timer_outlined,
            l10n.cacheTempDirectory,
            '${l10n.cacheTempDirectoryDesc}\n${sized(2048, 1)}',
            true,
          ),
          (
            Icons.image_outlined,
            l10n.cacheCoverImage,
            '${l10n.cacheCoverImageDesc}\n${l10n.cacheNoData}',
            true,
          ),
          (
            Icons.library_music_outlined,
            l10n.cacheLibraryCover,
            '${l10n.cacheLibraryCoverDesc}\n${l10n.cacheNoData}',
            true,
          ),
          (
            Icons.graphic_eq_outlined,
            l10n.cacheAudioAnalysis,
            '${l10n.cacheAudioAnalysisDesc}\n${sized(300, 1)}',
            true,
          ),
          (
            Icons.video_library_outlined,
            l10n.cacheMotionArtwork,
            '${l10n.cacheMotionArtworkDesc}\n${formatBytes(4096)}',
            true,
          ),
          (
            Icons.explore_outlined,
            l10n.cacheExploreFeed,
            '${l10n.cacheExploreFeedDesc}\n${l10n.cacheNoData}',
            true,
          ),
          (
            Icons.memory_outlined,
            l10n.cacheTrackLookup,
            '${l10n.cacheTrackLookupDesc}\n${l10n.cacheNoData}',
            false,
          ),
          (
            Icons.image_search_outlined,
            l10n.cacheRepairArtwork,
            l10n.cacheRepairArtworkDesc,
            true,
          ),
          (
            Icons.cleaning_services_outlined,
            l10n.cacheCleanupUnused,
            // One line: the row once repeated itself in other words.
            l10n.cacheCleanupUnusedDesc,
            false,
          ),
        ],
      );
      for (final row in rows) {
        if (row.title == l10n.cacheRepairArtwork) continue;
        expect(row.trailing, isA<ExpressiveButton>(), reason: row.title);
      }
      await tester.tap(find.text(l10n.cacheRepairArtwork));
      await tester.pumpAndSettle();
      AppDialogAction action(String label) =>
          tester.widget(find.widgetWithText(AppDialogAction, label));
      expect(action(l10n.cacheRepairArtworkLocal).filled, isTrue);
      // Material sets the two choices apart, says what each reads, and
      // leaves Cancel the only bare label. Mornye keeps the plain alert.
      expect(action(l10n.cacheRepairArtworkCsv).outlined, !mornye);
      expect(action(l10n.dialogCancel).outlined, isFalse);
      expect(action(l10n.dialogCancel).filled, isFalse);
      for (final hint in [
        l10n.cacheRepairArtworkLocalHint,
        l10n.cacheRepairArtworkCsvHint,
      ]) {
        expect(
          find.textContaining(hint, findRichText: true),
          mornye ? findsNothing : findsOneWidget,
          reason: hint,
        );
      }
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text(l10n.cacheRepairArtworkDesc),
        ),
        mornye ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text(l10n.dialogCancel));
      await tester.pumpAndSettle();
      // The total counts every sized row, audio analysis and motion included.
      const total = 1500 + 2048 + 300 + 4096;
      if (mornye) {
        expect(
          find.text(l10n.cacheEstimatedTotal(formatBytes(total))),
          findsOneWidget,
        );
        expect(find.byType(StorageShareBar), findsNothing);
        expect(find.byType(StorageShareLine), findsNothing);
      } else {
        // The phone shows the size alone and reads the sentence aloud.
        expect(find.text(formatBytes(total)), findsOneWidget);
        expect(
          find.bySemanticsLabel(l10n.cacheEstimatedTotal(formatBytes(total))),
          findsOneWidget,
        );
        // One bar split by kind in row order, and each sized row its share.
        final bar = tester.widget<StorageShareBar>(
          find.byType(StorageShareBar),
        );
        expect(bar.shares, [
          1500 / total,
          2048 / total,
          0,
          0,
          300 / total,
          4096 / total,
          0,
          0,
        ]);
        expect(
          [
            for (final line in tester.widgetList<StorageShareLine>(
              find.byType(StorageShareLine),
            ))
              (line.index, line.share),
          ],
          [
            (0, 1500 / total),
            (1, 2048 / total),
            (4, 300 / total),
            (5, 4096 / total),
          ],
        );
      }
      // A phone refreshes from the header alone.
      expect(find.text(l10n.cacheRefreshStats), findsNothing);
      expect(findByTooltip(l10n.cacheRefresh), findsOneWidget);

      // Clear all says it keeps the motion covers, which it does not clear.
      await tester.tap(find.text(l10n.cacheClearAll));
      await tester.pumpAndSettle();
      expect(
        (tester.widget<AppAlertDialog>(find.byType(AppAlertDialog)).content!
                as Text)
            .data,
        l10n.cacheClearAllExceptMotionMessage,
      );
      await tester.tap(find.text(l10n.dialogCancel));
      await tester.pumpAndSettle();

      // A row's clear button names that cache in the confirm dialog, and
      // cancelling clears nothing.
      final coverRow = find.byWidget(rows[2]);
      await tester.tap(
        find.descendant(of: coverRow, matching: find.byType(ExpressiveButton)),
      );
      await tester.pumpAndSettle();
      final dialog = tester.widget<AppAlertDialog>(find.byType(AppAlertDialog));
      expect((dialog.title! as Text).data, l10n.cacheClearConfirmTitle);
      expect(
        (dialog.content! as Text).data,
        l10n.cacheClearConfirmMessage(l10n.cacheCoverImage),
      );
      await tester.tap(find.text(l10n.dialogCancel));
      await tester.pumpAndSettle();
      expect(find.byType(AppAlertDialog), findsNothing);
      expect(File('${root.path}/cache/a.bin').existsSync(), isTrue);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('unrelated_setting', true);
      await tester.runAsync(
        () => ExploreCacheStore(prefs).write('{"sections":[]}'),
      );
      final exploreFile = File(
        '${root.path}/support/preference_blobs/explore_feed.json',
      );
      final bytes = await tester.runAsync(exploreFile.length);
      SettingsItem? exploreRow() => tester
          .widgetList<SettingsItem>(find.byType(SettingsItem))
          .where((row) => row.title == l10n.cacheExploreFeed)
          .firstOrNull;
      await tester.runAsync(() async {
        await tester.tap(findByTooltip(l10n.cacheRefresh));
        await tester.pump();
        // A refresh keeps the rows on the page instead of a full spinner.
        expect(find.byType(SettingsItem), findsWidgets);
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
          if (exploreRow()?.subtitle?.contains(
                l10n.cacheSizeOnly(formatBytes(bytes!)),
              ) ==
              true) {
            break;
          }
        }
      });
      expect(
        exploreRow()?.subtitle,
        contains(l10n.cacheSizeOnly(formatBytes(bytes!))),
      );
      await tester.tap(
        find.descendant(
          of: find.byWidget(exploreRow()!),
          matching: find.byType(ExpressiveButton),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text(l10n.dialogClear).hitTestable());
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
          if (!await exploreFile.exists() &&
              exploreRow()?.subtitle?.contains(l10n.cacheNoData) == true) {
            break;
          }
        }
      });
      await tester.pumpAndSettle();
      expect(await tester.runAsync(exploreFile.exists), isFalse);
      expect(prefs.getBool('unrelated_setting'), isTrue);
      expect(prefs.containsKey('explore_home_feed_cache'), isFalse);
      expect(exploreRow()?.subtitle, contains(l10n.cacheNoData));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed first read says so and retries (Mornye: $mornye)', (
      tester,
    ) async {
      var available = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_pathProvider, (call) async {
            // One platform error can affect several paths at once.
            return available ? dirs[call.method] : null;
          });
      Future<void> settle(bool Function() done) => tester.runAsync(() async {
        for (var i = 0; i < 50 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const CacheManagementPage(),
          ),
        ),
      );
      final l10n = tester.element(find.byType(CacheManagementPage)).l10n;
      final retry = find.text(l10n.dialogRetry);
      await settle(() => retry.evaluate().isNotEmpty);
      expect(retry, findsOneWidget);
      expect(find.textContaining("Couldn't read the cache sizes"), findsOne);
      expect(find.byType(SnackBar), findsNothing);

      available = true;
      await tester.tap(retry);
      await settle(() => find.byType(SettingsItem).evaluate().isNotEmpty);
      expect(find.byType(SettingsItem), findsWidgets);
      expect(retry, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('clean up says when there was nothing to clean '
        '(Mornye: $mornye)', (tester) async {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final orphaned in [0, 2]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              downloadHistoryProvider.overrideWith(() => _History(orphaned)),
              localLibraryProvider.overrideWith(_Library.new),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const CacheManagementPage(),
            ),
          ),
        );
        final l10n = tester.element(find.byType(CacheManagementPage)).l10n;
        final message = orphaned == 0
            ? l10n.cacheCleanupNothing
            : l10n.cacheCleanupResult(orphaned, 0);
        await tester.runAsync(() async {
          for (var i = 0; i < 50; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
            if (find.byType(SettingsItem).evaluate().isNotEmpty) break;
          }
          final cleanup = find.byWidgetPredicate(
            (w) => w is SettingsItem && w.title == l10n.cacheCleanupUnused,
          );
          final button = find.descendant(
            of: cleanup,
            matching: find.byType(ExpressiveButton),
          );
          await tester.ensureVisible(button);
          await tester.pump();
          await tester.tap(button);
          for (var i = 0; i < 50; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
            if (find.text(message).evaluate().isNotEmpty) break;
          }
        });
        expect(find.text(message), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('a Clear all search result highlights the Clear all button '
        '(Mornye: $mornye)', (tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const SettingsSearchHighlightScope(
                targetLabel: 'Clear all cache',
                child: CacheManagementPage(),
              ),
            ),
          ),
        );
        for (var i = 0; i < 50; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
          if (find.byType(SettingsItem).evaluate().isNotEmpty) break;
        }
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final highlight = find.byKey(
        const ValueKey('settings-highlight:Clear all cache'),
      );
      expect(highlight, findsOneWidget);
      expect(
        find.descendant(of: highlight, matching: find.text('Clear all cache')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('every cache search result names a row on the page '
        '(Mornye: $mornye)', (tester) async {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const CacheManagementPage(),
            ),
          ),
        );
        for (var i = 0; i < 50; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
          if (find.byType(SettingsItem).evaluate().isNotEmpty) break;
        }
      });
      await tester.pump();
      final l10n = tester.element(find.byType(CacheManagementPage)).l10n;
      final entries = SettingsSearchCatalog(l10n).cache;
      // The offline motion covers were once missing from search.
      expect(
        entries.map((entry) => entry.title),
        contains(l10n.cacheMotionArtwork),
      );
      for (final entry in entries) {
        expect(
          find.byWidgetPredicate(
            (w) =>
                (w is SettingsItem && w.title == entry.targetLabel) ||
                (w is SettingsSearchTarget && w.label == entry.targetLabel),
          ),
          findsWidgets,
          reason: entry.title,
        );
      }
    });
  }

  testWidgets('the desktop form uses push buttons and no summary card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MornyeSettingsForm(child: CacheManagementPage()),
          ),
        ),
      );
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find.byType(SettingsItem).evaluate().isNotEmpty) break;
      }
    });
    await tester.pump();

    final l10n = tester.element(find.byType(CacheManagementPage)).l10n;
    expect(find.byType(ExpressiveButton), findsNothing);
    expect(find.byType(AppActionButton), findsNothing);
    expect(
      find.widgetWithText(SettingsFormPushButton, l10n.cacheClearAll),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(SettingsFormPushButton, l10n.dialogClear),
      findsNWidgets(9),
    );
    expect(find.text(l10n.cacheSummarySubtitle), findsOneWidget);

    await tester.tap(
      find.widgetWithText(SettingsFormPushButton, l10n.cacheClearAll),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.cacheClearAllConfirmTitle), findsOneWidget);
  });
}
