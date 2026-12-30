import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_lyrics_translations.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkPhoneSession');

/// Opens a link on the phone the way a link shared to the app opens.
typedef LinkOpenUrl = void Function(String url);

/// The phone's side of a session with the paired desktop while it lasts:
/// it reports this phone's player as `player.state` (250 ms after a change
/// and every 15 s while connected and playing), and obeys the desktop's
/// `command` and `open` messages, answering commands that carry an id.
class LinkPhoneSession {
  LinkPhoneSession({
    required this.client,
    required this.player,
    required this.refs,
    required this.handoff,
    required this.openUrl,
    this.onDesktopPlaybackStarted,
    this.lyricsTranslations,
    this.allows,
    this.letsRelay,
    this.queueLocked,
    int Function()? nowMs,
    this.debounce = const Duration(milliseconds: 250),
    this.heartbeat = const Duration(seconds: 15),
    this.commandLimit = const Duration(seconds: 12),
  }) : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    handoff.onPlaybackMoved = pushState;
  }

  final LinkClientApi client;
  final LinkPhonePlayer player;
  final LinkTrackRefCache refs;
  final LinkHandoff handoff;
  final LinkOpenUrl openUrl;
  final VoidCallback? onDesktopPlaybackStarted;
  final LinkLyricsTranslations? lyricsTranslations;

  /// What the computer may do here; null allows everything.
  final LinkComputerAllows? allows;

  /// Whether other phones may reach this phone's music through [server],
  /// whose default depends on its kind; null asks [allows].
  final bool Function(LinkServerRecord server)? letsRelay;

  /// Whether the person locked the queue: nothing relayed replaces it.
  final bool Function()? queueLocked;
  final Duration debounce;
  final Duration heartbeat;

  /// How long a `queue_add` or `play_queue` with an id may look for its
  /// songs before this phone calls it off and goes on with the next.
  final Duration commandLimit;
  final int Function() _nowMs;

  final _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _debounceTimer;
  Timer? _heartbeatTimer;
  bool _disposed = false;
  bool _resolving = false;

  /// The queue offset of the last state sent, which `jump` indexes count
  /// from.
  int _windowStart = 0;
  List<MediaItem>? _sentQueue;
  LinkPlayerState? _lastSent;

  /// The queue windows sent last, by the `queueRev` their state carried, so
  /// a command naming one edits the entries the host showed.
  int _queueRev = 0;
  final _windows = <int, ({List<MediaItem> queue, int start})>{};
  static const _windowsKept = 8;

  /// The answers to recent commands by id: a retried command runs once.
  final _answers = <String, Future<LinkCommandResult>>{};
  static const _answersKept = 64;

  /// The `play_queue` and first `queue_add`s of the phone's queue, as
  /// [LinkPhonePlayer.queueGeneration], for the parts that name them.
  final _queues = <String, ({int queue, bool play})>{};

  /// Commands with an id run in the order they came: each waits for every
  /// one before it ([_all]), except that transport waits only for the
  /// `play_queue` and transport before it ([_plays]) and `play_queue` for
  /// no `queue_add` it calls off ([_notAdds]). Each connection starts afresh.
  Future<void> _all = Future.value();
  Future<void> _notAdds = Future.value();
  Future<void> _plays = Future.value();

  /// The `queue_add`s not done yet. A `play_queue` replaces the queue they
  /// were for: it calls off those that have not changed it yet (`callOff`
  /// is true) and waits for the rest.
  final _adds = <({bool Function() callOff, Future<void> done})>[];

  static const _transportActions = {
    LinkActions.play,
    LinkActions.pause,
    LinkActions.toggle,
    LinkActions.next,
    LinkActions.previous,
    LinkActions.seek,
    LinkActions.volume,
    LinkActions.shuffle,
    LinkActions.repeat,
    LinkActions.autoplay,
    LinkActions.autoMix,
    LinkActions.jump,
  };

  @visibleForTesting
  LinkPlayerState? get lastSent => _lastSent;

  void start() {
    lyricsTranslations?.start();
    _subscriptions
      ..add(client.messages.listen((message) => unawaited(handle(message))))
      ..add(player.changes.listen((_) => _onPlayerChanged()))
      ..add(
        client.connectionStates.listen((connection) {
          if (connection == LinkConnectionState.connected) {
            // A command stuck on the last connection holds up none here.
            _all = _notAdds = _plays = Future.value();
            _announce();
            lyricsTranslations?.connected();
            _lastSent = null;
            _schedule();
          } else {
            _debounceTimer?.cancel();
          }
          _restartHeartbeat();
        }),
      );
    if (client.connectionState == LinkConnectionState.connected) {
      _announce();
      lyricsTranslations?.connected();
      _schedule();
    }
    _restartHeartbeat();
  }

  /// Tells the host, before any state, what this phone takes from it and,
  /// to a host that lists its devices, what it lets that host do.
  void _announce() {
    final server = client.server;
    bool lets(LinkPermission permission) => permission == LinkPermission.relay
        ? letsRelay?.call(server) ??
              allows?.call(server.serverId, permission) ??
              true
        : allows?.call(server.serverId, permission) ?? true;
    client.send({
      'type': LinkQueueControl.clientFeatures,
      'features': const [LinkQueueControl.phoneFeature],
      if (_listsDevices)
        LinkQueueControl.allows: [
          for (final permission in LinkPermission.values)
            if (lets(permission)) permission.wire,
        ],
    });
  }

  bool get _listsDevices =>
      client.server.features?.contains(LinkHostFeatures.connectDevices) ??
      false;

  /// Tells a host that lists its devices again what this phone lets it do,
  /// after the person changed it here.
  void announceAllows() {
    if (_disposed || !_connected) return;
    if (_listsDevices) _announce();
    if (_sharesPlayer) {
      _schedule();
    } else {
      _debounceTimer?.cancel();
      _heartbeatTimer?.cancel();
    }
  }

  void dispose() {
    _disposed = true;
    if (handoff.onPlaybackMoved == pushState) {
      handoff.onPlaybackMoved = null;
    }
    lyricsTranslations?.dispose();
    _debounceTimer?.cancel();
    _heartbeatTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  void _restartHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (_disposed ||
        !_connected ||
        !_sharesPlayer ||
        !player.snapshot.playing) {
      return;
    }
    _heartbeatTimer = Timer(heartbeat, pushState);
  }

  bool get _connected =>
      client.connectionState == LinkConnectionState.connected;

  bool get _sharesPlayer =>
      allows?.call(client.server.serverId, LinkPermission.player) ?? true;

  void _schedule() {
    if (_disposed || !_connected || !_sharesPlayer) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, pushState);
  }

  void _onPlayerChanged() {
    if (_disposed || !_connected) return;
    final last = _lastSent;
    final snapshot = player.snapshot;
    if (!snapshot.playing) _restartHeartbeat();
    if (last == null ||
        !identical(snapshot.queue, _sentQueue) ||
        _differs(last, snapshot)) {
      _schedule();
    }
  }

  /// Whether [next] says something [last] did not, apart from the position
  /// moving on while playing; a seek counts. Position ticks arrive often,
  /// so the queue itself is compared by identity in [_onPlayerChanged].
  bool _differs(LinkPlayerState last, LinkPhoneSnapshot next) {
    final current = next.current;
    final lastIndex = last.index < 0 ? -1 : _windowStart + last.index;
    if (last.track != (current == null ? null : refs.refFor(current)) ||
        lastIndex != (current == null ? -1 : next.index) ||
        last.playing != next.playing ||
        last.shuffle != next.shuffle ||
        last.repeat != next.repeat ||
        last.autoplay != next.autoplay ||
        last.autoMix != next.autoMix ||
        last.durationMs != next.durationMs ||
        (last.volume - next.volume).abs() > 0.005) {
      return true;
    }
    return (last.positionAt(_nowMs()) - next.positionMs).abs() > 1500;
  }

  ({LinkPlayerState state, int start}) _build(
    LinkPhoneSnapshot snapshot, {
    required int queueRev,
  }) {
    final window = linkQueueWindow(snapshot.queue.length, snapshot.index);
    final queue = [
      for (final item in snapshot.queue.sublist(window.start, window.end))
        refs.refFor(item),
    ];
    final current = snapshot.current;
    return (
      start: window.start,
      state: LinkPlayerState(
        track: current == null ? null : refs.refFor(current),
        playing: snapshot.playing,
        positionMs: snapshot.positionMs,
        durationMs: snapshot.durationMs,
        updatedMs: _nowMs(),
        queue: queue,
        index: current == null ? -1 : snapshot.index - window.start,
        shuffle: snapshot.shuffle,
        repeat: snapshot.repeat,
        volume: snapshot.volume,
        autoplay: snapshot.autoplay,
        autoMix: snapshot.autoMix,
        queueRev: queueRev,
      ),
    );
  }

  /// Sends this phone's player now.
  void pushState() {
    if (_disposed || !_connected || !_sharesPlayer) return;
    _debounceTimer?.cancel();
    final snapshot = player.snapshot;
    final start = linkQueueWindow(snapshot.queue.length, snapshot.index).start;
    if (_windows.isEmpty ||
        !identical(snapshot.queue, _sentQueue) ||
        start != _windowStart) {
      _windows[++_queueRev] = (queue: snapshot.queue, start: start);
      while (_windows.length > _windowsKept) {
        _windows.remove(_windows.keys.first);
      }
    }
    final built = _build(snapshot, queueRev: _queueRev);
    _windowStart = built.start;
    _sentQueue = snapshot.queue;
    _lastSent = built.state;
    client.send({
      'type': LinkMessageTypes.playerState,
      'state': built.state.toJson(),
    });
    _restartHeartbeat();
    unawaited(_resolveRefs());
  }

  /// Looks up the ISRCs of the queue sent last; sends again when any of
  /// them changed a ref.
  Future<void> _resolveRefs() async {
    if (_resolving) return;
    _resolving = true;
    try {
      final snapshot = player.snapshot;
      final window = linkQueueWindow(snapshot.queue.length, snapshot.index);
      final changed = await refs.resolveAll(
        snapshot.queue.sublist(window.start, window.end),
      );
      if (changed && !_disposed) _schedule();
    } on Object catch (error) {
      _log.w('Could not look up queue identities: $error');
    } finally {
      _resolving = false;
    }
  }

  /// Applies one message the desktop pushed.
  Future<void> handle(Map<String, dynamic> message) async {
    if (_disposed) return;
    // Lyrics are of this phone's songs; asking fails quietly, as for lyrics.
    if (message['type'] == LinkMessageTypes.lyricsTranslationRequest &&
        !(allows?.call(client.server.serverId, LinkPermission.catalog) ??
            true)) {
      return;
    }
    if (lyricsTranslations?.handle(message) ?? false) return;
    try {
      switch (message['type']) {
        case LinkMessageTypes.command:
          final command = LinkCommand.fromJson(message);
          if (command == null) return;
          final id = message[LinkQueueControl.commandId];
          final answered = id is String && isLinkTransferId(id);
          // Refused before any queue of commands: never run or kept.
          if (!linkComputerAllows(
            client,
            allows,
            LinkPermission.player,
            about: LinkMessageTypes.command,
          )) {
            if (answered && _connected) {
              client.send(
                const LinkCommandResult.refused(linkForbiddenCode).toJson(id),
              );
            }
            return;
          }
          if (answered) {
            await _answer(id, command);
          } else {
            await apply(command);
          }
        case LinkMessageTypes.open:
          final url = message['url'];
          if (url is String &&
              url.trim().isNotEmpty &&
              linkComputerAllows(
                client,
                allows,
                LinkPermission.transfers,
                about: LinkMessageTypes.open,
              )) {
            openUrl(url.trim());
          }
      }
    } on Object catch (error) {
      _log.w('Could not apply a desktop message: $error');
    }
  }

  /// Runs the command [id] once, in its turn, and answers every time it
  /// arrives: a host that lost the answer sends it again. One called off
  /// before it changed anything runs again when the host sends it again.
  Future<void> _answer(String id, LinkCommand command) async {
    var answer = _answers[id];
    if (answer == null) {
      answer = _answers[id] = _queued(id, command);
      while (_answers.length > _answersKept) {
        _answers.remove(_answers.keys.first);
      }
    }
    final result = await answer;
    if (result.reason == LinkQueueControl.timeout &&
        identical(_answers[id], answer)) {
      _answers.remove(id);
    }
    if (!_disposed && _connected) client.send(result.toJson(id));
  }

  Future<LinkCommandResult> _queued(String id, LinkCommand command) {
    final action = command.action;
    final transport = _transportActions.contains(action);
    // Only these look songs up, and only that part can be called off.
    final cancellable =
        action == LinkQueueControl.enqueue || action == LinkActions.playQueue;
    var cancelled = false;
    var begun = !cancellable;
    bool begin() => !cancelled && (begun = true);

    Future<LinkCommandResult> attempt() async {
      try {
        final applying = apply(
          command,
          cancelled: () => cancelled,
          begin: begin,
        );
        if (!cancellable) return await applying;
        try {
          return await applying.timeout(commandLimit);
        } on TimeoutException {
          // Once it changes the queue it answers how that ended.
          if (begun) return await applying;
          cancelled = true;
          _log.w('A desktop command did not finish: $action');
          return const LinkCommandResult.refused(LinkQueueControl.timeout);
        }
      } on Object catch (error) {
        _log.w('Could not apply a desktop command: $error');
        return const LinkCommandResult.refused(LinkQueueControl.failed);
      }
    }

    Future<LinkCommandResult> run() async {
      final result = await attempt();
      // The queue it played or added to, which its later parts name; an
      // addition the phone found none of names it too.
      if (cancellable &&
          command.args[LinkQueueControl.partOf] == null &&
          (result.ok ||
              (action == LinkQueueControl.enqueue &&
                  result.reason == LinkQueueControl.unavailable))) {
        _rememberQueue(id, play: action == LinkActions.playQueue);
      }
      return result;
    }

    // It may send song files for minutes: it neither waits nor holds up.
    if (action == LinkActions.playOnDesktop) return run();
    final Future<void> after;
    if (transport) {
      after = _plays;
    } else if (action == LinkActions.playQueue) {
      after = Future.wait([
        _notAdds,
        for (final add in _adds)
          if (!add.callOff()) add.done,
      ]);
      _adds.clear();
    } else {
      after = _all;
    }
    final result = after.then((_) => run());
    if (action == LinkQueueControl.enqueue) {
      _all = result;
      bool callOff() => !begun && (cancelled = true);
      final add = (callOff: callOff, done: result);
      _adds.add(add);
      unawaited(result.whenComplete(() => _adds.remove(add)));
    } else if (transport) {
      _all = Future.wait([_all, result]);
      _notAdds = Future.wait([_notAdds, result]);
      _plays = result;
    } else {
      _all = _notAdds = result;
      if (action == LinkActions.playQueue) _plays = result;
    }
    return result;
  }

  /// Notes the queue command [id] played or added to. Only the current
  /// queue's entries are kept, and its `play_queue` stays while it is.
  void _rememberQueue(String id, {required bool play}) {
    final queue = player.queueGeneration;
    _queues.removeWhere((_, entry) => entry.queue != queue);
    _queues[id] = (queue: queue, play: play);
    while (_queues.length > _answersKept) {
      _queues.remove(_queues.entries.firstWhere((e) => !e.value.play).key);
    }
  }

  /// Runs [command] on the phone's player, as `POST command` does on the
  /// desktop, and tells how it went. A `queue_add` or `play_queue` stops
  /// its lookups once [cancelled], and asks [begin] before it changes the
  /// queue: false calls it off with nothing changed.
  Future<LinkCommandResult> apply(
    LinkCommand command, {
    bool Function()? cancelled,
    bool Function()? begin,
  }) async {
    final args = command.args;
    const invalid = LinkCommandResult.refused(LinkQueueControl.invalid);
    var result = const LinkCommandResult(ok: true);
    switch (command.action) {
      case LinkActions.play:
        await player.play();
      case LinkActions.pause:
        await player.pause();
      case LinkActions.toggle:
        await (player.snapshot.playing ? player.pause() : player.play());
      case LinkActions.next:
        await player.next();
      case LinkActions.previous:
        await player.previous();
      case LinkActions.seek:
        final position = args['positionMs'];
        if (position is num) {
          await player.seek(Duration(milliseconds: position.toInt()));
        } else {
          result = invalid;
        }
      case LinkActions.volume:
        final value = args['value'];
        if (value is num) {
          await player.setVolume(value.toDouble().clamp(0, 1));
        } else {
          result = invalid;
        }
      case LinkActions.shuffle:
        await player.setShuffle(args['enabled'] == true);
      case LinkActions.repeat:
        final mode = LinkRepeatMode.values.asNameMap()[args['mode']];
        if (mode != null) {
          await player.setRepeat(mode);
        } else {
          result = invalid;
        }
      case LinkActions.autoplay:
        final enabled = args['enabled'];
        if (enabled is bool) {
          await player.setAutoplay(enabled);
        } else {
          result = invalid;
        }
      case LinkActions.autoMix:
        final enabled = args['enabled'];
        if (enabled is bool) {
          await player.setAutoMix(enabled);
        } else {
          result = invalid;
        }
      case LinkActions.jump:
        final rev = args[LinkQueueControl.queueRev];
        if (rev != null) {
          final target = _locate(args['index'], rev);
          if (target.at case final at?) {
            await player.jump(at);
          } else {
            result = LinkCommandResult.refused(target.reason!);
          }
          break;
        }
        final index = args['index'];
        final length = player.snapshot.queue.length;
        if (index is num) {
          final target = _windowStart + index.toInt();
          if (target >= 0 && target < length) await player.jump(target);
        }
      case LinkActions.move:
        result = await _move(args);
      case LinkActions.remove:
        result = await _remove(args);
      case LinkQueueControl.enqueue:
        if (_lockedAgainst(args)) {
          return const LinkCommandResult.refused(LinkQueueControl.locked);
        }
        result = await _enqueue(args, cancelled, begin);
      case LinkQueueControl.clearUpcoming:
        result = await _clearUpcoming();
      case LinkActions.playQueue:
        if (_lockedAgainst(args)) {
          return const LinkCommandResult.refused(LinkQueueControl.locked);
        }
        var begun = begin == null;
        final played = await handoff.play(
          LinkHandoffQueue.fromJson(args),
          begin: () => begun = begin?.call() ?? true,
        );
        if (!begun) {
          return const LinkCommandResult.refused(LinkQueueControl.timeout);
        }
        if (played.skipped.isNotEmpty) {
          _log.i(
            'Desktop queue: ${played.skipped.length} tracks are not on this '
            'phone',
          );
        }
        result = played.started
            ? LinkCommandResult(
                ok: true,
                added: played.played,
                missing: played.missing,
              )
            : LinkCommandResult.refused(
                LinkQueueControl.unavailable,
                missing: played.missing,
              );
      case LinkActions.playOnDesktop:
        final moved = await handoff.playOnDesktop();
        if (!_disposed && moved?.started == true) {
          onDesktopPlaybackStarted?.call();
          // The handoff already published the paused state.
          return result;
        }
        result = const LinkCommandResult.refused(LinkQueueControl.unavailable);
      default:
        _log.w('Unknown desktop command ${command.action}');
        return const LinkCommandResult.refused(LinkQueueControl.unknown);
    }
    _schedule();
    return result;
  }

  /// Where entry [index] of the queue window [rev] is in the live queue: the
  /// same entry, else the nearest copy of its song that window did not show,
  /// as after its cover arrived. Without [rev], the window sent last.
  ({int? at, String? reason}) _locate(Object? index, Object? rev) {
    final window = rev == null
        ? _windows[_queueRev]
        : rev is num
        ? _windows[rev.toInt()]
        : null;
    if (index is! num) return (at: null, reason: LinkQueueControl.invalid);
    if (window == null) return (at: null, reason: LinkQueueControl.stale);
    final end = min(
      window.start + LinkPlayerState.maxQueue,
      window.queue.length,
    );
    final i = window.start + index.toInt();
    if (index < 0 || i >= end) {
      return (at: null, reason: LinkQueueControl.invalid);
    }
    final entry = window.queue[i];
    final queue = player.snapshot.queue;
    final same = queue.indexWhere((item) => identical(item, entry));
    if (same >= 0) return (at: same, reason: null);
    final shown = Set<MediaItem>.identity()..addAll(window.queue);
    int? nearest;
    for (var j = 0; j < queue.length; j++) {
      if (queue[j].id != entry.id || shown.contains(queue[j])) continue;
      if (nearest == null || (j - i).abs() < (nearest - i).abs()) nearest = j;
    }
    return nearest == null
        ? (at: null, reason: LinkQueueControl.gone)
        : (at: nearest, reason: null);
  }

  /// `move {"from","to"}`: the entry lands where the entry at `to` was in
  /// that window, before it when moving up and after it when moving down.
  Future<LinkCommandResult> _move(Map<String, dynamic> args) async {
    final rev = args[LinkQueueControl.queueRev];
    final from = args['from'];
    final to = args['to'];
    if (from is! num || to is! num) {
      return const LinkCommandResult.refused(LinkQueueControl.invalid);
    }
    final source = _locate(from, rev);
    final target = _locate(to, rev);
    final at = source.at;
    final beside = target.at;
    if (at == null || beside == null) {
      return LinkCommandResult.refused(source.reason ?? target.reason!);
    }
    if (from == to || at == beside) return const LinkCommandResult(ok: true);
    // The entry at `to` moves back one once the moved entry leaves before it.
    final shifted = at < beside ? beside - 1 : beside;
    await player.move(at, to > from ? shifted + 1 : shifted);
    return const LinkCommandResult(ok: true);
  }

  /// `remove {"index"}` or `{"indexes"}`, all counted from one window; the
  /// current entry stays.
  Future<LinkCommandResult> _remove(Map<String, dynamic> args) async {
    final rev = args[LinkQueueControl.queueRev];
    final many = args['indexes'];
    final indexes = many is List ? many : [args['index']];
    final snapshot = player.snapshot;
    final entries = <MediaItem>[];
    String? refused;
    for (final index in indexes) {
      final located = _locate(index, rev);
      final at = located.at;
      if (at == null) {
        refused ??= located.reason;
      } else if (at == snapshot.index) {
        refused ??= LinkQueueControl.current;
      } else if (!entries.any(
        (entry) => identical(entry, snapshot.queue[at]),
      )) {
        entries.add(snapshot.queue[at]);
      }
    }
    if (entries.isEmpty) {
      return LinkCommandResult.refused(refused ?? LinkQueueControl.invalid);
    }
    await player.remove(entries);
    return const LinkCommandResult(ok: true);
  }

  /// `queue_clear`: every entry after the current one, also those no window
  /// showed, in one queue change.
  Future<LinkCommandResult> _clearUpcoming() async {
    final snapshot = player.snapshot;
    if (snapshot.current == null) {
      return const LinkCommandResult.refused(LinkQueueControl.gone);
    }
    final upcoming = snapshot.queue.sublist(snapshot.index + 1);
    if (upcoming.isNotEmpty) await player.remove(upcoming);
    return const LinkCommandResult(ok: true);
  }

  /// Whether [args] came from another device while this queue is locked.
  bool _lockedAgainst(Map<String, dynamic> args) =>
      args[LinkQueueControl.relayed] == true && (queueLocked?.call() ?? false);

  /// `queue_add {"queue","next","start","partOf"}`: adds the songs the phone
  /// has or streams from the host, as its own Play next and Add to queue do,
  /// or before every song with `start`. Nothing changes when none plays
  /// here, or when the queue `partOf` names is no longer the phone's queue.
  Future<LinkCommandResult> _enqueue(
    Map<String, dynamic> args,
    bool Function()? cancelled,
    bool Function()? begin,
  ) async {
    final queue = args['queue'];
    if (queue is! List || queue.isEmpty) {
      return const LinkCommandResult.refused(LinkQueueControl.invalid);
    }
    final partOf = args[LinkQueueControl.partOf];
    bool replaced() =>
        partOf is String && _queues[partOf]?.queue != player.queueGeneration;
    if (replaced()) {
      return const LinkCommandResult.refused(LinkQueueControl.stale);
    }
    final items = <PlayableMedia>[];
    final missing = <int>[];
    for (var i = 0; i < queue.length; i++) {
      if (cancelled?.call() ?? false) break;
      final ref = TrackRef.fromJson(queue[i]);
      final media = ref == null ? null : await handoff.resolver.resolve(ref);
      if (media == null) {
        missing.add(i);
      } else {
        items.add(media);
      }
    }
    if (replaced() || !(begin?.call() ?? true)) {
      return const LinkCommandResult.refused(LinkQueueControl.stale);
    }
    if (items.isEmpty) {
      return LinkCommandResult.refused(
        LinkQueueControl.unavailable,
        missing: missing,
      );
    }
    if (args[LinkQueueControl.relayed] == true &&
        player.snapshot.queue.isEmpty) {
      // From another phone: the songs wait here, they do not start.
      await player.playQueue(
        items,
        index: 0,
        position: Duration.zero,
        playing: false,
      );
    } else if (args[LinkQueueControl.atStart] == true) {
      await player.prepend(items);
    } else {
      await player.enqueue(
        items,
        playNext: args['next'] == true,
        // The rest of the list a `play_queue` started.
        atEnd: _queues[partOf]?.play ?? false,
      );
    }
    return LinkCommandResult(ok: true, added: items.length, missing: missing);
  }
}
