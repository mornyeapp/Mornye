import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/artist_picture_finder.dart';
import 'package:mornye/services/artist_picture_store.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const _artist = 'Nova Lane';
const _found = 'https://img.example.test/found.jpg';
const _saved = 'https://img.example.test/saved.jpg';

void main() {
  late Directory root;
  late File source;
  late ArtistPictureStore store;
  late Map<String, String> saved;
  late List<String> searches;
  late List<String> checks;
  var readable = true;
  var resizes = 0;

  ProviderContainer container({
    // The lookup is off until the person turns it on.
    AppSettings settings = const AppSettings(libraryArtistPictures: true),
    List<ArtistPictureSource> sources = const [
      (id: 'provider-a', filter: 'artist'),
    ],
    bool offline = false,
    Future<List<Map<String, dynamic>>> Function(String query)? search,
    bool? Function(String url)? standIn,
  }) {
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        artistPictureStoreProvider.overrideWithValue(store),
        savedArtistPictureProvider.overrideWith(
          (ref, artist) async => saved[artist],
        ),
        artistPictureSourcesProvider.overrideWithValue(sources),
        artistPictureOfflineProvider.overrideWithValue(() async => offline),
        artistPictureSearchProvider.overrideWithValue((source, query) {
          searches.add('${source.id}:$query');
          return search?.call(query) ??
              Future.value([
                {'name': query, 'item_type': 'artist', 'images': _found},
              ]);
        }),
        artistPictureStandInProvider.overrideWithValue((url) async {
          checks.add(url);
          return standIn == null ? false : standIn(url);
        }),
        artistPictureLookupProvider.overrideWith(
          (ref) => ArtistPictureLookup(ref, pause: Duration.zero),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// What the artist's row shows now, read afresh.
  Future<ArtistPortrait?> shown(ProviderContainer container) {
    container.invalidate(savedArtistPictureProvider(_artist));
    container.invalidate(libraryArtistPictureProvider(_artist));
    return container.read(libraryArtistPictureProvider(_artist).future);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('artist_picture_test_');
    source = File(p.join(root.path, 'picked.png'));
    await source.writeAsBytes([1, 2, 3]);
    readable = true;
    store = ArtistPictureStore(
      directory: () async => root,
      resize: (input, output) async {
        resizes++;
        if (!readable) return false;
        await File(input).copy(output);
        return true;
      },
    );
    saved = {};
    searches = [];
    checks = [];
  });

  tearDown(() async {
    debugArtistPicturePicker = null;
    await root.delete(recursive: true);
  });

  test('the chosen picture wins over the saved page, which wins over one '
      'found by name', () async {
    final pictures = container();
    await store.saveLookup(_artist, _found);
    saved[_artist] = _saved;
    final chosen = await store.setCustom(_artist, source.path);

    expect(await shown(pictures), (uri: chosen, custom: true));
    await store.removeCustom(_artist);
    expect(await shown(pictures), (uri: _saved, custom: false));
    saved.clear();
    expect(await shown(pictures), (uri: _found, custom: false));
    await pictures.read(artistPictureLookupProvider).idle;
    expect(searches, isEmpty, reason: 'an artist with a picture is not asked');
  });

  test('an artist without a picture is looked up once by name', () async {
    final pictures = container();
    final lookup = pictures.read(artistPictureLookupProvider);
    final changes = <ArtistPortrait?>[];
    pictures.listen(
      libraryArtistPictureProvider(_artist),
      (_, next) => changes.add(next.value),
      fireImmediately: true,
    );

    expect(
      await pictures.read(libraryArtistPictureProvider(_artist).future),
      isNull,
    );
    await lookup.idle;
    expect(searches, ['provider-a:$_artist']);
    // The row watching it gets the picture without being asked for again.
    expect(await pictures.read(libraryArtistPictureProvider(_artist).future), (
      uri: _found,
      custom: false,
    ));
    expect(changes.last, (uri: _found, custom: false));

    expect(await shown(pictures), (uri: _found, custom: false));
    await lookup.idle;
    expect(searches, hasLength(1));
  });

  test('a name nothing was found for is not asked again', () async {
    final pictures = container(search: (_) async => const []);
    final lookup = pictures.read(artistPictureLookupProvider);
    expect(await shown(pictures), isNull);
    await lookup.idle;
    expect(searches, hasLength(1));
    expect((await store.read(_artist))?.lookedUp, isNotNull);

    expect(await shown(pictures), isNull);
    await lookup.idle;
    expect(searches, hasLength(1));
  });

  test('a picture kept earlier is checked once, and a stand-in gives way to '
      'a cover', () async {
    final pictures = container(
      search: (_) async => const [],
      standIn: (url) => url == _saved,
    );
    final lookup = pictures.read(artistPictureLookupProvider);
    await store.saveLookup(_artist, _found);
    saved[_artist] = _saved;
    expect(await shown(pictures), (uri: _saved, custom: false));
    await lookup.idle;
    // The saved page showed a stand-in; the one found by name is real.
    expect(await shown(pictures), (uri: _found, custom: false));
    await lookup.idle;
    expect(await shown(pictures), (uri: _found, custom: false));
    await lookup.idle;
    expect(checks, [_saved, _found]);

    // Another start knows both answers.
    final later = container();
    expect(await shown(later), (uri: _found, custom: false));
    await later.read(artistPictureLookupProvider).idle;
    expect(checks, hasLength(2));
    expect(searches, isEmpty);
  });

  test('a stand-in found by name is dropped, and the name is looked up '
      'again', () async {
    final pictures = container(standIn: (_) => true);
    final lookup = pictures.read(artistPictureLookupProvider);
    await store.saveLookup(_artist, _found);
    await shown(pictures);
    await lookup.idle;
    expect(await shown(pictures), isNull);
    await lookup.idle;
    expect(searches, hasLength(1));
    expect((await store.read(_artist))?.found, isNull);
    expect(await shown(pictures), isNull);
    await lookup.idle;
    expect(searches, hasLength(1), reason: 'not asked again for a month');
  });

  test('a server that does not answer keeps the picture and is not asked '
      'again in this run', () async {
    final pictures = container(standIn: (_) => null);
    final lookup = pictures.read(artistPictureLookupProvider);
    await store.saveLookup(_artist, _found);
    for (var i = 0; i < 2; i++) {
      expect(await shown(pictures), (uri: _found, custom: false));
      await lookup.idle;
    }
    expect(checks, [_found]);
    expect((await store.read(_artist))?.checked, isNull);
  });

  test('nothing is asked while turned off, offline or without an '
      'extension, and the name stays to be asked later', () async {
    for (final pictures in [
      container(settings: const AppSettings()),
      container(offline: true),
      container(sources: const []),
    ]) {
      expect(await shown(pictures), isNull);
      await pictures.read(artistPictureLookupProvider).idle;
    }
    expect(searches, isEmpty);
    expect(await store.read(_artist), isNull);
  });

  test(
    'a lookup that fails everywhere leaves the name to be asked later',
    () async {
      final pictures = container(
        search: (_) => Future.error(const SocketException('down')),
      );
      expect(await shown(pictures), isNull);
      await pictures.read(artistPictureLookupProvider).idle;
      expect(searches, hasLength(1));
      expect(await store.read(_artist), isNull);
    },
  );

  testWidgets('an artist page opens with the picture of the list', (
    tester,
  ) async {
    final file = File(p.join(root.path, 'portrait.png'))
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8A'
          'AwMCAO+aRZkAAAAASUVORK5CYII=',
        ),
      );
    final answer = Completer<ArtistPortrait?>();
    addTearDown(
      () => imageCache
        ..clear()
        ..clearLiveImages(),
    );
    Widget picture(int width) => SizedBox.square(
      dimension: 100,
      child: LibraryArtistPicture(
        artist: _artist,
        cacheWidth: width,
        fallback: (_) => const Text('own cover'),
      ),
    );
    Future<void> pump(List<int> widths) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryArtistPictureProvider.overrideWith((_, _) => answer.future),
        ],
        child: MaterialApp(
          home: Column(children: [for (final width in widths) picture(width)]),
        ),
      ),
    );
    List<int?> shown() => [
      for (final image in tester.widgetList<Image>(find.byType(Image)))
        (image.image as ResizeImage).width,
    ];

    await pump(const [104]);
    expect(find.text('own cover'), findsNothing, reason: 'still reading');
    answer.complete((uri: file.path, custom: false));
    await tester.pump();
    await tester.pump();
    expect(shown(), [104]);
    await pump(const [104, 640]);
    expect(find.text('own cover'), findsNothing);
    expect(
      shown(),
      unorderedEquals([104, 104, 640]),
      reason: 'the small one until 640 is read',
    );
  });

  testWidgets('an artist menu chooses a picture and removes it again', (
    tester,
  ) async {
    final pictures = container(sources: const []);
    late BuildContext rowContext;
    late WidgetRef rowRef;
    // The store reads real files, which the test clock does not run: the
    // picture is read outside it, and kept while the row is built.
    Future<void> settle() async {
      await tester.runAsync(
        () => pictures.read(libraryArtistPictureProvider(_artist).future),
      );
      await tester.pump();
    }

    // Started on the test clock, the first read would never end.
    await tester.runAsync(
      () async =>
          pictures.listen(libraryArtistPictureProvider(_artist), (_, _) {}),
    );
    await settle();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: pictures,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                rowContext = context;
                rowRef = ref;
                return SizedBox.square(
                  dimension: 52,
                  child: LibraryArtistPicture(
                    artist: _artist,
                    cacheWidth: 104,
                    fallback: (_) => const Text('own cover'),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    List<String> labels() => [
      for (final action in artistPictureMenuActions(
        rowContext,
        rowRef,
        _artist,
      ))
        action.label,
    ];
    Future<void> select(String label, Future<bool> Function() done) =>
        tester.runAsync(() async {
          artistPictureMenuActions(
            rowContext,
            rowRef,
            _artist,
          ).firstWhere((action) => action.label == label).onSelected!();
          for (var i = 0; i < 200 && !await done(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          // What follows the awaited step in the action.
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });

    await settle();
    expect(find.text('own cover'), findsOneWidget);
    expect(labels(), ['Choose Picture']);

    debugArtistPicturePicker = (_) async => source.path;
    await select(
      'Choose Picture',
      () async => await store.customPath(_artist) != null,
    );
    await settle();
    final chosen = await tester.runAsync(() => store.customPath(_artist));
    expect(
      tester
          .widget<LocalOrNetworkCoverImage>(
            find.byType(LocalOrNetworkCoverImage),
          )
          .url,
      chosen,
    );
    expect(labels(), ['Choose Picture', 'Remove Picture']);

    await select(
      'Remove Picture',
      () async => await store.customPath(_artist) == null,
    );
    await settle();
    expect(find.byType(LocalOrNetworkCoverImage), findsNothing);
    expect(find.text('own cover'), findsOneWidget);
    expect(labels(), ['Choose Picture']);

    // An image that cannot be read says so and changes nothing.
    readable = false;
    final before = resizes;
    await select('Choose Picture', () async => resizes > before);
    await tester.pump();
    expect(find.text('Could not use this picture.'), findsOneWidget);
    expect(await tester.runAsync(() => store.customPath(_artist)), isNull);
    // Nothing picked changes nothing either.
    debugArtistPicturePicker = (_) async => null;
    readable = true;
    await select('Choose Picture', () async => true);
    expect(await tester.runAsync(() => store.customPath(_artist)), isNull);
  });
}
