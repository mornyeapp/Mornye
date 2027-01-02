import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/media_session_filter.dart';
import 'package:mornye/services/romanization/text_romanizer.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/lyrics_timeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('LockScreenLyrics');

/// Synced lyrics as the lock screen shows them: the lead line being sung,
/// and no line before the first one, in a break of [minimumBreak] or more,
/// or after the last line's known end. Backing vocals never replace it,
/// nor does a line starting with it, such as a translation timed with the
/// line it translates. A line longer than [partLength] shows in parts, each from when it is
/// sung, since the system cuts a long title short.
class LockScreenLyricTimeline {
  LockScreenLyricTimeline(
    List<LyricLine> lines, {
    Duration offset = Duration.zero,
    LockScreenLyricsPreference preference = LockScreenLyricsPreference.original,
  }) : _rows = _rowsOf(lyricsShiftedBy(lines, offset), preference);

  /// The shortest silence that shows the song's own title again. Shorter
  /// pauses keep the line, so the title does not flicker between lines.
  static const minimumBreak = Duration(seconds: 3);

  /// About as many characters as a phone's lock screen and notification
  /// show of a title before cutting it short with an ellipsis. A wide
  /// character (Chinese, Japanese, Korean) counts as two.
  static const partLength = 24;

  /// The shortest time a part stays, so it can be read before the next.
  /// A line sung too fast for that shows in fewer, longer parts.
  static const minimumPart = Duration(milliseconds: 1500);

  /// The pace of a line with no known end, for timing its parts, and the
  /// slowest pace a line keeps when the next one starts long after it (an
  /// instrumental break).
  static const _paceWithoutEnd = Duration(milliseconds: 70);
  static const _slowestPace = Duration(milliseconds: 150);

  static final _whitespace = RegExp(r'\s+');

  /// Sung lines, and empty rows where a break starts, in time order.
  final List<LyricLine> _rows;

  /// The line sung at [position], or null for none, and when the next row
  /// starts, or null after the last one.
  ({String? line, Duration? next}) at(Duration position) {
    final index = LyricsParser.activeIndex(_rows, position);
    final next = index + 1 < _rows.length ? _rows[index + 1].time : null;
    final text = index < 0 ? '' : _rows[index].text;
    return (line: text.isEmpty ? null : text, next: next);
  }

