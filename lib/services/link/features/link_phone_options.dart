import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('LinkPhoneOptions');

/// This phone's choices for its paired computer.
@immutable
class LinkPhoneOptions {
  const LinkPhoneOptions({
    this.loaded = false,
    this.shareSongs = true,
    this.showComputerSongs = true,
    this.followDesktop = true,
    this.compressUploads = false,
  });

  /// The saved choices were read.
  final bool loaded;

  /// This phone's songs show in the computer's Library and play there.
  final bool shareSongs;

  /// Paired computers' songs show in this phone's Library.
  final bool showComputerSongs;

  /// The player screens follow the computer when it starts playing.
  final bool followDesktop;

  /// Lossless songs this phone sends to a computer go as smaller AAC
  /// copies, converted before they go. Off keeps them lossless.
  final bool compressUploads;

  LinkPhoneOptions copyWith({
    bool? shareSongs,
    bool? showComputerSongs,
    bool? followDesktop,
    bool? compressUploads,
  }) => LinkPhoneOptions(
    loaded: true,
    shareSongs: shareSongs ?? this.shareSongs,
    showComputerSongs: showComputerSongs ?? this.showComputerSongs,
    followDesktop: followDesktop ?? this.followDesktop,
    compressUploads: compressUploads ?? this.compressUploads,
  );
}

/// Keeps [LinkPhoneOptions] in shared preferences. Tests pass [initial],
/// which skips reading them.
class LinkPhoneOptionsNotifier extends Notifier<LinkPhoneOptions> {
  LinkPhoneOptionsNotifier({this.initial});

  static const shareSongsKey = 'link_phone_share_songs';
  static const showComputerSongsKey = 'link_phone_show_computer_songs';
  static const followDesktopKey = 'link_phone_follow_desktop';
  static const compressUploadsKey = 'link_phone_compress_uploads';

  final LinkPhoneOptions? initial;
  Future<void>? _loading;

  Future<void> ensureLoaded() => _loading ?? Future.value();

  @override
  LinkPhoneOptions build() {
    if (initial case final options?) return options;
    _loading = _restore();
    return const LinkPhoneOptions();
  }

  Future<void> _restore() async {
    var options = const LinkPhoneOptions(loaded: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      options = LinkPhoneOptions(
        loaded: true,
        shareSongs: prefs.getBool(shareSongsKey) ?? true,
        showComputerSongs: prefs.getBool(showComputerSongsKey) ?? true,
        followDesktop: prefs.getBool(followDesktopKey) ?? true,
        compressUploads: prefs.getBool(compressUploadsKey) ?? false,
      );
    } on Object catch (error) {
      _log.w('Could not read the Mornye Link choices: $error');
    }
    // A choice made meanwhile stands.
    if (ref.mounted && !state.loaded) state = options;
  }

  void setShareSongs(bool share) {
    state = state.copyWith(shareSongs: share);
    unawaited(_persist((prefs) => prefs.setBool(shareSongsKey, share)));
  }

  void setShowComputerSongs(bool show) {
    state = state.copyWith(showComputerSongs: show);
    unawaited(_persist((prefs) => prefs.setBool(showComputerSongsKey, show)));
  }

  void setFollowDesktop(bool follow) {
    state = state.copyWith(followDesktop: follow);
    unawaited(_persist((prefs) => prefs.setBool(followDesktopKey, follow)));
  }

  void setCompressUploads(bool compress) {
    state = state.copyWith(compressUploads: compress);
    unawaited(_persist((prefs) => prefs.setBool(compressUploadsKey, compress)));
  }

  Future<void> _persist(Future<void> Function(SharedPreferences) write) async {
    try {
      await write(await SharedPreferences.getInstance());
    } on Object catch (error) {
      _log.w('Could not save the Mornye Link choices: $error');
    }
  }
}

final linkPhoneOptionsProvider =
    NotifierProvider<LinkPhoneOptionsNotifier, LinkPhoneOptions>(
      LinkPhoneOptionsNotifier.new,
    );
