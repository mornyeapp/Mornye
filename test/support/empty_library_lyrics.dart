import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:mornye/providers/library_lyrics_search_provider.dart';
import 'package:mornye/services/library_lyrics_search.dart';

/// Metadata-only search fixtures do not have audio files to index.
final List<Override> emptyLibraryLyrics = [
  libraryLyricsIndexProvider.overrideWith(
    (ref) => Stream.value(const LibraryLyricsIndexProgress(complete: true)),
  ),
  libraryLyricsSearchProvider.overrideWithBuild((ref, notifier) async => []),
];
