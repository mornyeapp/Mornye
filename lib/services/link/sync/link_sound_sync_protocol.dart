import 'dart:convert';

import 'package:mornye/models/automix_options.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';

/// Mornye Link sound settings sync: the sound a user saved travels between
/// the phone and the paired computer when the phone's "Sync sound settings"
/// switch is on. The desktop answers any phone that asks.
///
/// Synced items:
///   `eqPreset`, key = the preset name: one of the user's own equalizer
///   presets, `data` = `{"settings": EqualizerSettings JSON}` (the same
///   model and band counts on every platform, so it converts without loss).
///   `setting`, key = one of [LinkSoundSettingKeys.all], `data` =
///   `{"value": ...}`: volume normalization level and mode, and the shape of
///   AutoMix transitions.
///   `songLyricOffset`, key = the song's title and artist as
///   `songLyricsOffsetKey` makes it (`"title|artist"`, trimmed and
///   lowercased), `data` = `{"offsetMs": int}` (-2000 to 2000, never 0):
///   one song's own lyric timing offset. A song put back in sync is a
///   tombstone, so an older offset does not return. Both devices keep every
///   song's offset, whether or not they have the song.
///
/// Not synced, on purpose: the curve playing now and the equalizer switch,
/// the switches that turn normalization, gapless and AutoMix on (a device
/// can have its own reasons, such as bit-perfect USB, exclusive output or a
/// slow phone), the one that lets normalization raise quiet songs (only some
/// outputs have a limiter), volume, speed and pitch, the loud volume warning, the
/// app-wide lyric timing offset (it makes up for this device's own output
/// delay, such as Bluetooth), output devices, direct USB, spatial audio and
/// skip silence.
///
/// `POST /mornye/v1/preferences`, body `{"device": sync id, "items": [Item]}`
/// with every item the phone holds, tombstones included. The desktop merges
/// them and replies `{"device": its sync id, "items": [Item]}` with every
/// item it holds after the merge; the phone merges the reply. One exchange
/// leaves both sides equal.
///
/// Item: `{"kind", "key", "updatedMs": int, "origin": author sync id,
///   "deleted": bool, "data": {...} (absent when deleted)}`.
///
/// Conflicts: last writer wins per (kind, key) by `updatedMs`, ties broken
/// by the greater `origin`, as collections sync does. A deleted preset or
/// song offset stays as a tombstone so an older copy never brings it back.
/// A song offset is dated by when it was set, not when a sync noticed it.
///
/// The desktop sends `{"type": "preferences.changed"}` over the WebSocket
/// when its side changed (a local edit, or a phone's items it applied); a
/// phone with the switch on syncs again.
///
/// Two more groups sync the same way, each with its own phone switch, its
/// own operation and its own state, so one group's switch never touches
/// another's values:
///   `POST /mornye/v1/preferences/profile`: the profile's `name`, `photo`
///   and `shape` (link_profile_sync.dart, which also moves the picture).
///   `POST /mornye/v1/preferences/app`: the app settings in
///   [LinkAppSettingKeys] (link_app_settings_sync.dart).
/// Their `preferences.changed` message carries `"scope"`: `"profile"` or
/// `"app"`. Without a scope it means the sound settings.
abstract final class LinkSoundSyncOps {
  static const preferences = 'preferences';
  static const profile = 'preferences/profile';
  static const app = 'preferences/app';
}

abstract final class LinkSoundSyncMessages {
  static const preferencesChanged = 'preferences.changed';
}

/// The `scope` of a `preferences.changed` message.
abstract final class LinkSyncScopes {
  static const profile = 'profile';
  static const app = 'app';
}

abstract final class LinkSoundKinds {
  static const eqPreset = 'eqPreset';
  static const setting = 'setting';
  static const songLyricOffset = 'songLyricOffset';
  static const profile = 'profile';
  static const appSetting = 'appSetting';

  /// The kinds each group carries. A group keeps and applies no other kind.
  static const sound = {eqPreset, setting, songLyricOffset};
  static const profileOnly = {profile};
  static const appOnly = {appSetting};
}

