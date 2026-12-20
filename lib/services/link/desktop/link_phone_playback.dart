import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_mirrored_playback.dart';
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

  @override
  Future<void> send(LinkCommand command) async {
    final result = await _run(command);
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
}

/// A message about the phone [deviceName]. Each one is new, so the same
/// message twice shows twice.
class LinkPhoneNotice {
  LinkPhoneNotice(this.kind, this.deviceName);

  final LinkPhoneNoticeKind kind;
  final String deviceName;
}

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
  if (!isDesktopPlatform) return null;
  final deviceId = ref.watch(
    linkDesktopHostProvider.select((state) => state.followedPhone),
  );
  if (deviceId == null) return null;
  final host = ref.read(linkDesktopHostProvider.notifier);
  final runtime = ref.watch(musicPlayerRuntimeProvider);
  // The desktop's own player, which songs picked here start.
  final local = MusicPlayerController(runtime: runtime);
  final playback = LinkPhonePlayback(
    name: host.deviceName(deviceId),
    run: (command) => host.runOnPhone(deviceId, command),
    onRefused: (command, result) {
      final kind = linkPhoneQueueNotice(command, result);
      if (kind == null || !ref.mounted) return;
      ref
          .read(linkPhoneNoticesProvider.notifier)
          .show(LinkPhoneNotice(kind, host.deviceName(deviceId)));
    },
    queueEditable: ref
        .read(linkDesktopHostProvider)
        .phoneControlsQueue(deviceId),
    resolve: (track) => host.phoneTrackMedia(deviceId, track),
    playHere: (items, index) async {
      host.stopFollowingPhone();
      await local.playAll(items, initialIndex: index);
    },
    enqueueHere: (items, playNext) async {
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
