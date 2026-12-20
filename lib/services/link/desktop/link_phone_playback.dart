import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_mirrored_playback.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// A connected phone's player as the desktop's player screens show and
/// drive it, while the desktop follows that phone. Songs picked on the
/// desktop play here instead, which takes the player back.
class LinkPhonePlayback extends LinkMirroredPlayback {
  LinkPhonePlayback({
    required super.name,
    Future<bool> Function(LinkCommand command)? send,
    Future<LinkCommandResult> Function(LinkCommand command)? run,
    required Future<PlayableMedia?> Function(TrackRef ref) resolve,
    required Future<void> Function(List<PlayableMedia> items, int index)
    playHere,
    required Future<void> Function(List<PlayableMedia> items, bool playNext)
    enqueueHere,
    required super.covers,
    this.onRefused,
    bool queueEditable = true,
    super.tick,
    super.seekTimeout,
    super.nowMs,
  }) : assert(send != null || run != null),
       _run =
           run ??
           ((command) async => await send!(command)
               ? LinkCommandResult.delivered
               : const LinkCommandResult.refused(LinkQueueControl.timeout)),
       _resolve = resolve,
       _playHere = playHere,
       _enqueueHere = enqueueHere {
    showQueueEditable(queueEditable);
  }

  final Future<LinkCommandResult> Function(LinkCommand command) _run;
  final Future<PlayableMedia?> Function(TrackRef ref) _resolve;
  final Future<void> Function(List<PlayableMedia> items, int index) _playHere;
  final Future<void> Function(List<PlayableMedia> items, bool playNext)
  _enqueueHere;

  /// Told of each command the phone refused or did not answer.
  final void Function(LinkCommand command, LinkCommandResult result)? onRefused;

  /// A phone that edits its queue for this computer takes the whole
  /// removal in one command; an older one drops it, as it drops `remove`.
  @override
  bool get removesMany => true;

  /// The phone started or stopped taking queue edits, as on a reconnect.
  void setQueueEditable(bool editable) => showQueueEditable(editable);

  /// The whole rest of the phone's queue, also past the rows shown here.
  @override
  Future<void> clearUpcoming() async {
    try {
      await send(const LinkCommand(LinkQueueControl.clearUpcoming, {}));
    } on LinkException {
      // [onRefused] already told the person.
    }
  }

  /// Shuffle as the phone last confirmed it here, until a newer state
  /// reports it, else as the phone reports it.
  bool get shuffleOn => _shuffleConfirmed ?? player?.shuffle ?? false;
  bool? _shuffleConfirmed;
  int? _confirmedOverMs;

  @override
  void show(LinkPlayerState? player) {
    if (player != null &&
        (player.shuffle == _shuffleConfirmed ||
            player.updatedMs > (_confirmedOverMs ?? player.updatedMs))) {
      _shuffleConfirmed = _confirmedOverMs = null;
    }
    super.show(player);
  }

  @override
  Future<void> send(LinkCommand command) async {
    final result = await _run(command);
    if (result.ok && command.action == LinkActions.shuffle) {
      _shuffleConfirmed = command.args['enabled'] == true;
      _confirmedOverMs = player?.updatedMs ?? 0;
    }
    if (result.ok) return;
    if (!disposed) onRefused?.call(command, result);
    throw LinkException(
      result.reason ?? LinkQueueControl.failed,
      'The phone did not take ${command.action}',
    );
  }

  @override
  Future<PlayableMedia?> resolvePlayable(TrackRef ref) => _resolve(ref);

  @override
  Future<void> playAll(List<PlayableMedia> items, {int initialIndex = 0}) =>
      _playHere(items, initialIndex);

  @override
  Future<void> enqueue(List<PlayableMedia> items, {bool playNext = false}) =>
      _enqueueHere(items, playNext);
}

/// What the computer tells about a command a phone refused.
enum LinkPhoneNoticeKind {
  /// The rows edited are no longer where they were on the phone.
  queueChanged,

  /// The phone did not answer in time.
  noAnswer,

  /// The phone took none of it for another reason.
  refused,

  /// The chosen phone has no connection: what was picked waits.
  away,

  /// Some songs picked are not on the phone ([LinkPhoneNotice.titles]).
  songsMissing,

  /// None of the songs picked plays on the phone.
  noneFound,
}

/// A message about the phone [deviceName]. Each one is new, so the same
/// message twice shows twice.
class LinkPhoneNotice {
  LinkPhoneNotice(this.kind, this.deviceName, {this.titles = const []});

  final LinkPhoneNoticeKind kind;
  final String deviceName;
  final List<String> titles;
}

/// The message a pick for the chosen phone shows, none when all went.
LinkPhoneNotice? linkPickNotice(LinkPickResult result, String deviceName) =>
    switch (result.outcome) {
      LinkPickOutcome.sent when result.missing.isEmpty => null,
      LinkPickOutcome.sent => LinkPhoneNotice(
        LinkPhoneNoticeKind.songsMissing,
        deviceName,
        titles: [for (final song in result.missing) song.title],
      ),
      LinkPickOutcome.away => LinkPhoneNotice(
        LinkPhoneNoticeKind.away,
        deviceName,
      ),
      LinkPickOutcome.noAnswer => LinkPhoneNotice(
        LinkPhoneNoticeKind.noAnswer,
        deviceName,
      ),
      LinkPickOutcome.noneFound => LinkPhoneNotice(
        LinkPhoneNoticeKind.noneFound,
        deviceName,
      ),
      LinkPickOutcome.refused => LinkPhoneNotice(
        LinkPhoneNoticeKind.refused,
        deviceName,
      ),
      // The phone's own refusal says it in plain words.
      LinkPickOutcome.notAllowed => null,
    };

