import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/batch_track_actions.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/re_enrich_undo.dart';
import 'package:mornye/services/re_enrich_undo_store.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/hires_batch_check_sheet.dart';
import 'package:mornye/widgets/lyrics_finder/find_lyrics_batch.dart';

import 'support/fake_backend.dart';
import 'support/menu_flow.dart';
import 'support/re_enrich_settings.dart';

LocalLibraryItem _song(String id, {String folder = 'music'}) =>
    LocalLibraryItem(
      id: id,
      trackName: 'Song $id',
      artistName: 'Artist',
      albumName: 'Album',
      filePath: 'content://$folder/$id.flac',
      format: 'flac',
      scannedAt: DateTime(2026),
    );

final _songs = [_song('1'), _song('2')];
final _items = [
  for (final song in _songs) UnifiedLibraryItem.fromLocalLibrary(song),
];

/// Answers the lookups and writes of a re-enrich, each once it is let go.
class _Backend {
  _Backend(WidgetTester tester) {
    answerBackend(tester, _answer);
  }

  Future<Object?> _answer(
    String method,
    Map<Object?, Object?> arguments,
  ) async {
    if (method == 'readFileMetadata') return {'title': 'Song'};
    if (method == 'getEnabledLyricsProviders') return ['lrclib', 'genius'];
    if (method == 'getLyricsFromProvider') {
      return {'lyrics': '[00:02.00]Words of ${arguments['provider']}'};
    }
    if (method == 'getLyricsLRCWithSource') {
      searched++;
      await search?.future;
      return {
        'lyrics': '[00:01.00]Words of ${arguments['track_name']}',
        'sync_type': 'LINE_SYNCED',
        'source': 'Example Lyrics',
      };
    }
    if (method != 'reEnrichFile') return null;
    final request = jsonDecode(arguments['request_json'] as String) as Map;
    if (request['preview_only'] == true) {
      searched++;
      await search?.future;
      return {
        'method': 'preview',
        'enriched_metadata': {'isrc': 'USABC2600001'},
      };
    }
    await write?.future;
    written++;
    final chosen = request['chosen_lyrics'] as String?;
    if (chosen == null) return {'method': 'native'};
    lyrics.add(chosen);
    return {'method': 'native', 'lyrics_status': 'updated'};
  }

  Completer<void>? search;
  Completer<void>? write;
  int searched = 0;
  int written = 0;
  final lyrics = <String>[];
}

final _noUndo = ReEnrichUndo(
  store: ReEnrichUndoStore(
    directory: () async => throw const FileSystemException('No storage'),
  ),
);

/// As [_openTool], for songs whose tags no test has read: those are kept.
Future<List<String>> _openFindLyrics(
  WidgetTester tester,
  String folder, {
  MenuForm form = MenuForm.phone,
}) => _openTool(
  tester,
  form: form,
  task: ReEnrichTask.findLyrics,
  kind: MenuKind.findLyrics,
  songs: [
    _song('1', folder: folder),
    _song('2', folder: folder),
  ],
);

/// Starts a tag tool on two songs from its menu and tells what became of the
/// selection.
Future<List<String>> _openTool(
  WidgetTester tester, {
  MenuForm form = MenuForm.phone,
  bool menu = true,
  ReEnrichTask task = ReEnrichTask.reEnrich,
  MenuKind kind = MenuKind.findDetails,
  List<LocalLibraryItem>? songs,
}) async {
  final events = <String>[];
  await openMenuFlow(
    tester,
    form: form,
    menu: menu,
    choose: 'Tool',
    overrides: [settingsProvider.overrideWith(ReEnrichTestSettings.new)],
    rows: (context, ref) => [
      ContextMenuAction(
        icon: Icons.auto_fix_high_outlined,
        label: 'Tool',
        kind: kind,
        onSelected: () => reEnrichLocalTracks(
          context,
          ref,
          songs ?? _songs,
          task: task,
          isActive: () => true,
          onSelectionHide: () async {
            events.add('hide');
            await Future<void>.delayed(const Duration(milliseconds: 300));
          },
          onSelectionRestore: () => events.add('restore'),
          onComplete: () => events.add('complete'),
          refreshLibrary: (written) async => events.add('refresh'),
          undo: _noUndo,
        ),
      ),
      ContextMenuAction(
        icon: Icons.info_outline,
        label: 'Other',
        onSelected: () {},
      ),
    ],
  );
  return events;
}

