import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/models/recent_music.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/services/cover_files.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/lock_screen_lyrics.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playback_metadata.dart';
import 'package:mornye/services/playback_notification.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/playback_artwork.dart';
import 'package:mornye/utils/string_utils.dart';

class PlayerWidgetArtwork {
  const PlayerWidgetArtwork(this.png, this.background);

  final Uint8List png;
  final int background;
}

/// The widget's quality badge: "FLAC 24-bit/96kHz" for a lossless file,
/// "MP3 320kbps" for a lossy one, or the format alone when that is all the
/// queue knows.
String playerWidgetQuality(MediaItem item) {
  final metadata = playbackAudioMetadataFromMediaItem(item);
  final format = metadata['format']?.toString();
  final bitrate = readPositiveInt(metadata['bitrate']);
  final bitDepth = readPositiveInt(metadata['bit_depth']);
  final sampleRate = readPositiveInt(metadata['sample_rate']);
  final detail = isLossyAudioFormat(format)
      ? (bitrate == null ? null : '${bitrate}kbps')
      : (bitDepth == null || sampleRate == null
            ? null
            : '$bitDepth-bit/${formatSampleRateKHz(sampleRate)}');
  return [?libraryTrackFileFormat(format, ''), ?detail].join(' ');
}

/// Shares only presentation data with the launcher. Playback stays owned by
/// the existing audio handler, including when a widget sends a command.
class PlayerWidgetService {
  PlayerWidgetService({
    MethodChannel channel = const MethodChannel(
      'com.zarz.mornye/player_widget',
    ),
    Future<PlayerWidgetArtwork?> Function(Uri?)? loadArtwork,
    Future<String?> Function(String source)? extractCover,
    ValueListenable<PlacedLyricLine?>? lyricLine,
    void Function(bool present)? onWidgetPresent,
    Duration coverPatience = const Duration(milliseconds: 400),
  }) : _channel = channel,
       _loadArtwork = loadArtwork ?? ((uri) => readArtwork(uri, side: 512)),
       _extractCover =
           extractCover ?? DownloadedEmbeddedCoverResolver.resolveOrExtract,
       _lyricLine = lyricLine ?? widgetLyricLine,
       _onWidgetPresent = onWidgetPresent ?? setLyricWidgetPresent,
       _coverPatience = coverPatience;

  static final instance = PlayerWidgetService();
  static final _log = AppLogger('PlayerWidget');

  /// As many as the largest widget lists.
  static const _nextSongs = 4;
  static const _recentEntries = 6;
  final MethodChannel _channel;
  final Future<PlayerWidgetArtwork?> Function(Uri?) _loadArtwork;
  final Future<String?> Function(String source) _extractCover;

  /// Covers read from the files of the next songs, by file: a queued song
  /// often has none before it plays. Empty while unread or without one.
  final _nextCovers = <String, String>{};

  /// The line being sung, while the listener wants it in the widget.
  final ValueListenable<PlacedLyricLine?> _lyricLine;

  /// Hears whether a widget is there to show that line.
  final void Function(bool present) _onWidgetPresent;
  bool _readsLyricLine = false;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  AudioHandler? _handler;
  bool Function(MediaItem item)? _isLoved;

  /// How the widget cuts covers, unless it was given a shape of its own.
  OutsideShape _shape = OutsideShape.platform;
  WidgetDress _dress = materialWidgets;

  void dress(OutsideShape shape, WidgetDress dress) {
    if (_shape == shape && _dress == dress) return;
    _shape = shape;
    _dress = dress;
    unawaited(_readRecent());
    unawaited(publish());
  }

  /// What was played lately, which only the widgets of the Mornye style list.
  Future<List<RecentMusic>> Function(int limit)? _loadRecent;
  List<(RecentMusic, String)> _recent = const [];
  int _recentRead = 0;

