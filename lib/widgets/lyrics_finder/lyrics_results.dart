import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mornye/widgets/song_details/song_words.dart' show SongLyrics;

typedef LyricsProviderLoader = Future<List<String>> Function();
typedef LyricsProviderFetcher =
    Future<Map<String, dynamic>> Function(String provider);

/// What a lyrics result is, for its label in the finder.
enum LyricsResultKind {
  wordSynced,
  synced,
  plain,
  instrumental,
  none,
  unavailable;

  /// Whether the lines carry times.
  bool get timed => this == wordSynced || this == synced;
}

/// One provider's answer in the finder.
class LyricsProviderResult {
  LyricsProviderResult(this.lyrics, this.kind);

  factory LyricsProviderResult.fromBridge(Map<String, dynamic> result) {
    if (result['unavailable'] == true) return unavailable;
    final lyrics = result['lyrics']?.toString() ?? '';
    if (result['instrumental'] == true) {
      return LyricsProviderResult(lyrics, LyricsResultKind.instrumental);
    }
    if (_previewLines(lyrics).isEmpty) return none;
    final synced =
        result['sync_type'] == 'LINE_SYNCED' ||
        result['sync_type'] == 'WORD_SYNCED';
    return LyricsProviderResult(
      lyrics,
      !synced
          ? LyricsResultKind.plain
          : _wordTiming.hasMatch(lyrics)
          ? LyricsResultKind.wordSynced
          : LyricsResultKind.synced,
    );
  }

  static final none = LyricsProviderResult('', LyricsResultKind.none);
  static final unavailable = LyricsProviderResult(
    '',
    LyricsResultKind.unavailable,
  );

  // Only a timestamp starting text on a timed line counts. A closing
  // timestamp or a time inside a metadata tag is not a word.
  static final _wordTiming = RegExp(
    r'^[ \t]*\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\][^\r\n]*?'
    r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>[ \t]*[^\s<\]]',
    multiLine: true,
  );

  final String lyrics;
  final LyricsResultKind kind;

  bool get usable =>
      kind != LyricsResultKind.none && kind != LyricsResultKind.unavailable;

  /// The lines as the preview shows them; null when it has no words.
  late final SongLyrics? words =
      (kind.timed ? SongLyrics.parse(lyrics, null) : null) ??
      SongLyrics.parse(null, _previewLines(lyrics).join('\n'));

  late final int lineCount = _previewLines(lyrics).length;

  /// What is written into a file. An instrumental answer without text is the
  /// tag that says so.
  String get text => lyrics.trim().isEmpty ? '[instrumental:true]' : lyrics;
}

final _tags = RegExp(r'\[[^\]]*\]|<[^>]*>');

/// Multi-person lyrics mark each line's singer, as in `[00:01.00]v1:Words`.
final _voice = RegExp(r'^v\d+:');

/// The first [limit] lines of lyric text, without timestamps, word timing,
/// singer marks or header tags such as `[ar:...]`. A negative [limit]
/// returns every line.
List<String> lyricsPreviewLines(String lyrics, {int limit = 3}) {
  final lines = _previewLines(lyrics);
  return (limit < 0 ? lines : lines.take(limit)).toList();
}

// A provider check needs just the first word, and the batch shows two
// lines. Leave the rest of the text untouched until it is actually shown.
Iterable<String> _previewLines(String lyrics) sync* {
  for (final raw in LineSplitter.split(lyrics)) {
    final text = raw.replaceAll(_tags, '').trim().replaceFirst(_voice, '');
    if (text.isNotEmpty) yield text;
  }
}

/// Lyrics a person looked over and chose.
@immutable
class FoundLyrics {
  const FoundLyrics(this.result, {required this.provider, this.source = ''});

  final LyricsProviderResult result;
  final String provider;

  /// The provider's name.
  final String source;

  /// What is written into a file, see [LyricsProviderResult.text].
  String get text => result.text;
}

/// Asks every enabled provider for one song's lyrics and keeps one answer on
/// show: the best at first, then the one the person picks.
class LyricsSearch extends ChangeNotifier {
  LyricsSearch({
    required this.load,
    required this.fetch,
    this.prefer,
    this.preferBestTiming = true,
  });

  final LyricsProviderLoader load;
  final LyricsProviderFetcher fetch;

  /// The provider whose answer is shown first when it has one.
  final String? prefer;

  final bool preferBestTiming;