/// The keys of the `profile` kind.
abstract final class LinkProfileKeys {
  static const name = 'name';
  static const photo = 'photo';
  static const shape = 'shape';
}

/// The longest profile name, as the profile editor allows.
const linkProfileMaxNameLength = 50;

/// The largest profile picture that travels: a 512 pixel PNG fits well
/// inside it.
const linkProfilePhotoMaxBytes = 2 << 20;

final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
final _shapePattern = RegExp(r'^[A-Za-z0-9]{1,24}$');

/// The app settings that travel, by their [AppSettings] field names.
///
/// Not synced, on purpose: anything about this device's screen, storage,
/// output or accounts (layout, theme, folders, download and tagging rules,
/// extensions, lyric and scrobbling services, notifications), and whatever
/// the sound settings already carry.
abstract final class LinkAppSettingKeys {
  static const locale = 'locale';
  static const lyricsTranslationLanguage = 'lyricsTranslationLanguage';
  static const lyricsTranslationSecondLanguage =
      'lyricsTranslationSecondLanguage';
  static const lyricsAutoTranslate = 'lyricsAutoTranslate';
  static const lyricsRomanize = 'lyricsRomanize';
  static const lyricsRomanizedMainLine = 'lyricsRomanizedMainLine';
  static const lyricsPreferBestTiming = 'lyricsPreferBestTiming';
  static const playerShowTranslation = 'playerShowTranslation';
  static const playerShowPronunciation = 'playerShowPronunciation';
  static const skipBackSeconds = 'skipBackSeconds';
  static const skipForwardSeconds = 'skipForwardSeconds';
  static const resumeRewind = 'resumeRewind';
  static const queuePlaysFirst = 'queuePlaysFirst';
  static const queueNoDuplicates = 'queueNoDuplicates';
  static const autoplay = 'autoplay';
  static const autoplayPersonalization = 'autoplayPersonalization';
  static const autoplayRandomness = 'autoplayRandomness';

  static const _text = {
    locale,
    lyricsTranslationLanguage,
    lyricsTranslationSecondLanguage,
  };
  static const _switches = {
    lyricsAutoTranslate,
    lyricsRomanize,
    lyricsRomanizedMainLine,
    lyricsPreferBestTiming,
    playerShowTranslation,
    playerShowPronunciation,
    resumeRewind,
    queuePlaysFirst,
    queueNoDuplicates,
    autoplay,
    autoplayPersonalization,
  };
  static const all = {
    ..._text,
    ..._switches,
    skipBackSeconds,
    skipForwardSeconds,
    autoplayRandomness,
  };
}

/// The synced app settings of [settings].
Map<String, Object> linkAppSettingValues(AppSettings settings) => {
  LinkAppSettingKeys.locale: settings.locale,
  LinkAppSettingKeys.lyricsTranslationLanguage:
      settings.lyricsTranslationLanguage,
  LinkAppSettingKeys.lyricsTranslationSecondLanguage:
      settings.lyricsTranslationSecondLanguage,
  LinkAppSettingKeys.lyricsAutoTranslate: settings.lyricsAutoTranslate,
  LinkAppSettingKeys.lyricsRomanize: settings.lyricsRomanize,
  LinkAppSettingKeys.lyricsRomanizedMainLine: settings.lyricsRomanizedMainLine,
  LinkAppSettingKeys.lyricsPreferBestTiming: settings.lyricsPreferBestTiming,
  LinkAppSettingKeys.playerShowTranslation: settings.playerShowTranslation,
  LinkAppSettingKeys.playerShowPronunciation: settings.playerShowPronunciation,
  LinkAppSettingKeys.skipBackSeconds: settings.skipBackSeconds,
  LinkAppSettingKeys.skipForwardSeconds: settings.skipForwardSeconds,
  LinkAppSettingKeys.resumeRewind: settings.resumeRewind,
  LinkAppSettingKeys.queuePlaysFirst: settings.queuePlaysFirst,
  LinkAppSettingKeys.queueNoDuplicates: settings.queueNoDuplicates,
  LinkAppSettingKeys.autoplay: settings.autoplay,
  LinkAppSettingKeys.autoplayPersonalization: settings.autoplayPersonalization,
  LinkAppSettingKeys.autoplayRandomness: settings.autoplayRandomness,
};