  /// The entries with their covers, without the one [item] itself is of: the
  /// widget shows that above them.
  List<Map<String, Object>> _recentBeside(MediaItem? item) => [
    for (final (entry, cover)
        in _recent
            .where(
              (recent) =>
                  item == null ||
                  (recent.$1.album
                      ? item.album != recent.$1.title
                      : item.extras?['source'] != recent.$1.source),
            )
            .take(_recentEntries))
      {
        'id': entry.id,
        'kind': entry.album ? 'album' : 'song',
        'title': entry.title,
        'detail': entry.artist,
        'cover': cover,
      },
  ];

  Future<void> _readRecent() async {
    final read = ++_recentRead;
    final load = _loadRecent;
    final wanted =
        _dress.style == AppThemeStyle.mornye &&
        (_installedWidgetCount ?? 0) > 0;
    if (load == null || !wanted) {
      _recent = const [];
      return;
    }
    try {
      final entries = [
        for (final entry in await load(_recentEntries + 1))
          (
            entry,
            await resolveEmbeddedArtworkUri(
                  entry.source,
                  entry.cover,
                  extract: _extractCover,
                ) ??
                entry.cover ??
                '',
          ),
      ];
      if (read != _recentRead) return;
      _recent = entries;
      await publish();
    } catch (error) {
      _log.w('Recent music for the widget unavailable: $error');
    }
  }

  /// Where the song stood when the widget last heard: [position] ms at the
  /// wall clock time [at], moving at [speed] (0 while it is not playing).
  /// The widget carries it on alone, so ticks along that line are not sent.
  ({int position, int at, double speed})? _timeline;
  Object? _transport;
  Uri? _artUri;
  PlayerWidgetArtwork? _artwork;
  String? _lastPayload;
  String? _lastArtworkKey;
  int? _installedWidgetCount;
  Future<void>? _consumerQuery;
  int _artworkGeneration = 0;

  /// How long a new song waits for its cover, so that the widget changes
  /// once instead of showing a placeholder in between.
  final Duration _coverPatience;
  Timer? _coverTimer;
  Completer<void>? _coverWait;
  Future<void> _writes = Future.value();
  Timer? _groupCooldown;
  bool _retriedWidgetWrite = false;
  Future<void> _commands = Future.value();
  bool _initialized = false;

