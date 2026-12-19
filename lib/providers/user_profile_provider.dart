import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/user_profile_store.dart';

final userProfileStoreProvider = Provider<UserProfileStore>(
  (ref) => UserProfileStore(),
);

final userProfileProvider =
    AsyncNotifierProvider<UserProfileNotifier, UserProfile>(
      UserProfileNotifier.new,
    );

class UserProfileNotifier extends AsyncNotifier<UserProfile> {
  /// The profile read before the first frame. The first build takes it, so
  /// Home greets by name from its first frame instead of a frame later.
  static UserProfile? preloaded;

  @override
  FutureOr<UserProfile> build() {
    final store = ref.watch(userProfileStoreProvider);
    final ready = preloaded;
    preloaded = null;
    return ready ?? store.read();
  }

  Future<void> restoreFromBackup(UserProfile profile) async {
    final path = profile.photoPath;
    final photo = path == null
        ? null
        : await prepareProfilePhoto(await File(path).readAsBytes());
    await save(name: profile.name, photo: photo, removePhoto: photo == null);
  }

  Future<void> save({
    required String name,
    Uint8List? photo,
    bool removePhoto = false,
    int? nameEditedMs,
    int? photoEditedMs,
  }) async {
    await future;
    final profile = await ref
        .read(userProfileStoreProvider)
        .save(
          name: name,
          photo: photo,
          removePhoto: removePhoto,
          nameEditedMs: nameEditedMs,
          photoEditedMs: photoEditedMs,
        );
    state = AsyncData(profile);
  }
}