  /// Searches at once; the rest wait their turn so a long provider list
  /// does not occupy every native worker.
  static const _concurrency = 4;

  /// How long a provider further up is waited for: until then only the first
  /// one with timed lyrics is shown, later any timed one, then anything.
  static const timedWait = Duration(milliseconds: 2500);
  static const anyWait = Duration(seconds: 6);

  // Allow nearby word timing to beat a line result. A slow source must
  // not hold up the preview or replace lyrics already being read.
  static const wordWait = Duration(milliseconds: 350);

  List<String>? _providers;
  List<LyricsProviderResult?> _results = const [];
  int? _shown;
  int _run = 0;
  Timer? _timer;
  Timer? _wordTimer;
  bool _anyTimed = false;
  bool _anyUsable = false;
  bool _disposed = false;

  /// The enabled providers in priority order; null until they are known.
  List<String>? get providers => _providers;

  /// The answer of the provider at [index]; null while it is asked.
  LyricsProviderResult? resultAt(int index) => _results[index];

  /// The provider whose lyrics are on show; null before there are any.
  int? get shown => _shown;

  LyricsProviderResult? get result => switch (_shown) {
    final shown? => _results[shown],
    null => null,
  };

  /// Whether every provider has answered.
  bool get done => _providers != null && !_results.contains(null);

  /// Whether no provider could be asked, rather than none having lyrics.
  bool get unreachable =>
      done &&
      _results.isNotEmpty &&
      _results.every((result) => result!.kind == LyricsResultKind.unavailable);

  Future<void> start() async {
    final run = ++_run;
    _timer?.cancel();
    _wordTimer?.cancel();
    _wordTimer = null;
    _providers = null;
    _results = const [];
    _shown = null;
    _anyTimed = _anyUsable = false;
    notifyListeners();
    List<String> providers;
    try {
      providers = await load();
    } catch (_) {
      providers = const [];
    }
    if (_disposed || run != _run) return;
    _providers = providers;
    final results = _results = List.filled(providers.length, null);
    _timer = Timer(timedWait, () {
      _anyTimed = true;
      _timer = Timer(anyWait - timedWait, () {
        _anyUsable = true;
        _settle();
      });
      _settle();
    });
    notifyListeners();
    var next = 0;
    Future<void> worker() async {
      while (!_disposed && run == _run && next < providers.length) {
        final index = next++;
        LyricsProviderResult result;
        try {
          result = LyricsProviderResult.fromBridge(
            await fetch(providers[index]),
          );
        } catch (_) {
          result = LyricsProviderResult.unavailable;
        }
        if (_disposed || run != _run) return;
        results[index] = result;
        _settle();
      }
    }

    await Future.wait([for (var i = 0; i < _concurrency; i++) worker()]);
  }

  void show(int index) {
    if (index == _shown || !(_results[index]?.usable ?? false)) return;
    _timer?.cancel();
    _wordTimer?.cancel();
    _shown = index;
    notifyListeners();
  }

  /// Shows an answer once it is clear which one is best, and leaves it there.
  void _settle() {
    if (_disposed) return;
    _shown ??= _best();
    if (_shown != null || done) {
      _timer?.cancel();
      _wordTimer?.cancel();
    }
    notifyListeners();
  }

  int? _best() {
    final preferred = prefer == null ? -1 : _providers!.indexOf(prefer!);
    if (preferred >= 0 && !_anyTimed) {
      final result = _results[preferred];
      if (result == null) return null;
      if (result.usable) return preferred;
    }
    int? line;
    for (final (index, result) in _results.indexed) {
      if (result == null) {
        if (!_anyTimed && line == null) return null;
      } else if (!preferBestTiming && result.usable) {
        return index;
      } else if (result.kind == LyricsResultKind.wordSynced) {
        return index;
      } else if (result.kind == LyricsResultKind.synced) {
        line ??= index;
      }
    }
    if (line != null) {
      if (done || _anyTimed) return line;
      _wordTimer ??= Timer(wordWait, _settle);
      return _wordTimer!.isActive ? null : line;
    }
    if (!done && !_anyUsable) return null;
    int? first(bool Function(LyricsResultKind kind) test) {
      final index = _results.indexWhere(
        (result) => result != null && test(result.kind),
      );
      return index < 0 ? null : index;
    }

    return first((kind) => kind == LyricsResultKind.plain) ??
        first((kind) => kind == LyricsResultKind.instrumental);
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _wordTimer?.cancel();
    super.dispose();
  }
}