  static List<LyricLine> _rowsOf(
    List<LyricLine> lines,
    LockScreenLyricsPreference preference,
  ) {
    final rows = <LyricLine>[];
    // When the singing stopped: an empty line, or the latest known end of
    // the lines sung so far. A line without an end lasts until the next.
    Duration? silentFrom;
    Duration? sungUntil;
    Duration? shownFrom;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line.isBackground) continue;
      final original = line.text.replaceAll(_whitespace, ' ').trim();
      if (original.isEmpty) {
        silentFrom ??= line.time;
        continue;
      }
      if (line.time == shownFrom) continue;
      shownFrom = line.time;
      if (silentFrom != null && line.time - silentFrom >= minimumBreak) {
        rows.add(LyricLine(time: silentFrom, text: ''));
      }
      // Even when the displayed words differ, the source decides where
      // the singing ends, including an end given only by its last word.
      final end = _endOf(line);
      rows.addAll(
        _partsOf(line, original, preference, end, _nextStart(lines, index)),
      );
      if (end == null) {
        sungUntil = null;
      } else if (sungUntil == null || end > sungUntil) {
        sungUntil = end;
      }
      silentFrom = sungUntil;
    }
    if (silentFrom != null) rows.add(LyricLine(time: silentFrom, text: ''));
    return List.unmodifiable(rows);
  }

  static Duration? _endOf(LyricLine line) {
    var end = line.end;
    final lastWord = line.words.lastOrNull?.end;
    if (lastWord != null && (end == null || lastWord > end)) end = lastWord;
    return end != null && end > line.time ? end : null;
  }

  /// When the lead line after [index] starts, or null after the last one.
  static Duration? _nextStart(List<LyricLine> lines, int index) {
    final time = lines[index].time;
    for (var next = index + 1; next < lines.length; next++) {
      final line = lines[next];
      if (!line.isBackground && line.time > time) return line.time;
    }
    return null;
  }

  static (String, List<LyricWord>) _displayOf(
    LyricLine line,
    String original,
    LockScreenLyricsPreference preference,
    Duration? end,
  ) {
    if (preference == LockScreenLyricsPreference.original) {
      return (original, line.words);
    }
    final (text, words) = preference == LockScreenLyricsPreference.romanization
        ? (line.romanization, line.romanizationWords)
        : (line.translation, line.translationWords);
    final alternative = text?.replaceAll(_whitespace, ' ').trim() ?? '';
    if (alternative.isEmpty) return (original, line.words);
    // The parsers check that the words spell the saved text. Their starts
    // can still fall outside this lead line, so use steady pacing then.
    if (words.isNotEmpty &&
        (words.last.time < line.time ||
            (end != null && words.last.time >= end))) {
      return (alternative, const []);
    }
    return (alternative, words);
  }

  /// Parts start at their first word, or at a steady pace without word
  /// timing. Every part starts before [nextStart], so a line never shows
  /// over the one after it.
  static List<LyricLine> _partsOf(
    LyricLine line,
    String original,
    LockScreenLyricsPreference preference,
    Duration? own,
    Duration? nextStart,
  ) {
    var end = own;
    if (nextStart != null && (end == null || nextStart < end)) end = nextStart;
    final (text, words) = _displayOf(line, original, preference, end);
    end ??= line.time + _paceWithoutEnd * text.length;
    final slowest = line.time + _slowestPace * text.length;
    if (own == null && end > slowest) end = slowest;
    for (var count = lyricPartCount(text, partLength); count > 1; count--) {
      final starts = lyricPartStarts(text, count);
      final parts = starts.length;
      final times = [
        line.time,
        for (final start in starts.skip(1))
          _timeAt(line.time, words, text, start, end),
      ];
      var readable = parts > 1;
      for (var part = 0; part < parts && readable; part++) {
        final until = part + 1 < parts ? times[part + 1] : end;
        readable = until - times[part] >= minimumPart;
      }
      if (!readable) continue;
      return [
        for (var part = 0; part < parts; part++)
          LyricLine(
            time: times[part],
            text: text
                .substring(
                  starts[part],
                  part + 1 < parts ? starts[part + 1] : text.length,
                )
                .trim(),
          ),
      ];
    }
    return [LyricLine(time: line.time, text: text)];
  }

  /// When the character at [offset] of [text] is sung.
  static Duration _timeAt(
    Duration start,
    List<LyricWord> words,
    String text,
    int offset,
    Duration end,
  ) {
    if (words.isNotEmpty) {
      // Spacing differs between the words and the tidied text, so count
      // the letters before [offset] and find the word that holds the next.
      var before = text.substring(0, offset).replaceAll(_whitespace, '').length;
      for (final word in words) {
        final letters = word.text.replaceAll(_whitespace, '').length;
        if (before < letters) {
          return word.time < start ? start : word.time;
        }
        before -= letters;
      }
    }
    return start + (end - start) * (offset / text.length);
  }
}

/// How many parts [text] needs so that none is wider than [maxWidth]
/// characters, counting a wide character as two (see [lyricTextWidth]).
@visibleForTesting
int lyricPartCount(String text, int maxWidth) {
  final width = lyricTextWidth(text);
  if (width <= maxWidth) return 1;
  for (var count = (width / maxWidth).ceil(); ; count++) {
    final starts = lyricPartStarts(text, count);
    var fits = true;
    for (var part = 0; part < starts.length && fits; part++) {
      final until = part + 1 < starts.length ? starts[part + 1] : text.length;
      fits =
          lyricTextWidth(text.substring(starts[part], until).trim()) <=
          maxWidth;
    }
    // A single word wider than the lock screen cannot fit however the
    // line is cut; stop once more parts only cut words.
    if (fits || count >= text.length || count * maxWidth >= width * 2) {
      return count;
    }
  }
}

