import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/recognition/desk/desk_menu.dart';
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/screens/recognition/recognition_song.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/services/music_recognition_library.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';

/// Whether a song that is not in Mornye can be searched for.
final _searchesProvider = Provider.autoDispose<bool>(
  (ref) =>
      resolveSearchExtension(
        ref.watch(extensionProvider.select((state) => state.extensions)),
        ref.watch(settingsProvider.select((state) => state.searchProvider)),
      ) !=
      null,
);

/// What an identified song offers, the large button first.
typedef RecognitionSongOffers = ({
  RecognitionStanding standing,
  ExpressiveAction lead,
  List<ExpressiveAction> others,
});

/// What the page says in each state, and what can be done then.
mixin RecognitionOffers<T extends RecognitionFlow> on ConsumerState<T> {
  // Past the second try, which comes after five seconds.
  static const longListen = 5.5 / 12;

  MusicRecognitionController get controller =>
      ref.read(musicRecognitionProvider.notifier);

  /// The file of the page's song, and whether it was looked for.
  RecognitionLibraryMatch? match;
  bool looked = false;

  /// Whether the music was hard to hear at some point.
  @protected
  bool wasFaint = false;

  void listen();
  void toWall(List<RecognizedSong> songs);

  /// Whether the page's song plays.
  @protected
  void onPlays(bool plays);

  /// Opens another page or sheet with [open].
  @protected
  void leadTo(void Function(BuildContext context) open) => open(context);

  @protected
  ({String message, String thanks, String closer, String missed, String quiet})
  get texts {
    final l10n = context.l10n;
    return (
      message: l10n.recognizeListeningMessage,
      thanks: l10n.recognizeCloserThanks,
      closer: l10n.recognizeCloserTitle,
      missed: l10n.recognizeNoMatchMessage,
      quiet: l10n.recognizeQuietMessage,
    );
  }

  ({IconData icon, String title, String message}) failure(
    MusicRecognitionState state,
  ) {
    final l10n = context.l10n;
    if (state.phase == RecognitionPhase.permissionDenied) {
      return (
        icon: Icons.mic_off,
        title: l10n.recognizePermissionTitle,
        message: l10n.recognizePermissionMessage,
      );
    }
    return switch (state.failure) {
      RecognitionFailure.notEnoughAudio => (
        icon: Icons.hearing,
        title: l10n.recognizeQuietTitle,
        message: texts.quiet,
      ),
      RecognitionFailure.network => (
        icon: Icons.wifi_off,
        title: l10n.recognizeNetworkTitle,
        message: state.canSendAgain
            ? l10n.recognizeKeptMessage
            : l10n.recognizeNetworkMessage,
      ),
      RecognitionFailure.rateLimited => (
        icon: Icons.timer_off,
        title: l10n.recognizeRateLimitedTitle,
        message: l10n.recognizeRateLimitedMessage,
      ),
      RecognitionFailure.microphone => (
        icon: Icons.mic_off,
        title: l10n.recognizeMicrophoneTitle,
        message: l10n.recognizeMicrophoneMessage,
      ),
      RecognitionFailure.unavailable || null => (
        icon: Icons.error_outline,
        title: l10n.recognizeUnavailableTitle,
        message: l10n.recognizeUnavailableMessage,
      ),
    };
  }

  (String, String?) wordsOf(MusicRecognitionState state) {
    final l10n = context.l10n;
    switch (state.phase) {
      case RecognitionPhase.processing || RecognitionPhase.result:
        return (l10n.recognizeSearching, null);
      case RecognitionPhase.noMatch:
        return (l10n.recognizeNoMatchTitle, texts.missed);
      case RecognitionPhase.failed || RecognitionPhase.permissionDenied:
        final (icon: _, :title, :message) = failure(state);
        return (title, message);
      case RecognitionPhase.idle || RecognitionPhase.listening:
        if (state.isFaint) {
          return (texts.closer, l10n.recognizeCloserMessage);
        }
        if (state.progress > longListen) {
          return (
            l10n.recognizeStillListening,
            l10n.recognizeStillListeningMessage,
          );
        }
        return (
          l10n.recognizeListening,
          wasFaint ? texts.thanks : texts.message,
        );
    }
  }

  /// The large button and a second one.
  (ExpressiveAction, bool, ExpressiveAction?) offersOf(
    MusicRecognitionState state,
    List<RecognizedSong> history,
  ) {
    final l10n = context.l10n;
    final again = ExpressiveAction(
      icon: Icons.mic,
      label: state.canSendAgain
          ? l10n.recognizeListenAgain
          : l10n.recognizeTryAgain,
      onTap: listen,
    );
    return switch (state.phase) {
      RecognitionPhase.idle ||
      RecognitionPhase.listening ||
      RecognitionPhase.processing ||
      RecognitionPhase.result => (
        ExpressiveAction(
          icon: Icons.close,
          label: l10n.dialogCancel,
          onTap: controller.cancel,
        ),
        true,
        null,
      ),
      RecognitionPhase.permissionDenied => (
        ExpressiveAction(
          icon: state.canOpenSettings ? Icons.settings : Icons.mic,
          label: state.canOpenSettings
              ? l10n.setupOpenSettings
              : l10n.recognizePermissionAllow,
          onTap: state.canOpenSettings ? widget.onOpenSettings : listen,
        ),
        false,
        null,
      ),
      _ when state.canSendAgain => (
        ExpressiveAction(
          icon: Icons.refresh,
          label: l10n.recognizeSendAgain,
          onTap: () => controller.sendAgain(),
        ),
        false,
        again,
      ),
      _ => (
        again,
        false,
        history.isEmpty
            ? null
            : ExpressiveAction(
                icon: Icons.history,
                label: l10n.recognizeHistory,
                onTap: () => toWall(const []),
              ),
      ),
    };
  }

  /// The page of [song] on the service's site, null when it has none.
  ExpressiveAction? shazamOf(RecognizedSong song) {
    final webUrl =
        song.webUrl ??
        (song.key.isEmpty ? null : 'https://www.shazam.com/track/${song.key}');
    return webUrl == null
        ? null
        : ExpressiveAction(
            icon: Icons.open_in_new,
            label: context.l10n.recognizeOpenInShazam,
            onTap: () => widget.onOpenInShazam(webUrl),
          );
  }

  ExpressiveAction searchOf(RecognizedSong song, {bool ready = true}) =>
      ExpressiveAction(
        icon: Icons.search,
        label: context.l10n.recognizeSearch,
        onTap: ready ? () => Navigator.pop(context, song.searchQuery) : null,
      );

  /// Plays the file of [song], or pauses it while [playback] plays it.
  ExpressiveAction playOf(
    RecognizedSong song,
    RecognitionLibraryMatch match,
    MediaPlaybackUi playback, {
    required bool hasPlayer,
  }) {
    final l10n = context.l10n;
    void toggle(bool plays) => unawaited(
      ref.read(musicPlayerControllerProvider).togglePlayPause(plays),
    );
    return playback.isPlaying
        ? ExpressiveAction(
            icon: Icons.pause,
            label: l10n.actionPause,
            onTap: () => toggle(true),
          )
        : ExpressiveAction(
            icon: Icons.play_arrow,
            // Without the built-in player another app plays it.
            label: hasPlayer ? l10n.recognizePlay : l10n.trackMetadataPlay,
            onTap: () =>
                playback.isCurrent ? toggle(false) : widget.onPlay(song, match),
          );
  }

  /// Follows what the page's song can do, with the ref of the builder that
  /// shows it.
  RecognitionSongOffers songOffers(WidgetRef ref, RecognizedSong song) {
    final match = this.match;
    final playback = match == null
        ? null
        : ref.watch(
            mediaItemPlaybackUiProvider((id: match.path, path: match.path)),
          );
    onPlays(playback?.isPlaying ?? false);
    final searches = ref.watch(_searchesProvider);
    final shazam = shazamOf(song);
    final extensions = ExpressiveAction(
      icon: Icons.extension,
      label: context.l10n.searchGetExtensions,
      onTap: () => leadTo(
        (context) => openSettingsPart(
          context,
          SettingsPart.extensions,
          page: (_) => const ExtensionsPage(),
        ),
      ),
    );
    final again = ExpressiveAction(
      icon: Icons.mic,
      label: context.l10n.recognizeListenAgain,
      onTap: listen,
    );
    final standing = !looked
        ? RecognitionStanding.unknown
        : match != null
        ? RecognitionStanding.inLibrary
        : searches
        ? RecognitionStanding.notInLibrary
        : RecognitionStanding.saved;
    return (
      standing: standing,
      lead: switch (standing) {
        RecognitionStanding.inLibrary => playOf(
          song,
          match!,
          playback!,
          hasPlayer: ref.watch(playerUiEnabledProvider),
        ),
        RecognitionStanding.saved => shazam ?? extensions,
        _ => searchOf(song, ready: looked),
      },
      others: [
        if (standing == RecognitionStanding.saved) ...[
          if (shazam != null) extensions,
        ] else
          ?shazam,
        again,
      ],
    );
  }

  /// Whether a song that is not in Mornye can be searched for.
  bool get searches => ref.read(_searchesProvider);

  /// Opens the menu of [song] on a computer, for the widget of [from].
  @protected
  Future<void> openSongMenu(
    RecognizedSong song,
    Offset at,
    BuildContext from, {
    required bool isPageSong,
  }) async {
    final match = isPageSong && looked ? this.match : await widget.onFind(song);
    if (!mounted || !from.mounted) return;
    showDeskSongMenu(
      from,
      song: song,
      at: at,
      play: match == null
          ? null
          : playOf(
              song,
              match,
              ref.read(
                mediaItemPlaybackUiProvider((id: match.path, path: match.path)),
              ),
              hasPlayer: ref.read(playerUiEnabledProvider),
            ),
      search: match == null && searches ? searchOf(song) : null,
      shazam: shazamOf(song),
      onAddToPlaylist: match == null
          ? null
          : () => unawaited(addToPlaylist(match)),
    );
  }

  @protected
  Future<void> addToPlaylist(RecognitionLibraryMatch match) async {
    final track = await ref.read(
      playerCollectionTrackProvider(
        MediaItem(
          id: match.path,
          title: match.title,
          artist: match.artist,
          album: match.album,
        ),
      ).future,
    );
    if (!mounted) return;
    leadTo(
      (context) =>
          unawaited(showAddTracksToPlaylistSheet(context, ref, [track])),
    );
  }
}
