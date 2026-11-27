import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_runner.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkSoundSyncHandlers');

final _watching = Expando<Set<String>>('linkPreferenceHandlers');
final _notifiers = Expando<Map<String, void Function()>>(
  'linkPreferenceNotify',
);

/// Registers `preferences` (sound settings sync) on the desktop's [router]
/// and watches this desktop's own sound edits. [notifyPhones] sends
/// `preferences.changed` to the connected phones; it runs after a phone's
/// items changed something here and after a local edit (debounced). Safe to
/// call again on server restart.
void registerLinkSoundSyncHandlers(
  LinkHostRouter router,
  Ref ref, {
  required void Function() notifyPhones,
}) => registerLinkPreferenceHandlers(
  router,
  ref,
  linkSoundSyncGroup,
  notifyPhones: notifyPhones,
);

/// Registers the exchange of one synced [group] on the host's [router] and
/// watches this device's own edits of it, as
/// [registerLinkSoundSyncHandlers] does for the sound settings.
void registerLinkPreferenceHandlers(
  LinkHostRouter router,
  Ref ref,
  LinkSyncGroup group, {
  required void Function() notifyPhones,
}) {
  final op = group.op;
  (_notifiers[ref] ??= {})[op] = notifyPhones;
  router.register(op, (request) async {
    if (request.method != 'POST') {
      throw LinkException('invalid', '$op takes POST');
    }
    final raw = request.args['items'];
    if (raw is! List) {
      throw const LinkException('invalid', 'items must be a list');
    }
    if (raw.length > linkSoundMaxItems) {
      throw const LinkException('invalid', 'Too many items in one request');
    }
    final device = request.args['device'];
    final theirs = LinkSoundItem.listFromJson(
      raw,
      fallbackOrigin: device is String ? device : null,
    );
    final carrier = switch (group.carrier) {
      final provider? => ref.read(provider),
      null => null,
    };
    var items = theirs;
    var resend = false;
    if (carrier != null) {
      (items, resend) = await carrier.receive(request.args, theirs);
    }
    final result = await ref.read(group.sync).exchange(items);
    // Other phones catch up; the asking phone's extra exchange is a no-op.
    if (result.applied > 0 || result.captured > 0) _notifiers[ref]?[op]?.call();
    return {
      'device': result.device,
      'items': [for (final item in result.items) item.toJson()],
      if (resend)
        linkSyncResendField: true
      else if (carrier != null)
        ...await carrier.attach(result.items, theirs),
    };
  });
  final watching = _watching[ref] ??= {};
  if (watching.add(op)) _watchLocalChanges(ref, group);
}

void _watchLocalChanges(Ref ref, LinkSyncGroup group) {
  final op = group.op;
  Timer? timer;
  void changed() {
    timer?.cancel();
    timer = Timer(
      ref.read(linkSoundSyncSettingsProvider).localDebounce,
      () async {
        if (!ref.mounted) return;
        try {
          final captured = await ref.read(group.sync).captureLocal();
          if (captured > 0 && ref.mounted) _notifiers[ref]?[op]?.call();
        } on Object catch (error) {
          _log.w('Could not check local changes of $op: $error');
        }
      },
    );
  }

  final subscriptions = [
    for (final edit in group.edits) ref.listen(edit, (_, _) => changed()),
  ];
  ref.onDispose(() {
    timer?.cancel();
    for (final subscription in subscriptions) {
      subscription.close();
    }
    // A rebuilt host registers again and watches anew.
    _watching[ref]?.remove(op);
  });
}