/// Where each of [count] parts of about equal width starts in [text], the
/// first at 0. A part ends after a space, preferably one after punctuation
/// near the even split, or after Chinese and Japanese punctuation; text
/// without either is cut at the even split.
@visibleForTesting
List<int> lyricPartStarts(String text, int count) {
  final widths = [for (final rune in text.runes) _runeWidth(rune)];
  final chars = text.runes.toList();
  // Code unit offsets of each rune, so substrings keep surrogate pairs.
  final offsets = <int>[];
  var unit = 0;
  for (final rune in chars) {
    offsets.add(unit);
    unit += rune > 0xFFFF ? 2 : 1;
  }
  final total = widths.fold(0, (sum, width) => sum + width);
  final window = total / count * 0.35;
  final starts = [0];
  for (var part = 1; part < count; part++) {
    final ideal = total * part / count;
    int? best;
    var bestScore = double.infinity;
    var position = 0;
    for (var index = 0; index < chars.length; index++) {
      if (index > 0 &&
          offsets[index] > starts.last &&
          _breaksBefore(chars, index)) {
        final distance = (position - ideal).abs();
        final score = _afterPunctuation(chars, index)
            ? distance - window
            : distance;
        if (score < bestScore) {
          bestScore = score;
          best = index;
        }
      }
      position += widths[index];
    }
    if (best == null || bestScore > window * 2) {
      // No space or punctuation near the even split: cut there.
      var at = 0;
      var width = 0;
      while (at < chars.length && width < ideal) {
        width += widths[at];
        at++;
      }
      best = at;
    }
    final start = best < offsets.length ? offsets[best] : text.length;
    if (start <= starts.last || start >= text.length) break;
    starts.add(start);
  }
  return starts;
}

/// The width [text] takes on screen in characters, a wide character
/// (Chinese, Japanese, Korean, full width forms) counting as two.
@visibleForTesting
int lyricTextWidth(String text) =>
    text.runes.fold(0, (sum, rune) => sum + _runeWidth(rune));

int _runeWidth(int rune) =>
    (rune >= 0x1100 && rune <= 0x115F) ||
        (rune >= 0x2E80 && rune <= 0xA4CF) ||
        (rune >= 0xAC00 && rune <= 0xD7A3) ||
        (rune >= 0xF900 && rune <= 0xFAFF) ||
        (rune >= 0xFE30 && rune <= 0xFE4F) ||
        (rune >= 0xFF00 && rune <= 0xFF60) ||
        (rune >= 0xFFE0 && rune <= 0xFFE6)
    ? 2
    : 1;

const _wideStops = {0x3001, 0x3002, 0xFF0C, 0xFF01, 0xFF1F, 0xFF1B, 0xFF1A};
const _stops = {0x2C, 0x3B, 0x3A, 0x2E, 0x21, 0x3F, 0x29};

/// Whether a part may start at rune [index]: after a space, or after
/// Chinese and Japanese punctuation, which has no space after it.
bool _breaksBefore(List<int> runes, int index) {
  final previous = runes[index - 1];
  return (previous == 0x20 && runes[index] != 0x20) ||
      _wideStops.contains(previous);
}

/// Whether the break at rune [index] follows punctuation, a natural pause.
bool _afterPunctuation(List<int> runes, int index) {
  final previous = runes[index - 1];
  if (_wideStops.contains(previous)) return true;
  return previous == 0x20 && index > 1 && _stops.contains(runes[index - 2]);
}

/// Whether the lock screen is showing. Android reports the screen on with
/// the keyguard up. iOS tells an app nothing about the lock screen, so
/// there it is whether Mornye is in the background, which includes it.
Stream<bool> lockScreenShowing() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const EventChannel(
      'com.zarz.mornye/lock_screen',
    ).receiveBroadcastStream().map((showing) => showing == true);
  }
  return _inBackground();
}

/// Whether the display is currently interactive (awake). Used on Android so
/// widget-only lyric updates pause while the screen is off in a pocket.
Stream<bool> screenInteractive() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const EventChannel(
      'com.zarz.mornye/screen_interactive',
    ).receiveBroadcastStream().map((interactive) => interactive != false);
  }
  return Stream<bool>.value(true);
}

Stream<bool> _inBackground() {
  bool hidden(AppLifecycleState? state) =>
      state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
  AppLifecycleListener? listener;
  late final StreamController<bool> states;
  states = StreamController<bool>(
    onListen: () {
      states.add(hidden(WidgetsBinding.instance.lifecycleState));
      listener = AppLifecycleListener(
        onStateChange: (state) => states.add(hidden(state)),
      );
    },
    onCancel: () {
      listener?.dispose();
      listener = null;
      return states.close();
    },
  );
  return states.stream.distinct();
}

