import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/widgets/create_playlist_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:mornye/widgets/open_on_platform_sheet.dart';
import 'package:mornye/widgets/song_share_sheet.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/widgets/audio_info_sheet.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/app_alert_dialog.dart' show AppDialogAction;
import 'package:mornye/widgets/prompt_sheet.dart' show PromptProgress;

import 'support/fixed_settings.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      Extension(
        id: 'first',
        name: 'first',
        displayName: 'First source',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasDownloadProvider: true,
        qualityOptions: [
          QualityOption(id: 'LOSSLESS', label: 'Lossless'),
          QualityOption(id: 'MP3_320', label: 'MP3 320'),
        ],
      ),
      Extension(
        id: 'second',
        name: 'second',
        displayName: 'Second source',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasDownloadProvider: true,
      ),
    ],
  );

  @override
  void refreshEnabledExtensionHealth({bool force = false}) {}

  @override
  Future<ExtensionHealthStatus?> checkExtensionHealth(
    String extensionId, {
    bool force = false,
  }) async => null;
}

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  required void Function(BuildContext, WidgetRef) open,
  List<Object> overrides = const [],
  AppSettings settings = const AppSettings(),
  Size size = const Size(1200, 800),
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
        extensionProvider.overrideWith(_Extensions.new),
        ...overrides.cast(),
      ],
      child: MaterialApp(
        theme: mornye
            ? MornyeTheme.build(Brightness.dark)
            : ThemeData(platform: TargetPlatform.macOS),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => open(context, ref),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  if (settle) {
    await tester.pumpAndSettle();
    return;
  }
  // A running task's wave never settles: the sheet's entrance is waited out.
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// No filled tonal box may sit behind the sheet's contents. The panel's own
/// push buttons are the only filled capsules.
void _expectNoFilledButtons(WidgetTester tester, Finder within) {
  final pushed = find.descendant(
    of: find.byType(DesktopPushButton),
    matching: find.byType(CupertinoButton),
  );
  final filled = tester
      .widgetList<CupertinoButton>(
        find.descendant(of: within, matching: find.byType(CupertinoButton)),
      )
      .where((button) => button.color != null)
      .where((button) => !tester.widgetList(pushed).contains(button));
  expect(filled, isEmpty);
  expect(
    find.descendant(of: within, matching: find.byType(ExpressiveButton)),
    findsNothing,
  );
}

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  group('download picker', () {
    void open(
      BuildContext context,
      WidgetRef ref,
      void Function(String, String) onSelect,
    ) => DownloadServicePicker.show(
      context,
      trackName: 'Example song',
      artistName: 'Example artist',
      onSelect: onSelect,
    );

    testWidgets('Mornye computer lists services and qualities as plain '
        'rows', (tester) async {
      (String, String)? chosen;
      await _pump(
        tester,
        mornye: true,
        open: (context, ref) => open(
          context,
          ref,
          (quality, service) => chosen = (quality, service),
        ),
      );
      final picker = find.byKey(const ValueKey('download-picker-desktop'));
      expect(picker, findsOneWidget);
      expect(find.byType(DesktopSheetChoiceRow), findsNWidgets(2));
      expect(
        tester.getSize(find.byType(DesktopSheetChoiceRow).first).height,
        DesktopSheetChoiceRow.height,
      );
      expect(find.byType(DesktopPlainRow), findsNWidgets(2));
      _expectNoFilledButtons(tester, picker);
      final title = tester.widget<Text>(find.text('Example song'));
      expect(title.style?.fontSize, 13);

      // A service row chooses; a quality row downloads from it.
      await tester.tap(find.text('Second source'));
      await tester.pump();
      expect(
        tester
            .widget<DesktopSheetChoiceRow>(
              find.widgetWithText(DesktopSheetChoiceRow, 'Second source'),
            )
            .selected,
        isTrue,
      );
      await tester.tap(find.byType(DesktopPlainRow).first);
      await tester.pumpAndSettle();
      expect(chosen?.$2, 'second');
      expect(picker, findsNothing);
    });

    testWidgets('Mornye computer Cancel closes without a choice', (
      tester,
    ) async {
      (String, String)? chosen;
      await _pump(
        tester,
        mornye: true,
        open: (context, ref) => open(
          context,
          ref,
          (quality, service) => chosen = (quality, service),
        ),
      );
      await tester.tap(find.widgetWithText(DesktopPushButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(DownloadServicePicker), findsNothing);
      expect(chosen, isNull);
    });

    testWidgets('Material keeps its chips and grouped rows', (tester) async {
      await _pump(
        tester,
        mornye: false,
        open: (context, ref) => open(context, ref, (_, _) {}),
      );
      expect(
        find.byKey(const ValueKey('download-picker-desktop')),
        findsNothing,
      );
      expect(find.byType(DesktopSheetChoiceRow), findsNothing);
      expect(find.byType(DesktopPushButton), findsNothing);
    });
  });

  group('album gap fill', () {
    Object finder(AlbumGapFill fill) =>
        albumGapFinderProvider.overrideWithValue(
          ({required onProgress, required cancelled}) async => fill,
        );
    final found = AlbumGapFill(
      tracks: [
        for (var i = 0; i < 3; i++)
          Track(
            id: 't$i',
            name: 'Song $i',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 200,
          ),
      ],
      albums: 2,
    );

    testWidgets('Mornye computer ends in push buttons, the download one '
        'last', (tester) async {
      await _pump(
        tester,
        mornye: true,
        open: (context, ref) => unawaited(showAlbumGapFill(context, ref)),
        overrides: [finder(found)],
      );
      final sheet = find.byKey(const ValueKey('album-gap-fill-desktop'));
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.byType(ExpressiveButton)),
        findsNothing,
      );
      final buttons = tester
          .widgetList<DesktopPushButton>(find.byType(DesktopPushButton))
          .toList();
      expect(buttons.map((button) => button.accent), [false, true]);
      expect(
        tester.getSize(find.byType(DesktopPushButton).last).height,
        DesktopPushButton.height,
      );
      expect(
        tester.getTopLeft(find.byType(DesktopPushButton).first).dx,
        lessThan(tester.getTopLeft(find.byType(DesktopPushButton).last).dx),
      );
    });

    testWidgets('a missing edition does not imply a complete album', (
      tester,
    ) async {
      await _pump(
        tester,
        mornye: true,
        open: (context, ref) => unawaited(showAlbumGapFill(context, ref)),
        overrides: [finder(const AlbumGapFill(unmatched: 1))],
      );
      expect(find.text('No missing songs were found'), findsNothing);
      expect(
        find.text('1 album was not found in the edition you have'),
        findsOneWidget,
      );
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('a Material tablet says what it found in the prompt sheet, '
        'Download first', (tester) async {
      await _pump(
        tester,
        mornye: false,
        open: (context, ref) => unawaited(showAlbumGapFill(context, ref)),
        overrides: [finder(found)],
      );
      expect(
        find.byKey(const ValueKey('album-gap-fill-desktop')),
        findsNothing,
      );
      final prompt = find.byKey(const ValueKey('album-gap-fill-prompt'));
      expect(prompt, findsOneWidget);
      expect(find.text('3 missing songs in 2 albums'), findsOneWidget);
      expect(find.byType(PromptProgress), findsNothing);
      final actions = tester
          .widgetList<AppDialogAction>(find.byType(AppDialogAction))
          .toList();
      expect(actions.map((action) => action.filled), [true, false]);
      expect(find.text('Download 3 songs'), findsOneWidget);
    });

    testWidgets('a Material phone shows the search under way', (tester) async {
      final searching = Completer<AlbumGapFill?>();
      addTearDown(() => searching.complete(null));
      await _pump(
        tester,
        mornye: false,
        open: (context, ref) => unawaited(showAlbumGapFill(context, ref)),
        overrides: [
          albumGapFinderProvider.overrideWithValue(({
            required onProgress,
            required cancelled,
          }) {
            onProgress(1, 4);
            return searching.future;
          }),
        ],
        size: const Size(393, 852),
        settle: false,
      );
      expect(find.text('Looking up album 2 of 4'), findsOneWidget);
      final progress = tester.widget<PromptProgress>(
        find.byType(PromptProgress),
      );
      expect(progress.value, 0.25);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byType(AppDialogAction), findsOneWidget);
    });
  });

  group('playlist picker', () {
    const track = Track(
      id: 'song',
      name: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      duration: 180,
    );
    final summaries = libraryPlaylistPickerSummariesProvider.overrideWith(
      (ref, request) async => const [
        PlaylistPickerSummary(
          id: 'a',
          name: 'Evening',
          trackCount: 3,
          containsAllRequestedTracks: false,
        ),
        PlaylistPickerSummary(
          id: 'b',
          name: 'Focus',
          trackCount: 8,
          containsAllRequestedTracks: true,
        ),
      ],
    );

    testWidgets('Mornye computer lists playlists as 48 pt rows with '
        'checkboxes', (tester) async {
      await _pump(
        tester,
        mornye: true,
        open: (context, ref) =>
            showAddTracksToPlaylistSheet(context, ref, [track]),
        overrides: [summaries],
      );
      expect(
        find.byKey(const ValueKey('playlist-picker-desktop')),
        findsOneWidget,
      );
      final evening = find.byKey(const ValueKey('playlist-picker-a'));
      expect(tester.getSize(evening).height, 48);
      DesktopCheckRow box(String id) => tester.widget<DesktopCheckRow>(
        find.descendant(
          of: find.byKey(ValueKey('playlist-picker-$id')),
          matching: find.byType(DesktopCheckRow),
        ),
      );
      // A playlist that holds the song already stays checked and disabled.
      expect(box('b').value, isTrue);
      expect(box('b').onChanged, isNull);
      expect(box('a').value, isFalse);
      await tester.tap(evening);
      await tester.pump();
      expect(box('a').value, isTrue);
      final done = tester.widget<DesktopPushButton>(
        find.byType(DesktopPushButton),
      );
      expect(done.accent, isTrue);
    });

    testWidgets('Material shows its pockets', (tester) async {
      await _pump(
        tester,
        mornye: false,
        open: (context, ref) =>
            showAddTracksToPlaylistSheet(context, ref, [track]),
        overrides: [
          summaries,
          playlistPocketSongsProvider.overrideWith((ref) async => const {}),
        ],
      );
      expect(
        find.byKey(const ValueKey('playlist-picker-desktop')),
        findsNothing,
      );
      expect(find.byType(DesktopPushButton), findsNothing);
      expect(find.byType(PlaylistPocketSheet), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Focus')),
        isSemantics(isButton: true, isChecked: true, hasCheckedState: true),
      );
      expect(
        tester.getSemantics(find.text('Evening')),
        isSemantics(isButton: true, isChecked: false, hasCheckedState: true),
      );
    });
  });

  group('speed and pitch', () {
    const tempo = AppSettings(playbackSpeed: 1.25);

    testWidgets('Mornye computer uses thin sliders, a checkbox and push '
        'buttons with no cards', (tester) async {
      await _pump(
        tester,
        mornye: true,
        open: (context, ref) => showPlaybackTempoSheet(context),
        settings: tempo,
      );
      final sheet = find.byKey(const ValueKey('playback-tempo-desktop'));
      expect(sheet, findsOneWidget);
      expect(find.byType(DesktopSlider), findsNWidgets(2));
      expect(
        tester.getSize(find.byKey(const ValueKey('playback-speed-slider'))),
        isA<Size>().having((size) => size.height, 'height', 20),
      );
      expect(find.byType(SettingsGroup), findsNothing);
      expect(find.byType(SettingsSwitchItem), findsNothing);
      expect(find.byType(DesktopCheckRow), findsOneWidget);
      expect(
        tester
            .widget<DesktopPushButton>(
              find.byKey(const ValueKey('playback-tempo-reset')),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('1.5x'));
      await tester.pump();
      expect(
        tester
            .widget<DesktopSegmentedControl<double>>(
              find.byType(DesktopSegmentedControl<double>),
            )
            .selected,
        1.5,
      );
    });

    testWidgets('Material keeps its grouped rows', (tester) async {
      await _pump(
        tester,
        mornye: false,
        open: (context, ref) => showPlaybackTempoSheet(context),
        settings: tempo,
      );
      expect(
        find.byKey(const ValueKey('playback-tempo-desktop')),
        findsNothing,
      );
      expect(find.byType(DesktopSlider), findsNothing);
      expect(find.byType(SettingsSwitchItem), findsOneWidget);
    });
  });

  group('audio info', () {
    for (final mornye in [true, false]) {
      testWidgets('Mornye=$mornye lists the same facts', (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('com.zarz.mornye/audio_route'),
              (call) async => null,
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel('com.zarz.mornye/audio_route'),
                null,
              ),
        );
        final metadata = PlayerMetadataController(
          readMetadata: (_) async => const {'format': 'mp3'},
        );
        addTearDown(metadata.dispose);
        await metadata.load(
          const MediaItem(
            id: 'track',
            title: 'Track',
            extras: {'source': 'https://example.test/song.mp3'},
          ),
        );
        await _pump(
          tester,
          mornye: mornye,
          open: (context, ref) =>
              showAudioInfoSheet(context, metadata: metadata),
        );
        expect(find.text('Volume normalization'), findsOneWidget);
        final copy = find.byKey(const ValueKey('audio-info-copy'));
        expect(copy, mornye ? findsOneWidget : findsNothing);
        expect(
          find.byType(DesktopSheetHeading),
          mornye ? findsWidgets : findsNothing,
        );
        if (mornye) {
          // No filled group sits behind the rows.
          final row = find.text('Volume normalization');
          final fill = MornyeTheme.controlFill(tester.element(row));
          expect(
            find.ancestor(
              of: row,
              matching: find.byWidgetPredicate(
                (widget) => widget is Material && widget.color == fill,
              ),
            ),
            findsNothing,
          );
          expect(tester.getSize(copy).height, DesktopPushButton.height);
        }
      });
    }
  });

  group('share', () {
    for (final mornye in [true, false]) {
      testWidgets('Mornye=$mornye keeps both ways to share', (tester) async {
        await _pump(
          tester,
          mornye: mornye,
          open: (context, ref) =>
              showSongShare(context, title: 'A song', artist: 'Someone'),
        );
        expect(find.byKey(const ValueKey('song-share-name')), findsOneWidget);
        expect(find.byKey(const ValueKey('song-share-link')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('song-share-desktop')),
          mornye ? findsOneWidget : findsNothing,
        );
        if (!mornye) return;
        expect(find.byType(DesktopPlainRow), findsNWidgets(2));
        await tester.tap(find.widgetWithText(DesktopPushButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('song-share-desktop')), findsNothing);
      });
    }
  });

  group('open on', () {
    const backend = MethodChannel('com.zarz.mornye/backend');
    for (final failed in [false, true]) {
      testWidgets('Mornye lists links as plain rows (failed=$failed)', (
        tester,
      ) async {
        var calls = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(backend, (call) async {
              calls++;
              // A reply after the next frame, as a real lookup arrives.
              await Future<void>.delayed(const Duration(milliseconds: 50));
              if (failed) throw PlatformException(code: 'offline');
              return {
                'platforms': {
                  'tidal': 'https://example.test/b',
                  'deezer': 'https://example.test/a',
                },
              };
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(backend, null),
        );
        Widget app() => MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: OpenOnPlatformSheet(isrc: 'XX0000000000')),
        );
        // The lookup runs through the mobile channel, which tests can fake.
        debugDesktopPlatformOverride = false;
        await tester.pumpWidget(app());
        await tester.pumpAndSettle();
        debugDesktopPlatformOverride = true;
        await tester.pumpWidget(app());
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('open-on-desktop')), findsOneWidget);
        if (failed) {
          expect(find.byType(ExpressiveButton), findsNothing);
          expect(calls, 1);
          final retry = find.byKey(const ValueKey('open-on-retry'));
          expect(tester.widget<DesktopPushButton>(retry).accent, isTrue);
          debugDesktopPlatformOverride = false;
          await tester.tap(retry);
          await tester.pump();
          debugDesktopPlatformOverride = true;
          await tester.pumpAndSettle();
          expect(calls, 2);
          return;
        }
        final rows = find.byType(DesktopSheetChoiceRow);
        expect(rows, findsNWidgets(2));
        expect(
          tester.getTopLeft(find.text('Deezer')).dy,
          lessThan(tester.getTopLeft(find.text('TIDAL')).dy),
        );
        expect(tester.getSize(rows.first).height, DesktopSheetChoiceRow.height);
      });
    }
  });

  group('create playlist', () {
    for (final mornye in [true, false]) {
      testWidgets('Mornye=$mornye offers the same three sources', (
        tester,
      ) async {
        await _pump(
          tester,
          mornye: mornye,
          open: (context, ref) => showCreatePlaylistSheet(context, ref),
        );
        final desktop = find.byKey(const ValueKey('create-playlist-desktop'));
        expect(desktop, mornye ? findsOneWidget : findsNothing);
        expect(
          find.byType(DesktopPlainRow),
          mornye ? findsNWidgets(3) : findsNothing,
        );
        for (final source
            in mornye
                ? [
                    find.text('Empty playlist'),
                    find.text('From a folder'),
                    find.text('Import playlist file'),
                  ]
                : [
                    for (final source in ['empty', 'folder', 'file'])
                      find.byKey(ValueKey('new-playlist-$source')),
                  ]) {
          expect(source, findsOneWidget);
        }
        if (mornye) {
          await tester.tap(find.widgetWithText(DesktopPushButton, 'Cancel'));
          await tester.pumpAndSettle();
          expect(desktop, findsNothing);
        }
      });
    }
  });
}
