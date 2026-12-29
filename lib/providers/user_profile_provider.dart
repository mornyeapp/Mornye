import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The already loaded preference cache, scoped to the running app.
final initialProfilePreferencesProvider = Provider<SharedPreferences?>(
  (ref) => null,
);

final userProfileStoreProvider = Provider<UserProfileStore>(
  (ref) => UserProfileStore(),
);

final userProfileProvider =
    AsyncNotifierProvider<UserProfileNotifier, UserProfile>(
      UserProfileNotifier.new,
    );

/// Home can greet by name while the avatar is still being verified. A
/// partial profile must never be published to Link or a backup.
final userProfileNameProvider = Provider<String>((ref) {
  final name = ref.watch(userProfileProvider.select((p) => p.value?.name));
  return name ?? ref.read(userProfileProvider.notifier)._storedName;
});

/// The photo's shape, known as early as the name.
final userProfileShapeProvider = Provider<String?>((ref) {
  final profile = ref.watch(userProfileProvider).value;
  return profile == null
      ? ref.read(userProfileProvider.notifier)._storedShape
      : profile.shape;
});

class UserProfileNotifier extends AsyncNotifier<UserProfile> {
  String _storedName = '';
  String? _storedShape;

  @override
  FutureOr<UserProfile> build() {
    final store = ref.watch(userProfileStoreProvider);
    final preferences = ref.read(initialProfilePreferencesProvider);
    if (preferences == null) return store.read();
    final stored = store.readStored(preferences);
    _storedName = stored.name;
    _storedShape = stored.shape;
    return stored.profile;
  }

  Future<void> restoreFromBackup(UserProfile profile) async {
    final path = profile.photoPath;
    final photo = path == null
        ? null
        : await prepareProfilePhoto(await File(path).readAsBytes());
    await save(
      name: profile.name,
      photo: photo,
      removePhoto: photo == null,
      shape: profile.shape,
    );
  }

  Future<void> save({
    required String name,
    Uint8List? photo,
    bool removePhoto = false,
    String? shape,
    int? nameEditedMs,
    int? photoEditedMs,
    int? shapeEditedMs,
  }) async {
    await future;
    final profile = await ref
        .read(userProfileStoreProvider)
        .save(
          name: name,
          photo: photo,
          removePhoto: removePhoto,
          shape: shape,
          nameEditedMs: nameEditedMs,
          photoEditedMs: photoEditedMs,
          shapeEditedMs: shapeEditedMs,
        );
    state = AsyncData(profile);
  }
}