  Future<void> initialize(Future<void> Function(String) onCommand) async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'installedWidgetCountChanged' &&
          call.arguments is int) {
        await _setInstalledWidgetCount(call.arguments as int);
        return true;
      }
      if (call.method != 'command' || call.arguments is! String) return false;
      final command = call.arguments as String;
      if (!const {
        'play',
        'pause',
        'toggle',
        'next',
        'previous',
        'shuffle',
        'repeat',
        'favorite',
        'open',
        'queue',
        'recent',
      }.contains(command.split(':').first)) {
        return false;
      }
      final operation = _commands.then((_) async {
        await onCommand(command);
        await publish(force: true);
      });
      _commands = operation.catchError((Object error) {
        _log.w('Widget command failed: $error');
      });
      await operation;
      return true;
    });
    try {
      await _channel.invokeMethod<void>('ready');
      await _refreshConsumers();
    } on MissingPluginException {
      // Desktop and tests do not install the mobile widget bridge.
    } on PlatformException catch (error) {
      _log.w('Widget bridge unavailable: ${error.code}');
    }
  }

  Future<void> _refreshConsumers() => _consumerQuery ??= () async {
    try {
      final count = await _channel.invokeMethod<int>('getInstalledWidgetCount');
      if (count != null) await _setInstalledWidgetCount(count);
    } on MissingPluginException {
      // Older bridges and desktop keep the existing lightweight publishing.
    } on PlatformException catch (error) {
      _log.w('Widget consumer query failed: ${error.code}');
    }
  }();

  Future<void> _setInstalledWidgetCount(int count) async {
    final wasAbsent = _installedWidgetCount == 0;
    final wasUnknown = _installedWidgetCount == null;
    _installedWidgetCount = count;
    _onWidgetPresent(count != 0);
    if (count == 0) {
      _artworkGeneration++;
      _artwork = null;
      _lastArtworkKey = null;
      _endCoverWait();
      await publish();
    } else if (wasAbsent) {
      final generation = ++_artworkGeneration;
      await _updateArtwork(_artUri, generation);
      await publish(force: true);
    } else if (wasUnknown) {
      // Reads the covers of the next songs now that a widget shows them.
      await publish();
    }
    if (wasAbsent || wasUnknown) await _readRecent();
  }

  /// Follows [handler]. [isLoved] says whether a song is in Loved; the
  /// handler's playback state changes whenever that answer does. [recent]
  /// answers what was played lately, the last first.
  void bind(
    AudioHandler handler, {
    bool Function(MediaItem item)? isLoved,
    Future<List<RecentMusic>> Function(int limit)? recent,
  }) {
    _isLoved = isLoved ?? _isLoved;
    _loadRecent = recent ?? _loadRecent;
    if (identical(_handler, handler)) return;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _handler = handler;
    _timeline = null;
    _transport = null;
    if (!_readsLyricLine) {
      _readsLyricLine = true;
      _lyricLine.addListener(_lyricLineChanged);
    }
    String? played;
    _subscriptions.add(
      handler.mediaItem.listen((item) {
        // The song before this one may have just earned a play.
        if (item?.id != played) {
          played = item?.id;
          unawaited(_readRecent());
        }
        if (_artUri != item?.artUri) {
          _artUri = item?.artUri;
          _artwork = null;
          final generation = ++_artworkGeneration;
          if (_artUri == null) {
            _endCoverWait();
          } else if ((_installedWidgetCount ?? 0) > 0 &&
              _coverPatience > Duration.zero) {
            _coverWait ??= Completer<void>();
            _coverTimer ??= Timer(_coverPatience, _endCoverWait);
          }
          unawaited(() async {
            await _refreshConsumers();
            if (_installedWidgetCount != 0 &&
                generation == _artworkGeneration) {
              await _updateArtwork(item?.artUri, generation);
            }
          }());
        }
        unawaited(publish());
      }),
    );
    _subscriptions.add(
      handler.playbackState.listen((state) {
        final moved = _moveTimeline(state);
        final item = handler.mediaItem.value;
        final transport = (
          state.playing,
          state.controls.any(
            (control) => control.action == MediaAction.skipToPrevious,
          ),
          state.controls.any(
            (control) => control.action == MediaAction.skipToNext,
          ),
          state.shuffleMode,
          state.repeatMode,
          state.queueIndex,
          item != null && (_isLoved?.call(item) ?? false),
        );
        if (!moved && transport == _transport && _lastPayload != null) return;
        _transport = transport;
        if (_groupCooldown != null) return;
        unawaited(publish());
      }),
    );
    // Only the next few songs reach the widget.
    _subscriptions.add(handler.queue.listen((_) => unawaited(publish())));
  }

  /// Takes [state]'s position when it leaves the line the widget follows:
  /// a seek, a pause, a new tempo or a stall. True when it did.
  bool _moveTimeline(PlaybackState state) {
    final speed =
        state.playing && state.processingState == AudioProcessingState.ready
        ? state.speed
        : 0.0;
    final position = state.updatePosition.inMilliseconds;
    final at = state.updateTime.millisecondsSinceEpoch;
    final old = _timeline;
    if (old != null && old.speed == speed) {
      final expected = old.position + ((at - old.at) * speed).round();
      if ((expected - position).abs() < 1500) return false;
    }
    _timeline = (position: position, at: at, speed: speed);
    return true;
  }

  Future<void> _updateArtwork(Uri? uri, int generation) async {
    try {
      final artwork = await _loadArtwork(uri);
      if (generation != _artworkGeneration || _installedWidgetCount == 0) {
        return;
      }
      _artwork = artwork;
      _endCoverWait();
      await publish();
    } catch (error) {
      _log.w('Widget artwork unavailable: $error');
      if (generation == _artworkGeneration) _endCoverWait();
    }
  }

  /// Sends what waited for a cover, with the cover if it came in time.
  void _endCoverWait() {
    _coverTimer?.cancel();
    _coverTimer = null;
    final wait = _coverWait;
    if (wait == null) return;
    _coverWait = null;
    wait.complete(publish());
  }

  void _lyricLineChanged() => unawaited(publish());

  void _readNextCovers(List<MediaItem> songs) {
    final artworks = {
      for (final song in songs)
        if (song.extras?['source'] case final String source)
          source: song.artUri?.toString(),
    };
    _nextCovers.removeWhere((source, _) => !artworks.containsKey(source));
    for (final MapEntry(key: source, value: artwork) in artworks.entries) {
      if (_nextCovers.containsKey(source)) continue;
      _nextCovers[source] = '';
      unawaited(() async {
        final cover = await resolveEmbeddedArtworkUri(
          source,
          artwork,
          extract: _extractCover,
        );
        if (cover == null || !_nextCovers.containsKey(source)) return;
        _nextCovers[source] = cover;
        await publish();
      }());
    }
  }

  String _nextCover(MediaItem song) =>
      switch (_nextCovers[song.extras?['source']]) {
        final cover? when cover.isNotEmpty => cover,
        _ => song.artUri?.toString() ?? '',
      };

  Future<void> publish({bool force = false}) {
    final handler = _handler;
    if (handler == null) return Future.value();
    if (_coverWait case final wait?) return wait.future;
    if (!force && _groupCooldown != null) return _writes;
    final item = handler.mediaItem.value;
    final state = handler.playbackState.value;
    final lyric = item == null ? null : _lyricLine.value;
    final queue = handler.queue.value;
    final index = state.queueIndex;
    final following = item == null || index == null
        ? const <MediaItem>[]
        : queue.skip(index + 1).take(_nextSongs).toList();
    if ((_installedWidgetCount ?? 0) > 0) _readNextCovers(following);
    final next = following.firstOrNull;
    final timeline = item == null ? null : _timeline;
    final song = item != null && mediaKindOf(item).isSong;
    final payload = <String, Object?>{
      'id': item?.id ?? '',
      'title': lyric != null && !lyric.keepTitle
          ? lyric.text
          : item?.title ?? '',
      'artist': lyric != null && lyric.keepTitle
          ? lyric.text
          : item?.artist ?? '',
      // A lyric line changes every few seconds: the widget then sets only
      // its text instead of drawing itself again.
      'lyric': lyric != null,
      'album': item?.album ?? '',
      'playing': item != null && state.playing,
      'canPlay': item != null,
      'canPrevious': state.controls.any(
        (control) => control.action == MediaAction.skipToPrevious,
      ),
      'canNext': state.controls.any(
        (control) => control.action == MediaAction.skipToNext,
      ),
      'artworkKey': _artwork == null ? '' : _artUri.toString(),
      'background': _artwork?.background ?? 0xff292433,
      'duration': item?.duration?.inMilliseconds ?? 0,
      'position': timeline?.position ?? 0,
      'positionAt': timeline?.at ?? 0,
      'speed': timeline?.speed ?? 0.0,
      'song': song,
      // The song itself, for another device to go on with.
      'songTitle': song ? item.title : '',
      'songArtist': song ? item.artist ?? '' : '',
      'loved': item != null && song && (_isLoved?.call(item) ?? false),
      'shuffle': state.shuffleMode != AudioServiceShuffleMode.none,
      'repeat': state.repeatMode.name,
      'quality': item == null ? '' : playerWidgetQuality(item),
      'nextTitle': next?.title ?? '',
      'nextArtist': next?.artist ?? '',
      'next': [
        for (final (ahead, song) in following.indexed)
          {
            'title': song.title,
            'artist': song.artist ?? '',
            'cover': _nextCover(song),
            'at': index! + 1 + ahead,
          },
      ],
      'shape': _shape.name,
      'style': _dress.style.name,
      'accent': _dress.accent,
      'recent': _recentBeside(item),
    };
    final key = jsonEncode(payload);
    if (!force && key == _lastPayload) return _writes;
    _lastPayload = key;
    // No position ticks cross the platform channel: the widget moves its
    // progress line from the last position, which changes on a seek, a
    // pause or a new song, not twice a second alongside the player UI.
    final artwork = _artwork;
    _writes = _writes.then((_) async {
      // An earlier write may have discovered a missing iOS App Group.
      if (!force && _groupCooldown != null) return;
      try {
        await _channel.invokeMethod<void>('update', {
          ...payload,
          if (artwork != null && payload['artworkKey'] != _lastArtworkKey)
            'artwork': artwork.png,
        });
        _groupCooldown?.cancel();
        _groupCooldown = null;
        _retriedWidgetWrite = false;
        _lastArtworkKey = payload['artworkKey'] as String;
      } on MissingPluginException {
        // Mobile-only capability.
      } on PlatformException catch (error) {
        _lastPayload = null;
        _lastArtworkKey = null;
        if (error.code == 'widget_group_unavailable' ||
            error.code == 'widget_update') {
          _backOffWidgetWrite();
        }
        _log.w('Widget update failed: ${error.code}');
      }
    });
    return _writes;
  }

  void _backOffWidgetWrite() {
    _groupCooldown?.cancel();
    // A paused song may never emit another playback tick. Give an installed
    // widget one automatic retry with the current state, then wait for an
    // event after the cooldown if the shared container is still unavailable.
    final retry = !_retriedWidgetWrite && (_installedWidgetCount ?? 0) > 0;
    _groupCooldown = Timer(
      retry ? const Duration(seconds: 5) : const Duration(minutes: 1),
      () {
        _groupCooldown = null;
        if (!retry || _installedWidgetCount == 0 || _handler == null) return;
        _retriedWidgetWrite = true;
        unawaited(publish(force: true));
      },
    );
  }

  static Future<void> control(AudioHandler handler, String command) async {
    final value = command.substring(command.indexOf(':') + 1);
    switch (command.split(':').first) {
      case 'queue':
        final at = int.tryParse(value);
        if (at == null || at < 0 || at >= handler.queue.value.length) return;
        await handler.skipToQueueItem(at);
        await handler.play();
      case 'recent':
        await handler.playFromMediaId(value);
      case 'play':
        await handler.play();
      case 'pause':
        await handler.pause();
      case 'toggle':
        if (handler.playbackState.value.playing) {
          await handler.pause();
        } else {
          await handler.play();
        }
      case 'next':
        await handler.skipToNext();
      case 'previous':
        await handler.skipToPrevious();
      case 'shuffle':
        final shuffled =
            handler.playbackState.value.shuffleMode !=
            AudioServiceShuffleMode.none;
        await handler.setShuffleMode(
          shuffled ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all,
        );
      case 'repeat':
        // The player's own order: off, all, then one.
        await handler.setRepeatMode(
          switch (handler.playbackState.value.repeatMode) {
            AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
            AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
            _ => AudioServiceRepeatMode.none,
          },
        );
      case 'favorite':
        await handler.customAction(PlaybackNotification.favoriteAction);
    }
  }

  Future<void> dispose() async {
    _artworkGeneration++;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    if (_readsLyricLine) {
      _readsLyricLine = false;
      _lyricLine.removeListener(_lyricLineChanged);
    }
    _handler = null;
    _isLoved = null;
    _loadRecent = null;
    _recentRead++;
    _timeline = null;
    _transport = null;
    _endCoverWait();
    await _writes;
    _groupCooldown?.cancel();
    _groupCooldown = null;
    _retriedWidgetWrite = false;
    _consumerQuery = null;
    _installedWidgetCount = null;
    _lastArtworkKey = null;
    _lastPayload = null;
    _initialized = false;
    _channel.setMethodCallHandler(null);
  }

  /// The cover at [uri], small enough for a widget or a Live Activity.
  static Future<PlayerWidgetArtwork?> readArtwork(
    Uri? uri, {
    int side = 256,
  }) async {
    final file = await coverFileOf(uri);
    if (file == null) return null;
    final (:image, :average) = await decodeCover(file, side);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return null;
      final hsl = HSLColor.fromColor(average);
      final background = hsl
          .withLightness(hsl.lightness.clamp(0.12, 0.26))
          .toColor();
      return PlayerWidgetArtwork(
        png.buffer.asUint8List(),
        background.toARGB32(),
      );
    } finally {
      image.dispose();
    }
  }
}