// A language as the app names it: `system`, `en`, `zh_CN`. A language this
// build lacks is refused where it would be applied.
final _localePattern = RegExp(r'^(system|[a-z]{2,3}(_[A-Za-z]{2,4})?)$');

/// [value] for app setting [key] as this app stores it, or null when it is
/// not one.
Object? linkAppSettingValue(String key, Object? value) => switch (key) {
  LinkAppSettingKeys.locale when value is String =>
    _localePattern.hasMatch(value) ? value : null,
  LinkAppSettingKeys.lyricsTranslationLanguage ||
  LinkAppSettingKeys.lyricsTranslationSecondLanguage when value is String =>
    value.trim().length <= 16 ? value.trim() : null,
  LinkAppSettingKeys.skipBackSeconds when value is num =>
    skipIntervalChoices.contains(value) ? value.toInt() : null,
  LinkAppSettingKeys.skipForwardSeconds when value is num =>
    skipIntervalChoices.contains(value) ? value.toInt() : null,
  LinkAppSettingKeys.autoplayRandomness when value is num && value.isFinite =>
    autoplayRandomnessFromJson(value),
  _ when LinkAppSettingKeys._switches.contains(key) && value is bool => value,
  _ => null,
};

/// The longest song key kept, in characters.
const linkSoundMaxSongKeyLength = 512;

/// The settings that travel, by their [AppSettings] field names.
abstract final class LinkSoundSettingKeys {
  static const normalizationPreamp = 'playbackNormalizationPreamp';
  static const normalizationMode = 'playbackNormalizationMode';
  static const autoMixDuration = 'autoMixDuration';
  static const autoMixEffect = 'autoMixEffect';
  static const autoMixSpeed = 'autoMixSpeed';
  static const autoMixPitch = 'autoMixPitch';
  static const autoMixEcho = 'autoMixEcho';
  static const autoMixLowPass = 'autoMixLowPass';
  static const autoMixMatching = 'autoMixMatching';
  static const autoMixAlbumsStraight = 'autoMixAlbumsStraight';

  static const all = {
    normalizationPreamp,
    normalizationMode,
    autoMixDuration,
    autoMixEffect,
    autoMixSpeed,
    autoMixPitch,
    autoMixEcho,
    autoMixLowPass,
    autoMixMatching,
    autoMixAlbumsStraight,
  };
}

/// Most items one request may carry: 100 presets, the settings and up to
/// 500 song offsets (`kMaxSongLyricsOffsets`), plus room for tombstones.
const linkSoundMaxItems = 1000;

/// Tombstones kept per device; the oldest go first.
const linkSoundMaxTombstones = 300;

typedef LinkSoundId = (String kind, String key);

/// The synced settings values of [settings], normalized as the setters
/// store them.
Map<String, Object> linkSoundSettingValues(AppSettings settings) => {
  LinkSoundSettingKeys.normalizationPreamp:
      settings.playbackNormalizationPreamp,
  LinkSoundSettingKeys.normalizationMode: settings.playbackNormalizationMode,
  LinkSoundSettingKeys.autoMixDuration: settings.autoMixDuration,
  LinkSoundSettingKeys.autoMixEffect: settings.autoMixEffect.name,
  LinkSoundSettingKeys.autoMixSpeed: settings.autoMixSpeed,
  LinkSoundSettingKeys.autoMixPitch: settings.autoMixPitch,
  LinkSoundSettingKeys.autoMixEcho: settings.autoMixEcho,
  LinkSoundSettingKeys.autoMixLowPass: settings.autoMixLowPass,
  LinkSoundSettingKeys.autoMixMatching: settings.autoMixMatching.name,
  LinkSoundSettingKeys.autoMixAlbumsStraight: settings.autoMixAlbumsStraight,
};

