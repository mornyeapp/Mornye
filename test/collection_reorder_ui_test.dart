import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/external_playlist.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/collection_reorder_sliver.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

final _entries = [
  for (final id in ['a', 'b', 'c'])
    CollectionTrackEntry(
      key: id,
      addedAt: DateTime(2026),
      track: Track(
        id: id,
        name: 'Song $id',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 180,
      ),
    ),
];

class _Collections extends LibraryCollectionsNotifier {
  _Collections({this.empty = false});
  final bool empty;
  int _writes = 0;
  bool _failSave = false;

  List<String> get _playlistOrder => [
    for (final entry in state.playlistById('mix')!.tracks) entry.key,
  ];

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    loved: _entries,
    wishlist: _entries,
    playlists: [
      UserPlaylistCollection(
        id: 'mix',
        name: 'My mix',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: empty ? const [] : _entries,
      ),
    ],
  );

  @override
  Future<void> ensurePlaylistLoaded(String id) async {}

  @override
  Future<bool> reorderPlaylistTracks(String id, List<String> keys) async {
    if (_failSave) throw StateError('Storage unavailable');
    _writes++;
    final playlist = state.playlistById(id)!;
    final byKey = {for (final entry in playlist.tracks) entry.key: entry};
    state = state.copyWith(
      playlists: [
        playlist.copyWith(tracks: [for (final key in keys) byKey[key]!]),
      ],
    );
    return true;
  }

  @override
  Future<bool> reorderSavedTracks(
    LibraryTracksFolderMode mode,
    List<String> keys,
  ) async {
    if (_failSave) throw StateError('Storage unavailable');
    _writes++;
    final byKey = {for (final entry in _entries) entry.key: entry};
    final entries = [for (final key in keys) byKey[key]!];
    state = mode == LibraryTracksFolderMode.loved
        ? state.copyWith(loved: entries)
        : state.copyWith(wishlist: entries);
    return true;
  }
}

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Host extends LinkDesktopHost {
  @override
  LinkDesktopHostState build() => const LinkDesktopHostState();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDesktopPlatformOverride = null);

  // The header's More button, on a phone and on desktop.
  final more = findByTooltip('Show menu').hitTestable().first;

  Future<_Collections> open(
    WidgetTester tester, {
    bool desktop = false,
    bool mornye = false,
    LibraryTracksFolderMode mode = LibraryTracksFolderMode.loved,
    bool editOrder = true,
    bool empty = false,
    ExternalPlaylistLink? link,
  }) async {
    debugDesktopPlatformOverride = desktop;
    tester.view.physicalSize = desktop
        ? const Size(1200, 900)
        : const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final collections = _Collections(empty: empty);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          libraryCollectionsProvider.overrideWith(() => collections),
          externalPlaylistLinksProvider.overrideWith(
            (ref) async => link == null ? {} : {link.playlistId: link},
          ),
          linkDesktopHostProvider.overrideWith(_Host.new),
          localLibraryProvider.overrideWith(_Library.new),
          downloadHistoryProvider.overrideWith(_History.new),
          downloadHistoryVisibleBatchExistsProvider.overrideWith(
            (ref, request) => const {},
          ),
          localLibraryCoverProvider.overrideWith((ref, request) async => null),
          localLibraryFirstCoverProvider.overrideWith(
            (ref, request) async => null,
          ),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LibraryTracksFolderScreen(
            mode: mode,
            playlistId: mode == LibraryTracksFolderMode.playlist ? 'mix' : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (!editOrder) return collections;
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(
      find.text('Link external playlist'),
      mode == LibraryTracksFolderMode.playlist ? findsOneWidget : findsNothing,
    );
    await tester.tap(find.text('Edit order'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryTracksFolderScreen), findsOneWidget);
    expect(find.byType(CollectionReorderSliver), findsOneWidget);
    return collections;
  }

  testWidgets('an empty user playlist can be linked from More', (tester) async {
    await open(
      tester,
      mode: LibraryTracksFolderMode.playlist,
      editOrder: false,
      empty: true,
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link external playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Playlist URL'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
  });

  testWidgets('a linked playlist opens management from More', (tester) async {
    await open(
      tester,
      mode: LibraryTracksFolderMode.playlist,
      editOrder: false,
      mornye: true,
      link: ExternalPlaylistLink(
        playlistId: 'mix',
        providerId: 'catalog',
        providerName: 'Catalog',
        remoteId: 'external',
        name: 'External mix',
        lastSync: DateTime(2026),
        revision: 'v1',
      ),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Link external playlist'), findsNothing);
    await tester.tap(find.text('Linked playlist'));
    await tester.pumpAndSettle();
    expect(find.text('External mix'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Unlink playlist'), findsOneWidget);
  });

  Future<void> moveFirstToLast(
    WidgetTester tester, {
    bool holdRow = false,
    bool desktop = false,
  }) async {
    final handle = find.byKey(const ValueKey('collection-order-handle-a'));
    await tester.ensureVisible(handle);
    await tester.pumpAndSettle();
    final origin = holdRow
        ? tester.getCenter(find.text('Song a'))
        : tester.getCenter(handle);
    final lastBottom = tester.getBottomRight(
      find.byKey(const ValueKey('collection-order-handle-c')),
    );
    final target = Offset(origin.dx, lastBottom.dy + 80);
    final gesture = await tester.startGesture(
      origin,
      kind: desktop ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
    );
    if (holdRow) await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveBy(const Offset(0, 4));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveTo(target);
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CollectionReorderSliver>(find.byType(CollectionReorderSliver))
          .entries
          .map((entry) => entry.key),
      ['b', 'c', 'a'],
    );
  }

  testWidgets('a phone joins the rows to reorder as the playlist page does', (
    tester,
  ) async {
    await open(tester, mode: LibraryTracksFolderMode.playlist);
    final sliver = find.byType(CollectionReorderSliver);
    final segments = tester.widgetList<TrackCardSegment>(
      find.descendant(of: sliver, matching: find.byType(TrackCardSegment)),
    );
    expect(
      [for (final s in segments) (s.first, s.last)],
      [(true, false), (false, false), (false, true)],
    );
    final cards = find.descendant(of: sliver, matching: find.byType(TrackCard));
    expect(cards, findsNWidgets(3));
    for (final card in tester.widgetList<TrackCard>(cards)) {
      expect(card.style, TrackCardStyle.filled);
    }
  });

  for (final mornye in [false, true]) {
    testWidgets('dragging a handle reorders and saves (Mornye: $mornye)', (
      tester,
    ) async {
      final collections = await open(
        tester,
        mornye: mornye,
        mode: LibraryTracksFolderMode.playlist,
      );
      final save = find.byKey(const ValueKey('collection-order-save'));
      expect(tester.widget<ExpressiveButton>(save).onPressed, isNull);
      final handles = find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == Icons.drag_handle,
      );
      expect(handles, findsNWidgets(3));
      final rowHeight =
          tester.getTopLeft(handles.at(1)).dy -
          tester.getTopLeft(handles.at(0)).dy;
      final gesture = await tester.startGesture(
        tester.getCenter(handles.at(2)),
      );
      await tester.pump();
      for (var step = 0; step < 10; step++) {
        await gesture.moveBy(Offset(0, -rowHeight * 0.25));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(collections._writes, 0);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(collections._writes, 1);
      expect(collections._playlistOrder, ['c', 'a', 'b']);
      expect(find.text('Song order saved'), findsOneWidget);
      expect(find.byType(CollectionReorderSliver), findsNothing);
      expect(find.byType(LibraryTracksFolderScreen), findsOneWidget);
    });
  }

  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      for (final mode in LibraryTracksFolderMode.values) {
        testWidgets(
          'reorder ${mode.name} in place (desktop=$desktop, mornye=$mornye)',
          (tester) async {
            final semantics = desktop && !mornye
                ? tester.ensureSemantics()
                : null;
            try {
              final collections = await open(
                tester,
                desktop: desktop,
                mornye: mornye,
                mode: mode,
              );
              await moveFirstToLast(
                tester,
                desktop: desktop,
                holdRow: !desktop,
              );
              expect(collections._writes, 0);
              // A computer has no touch to hold.
              expect(
                find.text('Drag a song by its handle to move it.'),
                desktop && mornye ? findsOneWidget : findsNothing,
              );
              // A Mornye computer saves from a capsule push button.
              expect(
                find.descendant(
                  of: find.byKey(const ValueKey('collection-order-save')),
                  matching: find.byType(DesktopPushButton),
                ),
                desktop && mornye ? findsOneWidget : findsNothing,
              );
              await tester.tap(
                find.byKey(const ValueKey('collection-order-save')),
              );
              await tester.pumpAndSettle();
              expect(collections._writes, 1);
              expect(find.byType(CollectionReorderSliver), findsNothing);
              expect(find.text('Song order saved'), findsOneWidget);
              expect(tester.takeException(), isNull);
            } finally {
              semantics?.dispose();
            }
          },
        );
      }
    }
  }

  for (final (desktop, mornye) in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    testWidgets('playlist actions open from one More button '
        '(desktop: $desktop, Mornye: $mornye)', (tester) async {
      await open(
        tester,
        desktop: desktop,
        mornye: mornye,
        mode: LibraryTracksFolderMode.playlist,
        editOrder: false,
      );
      // A phone pairs More with Share; the desktop header has More alone.
      expect(
        findByTooltip('Share').hitTestable(),
        desktop ? findsNothing : findsWidgets,
      );
      expect(find.byIcon(Icons.camera_alt_outlined), findsNothing);

      await tester.tap(more);
      await tester.pumpAndSettle();
      for (final label in [
        // Material keeps it on the page of ways to send.
        if (mornye) 'Export as M3U8' else 'Send and share',
        'Edit order',
        'Rename playlist',
        'Change cover image',
      ]) {
        final row = find.text(label).hitTestable();
        expect(row, findsOneWidget, reason: label);
        final rect = tester.getRect(row);
        expect(rect.left, greaterThanOrEqualTo(0), reason: label);
        expect(
          rect.right,
          lessThanOrEqualTo(tester.view.physicalSize.width),
          reason: label,
        );
      }
      // Nothing to remove without a cover of the listener's own.
      expect(find.text('Remove cover image'), findsNothing);
      if (!mornye) {
        await tester.tap(find.text('Send and share'));
        await tester.pumpAndSettle();
        expect(find.text('Export as M3U8').hitTestable(), findsOneWidget);
      }
    });
  }

  for (final (desktop, mornye) in [
    (true, true),
    (true, false),
    (false, true),
  ]) {
    testWidgets('order rows (desktop: $desktop, Mornye: $mornye)', (
      tester,
    ) async {
      await open(
        tester,
        desktop: desktop,
        mornye: mornye,
        mode: LibraryTracksFolderMode.playlist,
      );
      final sliver = find.byType(CollectionReorderSliver);
      final cards = find.descendant(
        of: sliver,
        matching: find.byType(TrackCard),
      );
      final handle = find.byKey(const ValueKey('collection-order-handle-a'));
      if (!(desktop && mornye)) {
        // Phones and the Material style keep the track cards.
        expect(cards, findsNWidgets(3));
        return;
      }
      // Mornye on a computer: 44 pt rows numbered in the table's column, a
      // 13 pt title, a 28 pt handle and a 12 pt note above.
      expect(cards, findsNothing);
      expect(tester.getSize(find.byKey(const ValueKey('a')).first).height, 44);
      expect(
        find.descendant(of: sliver, matching: find.text('1')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.descendant(of: sliver, matching: find.text('Song a')),
            )
            .style
            ?.fontSize,
        13,
      );
      expect(tester.getSize(handle), const Size.square(28));
      expect(
        tester
            .widget<Text>(find.text('Drag a song by its handle to move it.'))
            .style
            ?.fontSize,
        12,
      );
    });
  }

  testWidgets('a Material computer lines the order rows up with the table '
      'they stand in for', (tester) async {
    await open(
      tester,
      desktop: true,
      mode: LibraryTracksFolderMode.playlist,
      editOrder: false,
    );
    // Where the table's rows start.
    final table = tester.getRect(find.byKey(const ValueKey('a')).first).left;
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit order'));
    await tester.pumpAndSettle();
    final card = find
        .descendant(
          of: find.byType(CollectionReorderSliver),
          matching: find.byType(TrackCard),
        )
        .first;
    final margin = TrackCardSegment.marginOf(
      tester.element(find.text('Song a')),
    );
    expect(
      tester.getRect(card).left + margin!.left,
      moreOrLessEquals(table, epsilon: 0.5),
    );
  });

  testWidgets('discard keeps the original order', (tester) async {
    final collections = await open(tester);
    await moveFirstToLast(tester);
    await tester.tap(findByTooltip('Close').first);
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionReorderSliver), findsNothing);
    expect(collections._writes, 0);
  });

  testWidgets('failed save keeps the draft available for retry', (
    tester,
  ) async {
    final collections = await open(tester);
    collections._failSave = true;
    await moveFirstToLast(tester);
    await tester.tap(find.byKey(const ValueKey('collection-order-save')));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionReorderSliver), findsOneWidget);
    expect(
      find.text('Could not save the song order. Try again.'),
      findsOneWidget,
    );
    expect(collections._writes, 0);
  });

  testWidgets('cancelling a drag leaves previous edits ready to save', (
    tester,
  ) async {
    final collections = await open(tester);
    await moveFirstToLast(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('collection-order-handle-b'))),
    );
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester
          .widget<ExpressiveButton>(
            find.byKey(const ValueKey('collection-order-save')),
          )
          .onPressed,
      isNull,
    );
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ExpressiveButton>(
            find.byKey(const ValueKey('collection-order-save')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('collection-order-save')));
    await tester.pumpAndSettle();
    expect(collections._writes, 1);
  });
}
