import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/duplicate_review_sheet.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';

import 'support/fixed_settings.dart';

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

/// Fails every delete, as a file the app may not remove does.
class _StuckLeftovers implements SongLeftovers {
  @override
  Future<bool> deleteDuplicate(
    String source,
    Future<bool> Function() verify,
  ) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets('copies that stay say so inside the sheet ($mornye)', (
      tester,
    ) async {
      var loads = 0;
      final again = Completer<List<IsrcDuplicateGroup>>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            localLibraryProvider.overrideWith(_Library.new),
            songLeftoversProvider.overrideWithValue(_StuckLeftovers()),
            duplicateReviewGroupsLoaderProvider.overrideWithValue(
              () => ++loads == 1
                  ? Future.value(_groups(TargetPlatform.linux, count: 2))
                  : again.future,
            ),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => DuplicateReviewSheet.show(context),
                  child: const Text('Review'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep best for all'));
      // The button spins while the question is open.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Deletion is permanent'), findsOneWidget);
      final preview = find.descendant(
        // In Material the question is a page of the sheet.
        of: find.byType(mornye ? AppAlertDialog : SheetQuestionPage),
        matching: find.byType(ListView),
      );
      await tester.drag(preview, const Offset(0, -210));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Keep'), findsWidgets);
      for (final copy in [0, 1]) {
        expect(
          find.descendant(
            of: preview,
            matching: find.textContaining('100% Hits/$copy/Track 0.flac'),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.text('Delete').last);
      // The copies stay while they are read again, and cannot be tapped yet.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(loads, 2);
      expect(find.text('Track 0').hitTestable(), findsOneWidget);
      final keep = find.widgetWithText(ExpressiveButton, 'Keep best').first;
      expect(tester.widget<ExpressiveButton>(keep).onPressed, isNull);
      again.complete(_groups(TargetPlatform.linux, count: 2));
      await tester.pumpAndSettle();
      expect(tester.widget<ExpressiveButton>(keep).onPressed, isNotNull);
      expect(
        find.text('2 copies could not be deleted').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final computer in [true, false]) {
    testWidgets(
      computer
          ? 'a Mornye computer lists copies as plain rows'
          : 'a Mornye phone keeps its grouped cards',
      (tester) async {
        debugDesktopPlatformOverride = computer;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              localLibraryProvider.overrideWith(_Library.new),
              duplicateReviewGroupsLoaderProvider.overrideWithValue(
                () async => _groups(TargetPlatform.macOS, count: 2),
              ),
            ],
            child: MaterialApp(
              theme: MornyeTheme.build(Brightness.light),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => DuplicateReviewSheet.show(context),
                    child: const Text('Review'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Review'));
        await tester.pumpAndSettle();
        final desktop = find.byKey(const ValueKey('duplicate-review-desktop'));
        if (!computer) {
          expect(desktop, findsNothing);
          expect(find.byType(SettingsGroup), findsNWidgets(2));
          return;
        }
        expect(desktop, findsOneWidget);
        expect(find.byType(SettingsGroup), findsNothing);
        expect(find.byType(ExpressiveButton), findsNothing);
        expect(find.byType(AudioQualityBadge), findsNothing);
        final keepAll = tester.widget<DesktopPushButton>(
          find.widgetWithText(DesktopPushButton, 'Keep best for all'),
        );
        expect(keepAll.destructive, isTrue);
        expect(keepAll.accent, isFalse);
        expect(
          tester
              .widget<DesktopPushButton>(
                find.widgetWithText(DesktopPushButton, 'Done'),
              )
              .accent,
          isTrue,
        );
        expect(tester.widget<Text>(find.text('Track 0')).style?.fontSize, 13);
        expect(
          tester.widget<Text>(find.text('16/44.1 FLAC').first).style?.fontSize,
          13,
        );
        // One delete glyph per copy, and a Keep best per song.
        expect(find.byType(DesktopGlyphButton), findsNWidgets(4));
        expect(
          find.widgetWithText(DesktopTextAction, 'Keep best'),
          findsNWidgets(2),
        );

        await tester.tap(find.text('Keep best for all'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('2 songs'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(desktop, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('copies without tags leave no empty badge or lone dot', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          localLibraryProvider.overrideWith(_Library.new),
          duplicateReviewGroupsLoaderProvider.overrideWithValue(
            () async => const [
              IsrcDuplicateGroup(
                isrc: 'ISRC0',
                entries: [
                  IsrcDuplicateEntry(
                    id: 'a',
                    source: 'local',
                    trackName: 'Track',
                    artistName: '',
                    filePath: '/music/a',
                  ),
                  IsrcDuplicateEntry(
                    id: 'b',
                    source: 'local',
                    trackName: 'Track',
                    artistName: '',
                    filePath: '/music/b.mp3',
                    bitrate: 320,
                    format: 'mp3',
                  ),
                ],
              ),
            ],
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => DuplicateReviewSheet.show(context),
                child: const Text('Review'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('ISRC0'), findsOneWidget);
    // The library stores kbps, so this is not "0k".
    expect(
      tester.widget<AudioQualityBadge>(find.byType(AudioQualityBadge)).label,
      '320k MP3',
    );
  });

  testWidgets('a Material phone keeps Keep best for all quiet', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          localLibraryProvider.overrideWith(_Library.new),
          duplicateReviewGroupsLoaderProvider.overrideWithValue(
            () async => _groups(TargetPlatform.android, count: 2),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => DuplicateReviewSheet.show(context),
                child: const Text('Review'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final colors = Theme.of(tester.element(sheet)).colorScheme;
    // The sheet's own colour, so the boxed groups show on it.
    expect(
      tester.widget<BottomSheet>(sheet).backgroundColor,
      colors.surfaceContainerLow,
    );
    // The action that deletes copies is an outline, not a red slab.
    final keepAll = tester.widget<ExpressiveButton>(
      find.widgetWithText(ExpressiveButton, 'Keep best for all'),
    );
    expect(keepAll.outlined, isTrue);
    // Its question is the next page of the sheet and leads back to the list.
    await tester.tap(find.text('Keep best for all'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 songs').hitTestable(), findsOneWidget);
    expect(find.byType(AppAlertDialog), findsNothing);
    await tester.tap(find.text('Cancel').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Keep best for all').hitTestable(), findsOneWidget);
    expect(sheet, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('duplicate query can retry on $platform', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final previousDebugPrint = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = previousDebugPrint);
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            localLibraryProvider.overrideWith(_Library.new),
            duplicateReviewGroupsLoaderProvider.overrideWithValue(() async {
              if (++attempts == 1) throw StateError('Duplicate query failed');
              return _groups(platform);
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.dark().copyWith(platform: platform),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: DuplicateReviewSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No duplicate songs found.'), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(
        logs.any((line) => line.contains('Could not load duplicate copies')),
        isTrue,
      );
      expect(find.text('Track 0').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugPrint = previousDebugPrint;
    });

    for (final mornye in [false, true]) {
      for (final brightness in Brightness.values) {
        testWidgets(
          'duplicate rows with percent paths render on $platform ($mornye, $brightness)',
          (tester) async {
            debugDesktopPlatformOverride = true;
            addTearDown(() => debugDesktopPlatformOverride = null);
            tester.view.physicalSize = const Size(1280, 720);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final theme = mornye
                ? MornyeTheme.build(brightness)
                : brightness == Brightness.dark
                ? AppTheme.dark()
                : AppTheme.light();
            final count = brightness == Brightness.dark ? 10 : 24;
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  settingsProvider.overrideWith(FixedSettingsNotifier.new),
                  localLibraryProvider.overrideWith(_Library.new),
                  duplicateReviewGroupsLoaderProvider.overrideWithValue(
                    () async => _groups(platform, count: count),
                  ),
                ],
                child: MaterialApp(
                  theme: theme.copyWith(platform: platform),
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => TextButton(
                        onPressed: () => DuplicateReviewSheet.show(context),
                        child: const Text('Review'),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.tap(find.text('Review'));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.text('Track 0').hitTestable(), findsOneWidget);
            if (count > 12) {
              await tester.scrollUntilVisible(
                find.text('Track ${count - 1}'),
                300,
              );
              await tester.pumpAndSettle();
              expect(
                find.text('Track ${count - 1}').hitTestable(),
                findsOneWidget,
              );
              tester
                  .state<ScrollableState>(find.byType(Scrollable).last)
                  .position
                  .jumpTo(0);
              await tester.pumpAndSettle();
            }
            await tester.tap(find.text('Keep best for all'));
            await tester.pump(const Duration(milliseconds: 400));
            expect(find.textContaining('$count songs'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.tap(find.text('Cancel'));
            await tester.pumpAndSettle();
            expect(find.text('Track 0').hitTestable(), findsOneWidget);
          },
        );
      }
    }
  }
}

List<IsrcDuplicateGroup> _groups(TargetPlatform platform, {int count = 10}) => [
  for (var group = 0; group < count; group++)
    IsrcDuplicateGroup(
      isrc: 'ISRC$group',
      entries: [
        for (var copy = 0; copy < 2; copy++)
          IsrcDuplicateEntry(
            id: '$group-$copy',
            source: 'local',
            trackName: 'Track $group',
            artistName: 'Artist',
            filePath: platform == TargetPlatform.windows
                ? r'C:\Music\Albums\Artist\100% Hits'
                      '\\$copy\\Track $group.flac'
                : '/music/Albums/Artist/100% Hits/$copy/Track $group.flac',
            bitDepth: 16,
            sampleRate: 44100,
            format: 'flac',
          ),
      ],
    ),
];