/// [value] for setting [key] as this app stores it, or null when it is not
/// one.
Object? linkSoundSettingValue(String key, Object? value) => switch (key) {
  LinkSoundSettingKeys.normalizationPreamp when value is num =>
    playbackNormalizationPreampFromJson(value),
  LinkSoundSettingKeys.normalizationMode when value is String =>
    playbackNormalizationModeFromJson(value),
  LinkSoundSettingKeys.autoMixDuration when value is num =>
    autoMixDurationFromJson(value),
  LinkSoundSettingKeys.autoMixEffect when value is String =>
    AutoMixEffect.values.any((effect) => effect.name == value) ? value : null,
  LinkSoundSettingKeys.autoMixSpeed when value is num => autoMixSpeedFromJson(
    value,
  ),
  LinkSoundSettingKeys.autoMixPitch when value is num => autoMixPitchFromJson(
    value,
  ),
  LinkSoundSettingKeys.autoMixEcho ||
  LinkSoundSettingKeys.autoMixLowPass ||
  LinkSoundSettingKeys.autoMixAlbumsStraight when value is bool => value,
  LinkSoundSettingKeys.autoMixMatching when value is String =>
    AutoMixMatching.values.any((level) => level.name == value) ? value : null,
  _ => null,
};

/// A stable text form of a JSON value for comparing two devices' copies:
/// map keys sorted and every number as a double, so `6` and `6.0` agree.
String linkSoundCanonical(Object? value) => jsonEncode(_canonical(value));

Object? _canonical(Object? value) => switch (value) {
  final Map<dynamic, dynamic> map => {
    for (final key in map.keys.map((key) => '$key').toList()..sort())
      key: _canonical(map[key]),
  },
  final List<dynamic> list => [for (final item in list) _canonical(item)],
  final num number => number.toDouble(),
  _ => value,
};

int? _int(Object? value) => switch (value) {
  final num number when number.isFinite => number.toInt(),
  _ => null,
};

