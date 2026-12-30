import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/services/word_timing/song_word_timer.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:mornye/services/word_timing/word_timing_pack_store.dart';
import 'package:mornye/utils/lyrics_parser.dart';

/// Language packs that come when a test says so.
class FakePackStore extends WordTimingPackStore {
  FakePackStore([Iterable<String> here = const []]) {
    for (final id in here) {
      packs[id] = 36923569;
    }
  }

  final packs = <String, int>{};
  Completer<void>? arriving;
  void Function(int received)? progress;

  @override
  Future<File> file(WordTimingPack pack) async => File('/${pack.id}.tzf');

  @override
  Future<Map<String, int>> installed() async => {...packs};

  @override
  Future<void> remove(WordTimingPack pack) async => packs.remove(pack.id);

  @override
  Future<void> download(
    WordTimingPack pack,
    http.Client client,
    void Function(int received) progress,
  ) async {
    this.progress = progress;
    final arrival = arriving = Completer();
    if (client is FakeClient) client.closed = arrival;
    await arrival.future;
    packs[pack.id] = 36923569;
  }
}

/// Closing it breaks the download off, as a real one does.
class FakeClient extends http.BaseClient {
  Completer<void>? closed;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw UnimplementedError();

  @override
  void close() {
    final arrival = closed;
    if (arrival != null && !arrival.isCompleted) {
      arrival.completeError(http.ClientException('closed'));
    }
  }
}

class FakeTimesStore extends WordTimesStore {
  final songs = <String, WordTimes>{};

  @override
  Future<WordTimes?> read(String key) async => songs[key];

  @override
  Future<void> write(String key, WordTimes times) async => songs[key] = times;
}

/// Hears a song when a test says what it heard.
class FakeTimer extends SongWordTimer {
  final heard = <(WordTimingRequest, String, String?)>[];
  Completer<WordTimes>? answer;

  @override
  Future<WordTimes> time(
    WordTimingRequest request, {
    required String model,
    String? language,
  }) {
    heard.add((request, model, language));
    return (answer = Completer()).future;
  }

  @override
  void cancel() {
    final waiting = answer;
    if (waiting != null && !waiting.isCompleted) {
      waiting.completeError(const AudioAnalysisCancelled());
    }
  }

  @override
  void dispose() {}

  /// Every word of the song on show, a tenth of a second apart.
  void find() {
    final lyrics = heard.last.$1.lyrics;
    answer!.complete(
      WordTimes([
        for (final line in lyrics.lines)
          [
            for (final (index, _) in wordTimingParts(line.text).indexed)
              line.time.inMilliseconds + index * 100,
          ],
      ]),
    );
  }

  void miss() => answer!.complete(
    WordTimes([for (final _ in heard.last.$1.lyrics.lines) null]),
  );
}

class _NoEvents extends SourceMetadataEvents {
  @override
  Future<void> publish(String source) async {}
}

const lineLyrics =
    '[00:01.00]I will be waiting for you when the morning comes\n'
    '[00:05.00]And the light that you have is all that I know\n'
    '[00:09.00]What would you do with the rest of the night';

/// The player's metadata of a song with [lyrics].
Future<PlayerMetadataController> songWithLyrics(
  String lyrics, {
  String path = '/music/song.flac',
}) async {
  final metadata = PlayerMetadataController(
    readMetadata: (_) async => {'lyrics': lyrics},
    parseLyrics: (raw) async => LyricsParser.parse(raw),
    metadataEvents: _NoEvents(),
  );
  await metadata.load(
    MediaItem(
      id: path,
      title: 'Tidewater',
      artist: 'Example Artist',
      duration: const Duration(minutes: 3),
      extras: {'source': path},
    ),
  );
  return metadata;
}