/// The stored offset of the playing output (or the app-wide one) plus
/// the song's own, as the player times it.
Future<Duration> storedLyricsOffset(String title, String? artist) async {
  final prefs = await SharedPreferences.getInstance();
  return Duration(
    milliseconds:
        storedLyricsOutputOffsetMs(
          prefs,
          LyricsOutputWatcher.instance.current.value,
        ) +
        storedSongLyricsOffsetMs(prefs, songLyricsOffsetKey(title, artist)),
  );
}

/// A lyric line where it shows: in place of the song's title, or of its
/// artist with [keepTitle].
typedef PlacedLyricLine = ({String text, bool keepTitle});

/// The line the home screen widget shows, or null for the song as it is.
final widgetLyricLine = ValueNotifier<PlacedLyricLine?>(null);

/// Gives the lines of a song's saved lyrics the version a preference asks
/// for, where they were saved without it.
typedef LyricVersionFiller =
    Future<ParsedLyrics> Function(
      ParsedLyrics lyrics,
      LockScreenLyricsPreference preference,
    );

/// Shows the line being sung in place of the song's title on the lock
/// screen, or of its artist with [keepTitle], while the listener has it on.
///
/// It sits right before the system media session, under
/// `MediaSessionFilter`, so only the system sees the line. The app's own
/// listeners (Last.fm, Discord, Link) keep the real title. The widget gets
/// the line through [widgetLine] when the listener asks for it. CarPlay
/// shares the lock screen session, so keep its track metadata stable while
/// the car is the audio output. Lyrics come from the song and its `.mlrc`
/// file without an online search.
class LockScreenLyrics extends MediaSessionProxy {
  LockScreenLyrics(
    super.platform, {
    Stream<bool> Function()? lockScreen,
    Stream<bool> Function()? screenOn,
    PlayerMetadataController Function()? metadata,
    Future<Duration> Function(MediaItemMessage item)? lyricsOffset,
    Listenable? outputChanges,
    this.fillVersions,
    this.carAudioActive,
    ValueNotifier<PlacedLyricLine?>? widgetLine,
    this.restatePosition = false,
    DateTime Function()? now,
  }) : _lockScreen = lockScreen ?? lockScreenShowing,
       _screenOnStream = screenOn ?? screenInteractive,
       _createMetadata = metadata ?? PlayerMetadataController.new,
       _lyricsOffset =
           lyricsOffset ??
           ((item) => storedLyricsOffset(item.title, item.artist)),
       widgetLine = widgetLine ?? widgetLyricLine,
       _now = now ?? DateTime.now {
    // Each output may keep its own timing, and a timing may be edited.
    _inCar = carAudioActive?.call() ?? false;
    outputChanges?.addListener(_outputChanged);
  }

  /// Whether each change goes out after a state at the current position.
  /// iOS's Now Playing takes a changed item's elapsed time from the last
  /// state as it was, so the scrubber would jump back to it.
  final bool restatePosition;
  final bool Function()? carAudioActive;

  /// Without it, only versions saved with the song show.
  final LyricVersionFiller? fillVersions;
  late bool _inCar;

  /// The shortest time between two changes, below the rate at which
  /// Android drops notification updates.
  static const minimumInterval = Duration(milliseconds: 500);

  final Stream<bool> Function() _lockScreen;
  final Stream<bool> Function() _screenOnStream;
  final PlayerMetadataController Function() _createMetadata;

  /// The lyrics timing of an item: app-wide plus the song's own.
  final Future<Duration> Function(MediaItemMessage item) _lyricsOffset;

  /// What the widget shows of the line; see [inWidget].
  final ValueNotifier<PlacedLyricLine?> widgetLine;
  final DateTime Function() _now;

  bool _enabled = false;
  LockScreenLyricsPreference _preference = LockScreenLyricsPreference.original;
  bool _keepTitle = false;
  bool _inNotification = false;
  bool _inWidget = false;
  bool _showing = false;
  bool _screenOn = true;
  StreamSubscription<bool>? _lockScreenStates;
  StreamSubscription<bool>? _screenOnStates;
  PlayerMetadataController? _metadata;