/// The latest [LinkPhoneNotice], which the desktop shell shows.
class LinkPhoneNotices extends Notifier<LinkPhoneNotice?> {
  @override
  LinkPhoneNotice? build() => null;

  void show(LinkPhoneNotice notice) => state = notice;
}

final linkPhoneNoticesProvider =
    NotifierProvider<LinkPhoneNotices, LinkPhoneNotice?>(LinkPhoneNotices.new);

/// The message a refused queue edit shows; transport commands show none,
/// as before phones answered.
LinkPhoneNoticeKind? linkPhoneQueueNotice(
  LinkCommand command,
  LinkCommandResult result,
) {
  const edits = {
    LinkActions.jump,
    LinkActions.move,
    LinkActions.remove,
    LinkQueueControl.clearUpcoming,
  };
  if (result.ok || !edits.contains(command.action)) return null;
  return switch (result.reason) {
    // The phone's own refusal says it in plain words.
    linkForbiddenCode => null,
    LinkQueueControl.timeout => LinkPhoneNoticeKind.noAnswer,
    LinkQueueControl.stale ||
    LinkQueueControl.gone ||
    LinkQueueControl.current => LinkPhoneNoticeKind.queueChanged,
    _ => LinkPhoneNoticeKind.refused,
  };
}

/// The phone the desktop follows, as [activeRemotePlaybackProvider] shows
/// it, else null. Always null on phones.
final linkFollowedPhonePlaybackProvider = Provider<RemotePlayback?>((ref) {
  final deviceId = ref.watch(
    linkDesktopHostProvider.select((state) => state.followedPhone),
  );
  return deviceId == null ? null : ref.watch(_phonePlayback(deviceId));
});

/// The phone songs picked on the desktop go to, as [pickRemotePlaybackProvider]:
/// the chosen one, also before it took the desktop's song, else the one
/// followed. Always null on phones.
final linkPickPhonePlaybackProvider = Provider<RemotePlayback?>((ref) {
  final deviceId = ref.watch(
    linkDesktopHostProvider.select(
      (state) => state.chosenPhone ?? state.followedPhone,
    ),
  );
  return deviceId == null ? null : ref.watch(_phonePlayback(deviceId));
});

final _phonePlayback = Provider.autoDispose.family<RemotePlayback?, String>((
  ref,
  deviceId,
) {
  if (!isDesktopPlatform) return null;
  final host = ref.read(linkDesktopHostProvider.notifier);
  final runtime = ref.watch(musicPlayerRuntimeProvider);
  // The desktop's own player, which songs picked here start.
  final local = MusicPlayerController(runtime: runtime);
  void notify(LinkPhoneNotice? notice) {
    if (notice != null && ref.mounted) {
      ref.read(linkPhoneNoticesProvider.notifier).show(notice);
    }
  }

  // Songs picked here go to the phone the person chose; following a phone
  // that started by itself, they play here and end following.
  bool chosen() => ref.read(linkDesktopHostProvider).chosenPhone == deviceId;
  void picked(LinkPickResult result) {
    // A pick given up on by playing here meanwhile says nothing more.
    if (!ref.mounted || (result.outcome != LinkPickOutcome.sent && !chosen())) {
      return;
    }
    notify(linkPickNotice(result, host.deviceName(deviceId)));
  }

  late final LinkPhonePlayback playback;
  playback = LinkPhonePlayback(
    name: host.deviceName(deviceId),
    run: (command) => host.runOnPhone(deviceId, command),
    onRefused: (command, result) {
      final name = host.deviceName(deviceId);
      if (ref.read(linkDesktopHostProvider).chosenPhoneAway) {
        return notify(LinkPhoneNotice(LinkPhoneNoticeKind.away, name));
      }
      final kind = linkPhoneQueueNotice(command, result);
      if (kind != null) notify(LinkPhoneNotice(kind, name));
    },
    queueEditable: ref
        .read(linkDesktopHostProvider)
        .phoneControlsQueue(deviceId),
    resolve: (track) => host.phoneTrackMedia(deviceId, track),
    playHere: (items, index) async {
      if (chosen() &&
          index >= 0 &&
          index < items.length &&
          items[index].kind.isSong) {
        return picked(
          await host.playOnPhone(
            deviceId,
            items,
            index: index,
            shuffle: playback.shuffleOn,
          ),
        );
      }
      host.stopFollowingPhone();
      await local.playAll(items, initialIndex: index);
    },
    enqueueHere: (items, playNext) async {
      if (chosen() && items.any((item) => item.kind.isSong)) {
        return picked(
          await host.enqueueOnPhone(deviceId, items, playNext: playNext),
        );
      }
      host.stopFollowingPhone();
      await (await local.ensureInitialized())?.enqueueAll(
        items,
        playNext: playNext,
      );
    },
    covers: runtime.dependencies.coverStore,
  );
  playback.show(ref.read(linkDesktopHostProvider).phoneStates[deviceId]);
  ref.listen(
    linkDesktopHostProvider.select((state) => state.phoneStates[deviceId]),
    (_, next) => playback.show(next),
  );
  ref.listen(
    linkDesktopHostProvider.select(
      (state) => state.phoneCatalogRevisions[deviceId],
    ),
    (_, _) => playback.refreshTracks(),
  );
  // An older phone drops reorders and removals, so they are not offered.
  ref.listen(
    linkDesktopHostProvider.select(
      (state) => state.phoneControlsQueue(deviceId),
    ),
    (_, editable) => playback.setQueueEditable(editable),
  );
  ref.onDispose(playback.dispose);
  return playback;
});
