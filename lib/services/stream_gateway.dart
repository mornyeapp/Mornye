import 'package:flutter/foundation.dart';
import 'package:mornye/services/playable_media.dart';

/// What a live stream last announced about itself.
@immutable
class LiveStreamInfo {
  const LiveStreamInfo({required this.mediaId, this.title, this.station});

  /// The queue item the stream plays for.
  final String mediaId;

  /// The song or show on air, as the stream words it.
  final String? title;

  /// The station name the stream itself reports.
  final String? station;

  @override
  bool operator ==(Object other) =>
      other is LiveStreamInfo &&
      other.mediaId == mediaId &&
      other.title == title &&
      other.station == station;

  @override
  int get hashCode => Object.hash(mediaId, title, station);
}

/// Opens remote streams for the player: stations and streamed episodes.
abstract interface class StreamGateway {
  /// The URL an engine opens for [media]: a loopback relay where the engine
  /// cannot open the stream itself, else the stream's own address.
  Future<String> open(PlayableMedia media);

  /// Ends the relay of [mediaId], if one runs.
  Future<void> close(String mediaId);

  /// The stream now relayed, as it last described itself.
  ValueListenable<LiveStreamInfo?> get live;
}

/// Hands every stream to the engine as it is.
class DirectStreamGateway implements StreamGateway {
  DirectStreamGateway();

  final _live = ValueNotifier<LiveStreamInfo?>(null);

  @override
  Future<String> open(PlayableMedia media) async => media.source;

  @override
  Future<void> close(String mediaId) async {}

  @override
  ValueListenable<LiveStreamInfo?> get live => _live;
}
