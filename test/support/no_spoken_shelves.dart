import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';

/// Home's Radio shelves with nothing started or new. The real providers read
/// databases a widget test does not have, and Home would wait on them.
final List<Override> noSpokenShelves = [
  podcastInProgressProvider.overrideWith((ref) async => const []),
  podcastLatestProvider.overrideWith((ref) async => const []),
  audiobooksInProgressProvider.overrideWith((ref) async => const []),
];
