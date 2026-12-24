import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';

/// One live station: from the open station directory, or added by the
/// listener from its own stream link.
@immutable
class RadioStation {
  const RadioStation({
    required this.id,
    required this.name,
    required this.streamUrl,
    this.homepage = '',
    this.artUrl = '',
    this.country = '',
    this.countryCode = '',
    this.region = '',
    this.language = '',
    this.tags = const [],
    this.codec = '',
    this.bitrate = 0,
    this.hls = false,
    this.directoryId,
    this.votes = 0,
    this.clicks = 0,
  });

  /// A station the listener added from [url]. [name] defaults to the
  /// link's host. Throws a [FormatException] for anything but an http or
  /// https link with a host.
  factory RadioStation.custom(String url, {String? name}) {
    final link = url.trim();
    final uri = streamUri(link);
    if (uri == null) {
      throw FormatException('Not an http or https stream link', url);
    }
    final given = tidyName(name ?? '');
    return RadioStation(
      id: customIdFor(link),
      name: given.isEmpty ? uri.host : given,
      streamUrl: link,
    );
  }

  /// `radio:<directory uuid>` or `radio:custom:<16 hex>`.
  final String id;
  final String name;

  /// The stream to open: the directory's resolved stream when it has one.
  final String streamUrl;
  final String homepage;

  /// The station icon; empty when there is none.
  final String artUrl;
  final String country;

  /// Upper-case ISO 3166-1 code; empty when unknown.
  final String countryCode;

  /// The state or city the directory names; empty when unknown.
  final String region;

  /// The directory's language names, comma separated as it sends them.
  final String language;
  final List<String> tags;

  /// As the directory names it (MP3, AAC, OGG...); empty when unknown.
  final String codec;

  /// In kbps; 0 when unknown.
  final int bitrate;

  /// Whether the stream is an HLS playlist.
  final bool hls;

  /// The directory uuid; null for a station added by the listener.
  final String? directoryId;
  final int votes;
  final int clicks;

  bool get isCustom => directoryId == null;

  static const idPrefix = 'radio:';
  static const _customPrefix = 'radio:custom:';

  static String directoryIdFor(String uuid) => '$idPrefix$uuid';

  static String customIdFor(String streamUrl) {
    final digest = sha1.convert(utf8.encode(streamUrl.trim())).toString();
    return '$_customPrefix${digest.substring(0, 16)}';
  }

  /// [link] as an http or https [Uri] with a host, or null.
  static Uri? streamUri(String link) {
    final uri = Uri.tryParse(link.trim());
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  /// [raw] trimmed, with runs of white space as one space.
  static String tidyName(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// The directory gives formal names, which cut off the genre beside them.
  static const _shortCountries = {
    'Bolivarian Republic Of Venezuela': 'Venezuela',
    'Brunei Darussalam': 'Brunei',
    'Dutch Part Sint Maarten': 'Sint Maarten',
    'Islamic Republic Of Iran': 'Iran',
    'Republic Of North Macedonia': 'North Macedonia',
    'State Of Palestine': 'Palestine',
    'Syrian Arab Republic': 'Syria',
    'Taiwan, Republic Of China': 'Taiwan',
    'The Democratic Peoples Republic Of Korea': 'North Korea',
    'The Democratic Republic Of The Congo': 'DR Congo',
    'The Falkland Islands Malvinas': 'Falkland Islands',
    'The Holy See': 'Vatican City',
    'The Lao Peoples Democratic Republic': 'Laos',
    'The Republic Of Korea': 'South Korea',
    'The Republic Of Moldova': 'Moldova',
    'The Russian Federation': 'Russia',
    'The United Kingdom Of Great Britain And Northern Ireland':
        'United Kingdom',
    'The United States Of America': 'United States',
    'United Republic Of Tanzania': 'Tanzania',
  };

  /// The directory's country name as people write it: "United States",
  /// "Netherlands", "Isle of Man".
  static String tidyCountry(String raw) {
    final name = tidyName(raw);
    return _shortCountries[name] ??
        name
            .replaceFirst(RegExp('^The '), '')
            .replaceAllMapped(
              RegExp('(?<= )(Of|And|The)(?= )'),
              (match) => match[0]!.toLowerCase(),
            );
  }

  RadioStation copyWith({
    String? name,
    String? streamUrl,
    String? artUrl,
    String? region,
    String? codec,
    int? bitrate,
    bool? hls,
  }) => RadioStation(
    id: id,
    name: name ?? this.name,
    streamUrl: streamUrl ?? this.streamUrl,
    homepage: homepage,
    artUrl: artUrl ?? this.artUrl,
    country: country,
    countryCode: countryCode,
    region: region ?? this.region,
    language: language,
    tags: tags,
    codec: codec ?? this.codec,
    bitrate: bitrate ?? this.bitrate,
    hls: hls ?? this.hls,
    directoryId: directoryId,
    votes: votes,
    clicks: clicks,
  );

  /// This station as a queue item. A plain http icon is left out: the
  /// image loader cannot fetch cleartext on phones.
  PlayableMedia toPlayable() {
    final art = Uri.tryParse(artUrl);
    return PlayableMedia(
      kind: MediaKind.radio,
      id: id,
      collectionId: id,
      source: streamUrl,
      title: name,
      artist: '',
      artUri: art != null && art.scheme == 'https' && art.host.isNotEmpty
          ? artUrl
          : null,
      format: codec.isEmpty ? null : codec,
      bitrate: bitrate > 0 ? bitrate : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'streamUrl': streamUrl,
    if (homepage.isNotEmpty) 'homepage': homepage,
    if (artUrl.isNotEmpty) 'artUrl': artUrl,
    if (country.isNotEmpty) 'country': country,
    if (countryCode.isNotEmpty) 'countryCode': countryCode,
    if (region.isNotEmpty) 'region': region,
    if (language.isNotEmpty) 'language': language,
    if (tags.isNotEmpty) 'tags': tags,
    if (codec.isNotEmpty) 'codec': codec,
    if (bitrate > 0) 'bitrate': bitrate,
    if (hls) 'hls': true,
    if (directoryId != null) 'directoryId': directoryId,
    if (votes > 0) 'votes': votes,
    if (clicks > 0) 'clicks': clicks,
  };

  /// Null when [json] lacks an id, a name or a stream.
  static RadioStation? fromJson(Object? json) {
    if (json is! Map) return null;
    String text(String key) {
      final value = json[key];
      return value is String ? value : '';
    }

    int number(String key) {
      final value = json[key];
      return value is num ? value.toInt() : 0;
    }

    final id = text('id');
    final name = text('name');
    final streamUrl = text('streamUrl');
    if (!id.startsWith(idPrefix) || name.isEmpty || streamUrl.isEmpty) {
      return null;
    }
    final tags = json['tags'];
    final directoryId = json['directoryId'];
    return RadioStation(
      id: id,
      name: name,
      streamUrl: streamUrl,
      homepage: text('homepage'),
      artUrl: text('artUrl'),
      // Stations saved earlier hold the formal name.
      country: tidyCountry(text('country')),
      countryCode: text('countryCode'),
      region: text('region'),
      language: text('language'),
      tags: tags is List
          ? List.unmodifiable(tags.whereType<String>())
          : const [],
      codec: text('codec'),
      bitrate: number('bitrate'),
      hls: json['hls'] == true,
      directoryId: directoryId is String && directoryId.isNotEmpty
          ? directoryId
          : null,
      votes: number('votes'),
      clicks: number('clicks'),
    );
  }

  @override
  bool operator ==(Object other) => other is RadioStation && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'RadioStation($id, $name)';
}