final _fields = find.text('Fill missing tags').hitTestable();
final _review = find.text('Review changes').hitTestable();
final _apply = find.text('Apply changes').hitTestable();

void main() {
  for (final form in MenuForm.values) {
    testWidgets('re-enrich goes on in one sheet to its result (${form.name})', (
      tester,
    ) async {
      final backend = _Backend(tester)..search = Completer();
      final events = await _openTool(tester, form: form);
      expect(_fields, findsOneWidget);
      // A computer's menu is too narrow for it, so it has one dialog.
      expect(openSurfaces(), 1);

      await tester.tap(_review);
      await turnPage(tester);
      expect(find.text('Run in Background').hitTestable(), findsOneWidget);
      expect(find.text('Song 1 - Artist').hitTestable(), findsOneWidget);
      expect(openSurfaces(), 1);
      backend.search!.complete();
      await turnPage(tester);
      expect(_apply, findsOneWidget);

      // Back leads to the fields, not to the search.
      await tester.tap(backButton());
      await turnPage(tester);
      expect(_fields, findsOneWidget);
      await tester.tap(_review);
      await turnPage(tester);
      expect(backend.searched, 4);

      backend.write = Completer();
      await tester.tap(_apply);
      await turnPage(tester);
      expect(find.text('Run in Background').hitTestable(), findsOneWidget);
      expect(openSurfaces(), 1);
      backend.write!.complete();
      await turnPage(tester);
      expect(
        find.text('Metadata re-enriched successfully (2/2)').hitTestable(),
        findsOneWidget,
      );
      expect(openSurfaces(), 1);
      await tester.tap(find.text('OK').hitTestable());
      await tester.pumpAndSettle();
      expect(openSurfaces(), 0);
      expect(events, ['hide', 'refresh', 'complete']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the fields lead back to the menu and to the selection', (
    tester,
  ) async {
    _Backend(tester);
    final events = await _openTool(tester);
    await tester.tap(backButton());
    await turnPage(tester);
    expect(find.text('Other').hitTestable(), findsOneWidget);
    expect(events, ['hide', 'restore']);
    // The menu is there again as it was.
    await tester.tap(find.text('Tool').hitTestable());
    await turnPage(tester);
    expect(_fields, findsOneWidget);
    expect(openSurfaces(), 1);
  });

  testWidgets('a search given up leaves the fields as they were', (
    tester,
  ) async {
    final backend = _Backend(tester)..search = Completer();
    await _openTool(tester);
    await tester.tap(find.text('Update selected tags').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Tags to update'), findsOneWidget);
    await tester.tap(_review);
    await turnPage(tester);
    await tester.tap(find.text('Cancel').hitTestable());
    await turnPage(tester);
    expect(_fields, findsOneWidget);
    expect(find.text('Tags to update'), findsOneWidget);
    backend.search!.complete();
    await turnPage(tester);
    expect(_fields, findsOneWidget);
    expect(backend.searched, 1);
    expect(find.byType(BatchProgressDialog), findsNothing);
  });

  for (final menu in [true, false]) {
    testWidgets('a hidden search opens its review (menu: $menu)', (
      tester,
    ) async {
      final backend = _Backend(tester)..search = Completer();
      final events = await _openTool(tester, menu: menu);
      await tester.tap(_review);
      await turnPage(tester);
      await tester.tap(find.text('Run in Background').hitTestable());
      await tester.pumpAndSettle();
      expect(openSurfaces(), 0);
      // The songs are free again meanwhile.
      expect(events, ['hide', 'restore']);
      backend.search!.complete();
      await turnPage(tester);
      expect(_apply, findsOneWidget);
      expect(openSurfaces(), 1);
      await tester.tap(_apply);
      await turnPage(tester);
      expect(backend.written, 2);
      await tester.tap(find.text('OK').hitTestable());
      await tester.pumpAndSettle();
      expect(openSurfaces(), 0);
      expect(events, ['hide', 'restore', 'refresh', 'complete']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('writing goes on when the sheet is closed over it', (
    tester,
  ) async {
    final backend = _Backend(tester);
    final events = await _openTool(tester);
    await tester.tap(_review);
    await turnPage(tester);
    backend.write = Completer();
    await tester.tap(_apply);
    await turnPage(tester);
    // Beside the sheet.
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(openSurfaces(), 0);
    expect(events, ['hide', 'complete']);
    backend.write!.complete();
    await turnPage(tester);
    expect(backend.written, 2);
    expect(
      find.text('Metadata re-enriched successfully (2/2)'),
      findsOneWidget,
    );
    expect(openSurfaces(), 0);
    expect(tester.takeException(), isNull);
  });

  for (final form in MenuForm.values) {
    testWidgets('a ${form.name} checks found lyrics before they are written', (
      tester,
    ) async {
      final backend = _Backend(tester)..search = Completer();
      final events = await _openFindLyrics(tester, form.name, form: form);
      // It looks at once: nothing has to be agreed to for that.
      expect(find.text('Looking for lyrics...').hitTestable(), findsOneWidget);
      final open = openSurfaces();
      backend.search!.complete();
      await turnPage(tester);
      expect(find.text('Save lyrics (2)').hitTestable(), findsOneWidget);
      expect(find.textContaining('Words of Song 2'), findsOneWidget);
      expect(find.text('Example Lyrics · Synced · 1 line'), findsNWidgets(2));
      expect(openSurfaces(), open);
      expect(backend.written, 0);

      // Other lyrics for the second song, and none for the first.
      await tester.tap(find.byKey(const ValueKey('lyrics-review-2')));
      await turnPage(tester);
      await tester.tap(find.byKey(const ValueKey('lyrics-provider-genius')));
      await turnPage(tester);
      await tester.tap(find.text('Use these lyrics').hitTestable());
      await turnPage(tester);
      expect(find.textContaining('Words of genius'), findsOneWidget);
      expect(find.text('Save lyrics (2)').hitTestable(), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('lyrics-review-1')),
          matching: find.byType(AppSwitch),
        ),
      );
      await turnPage(tester);
      expect(backend.written, 0);
      await tester.tap(find.text('Save lyrics (1)').hitTestable());
      await turnPage(tester);
      expect(backend.lyrics, ['[00:02.00]Words of genius']);
      expect(find.textContaining('Lyrics added to 1 song.'), findsOneWidget);
      await tester.tap(find.text('OK').hitTestable());
      await tester.pumpAndSettle();
      expect(openSurfaces(), 0);
      expect(events, contains('complete'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('lyrics that are not agreed to are not written', (tester) async {
    final backend = _Backend(tester);
    final events = await _openFindLyrics(tester, 'cancelled');
    await tester.tap(find.text('Cancel').hitTestable());
    await turnPage(tester);
    expect(find.byType(LyricsReview), findsNothing);
    expect(backend.written, 0);
    expect(events, isNot(contains('complete')));
  });

  testWidgets('a lookup goes on while its sheet is closed', (tester) async {
    final backend = _Backend(tester)..search = Completer();
    await _openFindLyrics(tester, 'closed');
    // Beside the sheet.
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(openSurfaces(), 0);
    backend.search!.complete();
    await turnPage(tester);
    expect(find.byType(LyricsReview), findsOneWidget);
    expect(backend.written, 0);
    await tester.tap(find.text('Save lyrics (2)').hitTestable());
    await turnPage(tester);
    expect(backend.lyrics, [
      '[00:01.00]Words of Song 1',
      '[00:01.00]Words of Song 2',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the question of a conversion leads back to its options', (
    tester,
  ) async {
    final events = <String>[];
    await openMenuFlow(
      tester,
      choose: 'Tool',
      rows: (context, ref) => [
        ContextMenuAction(
          icon: Icons.swap_horiz,
          label: 'Tool',
          kind: MenuKind.convert,
          onSelected: () => showBatchConvertSheet(
            context,
            ref,
            _items,
            onExitSelectionMode: () => events.add('exit'),
            onSheetOpen: () => events.add('open'),
            onSheetClosed: (started) async => events.add('closed $started'),
          ),
        ),
        ContextMenuAction(
          icon: Icons.info_outline,
          label: 'Other',
          onSelected: () {},
        ),
      ],
    );
    final convert = find.text('Convert 2 songs').hitTestable();
    await tester.tap(find.text('MP3').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(convert);
    await turnPage(tester);
    expect(find.textContaining('to MP3').hitTestable(), findsOneWidget);
    // On a card, which the system's Back lowers as Cancel does.
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.binding.handlePopRoute();
    await turnPage(tester);
    expect(find.byType(BatchConvertSheet), findsOneWidget);
    // The choice is still made: it asks the same again.
    await tester.tap(convert);
    await turnPage(tester);
    expect(find.textContaining('to MP3').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel').hitTestable());
    await turnPage(tester);
    await tester.tap(backButton());
    await turnPage(tester);
    expect(find.text('Other').hitTestable(), findsOneWidget);
    expect(events, ['open', 'closed false']);
    expect(tester.takeException(), isNull);
  });

  for (final form in MenuForm.values) {
    testWidgets('ReplayGain asks in the menu (${form.name})', (tester) async {
      final events = <String>[];
      await openMenuFlow(
        tester,
        form: form,
        choose: 'Tool',
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.graphic_eq,
            label: 'Tool',
            kind: MenuKind.asks,
            onSelected: () => runBatchReplayGain(
              context,
              _items,
              onExitSelectionMode: () => events.add('exit'),
              onConfirmClosed: (confirmed) async =>
                  events.add('confirmed $confirmed'),
            ),
          ),
          ContextMenuAction(
            icon: Icons.info_outline,
            label: 'Other',
            onSelected: () {},
          ),
        ],
      );
      expect(openSurfaces(), 1);
      await tester.tap(find.text('Cancel').hitTestable());
      await turnPage(tester);
      expect(find.text('Other').hitTestable(), findsOneWidget);
      expect(events, ['confirmed false']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the quality check ends the selection once it is left', (
    tester,
  ) async {
    var left = 0;
    await openMenuFlow(
      tester,
      choose: 'Tool',
      rows: (context, ref) => [
        ContextMenuAction(
          icon: Icons.verified_outlined,
          label: 'Tool',
          kind: MenuKind.roomyTool,
          onSelected: () =>
              showHiResBatchCheckSheet(context, _items, onLeave: () => left++),
        ),
        ContextMenuAction(
          icon: Icons.info_outline,
          label: 'Other',
          onSelected: () {},
        ),
      ],
    );
    expect(find.byType(HiResBatchCheck), findsOneWidget);
    expect(openSurfaces(), 1);
    await tester.tap(backButton());
    await turnPage(tester);
    expect(find.text('Other').hitTestable(), findsOneWidget);
    expect(left, 0);
    await tester.tap(find.text('Tool').hitTestable());
    await turnPage(tester);
    await tester.tapAt(const Offset(200, 20));
    await turnPage(tester);
    expect(openSurfaces(), 0);
    expect(left, 1);
  });
}
