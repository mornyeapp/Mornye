import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/lock_screen_lyrics.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playback_metadata.dart';
import 'package:mornye/services/playback_notification.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/logger.dart';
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
    ValueListenable<PlacedLyricLine?>? lyricLine,
    void Function(bool present)? onWidgetPresent,
  }) : _channel = channel,
       _loadArtwork = loadArtwork ?? readArtwork,
       _lyricLine = lyricLine ?? widgetLyricLine,
       _onWidgetPresent = onWidgetPresent ?? setLyricWidgetPresent;

  static final instance = PlayerWidgetService();
  static final _log = AppLogger('PlayerWidget');
  final MethodChannel _channel;
  final Future<PlayerWidgetArtwork?> Function(Uri?) _loadArtwork;

  /// The line being sung, while the listener wants it in the widget.
  final ValueListenable<PlacedLyricLine?> _lyricLine;

  /// Hears whether a widget is there to show that line.
  final void Function(bool present) _onWidgetPresent;
  bool _readsLyricLine = false;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  AudioHandler? _handler;
  bool Function(MediaItem item)? _isLoved;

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
  Future<void> _writes = Future.value();
  Timer? _groupCooldown;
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
      }.contains(command)) {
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
    _installedWidgetCount = count;
    _onWidgetPresent(count != 0);
    if (count == 0) {
      _artworkGeneration++;
      _artwork = null;
      _lastArtworkKey = null;
      await publish();
    } else if (wasAbsent) {
      final generation = ++_artworkGeneration;
      await _updateArtwork(_artUri, generation);
      await publish(force: true);
    }
  }

  /// Follows [handler]. [isLoved] says whether a song is in Loved; the
  /// handler's playback state changes whenever that answer does.
  void bind(AudioHandler handler, {bool Function(MediaItem item)? isLoved}) {
    _isLoved = isLoved ?? _isLoved;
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
    _subscriptions.add(
      handler.mediaItem.listen((item) {
        if (_artUri != item?.artUri) {
          _artUri = item?.artUri;
          _artwork = null;
          final generation = ++_artworkGeneration;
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
    // Only the next song's title and artist reach the widget.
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
      await publish();
    } catch (error) {
      _log.w('Widget artwork unavailable: $error');
    }
  }

  void _lyricLineChanged() => unawaited(publish());

  Future<void> publish({bool force = false}) {
    final handler = _handler;
    if (handler == null) return Future.value();
    if (!force && _groupCooldown != null) return _writes;
    final item = handler.mediaItem.value;
    final state = handler.playbackState.value;
    final lyric = item == null ? null : _lyricLine.value;
    final queue = handler.queue.value;
    final index = state.queueIndex;
    final next = item != null && index != null && index + 1 < queue.length
        ? queue[index + 1]
        : null;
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
        _lastArtworkKey = payload['artworkKey'] as String;
      } on MissingPluginException {
        // Mobile-only capability.
      } on PlatformException catch (error) {
        _lastPayload = null;
        _lastArtworkKey = null;
        if (error.code == 'widget_group_unavailable') {
          // Playback ticks resume writes with the latest state after a minute.
          _groupCooldown?.cancel();
          _groupCooldown = Timer(
            const Duration(minutes: 1),
            () => _groupCooldown = null,
          );
        }
        _log.w('Widget update failed: ${error.code}');
      }
    });
    return _writes;
  }

  static Future<void> control(AudioHandler handler, String command) async {
    switch (command) {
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
    _timeline = null;
    _transport = null;
    await _writes;
    _groupCooldown?.cancel();
    _groupCooldown = null;
    _consumerQuery = null;
    _installedWidgetCount = null;
    _lastArtworkKey = null;
    _lastPayload = null;
    _initialized = false;
    _channel.setMethodCallHandler(null);
  }

  /// The cover at [uri], small enough for a widget or a Live Activity.
  static Future<PlayerWidgetArtwork?> readArtwork(Uri? uri) async {
    if (uri == null) return null;
    final File file;
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      final url = uri.toString();
      file = await CoverCacheManager.instance.getSingleFile(
        url,
        key: coverCacheKey(url, width: coverSides.last),
      );
    } else if (uri.scheme == 'file' || !uri.hasScheme) {
      file = File(uri.scheme == 'file' ? uri.toFilePath() : uri.toString());
    } else {
      return null;
    }
    if (!await file.exists() || await file.length() > 20 * 1024 * 1024) {
      return null;
    }
    final codec = await ui.instantiateImageCodec(
      await file.readAsBytes(),
      targetWidth: 256,
      targetHeight: 256,
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final rgba = await frame.image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        final png = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (rgba == null || png == null) return null;
        var red = 0.0;
        var green = 0.0;
        var blue = 0.0;
        var weight = 0.0;
        for (var i = 0; i < rgba.lengthInBytes; i += 64) {
          final alpha = rgba.getUint8(i + 3) / 255;
          red += rgba.getUint8(i) * alpha;
          green += rgba.getUint8(i + 1) * alpha;
          blue += rgba.getUint8(i + 2) * alpha;
          weight += alpha;
        }
        final average = weight == 0
            ? const Color(0xff292433)
            : Color.fromARGB(
                255,
                (red / weight).round(),
                (green / weight).round(),
                (blue / weight).round(),
              );
        final hsl = HSLColor.fromColor(average);
        final background = hsl
            .withLightness(hsl.lightness.clamp(0.12, 0.26))
            .toColor();
        return PlayerWidgetArtwork(
          png.buffer.asUint8List(),
          background.toARGB32(),
        );
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}
