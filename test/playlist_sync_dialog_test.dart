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
      await tap('Preview');
      expect(find.text('Enter a valid playlist URL.'), findsOneWidget);
      await tester.enterText(
        find.byType(EditableText),
        'https://example.org/playlist/abc',
      );
      await tap('Preview');
      expect(find.text('Road trip'), findsOneWidget);
      expect(find.text('0 tracks'), findsOneWidget);
      expect(container.read(_links), isNull);
      await tap('Link playlist');
      expect(find.text('Catalog'), findsOneWidget);
      expect(find.textContaining('Last synced'), findsOneWidget);
      expect(find.text('Already up to date'), findsOneWidget);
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
            2 => 'Added 2 tracks',
            0 => 'Already up to date',
            _ => 'incomplete playlist',
          }),
          findsOneWidget,
        );
      }
      await tap('Unlink playlist');
      expect(find.textContaining('All local tracks will stay'), findsOneWidget);
      await tap('Cancel');
      expect(container.read(_links), isNotNull);
      await tap('Unlink playlist');
      await tap('Unlink playlist');
      expect(container.read(_links), isNull);
      expect(find.text('Open'), findsOneWidget);
    });
  }
}