  /// The media item [_metadata] reads, by id.
  String? _loadedId;
  Duration _offset = Duration.zero;

  /// The real media item and state, as the filter above sends them.
  SetMediaItemRequest? _item;
  PlaybackStateMessage? _state;

  LockScreenLyricTimeline? _timeline;

  /// The lyrics as they were read, and with [fillVersions] applied.
  ParsedLyrics? _timelineLyrics;
  ParsedLyrics? _filledLyrics;
  String? _timelineId;

  /// Counts the calls of [fillVersions], so a late one is dropped.
  int _fills = 0;

  /// The line being sung, or null for the song's own title and artist.
  String? _line;

  /// What the system was last given of [_line].
  PlacedLyricLine? _sent;
  Timer? _nextLine;
  Timer? _publishing;
  DateTime? _publishedAt;

  bool get enabled => _enabled;

  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    if (value) {
      _lockScreenStates = _lockScreen().listen(
        _setShowing,
        onError: (Object error) => _log.w('No lock screen state: $error'),
      );
      _screenOnStates = _screenOnStream().listen(
        _setScreenOn,
        onError: (Object error) => _log.w('No screen state: $error'),
      );
      _placesChanged();
      return;
    }
    unawaited(_lockScreenStates?.cancel());
    _lockScreenStates = null;
    unawaited(_screenOnStates?.cancel());
    _screenOnStates = null;
    _showing = false;
    _screenOn = true;
    _update();
    _metadata
      ?..removeListener(_lyricsChanged)
      ..dispose();
    _metadata = null;
    _loadedId = null;
    _clearTimeline();
  }

  /// Rebuild from the same file snapshot, even while the session is hidden.
  LockScreenLyricsPreference get preference => _preference;

  set preference(LockScreenLyricsPreference value) {
    if (value == _preference) return;
    _preference = value;
    _fillLyrics();
  }

  /// Whether the line takes the artist's place and the title stays.
  bool get keepTitle => _keepTitle;

  set keepTitle(bool value) {
    if (value == _keepTitle) return;
    _keepTitle = value;
    // A line on show moves to its new place.
    if (_publishing == null) _publish();
  }

  /// Whether the system also gets the line while the phone is unlocked,
  /// which is when the notification is read.
  bool get inNotification => _inNotification;

  set inNotification(bool value) {
    if (value == _inNotification) return;
    _inNotification = value;
    _placesChanged();
  }

  /// Whether [widgetLine] carries the line, locked or not.
  bool get inWidget => _inWidget;

  set inWidget(bool value) {
    if (value == _inWidget) return;
    _inWidget = value;
    _placesChanged();
  }

  /// Whether the line is followed at all: some place shows it.
  bool get _active => _onSession || _onWidget;

  bool get _onSession => _enabled && !_inCar && (_showing || _inNotification);

  bool get _onWidget => _enabled && _inWidget && _screenOn;

  /// [_line] as a place that is [on] shows it.
  PlacedLyricLine? _placed(bool on) {
    final line = _line;
    return on && line != null ? (text: line, keepTitle: _keepTitle) : null;
  }

  void _placesChanged() {
    _load();
    _update();
  }

  void _setShowing(bool showing) {
    if (showing == _showing) return;
    _showing = showing;
    if (showing) _load();
    _update();
  }

  void _setScreenOn(bool screenOn) {
    if (screenOn == _screenOn) return;
    _screenOn = screenOn;
    if (screenOn && _inWidget) _load();
    _update();
  }

  /// Reads the timing of [item]'s lyrics, each time the lock screen shows
  /// and for each song, since every song may have its own.
  void _loadOffset(MediaItemMessage item) {
    unawaited(
      _lyricsOffset(item).then((offset) {
        if (!_active || _item?.mediaItem.id != item.id) return;
        if (offset == _offset) return;
        _offset = offset;
        _rebuildTimeline();
      }, onError: (Object error) => _log.w('No lyrics offset: $error')),
    );
  }

  void _outputChanged() {
    final inCar = carAudioActive?.call() ?? false;
    if (_inCar != inCar) {
      _inCar = inCar;
      // Restore the real item immediately, even with a lyric update pending.
      _publishing?.cancel();
      _publishing = null;
      _publishedAt = null;
      _placesChanged();
      return;
    }
    final item = _item?.mediaItem;
    if (_active && item != null) _loadOffset(item);
  }

  /// Reads the current item's lyrics. A controller already reading the
  /// same item keeps what it has.
  void _load() {
    final item = _item?.mediaItem;
    if (!_active || item == null) return;
    _loadOffset(item);
    final metadata = _metadata ??= _createMetadata()
      ..addListener(_lyricsChanged);
    _loadedId = item.id;
    unawaited(
      metadata.load(
        MediaItem(
          id: item.id,
          title: item.title,
          album: item.album,
          artist: item.artist,
          duration: item.duration,
          extras: item.extras,
        ),
        // Playback streams an SAF song straight from its document and
        // publishes no resolved copy, so the lyrics are read from it.
        inspectUnresolvedContentUri: true,
      ),
    );
    _lyricsChanged();
  }

  void _lyricsChanged() {
    final metadata = _metadata;
    final id = _item?.mediaItem.id;
    if (metadata == null || id == null || _loadedId != id) return;
    final lyrics = metadata.lyrics;
    // A new source of the same song clears its lyrics until they are read
    // again; keep the line meanwhile.
    if (metadata.loading && lyrics.isEmpty && _timelineId == id) return;
    if (identical(lyrics, _timelineLyrics) && _timelineId == id) return;
    _timelineLyrics = lyrics;
    _timelineId = id;
    _fillLyrics();
  }

  /// Fills in the preferred version again, once there may be more of it.
  void versionsChanged() {
    if (_preference != LockScreenLyricsPreference.original) _fillLyrics();
  }

  /// Until the preferred version is there, a new song keeps its title and
  /// the same song its line.
  void _fillLyrics() {
    final fill = ++_fills;
    final lyrics = _timelineLyrics;
    if (lyrics == null) return;
    void show(ParsedLyrics filled) {
      if (fill != _fills) return;
      _filledLyrics = filled;
      _rebuildTimeline();
    }

    if (fillVersions case final fillVersions?
        when lyrics.synced &&
            _preference != LockScreenLyricsPreference.original) {
      unawaited(
        fillVersions(lyrics, _preference).then(
          show,
          onError: (Object error) {
            _log.w('No lyric versions: $error');
            show(lyrics);
          },
        ),
      );
      return;
    }
    show(lyrics);
  }

  void _rebuildTimeline() {
    final lyrics = _filledLyrics;
    if (lyrics == null) return;
    _timeline = lyrics.synced && lyrics.lines.isNotEmpty
        ? LockScreenLyricTimeline(
            lyrics.lines,
            offset: _offset,
            preference: _preference,
          )
        : null;
    _update();
  }

  void _clearTimeline() {
    _fills++;
    _timeline = null;
    _timelineLyrics = null;
    _filledLyrics = null;
    _timelineId = null;
  }

  /// Shows the line for now and waits for the next one.
  void _update() {
    _nextLine?.cancel();
    _nextLine = null;
    _show(_currentLine());
  }

  String? _currentLine() {
    final item = _item?.mediaItem;
    final state = _state;
    final timeline = _timeline;
    if (!_active ||
        item == null ||
        state == null ||
        timeline == null ||
        _timelineId != item.id ||
        !state.playing) {
      return null;
    }
    final advancing =
        state.processingState == AudioProcessingStateMessage.ready &&
        state.speed > 0;
    // While buffering the position holds, and so does the line.
    if (!advancing &&
        state.processingState != AudioProcessingStateMessage.buffering) {
      return null;
    }
    final position = advancing
        ? _positionAt(state, _now())
        : state.updatePosition;
    final (:line, :next) = timeline.at(position);
    if (advancing && next != null) {
      _nextLine = Timer((next - position) * (1 / state.speed), _update);
    }
    return line;
  }

  /// Where [state] has advanced to at [now], as the system works it out.
  static Duration _positionAt(PlaybackStateMessage state, DateTime now) {
    final elapsed = now.difference(state.updateTime);
    if (elapsed <= Duration.zero) return state.updatePosition;
    return state.updatePosition + elapsed * state.speed;
  }

  bool get _published =>
      _placed(_onSession) == _sent && _placed(_onWidget) == widgetLine.value;

  void _show(String? line) {
    _line = line;
    if (_published || _publishing != null) return;
    final since = _publishedAt == null
        ? null
        : _now().difference(_publishedAt!);
    if (since == null || since >= minimumInterval) {
      _publish();
      return;
    }
    _publishing = Timer(minimumInterval - since, () {
      _publishing = null;
      _publish();
    });
  }

  void _publish() {
    final item = _item;
    if (item == null || _published) return;
    final now = _publishedAt = _now();
    widgetLine.value = _placed(_onWidget);
    // The widget alone leaves the session as it is.
    final session = _placed(_onSession);
    if (session == _sent) return;
    _sent = session;
    final state = _state;
    final sends = [
      // Both go out now, in order, so no newer item can come between them.
      if (restatePosition && state != null)
        platform.setState(
          SetStateRequest(state: _state = _restated(state, now)),
        ),
      platform.setMediaItem(_shown(item)),
    ];
    unawaited(
      Future.wait(sends).then<void>(
        (_) {},
        onError: (Object error) => _log.w('Could not show lyrics: $error'),
      ),
    );
  }

  /// [request] with the line in [_sent] in its place.
  SetMediaItemRequest _shown(SetMediaItemRequest request) {
    final sent = _sent;
    if (sent == null) return request;
    final item = request.mediaItem;
    // The system shows the display fields first where an item has them.
    final (text: line, keepTitle: keep) = sent;
    final extras = <String, dynamic>{
      ...?item.extras,
      'mornye_lyric_line': line,
      'mornye_original_title': item.title,
      if (item.artist != null) 'mornye_original_artist': item.artist,
    };
    return SetMediaItemRequest(
      mediaItem: MediaItemMessage(
        id: item.id,
        title: keep ? item.title : line,
        album: item.album,
        artist: keep ? line : item.artist,
        genre: item.genre,
        duration: item.duration,
        artUri: item.artUri,
        playable: item.playable,
        displayTitle: keep || item.displayTitle == null
            ? item.displayTitle
            : line,
        displaySubtitle: keep && item.displaySubtitle != null
            ? line
            : item.displaySubtitle,
        displayDescription: item.displayDescription,
        rating: item.rating,
        isLive: item.isLive,
        extras: extras,
      ),
    );
  }

  /// [state] at the position it has reached at [now].
  static PlaybackStateMessage _restated(
    PlaybackStateMessage state,
    DateTime now,
  ) => PlaybackStateMessage(
    processingState: state.processingState,
    playing: state.playing,
    controls: state.controls,
    androidCompactActionIndices: state.androidCompactActionIndices,
    systemActions: state.systemActions,
    updatePosition:
        state.playing &&
            state.processingState == AudioProcessingStateMessage.ready
        ? _positionAt(state, now)
        : state.updatePosition,
    bufferedPosition: state.bufferedPosition,
    speed: state.speed,
    updateTime: now,
    errorCode: state.errorCode,
    errorMessage: state.errorMessage,
    repeatMode: state.repeatMode,
    shuffleMode: state.shuffleMode,
    captioningEnabled: state.captioningEnabled,
    queueIndex: state.queueIndex,
  );

  @override
  Future<void> setMediaItem(SetMediaItemRequest request) {
    final previous = _item?.mediaItem.id;
    _item = request;
    if (previous != request.mediaItem.id) {
      // Another song shows its own title until its lyrics are read.
      _nextLine?.cancel();
      _nextLine = null;
      _line = null;
      widgetLine.value = null;
      _clearTimeline();
    }
    _publishedAt = _now();
    _sent = _placed(_onSession);
    final sent = platform.setMediaItem(_shown(request));
    _load();
    return sent;
  }

  @override
  Future<void> setState(SetStateRequest request) {
    _state = request.state;
    final sent = platform.setState(request);
    if (_enabled) _update();
    return sent;
  }

  @override
  Future<void> stopService(StopServiceRequest request) {
    _item = null;
    _state = null;
    _line = null;
    _sent = null;
    widgetLine.value = null;
    _nextLine?.cancel();
    _nextLine = null;
    _publishing?.cancel();
    _publishing = null;
    _loadedId = null;
    _clearTimeline();
    return platform.stopService(request);
  }
}