String? _string(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// One author's version of one synced value.
class LinkSoundItem {
  const LinkSoundItem({
    required this.kind,
    required this.key,
    required this.updatedMs,
    required this.origin,
    this.deleted = false,
    this.data,
  });

  final String kind;
  final String key;
  final int updatedMs;
  final String origin;
  final bool deleted;

  /// Absent when [deleted].
  final Map<String, dynamic>? data;

  LinkSoundId get id => (kind, key);

  /// Whether this version replaces [other] under last writer wins.
  bool winsOver(LinkSoundItem other) =>
      updatedMs > other.updatedMs ||
      (updatedMs == other.updatedMs && origin.compareTo(other.origin) > 0);

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'key': key,
    'updatedMs': updatedMs,
    'origin': origin,
    'deleted': deleted,
    if (!deleted && data != null) 'data': data,
  };

  /// Parses and normalizes an item. Returns null for an unknown kind or
  /// setting, or for data this app cannot use, so nothing malformed is kept
  /// or passed on.
  static LinkSoundItem? fromJson(Object? json, {String? fallbackOrigin}) {
    if (json is! Map) return null;
    final kind = json['kind'];
    final origin = _string(json['origin']) ?? fallbackOrigin;
    final updatedMs = _int(json['updatedMs']);
    if (origin == null || updatedMs == null || updatedMs < 0) return null;
    final deleted = json['deleted'] == true;
    final raw = json['data'];
    switch (kind) {
      case LinkSoundKinds.eqPreset:
        final name = json['key'];
        if (name is! String) return null;
        final key = name.trim();
        if (key.isEmpty || key.length > 80) return null;
        Map<String, dynamic>? data;
        if (!deleted) {
          if (raw is! Map || raw['settings'] is! Map) return null;
          try {
            data = {
              'settings': EqualizerSettings.fromJson(
                Map<String, dynamic>.from(raw['settings'] as Map),
              ).toJson(),
            };
          } on FormatException {
            return null;
          }
        }
        return LinkSoundItem(
          kind: LinkSoundKinds.eqPreset,
          key: key,
          updatedMs: updatedMs,
          origin: origin,
          deleted: deleted,
          data: data,
        );
      case LinkSoundKinds.setting:
        final key = json['key'];
        if (key is! String || !LinkSoundSettingKeys.all.contains(key)) {
          return null;
        }
        // A setting always has a value; it is never deleted.
        if (deleted || raw is! Map) return null;
        final value = linkSoundSettingValue(key, raw['value']);
        if (value == null) return null;
        return LinkSoundItem(
          kind: LinkSoundKinds.setting,
          key: key,
          updatedMs: updatedMs,
          origin: origin,
          data: {'value': value},
        );
      case LinkSoundKinds.songLyricOffset:
        final name = json['key'];
        if (name is! String) return null;
        // Lowercasing a key made by this app changes nothing; it only lines
        // up a differently cased one with the songs here.
        final key = name.trim().toLowerCase();
        // A title, then `|` and the artist (which may be empty).
        if (key.indexOf('|') <= 0 || key.length > linkSoundMaxSongKeyLength) {
          return null;
        }
        Map<String, dynamic>? data;
        if (!deleted) {
          final offset = raw is Map ? raw['offsetMs'] : null;
          if (offset is! num || !offset.isFinite) return null;
          final offsetMs = normalizeLyricsOffsetMs(offset);
          // In sync is a deletion, never a live value.
          if (offsetMs == 0) return null;
          data = {'offsetMs': offsetMs};
        }
        return LinkSoundItem(
          kind: LinkSoundKinds.songLyricOffset,
          key: key,
          updatedMs: updatedMs,
          origin: origin,
          deleted: deleted,
          data: data,
        );
      case LinkSoundKinds.profile:
        final key = json['key'];
        Map<String, dynamic>? data;
        switch (key) {
          case LinkProfileKeys.name:
            // A name always has a value, which may be empty.
            final name = raw is Map ? raw['value'] : null;
            if (deleted || name is! String) return null;
            final trimmed = name.trim();
            if (trimmed.length > linkProfileMaxNameLength) return null;
            data = {'value': trimmed};
          case LinkProfileKeys.photo:
            if (!deleted) {
              final hash = raw is Map ? raw['sha256'] : null;
              final size = raw is Map ? _int(raw['size']) : null;
              if (hash is! String ||
                  !_sha256Pattern.hasMatch(hash) ||
                  size == null ||
                  size <= 0 ||
                  size > linkProfilePhotoMaxBytes) {
                return null;
              }
              data = {'sha256': hash, 'size': size};
            }
          case LinkProfileKeys.shape:
            // Sent once one was chosen, and never taken back.
            final shape = raw is Map ? raw['value'] : null;
            if (deleted || shape is! String) return null;
            if (!_shapePattern.hasMatch(shape)) return null;
            data = {'value': shape};
          default:
            return null;
        }
        return LinkSoundItem(
          kind: LinkSoundKinds.profile,
          key: key as String,
          updatedMs: updatedMs,
          origin: origin,
          deleted: deleted,
          data: data,
        );
      case LinkSoundKinds.appSetting:
        final key = json['key'];
        if (key is! String || !LinkAppSettingKeys.all.contains(key)) {
          return null;
        }
        // A setting always has a value; it is never deleted.
        if (deleted || raw is! Map) return null;
        final value = linkAppSettingValue(key, raw['value']);
        if (value == null) return null;
        return LinkSoundItem(
          kind: LinkSoundKinds.appSetting,
          key: key,
          updatedMs: updatedMs,
          origin: origin,
          data: {'value': value},
        );
      default:
        return null;
    }
  }

  static List<LinkSoundItem> listFromJson(
    Object? json, {
    String? fallbackOrigin,
  }) => json is List
      ? [
          for (final item in json.take(linkSoundMaxItems))
            ?LinkSoundItem.fromJson(item, fallbackOrigin: fallbackOrigin),
        ]
      : const [];
}
