import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/utils/desktop_platform.dart';

class UserProfile {
  const UserProfile({
    this.name = '',
    this.photoPath,
    this.shape,
    this.nameEditedMs,
    this.photoEditedMs,
    this.shapeEditedMs,
  });

  final String name;
  final String? photoPath;

  /// The name of the shape cut out of the photo, or null while none was
  /// chosen.
  final String? shape;

  /// When the name, the photo and its shape were last set or removed, in
  /// Unix milliseconds, where known. Mornye Link dates an edit by them.
  final int? nameEditedMs;
  final int? photoEditedMs;
  final int? shapeEditedMs;
}

/// Local identity only. Persist a relative filename so iOS container relocation
/// does not break the avatar after reinstalling an app update.
class UserProfileStore {
  UserProfileStore({
    Future<SharedPreferences> Function()? preferences,
    Future<Directory> Function()? documents,
  }) : _preferences = preferences ?? SharedPreferences.getInstance,
       // Desktop Documents is the user's own folder; keep the avatar in the
       // app's support folder there.
       _documents =
           documents ??
           (isDesktopPlatform
               ? getApplicationSupportDirectory
               : getApplicationDocumentsDirectory);

  static const _key = 'user_profile_v1';
  final Future<SharedPreferences> Function() _preferences;
  final Future<Directory> Function() _documents;

  Future<Directory> _directory() async =>
      Directory(p.join((await _documents()).path, 'profile'));

  static int? _stamp(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toInt() : null;

  Future<UserProfile> read() async => readStored(await _preferences()).profile;

  /// The name and the photo's shape are already in memory at launch. Only a
  /// saved avatar needs I/O.
  /// Backups and sync always use the complete, verified profile.
  ({String name, String? shape, FutureOr<UserProfile> profile}) readStored(
    SharedPreferences preferences,
  ) {
    const empty = (name: '', shape: null, profile: UserProfile());
    try {
      final raw = preferences.getString(_key);
      if (raw == null) return empty;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final name = data['name'] as String? ?? '';
      final photo = data['photo'] as String? ?? '';
      final nameEdited = _stamp(data['nameEdited']);
      final photoEdited = _stamp(data['photoEdited']);
      final stamp = RegExp(r'^avatar-(\d+)\.png$').firstMatch(photo);
      UserProfile resolved(String? path) => UserProfile(
        name: name,
        photoPath: path,
        shape: data['shape'] as String?,
        nameEditedMs: nameEdited,
        // A photo saved before edit times were kept is dated by its file.
        photoEditedMs:
            photoEdited ??
            (stamp == null
                ? null
                : (int.tryParse(stamp.group(1)!) ?? 0) ~/ 1000),
        shapeEditedMs: _stamp(data['shapeEdited']),
      );

      Future<UserProfile> withPhoto() async {
        final file = File(p.join((await _directory()).path, photo));
        return resolved(await file.exists() ? file.path : null);
      }

      return (
        name: name,
        shape: data['shape'] as String?,
        profile: stamp == null ? resolved(null) : withPhoto(),
      );
    } on FormatException {
      return empty;
    } on TypeError {
      return empty;
    }
  }

  /// [nameEditedMs], [photoEditedMs] and [shapeEditedMs] date a value that
  /// was set elsewhere (Mornye Link); without them a changed value is dated
  /// now. Without a [shape] the photo keeps the one it has.
  Future<UserProfile> save({
    required String name,
    Uint8List? photo,
    bool removePhoto = false,
    String? shape,
    int? nameEditedMs,
    int? photoEditedMs,
    int? shapeEditedMs,
  }) async {
    final previous = await read();
    File? created;
    var path = removePhoto ? null : previous.photoPath;
    try {
      final now = DateTime.now();
      if (photo != null) {
        final directory = await _directory();
        await directory.create(recursive: true);
        created = File(
          p.join(directory.path, 'avatar-${now.microsecondsSinceEpoch}.png'),
        );
        await created.writeAsBytes(photo, flush: true);
        path = created.path;
      }
      final updated = UserProfile(
        name: name.trim(),
        photoPath: path,
        shape: shape ?? previous.shape,
        nameEditedMs:
            nameEditedMs ??
            (name.trim() == previous.name
                ? previous.nameEditedMs
                : now.millisecondsSinceEpoch),
        photoEditedMs:
            photoEditedMs ??
            (path == previous.photoPath
                ? previous.photoEditedMs
                : now.millisecondsSinceEpoch),
        shapeEditedMs:
            shapeEditedMs ??
            (shape == null || shape == previous.shape
                ? previous.shapeEditedMs
                : now.millisecondsSinceEpoch),
      );
      final saved = await (await _preferences()).setString(
        _key,
        jsonEncode({
          'name': updated.name,
          'photo': path == null ? '' : p.basename(path),
          'shape': ?updated.shape,
          'nameEdited': ?updated.nameEditedMs,
          'photoEdited': ?updated.photoEditedMs,
          'shapeEdited': ?updated.shapeEditedMs,
        }),
      );
      if (!saved) throw const FileSystemException('Could not save profile');
      if (previous.photoPath != null && previous.photoPath != path) {
        try {
          await File(previous.photoPath!).delete();
        } on FileSystemException {
          // The new profile is committed; an old file must not block saving.
        }
      }
      return updated;
    } catch (_) {
      if (created != null && await created.exists()) await created.delete();
      rethrow;
    }
  }
}

/// Decode one frame and store a bounded PNG instead of retaining a picker temp
/// path or a full-resolution camera image. The circle crop is applied in UI.
Future<Uint8List> prepareProfilePhoto(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final longest = descriptor.width > descriptor.height
        ? descriptor.width
        : descriptor.height;
    final scale = longest > 512 ? 512 / longest : 1.0;
    codec = await descriptor.instantiateCodec(
      targetWidth: (descriptor.width * scale).round().clamp(1, 512),
      targetHeight: (descriptor.height * scale).round().clamp(1, 512),
    );
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw const FormatException('Unsupported profile photo');
    return png.buffer.asUint8List();
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