LockScreenLyrics? _installed;
bool _enabled = false;
LockScreenLyricsPreference _preference = LockScreenLyricsPreference.original;
bool _keepTitle = false;
bool _inNotification = false;
bool _inWidget = false;
Set<LyricsScript> _readerScripts = const {};

/// The AI translations already made, while the app is open to look them up.
Future<ParsedLyrics> Function(ParsedLyrics lyrics)? _madeTranslations;

/// Whether a player widget is on a home screen; unknown counts as one.
bool _widgetPresent = true;

/// Counts the times [fillLyricVersions] may give more than before.
final lyricVersionChanges = ValueNotifier<int>(0);

/// [lyrics] with the versions the player shows beside the ones saved in the
/// song: AI translations already made, and romanization worked out on this
/// device. A car can start music with the app closed, and has the latter.
Future<ParsedLyrics> fillLyricVersions(
  ParsedLyrics lyrics,
  LockScreenLyricsPreference preference,
) async {
  final filled = await _madeTranslations?.call(lyrics) ?? lyrics;
  if (preference != LockScreenLyricsPreference.romanization) return filled;
  final readers = _readerScripts;
  return lyricsWithOfflineRomanization(
    filled,
    pinyin: lyricsNeedPinyin(filled, readerScripts: readers)
        ? await PinyinDataLoader.shared.load()
        : null,
    readerScripts: readers,
  );
}

