import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/external_playlist.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playlist_sync_provider.dart';
import 'package:mornye/services/external_playlist_source.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/playlist_sync_dialog.dart';

class _TestLinks extends Notifier<ExternalPlaylistLink?> {
  @override
  ExternalPlaylistLink? build() => null;
  void setLink(ExternalPlaylistLink? value) => state = value;
}

final _links = NotifierProvider<_TestLinks, ExternalPlaylistLink?>(
  _TestLinks.new,
);

class _Library extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<void> unlinkExternalPlaylist(ExternalPlaylistLink link) async {
    ref.read(_links.notifier).setLink(null);
  }
}

class _Sync extends PlaylistSyncNotifier {
  Completer<int>? _pending;

  void automatic(bool running) {
    state = running ? {'new': const AsyncLoading<int>()} : {};
  }

  @override
  Future<ExternalPlaylist> preview(
    String url, {
    VerifyPlaylistProvider? verify,
  }) async {
    if (!url.startsWith('https://')) throw PlaylistSyncFailure.invalidUrl;
    return const ExternalPlaylist(
      providerId: 'catalog',
      providerName: 'Catalog',
      remoteId: 'abc',
      name: 'Road trip',
      tracks: [],
      complete: false,
    );
  }

  @override
  Future<int> link(String playlistId, ExternalPlaylist playlist) async {
    ref
        .read(_links.notifier)
        .setLink(
          ExternalPlaylistLink(
            playlistId: playlistId,
            providerId: playlist.providerId,
            providerName: playlist.providerName,
            remoteId: playlist.remoteId,
            name: playlist.name,
            lastSync: DateTime(2026),
            revision: 'new',
          ),
        );
    return 0;
  }

  @override
  Future<int> sync(
    ExternalPlaylistLink link, {
    VerifyPlaylistProvider? verify,
  }) => (_pending = Completer<int>()).future;
}

void main() {
  for (final mornye in [true, false]) {
    testWidgets('link preview, feedback and unlink (Mornye: $mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final sync = _Sync();
      final container = ProviderContainer(
        overrides: [
          libraryCollectionsProvider.overrideWith(_Library.new),
          playlistSyncProvider.overrideWith(() => sync),
          externalPlaylistLinksProvider.overrideWith((ref) async {
            final link = ref.watch(_links);
            return link == null ? {} : {link.playlistId: link};
          }),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPlaylistSyncDialog(context, 'local'),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      await tap('Open');
      expect(
        find.text(
          'Paste a Spotify or other supported playlist link. '
          'On launch, Mornye keeps your songs and adds missing ones.',
        ),
        findsOneWidget,
      );
      await tap('Preview');
      expect(find.text('Enter a valid playlist URL.'), findsOneWidget);
      if (!mornye) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(EditableText));
        expect(find.byType(EditableText).hitTestable(), findsOneWidget);
        expect(find.text('Preview').hitTestable(), findsOneWidget);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
      await tester.enterText(
        find.byType(EditableText),
        'https://example.org/playlist/abc',
      );
      await tap('Preview');
      expect(find.text('Road trip'), findsOneWidget);
      expect(
        find.text(mornye ? '0 songs' : 'Catalog · 0 songs'),
        findsOneWidget,
      );
      expect(find.textContaining('Some songs may be missing'), findsOneWidget);
      expect(find.textContaining('come back'), findsOneWidget);
      expect(container.read(_links), isNull);
      await tap('Link playlist');
      expect(find.text('Catalog'), findsOneWidget);
      expect(find.textContaining('Last synced'), findsOneWidget);
      expect(find.text('Already up to date'), findsOneWidget);
      sync.automatic(true);
      await tester.pump();
      sync.automatic(false);
      await tester.pumpAndSettle();
      expect(find.text('Already up to date'), findsNothing);
      if (mornye) {
        expect(find.text('Done'), findsOneWidget);
      } else {
        expect(find.text('Done'), findsNothing);
        expect(find.byTooltip('Close'), findsOneWidget);
        final syncButton = find.widgetWithText(ExpressiveButton, 'Sync now');
        final unlinkButton = find.widgetWithText(
          ExpressiveButton,
          'Unlink playlist',
        );
        final syncRect = tester.getRect(syncButton);
        expect(syncRect.width, greaterThan(230));
        expect(syncRect.width, tester.getSize(unlinkButton).width);
        expect(
          syncRect.bottom,
          lessThanOrEqualTo(tester.getTopLeft(unlinkButton).dy),
        );
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(container.read(_links), isNotNull);
        await tap('Open');
      }
      for (final result in [2, 0, -1]) {
        await tester.tap(find.text('Sync now'));
        await tester.pump();
        expect(find.text('Syncing…'), findsOneWidget);
        if (result < 0) {
          sync._pending!.completeError(PlaylistSyncFailure.incomplete);
        } else {
          sync._pending!.complete(result);
        }
        await tester.pumpAndSettle();
        expect(
          find.textContaining(switch (result) {
            2 => 'Added 2 songs',
            0 => 'Already up to date',
            _ => 'incomplete playlist',
          }),
          findsOneWidget,
        );
      }
      sync.automatic(true);
      await tester.pump();
      expect(find.text('Syncing…'), findsOneWidget);
      sync.automatic(false);
      await tester.pumpAndSettle();
      expect(find.textContaining('incomplete playlist'), findsNothing);
      await tap('Unlink playlist');
      expect(find.textContaining('All local songs will stay'), findsOneWidget);
      await tap('Cancel');
      expect(container.read(_links), isNotNull);
      await tap('Unlink playlist');
      await tap('Unlink playlist');
      expect(container.read(_links), isNull);
      expect(find.text('Open'), findsOneWidget);
    });
  }

  testWidgets(
    'narrow dark Material dialog supports long names and larger text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final link = ExternalPlaylistLink(
        playlistId: 'local',
        providerId: 'catalog',
        providerName: 'Spotify Web',
        remoteId: 'abc',
        name:
            'Instrumental soundtracks for long journeys through the mountains',
        lastSync: DateTime(2026),
        revision: 'initial',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            externalPlaylistLinksProvider.overrideWith(
              (_) async => {'local': link},
            ),
            playlistSyncProvider.overrideWith(_Sync.new),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.3)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPlaylistSyncDialog(context, 'local'),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text(link.name), findsOneWidget);
      expect(find.text(link.providerName), findsOneWidget);
      for (final label in ['Sync now', 'Unlink playlist']) {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
