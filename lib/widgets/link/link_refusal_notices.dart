import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/link/link_permission_texts.dart';

/// How long the same refusal from the same phone stays quiet after it was
/// shown, so a computer starting to play does not repeat it.
const linkRefusalQuiet = Duration(seconds: 30);

/// Says in plain words what a paired phone's owner did not allow this
/// computer, over whatever page is open. Watched at the app root on desktop.
final linkRefusalNoticesProvider = Provider<void>((ref) {
  final host = ref.watch(linkDesktopHostProvider.notifier);
  final shown = <String, DateTime>{};
  final subscription = host.refusals().listen((refusal) {
    // One quiet time per side and known permission; the rest share one.
    final known = refusal.error.known?.wire ?? '*';
    final key = '${refusal.deviceId}/${refusal.here ? 'here' : 'there'}/$known';
    final now = DateTime.now();
    final last = shown[key];
    if (last != null && now.difference(last) < linkRefusalQuiet) return;
    shown[key] = now;
    final context = AppNavigationService.rootNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final device = ref
        .read(linkDesktopHostProvider)
        .devices
        .where((device) => device.deviceId == refusal.deviceId)
        .firstOrNull;
    final name = device == null || device.name.isEmpty
        ? context.l10n.linkDeviceUnnamed
        : device.name;
    showAppSnackBar(
      context,
      content: Text(
        refusal.here
            ? linkRefusedHereText(context.l10n, name, refusal.error)
            : linkRefusedText(context.l10n, name, refusal.error)!,
      ),
    );
  });
  ref.onDispose(() => unawaited(subscription.cancel()));
});