/// Installs [LockScreenLyrics] before `installMediaSessionFilter` and
/// `AudioService.init`, which reads the platform instance once. Android and
/// iOS only: elsewhere no lock screen shows the session.
void installLockScreenLyrics() {
  if (_installed != null) return;
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  if (!ios && defaultTargetPlatform != TargetPlatform.android) return;
  final installed = _installed = LockScreenLyrics(
    AudioServicePlatform.instance,
    fillVersions: fillLyricVersions,
    outputChanges: Listenable.merge([
      LyricsOutputWatcher.instance.current,
      lyricsTimingSaves,
    ]),
    carAudioActive: ios
        ? () => LyricsOutputWatcher.instance.current.value?.type == 'car'
        : null,
    restatePosition: ios,
  );
  AudioServicePlatform.instance = installed;
  _apply(installed);
}

void _apply(LockScreenLyrics installed) => installed
  ..preference = _preference
  ..keepTitle = _keepTitle
  ..inNotification = _inNotification
  // Without a widget to show it, the line is not followed for one.
  ..inWidget = _inWidget && _widgetPresent
  ..enabled = _enabled;

/// Turns lyrics on the lock screen on or off, and sets whether the line
/// takes the artist's place ([keepTitle]) and whether the notification of
/// an unlocked phone ([inNotification]) and the player widget ([inWidget])
/// show it too, before or after installing. Lines in [readerScripts] are
/// never romanized: the listener reads them.
void configureLockScreenLyrics({
  required bool enabled,
  LockScreenLyricsPreference preference = LockScreenLyricsPreference.original,
  Set<LyricsScript> readerScripts = const {},
  bool keepTitle = false,
  bool inNotification = false,
  bool inWidget = false,
}) {
  _enabled = enabled;
  _preference = preference;
  _keepTitle = keepTitle;
  _inNotification = inNotification;
  _inWidget = inWidget;
  final readersChanged = !setEquals(readerScripts, _readerScripts);
  _readerScripts = readerScripts;
  final installed = _installed;
  if (installed != null) _apply(installed);
  if (readersChanged) refreshLockScreenLyrics();
}

/// Sets where AI translations already made are looked up, or null once
/// nothing can.
void setLockScreenLyricsTranslations(
  Future<ParsedLyrics> Function(ParsedLyrics lyrics)? made,
) {
  _madeTranslations = made;
  refreshLockScreenLyrics();
}

/// Looks the current song's lyric versions up again.
void refreshLockScreenLyrics() {
  lyricVersionChanges.value++;
  _installed?.versionsChanged();
}

/// Tells whether any player widget is on a home screen.
void setLyricWidgetPresent(bool present) {
  if (present == _widgetPresent) return;
  _widgetPresent = present;
  final installed = _installed;
  if (installed != null) _apply(installed);
}
