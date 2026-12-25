/// Mornye Link profile sync: the name, the picture and its shape a user
/// gave their profile travel between the phone and the paired computer
/// while the phone's "Sync profile" switch is on.
///
/// Items (`POST /mornye/v1/preferences/profile`, the exchange of
/// link_sound_sync_protocol.dart):
///   `profile`/`name`, `data` = `{"value": the name}`, empty when unset.
///   `profile`/`photo`, `data` = `{"sha256": hex, "size": bytes}` of the
///   picture's PNG file. No picture is a tombstone once one was removed.
///   `profile`/`shape`, `data` = `{"value": the shape's name}`, once one
///   was chosen. An app that does not know the item leaves it out, which
///   changes nothing on the other device.
///
/// The picture itself travels beside the items, only when the receiver
/// lacks it: `"photo": {"sha256", "png": base64}` in a request or a reply.
/// The desktop attaches its picture when the phone's own item names another
/// one. The phone cannot know what the desktop holds, so it sends without,
/// and the desktop answers `"resend": true` (leaving the photo item out of
/// that merge) when it needs the bytes; the phone then sends again with
/// them. A photo item whose bytes are missing is never merged, so a device
/// never claims a picture it does not hold.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/sync/link_sound_sync_handlers.dart';
import 'package:mornye/services/link/sync/link_sound_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_runner.dart';
import 'package:mornye/services/link/sync/link_sound_sync_store.dart';

const _photoId = (LinkSoundKinds.profile, LinkProfileKeys.photo);
const _nameId = (LinkSoundKinds.profile, LinkProfileKeys.name);
const _shapeId = (LinkSoundKinds.profile, LinkProfileKeys.shape);

const _pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

/// The widest picture accepted from a peer; the app saves 512 pixels.
const _maxPhotoSide = 1024;

/// A profile picture on its way between two devices.
class LinkProfilePhoto {
  LinkProfilePhoto(this.bytes) : sha256 = _hash(bytes);

  final Uint8List bytes;
  final String sha256;

  Map<String, dynamic> toJson() => {
    'sha256': sha256,
    'png': base64Encode(bytes),
  };

  /// The picture in [json], or null unless it is a PNG of a size this app
  /// saves. Its hash is counted here, never taken from the peer.
  static LinkProfilePhoto? fromJson(Object? json) {
    final png = json is Map ? json['png'] : null;
    // Base64 is four characters for three bytes.
    if (png is! String || png.length > linkProfilePhotoMaxBytes * 4 ~/ 3 + 4) {
      return null;
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(png);
    } on FormatException {
      return null;
    }
    return isProfilePng(bytes) ? LinkProfilePhoto(bytes) : null;
  }
}

String _hash(List<int> bytes) => sha256.convert(bytes).toString();

/// Whether [bytes] starts as a PNG no larger than a profile picture.
bool isProfilePng(Uint8List bytes) {
  if (bytes.length < 24 || bytes.length > linkProfilePhotoMaxBytes) {
    return false;
  }
  for (var i = 0; i < _pngSignature.length; i++) {
    if (bytes[i] != _pngSignature[i]) return false;
  }
  // The header chunk comes first: its length, "IHDR", width and height.
  final header = ByteData.sublistView(bytes, 8, 24);
  if (header.getUint32(4) != 0x49484452) return false;
  final width = header.getUint32(8);
  final height = header.getUint32(12);
  return width > 0 &&
      height > 0 &&
      width <= _maxPhotoSide &&
      height <= _maxPhotoSide;
}

/// The profile's name and picture, through the app's profile provider.
class LinkProfileAccess implements LinkSoundSettingsAccess {
  LinkProfileAccess(this._ref);

  final Ref _ref;
  LinkProfilePhoto? _staged;
  (String, LinkProfilePhoto)? _read;

  /// The bytes of a peer's picture, for the merge that follows.
  void stage(LinkProfilePhoto? photo) => _staged = photo;

  /// This device's picture, or null without one or when it is unreadable.
  Future<LinkProfilePhoto?> photo() async {
    final path = (await _ref.read(userProfileProvider.future)).photoPath;
    if (path == null) return null;
    if (_read case (final read, final photo) when read == path) return photo;
    try {
      final bytes = await File(path).readAsBytes();
      if (!isProfilePng(bytes)) return null;
      final photo = LinkProfilePhoto(bytes);
      _read = (path, photo);
      return photo;
    } on FileSystemException {
      return null;
    }
  }

  @override
  LinkSoundValues get defaults => const {
    _nameId: {'value': ''},
  };

  @override
  Future<LinkSoundValues?> read() async {
    try {
      final profile = await _ref.read(userProfileProvider.future);
      final photo = await this.photo();
      // A picture that cannot be read is in doubt, not removed.
      if (profile.photoPath != null && photo == null) return null;
      return {
        _nameId: {'value': profile.name},
        if (photo != null)
          _photoId: {'sha256': photo.sha256, 'size': photo.bytes.length},
        if (profile.shape case final shape?) _shapeId: {'value': shape},
      };
    } on Object {
      return null;
    }
  }

  @override
  int? editedMs(LinkSoundId id) {
    final profile = _ref.read(userProfileProvider).value;
    return switch (id.$2) {
      LinkProfileKeys.name => profile?.nameEditedMs,
      LinkProfileKeys.shape => profile?.shapeEditedMs,
      _ => profile?.photoEditedMs,
    };
  }

