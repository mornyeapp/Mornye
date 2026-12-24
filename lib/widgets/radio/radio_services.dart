import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/radio/radio_genres.dart';
import 'package:mornye/services/streaming/relay_stream_gateway.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart'
    show stationOnAir;
import 'package:share_plus/share_plus.dart';

export 'package:mornye/services/streaming/relay_stream_gateway.dart'
    show
        StreamProbe,
        AudioStreamProbe,
        HlsStreamProbe,
        PlaylistStreamProbe,
        FailedStreamProbe;
export 'package:mornye/services/streaming/icy.dart' show IcyHeaders;
export 'package:mornye/services/streaming/stream_playlist.dart'
    show StreamCandidate;
export 'package:mornye/services/streaming/stream_resolver.dart'
    show StreamOpenException, StreamOpenFailure;

/// Reads what a station link leads to, for the Add a station sheet.
typedef RadioStreamProber = Future<StreamProbe> Function(Uri url);

/// The probe of the gateway the player uses, so the sheet sees what the
/// player will see. Tests replace it with a fake.
final radioStreamProbeProvider = Provider<RadioStreamProber>((ref) {
  final installed = PlaybackDependencies.appStreamGateway;
  final gateway = installed is RelayStreamGateway
      ? installed
      : RelayStreamGateway.install();
  return gateway.probe;
});

/// A station list file the listener picked.
typedef RadioPickedFile = ({String name, String text});

/// Picks station list files and hands exported ones to the listener.
class RadioStationFiles {
  const RadioStationFiles();

  /// The text of an `.m3u`, `.m3u8` or `.pls` file, or null when the
  /// listener cancels.
  Future<RadioPickedFile?> pick() async {
    // Android maps extensions to media types and hides files it cannot map,
    // so it lists every file and the parser decides.
    final picked = Platform.isAndroid
        ? await FilePicker.pickFile(type: FileType.any)
        : await FilePicker.pickFile(
            type: FileType.custom,
            allowedExtensions: const ['m3u', 'm3u8', 'pls'],
          );
    if (picked == null) return null;
    if ((await picked.length() ?? 0) > _maxBytes) {
      throw const FormatException('Station list too large');
    }
    final bytes = await picked.readAsBytes();
    return (name: picked.name, text: utf8.decode(bytes, allowMalformed: true));
  }

  /// Saves [text] where the listener picks on desktop, else opens the share
  /// sheet with it as a file. False when the listener cancels a save.
  Future<bool> export(String text, {Rect? origin}) async {
    final bytes = Uint8List.fromList(utf8.encode(text));
    if (isDesktopPlatform) {
      return await FilePicker.saveFile(
            fileName: exportFileName,
            bytes: bytes,
            mimeType: 'audio/x-mpegurl',
          ) !=
          null;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'audio/x-mpegurl')],
        fileNameOverrides: const [exportFileName],
        sharePositionOrigin: origin,
      ),
    );
    return true;
  }

  static const exportFileName = 'stations.m3u';

  /// A station list is text; anything larger is not one.
  static const _maxBytes = 4 << 20;
}

final radioStationFilesProvider = Provider<RadioStationFiles>(
  (ref) => const RadioStationFiles(),
);

/// The country whose popular stations the main view lists: null follows
/// the listener's country, an empty code is worldwide. Kept on this
/// device.
final radioPopularCountryProvider =
    NotifierProvider<RadioPopularCountryNotifier, String?>(
      RadioPopularCountryNotifier.new,
    );

class RadioPopularCountryNotifier extends Notifier<String?> {
  @override
  String? build() => PageChoices.radioCountry;

  /// The listener's own country goes back to following it.
  void choose(String? code) {
    final followed = code == ref.read(radioListenerCountryProvider);
    state = followed ? null : code;
    PageChoices.radioCountry = state;
  }
}

/// The country code the popular stations come from, after the listener's
/// choice.
final radioPopularCountryCodeProvider = Provider<String>(
  (ref) =>
      ref.watch(radioPopularCountryProvider) ??
      ref.watch(radioListenerCountryProvider),
);

/// The station the player holds, playing or paused; null with a song, an
/// episode or nothing in it.
final radioCurrentStationIdProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(
    currentMediaItemProvider.select((state) {
      final item = state.value;
      return mediaKindOf(item) == MediaKind.radio
          ? mediaCollectionOf(item)
          : null;
    }),
  ),
);

/// What the station in the player announces it is playing.
final radioOnAirTitleProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(
    currentMediaItemProvider.select((state) {
      final item = state.value;
      return item == null || mediaKindOf(item) != MediaKind.radio
          ? null
          : stationOnAir(item);
    }),
  ),
);

/// The station the Radio page leads with: the one in the player, else the
/// one played last.
final radioLeadStationProvider = Provider.autoDispose<RadioStation?>((ref) {
  final current = ref.watch(radioCurrentStationIdProvider);
  return ref.watch(
    radioProvider.select(
      (state) =>
          (current == null ? null : state.stationById(current)) ??
          state.recents.firstOrNull,
    ),
  );
});

/// The most played stations of the country chosen for the popular list. The
/// page's first stations and its genres both come from this one answer.
const radioPopularLimit = 100;

RadioStationQuery radioPopularQuery(String countryCode) =>
    RadioStationQuery(countryCode: countryCode, limit: radioPopularLimit);

/// The genres to narrow the popular stations by, after what the country's
/// own stations play.
final radioPopularGenresProvider = Provider.autoDispose<List<String>>((ref) {
  final code = ref.watch(radioPopularCountryCodeProvider);
  return ref
      .watch(
        radioSearchProvider(
          radioPopularQuery(code),
        ).select((top) => RadioGenreList(radioGenresOf(top.value ?? const []))),
      )
      .tags;
});

/// Compared by its tags, so an answer with the same genres rebuilds nothing.
@immutable
class RadioGenreList {
  const RadioGenreList(this.tags);

  final List<String> tags;

  @override
  bool operator ==(Object other) =>
      other is RadioGenreList && listEquals(other.tags, tags);

  @override
  int get hashCode => Object.hashAll(tags);
}

/// Whether the station [stationId] is the player's current item, and how it
/// plays. Only the current row follows play and loading.
final radioStationPlaybackProvider = Provider.autoDispose
    .family<MediaPlaybackUi, String>((ref, stationId) {
      final isCurrent = ref.watch(
        currentMediaItemProvider.select((state) {
          final item = state.value;
          return mediaKindOf(item) == MediaKind.radio &&
              mediaCollectionOf(item) == stationId;
        }),
      );
      if (!isCurrent) {
        return (isCurrent: false, isPlaying: false, isLoading: false);
      }
      return (
        isCurrent: true,
        isPlaying: ref.watch(playbackPlayingProvider),
        isLoading: ref.watch(playbackLoadingProvider),
      );
    });