  @override
  Future<void> apply(List<LinkSoundItem> winners) async {
    final profile = await _ref.read(userProfileProvider.future);
    var name = profile.name;
    int? nameEditedMs;
    Uint8List? photo;
    var removePhoto = false;
    int? photoEditedMs;
    String? shape;
    int? shapeEditedMs;
    for (final item in winners) {
      if (item.id == _nameId) {
        final value = item.data?['value'];
        if (value is! String || value == name) continue;
        name = value;
        nameEditedMs = item.updatedMs;
      } else if (item.id == _shapeId) {
        final value = item.data?['value'];
        if (value is! String || value == profile.shape) continue;
        shape = value;
        shapeEditedMs = item.updatedMs;
      } else if (item.id == _photoId) {
        if (item.deleted) {
          removePhoto = profile.photoPath != null;
          if (removePhoto) photoEditedMs = item.updatedMs;
          continue;
        }
        final hash = item.data?['sha256'];
        final staged = _staged;
        if ((await this.photo())?.sha256 == hash) continue;
        if (staged == null || staged.sha256 != hash) continue;
        photo = staged.bytes;
        photoEditedMs = item.updatedMs;
      }
    }
    _staged = null;
    if (nameEditedMs == null &&
        photoEditedMs == null &&
        shapeEditedMs == null) {
      return;
    }
    await _ref
        .read(userProfileProvider.notifier)
        .save(
          name: name,
          photo: photo,
          removePhoto: removePhoto,
          shape: shape,
          nameEditedMs: nameEditedMs,
          photoEditedMs: photoEditedMs,
          shapeEditedMs: shapeEditedMs,
        );
  }
}

/// Moves the picture beside the profile's items.
class LinkProfileCarrier implements LinkSyncCarrier {
  LinkProfileCarrier(this._sync, this._access);

  final LinkSoundSync _sync;
  final LinkProfileAccess _access;

  static LinkSoundItem? _photoOf(List<LinkSoundItem> items) {
    for (final item in items) {
      if (item.id == _photoId) return item;
    }
    return null;
  }

  @override
  Future<(List<LinkSoundItem>, bool)> receive(
    Map<dynamic, dynamic> message,
    List<LinkSoundItem> items,
  ) async {
    _access.stage(null);
    final incoming = _photoOf(items);
    if (incoming == null || incoming.deleted) return (items, false);
    final current = await _sync.itemOf(_photoId);
    // A version that loses here needs no bytes.
    if (current != null && !incoming.winsOver(current)) return (items, false);
    final hash = incoming.data?['sha256'];
    if ((await _access.photo())?.sha256 == hash) return (items, false);
    final photo = LinkProfilePhoto.fromJson(message['photo']);
    if (photo != null && photo.sha256 == hash) {
      _access.stage(photo);
      return (items, false);
    }
    return (
      [
        for (final item in items)
          if (item.id != _photoId) item,
      ],
      true,
    );
  }

  @override
  Future<Map<String, dynamic>> attach(
    List<LinkSoundItem> mine,
    List<LinkSoundItem> theirs, {
    bool asked = false,
  }) async {
    final held = _photoOf(mine);
    if (held == null || held.deleted) return const {};
    final hash = held.data?['sha256'];
    final other = _photoOf(theirs);
    if (!asked &&
        other != null &&
        !other.deleted &&
        other.data?['sha256'] == hash) {
      return const {};
    }
    final photo = await _access.photo();
    return photo == null || photo.sha256 != hash
        ? const {}
        : {'photo': photo.toJson()};
  }
}

/// The access this app's profile sync uses. Tests override it.
final linkProfileAccessProvider = Provider<LinkProfileAccess>(
  LinkProfileAccess.new,
);

final linkProfileSyncProvider = Provider<LinkSoundSync>(
  (ref) => LinkSoundSync(
    access: ref.watch(linkProfileAccessProvider),
    kinds: LinkSoundKinds.profileOnly,
    storage: const LinkSoundPreferencesStorage(name: 'link_profile_sync_v1'),
  ),
);

final linkProfileCarrierProvider = Provider<LinkSyncCarrier>(
  (ref) => LinkProfileCarrier(
    ref.watch(linkProfileSyncProvider),
    ref.watch(linkProfileAccessProvider),
  ),
);

/// The phone's "Sync profile" choice, off until turned on.
final linkProfileSyncOptionProvider =
    NotifierProvider<LinkSoundSyncOptionNotifier, LinkSoundSyncOption>(
      () => LinkSoundSyncOptionNotifier(
        preference: LinkSoundSyncOptionNotifier.profileKey,
      ),
    );

final linkProfileSyncGroup = LinkSyncGroup(
  op: LinkSoundSyncOps.profile,
  scope: LinkSyncScopes.profile,
  label: 'profile values',
  option: linkProfileSyncOptionProvider,
  sync: linkProfileSyncProvider,
  edits: [userProfileProvider],
  carrier: linkProfileCarrierProvider,
);

final linkProfileSyncRunnerForServerProvider = NotifierProvider.autoDispose
    .family<LinkPreferenceSyncRunner, void, String>(
      (serverId) => LinkPreferenceSyncRunner(linkProfileSyncGroup, serverId),
    );

/// Registers the profile exchange on the host's [router] and watches this
/// device's own profile edits.
void registerLinkProfileSyncHandlers(
  LinkHostRouter router,
  Ref ref, {
  required void Function() notifyPhones,
}) => registerLinkPreferenceHandlers(
  router,
  ref,
  linkProfileSyncGroup,
  notifyPhones: notifyPhones,
);
