import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/link/desk/desk_pair_request.dart';
import 'package:mornye/widgets/link/link_pair_request_answer.dart';
import 'package:mornye/widgets/link/link_pairing_digits.dart';

final _log = AppLogger('MornyeLink');

/// "Allow `phone`?": a phone asks to pair without a PIN. Shows the phone's
/// address, which tells requests apart, and the code to compare with the one
/// on the phone. Pops true for Allow, false for Deny, and null
/// when the request ends first ([ended] reports its end, or its `expiresMs`
/// passes).
class LinkPairRequestAllowDialog extends StatefulWidget {
  const LinkPairRequestAllowDialog({
    super.key,
    required this.request,
    required this.ended,
    this.pairedAs,
  });

  final LinkPairRequestAsked request;
  final Stream<LinkPairRequestEvent> ended;

  /// The name of the paired device that has the request's device ID, which
  /// allowing replaces; null for a new device.
  final String? pairedAs;

  @override
  State<LinkPairRequestAllowDialog> createState() =>
      _LinkPairRequestAllowDialogState();
}

class _LinkPairRequestAllowDialogState extends State<LinkPairRequestAllowDialog>
    with LinkPairRequestAnswer {
  @override
  void initState() {
    super.initState();
    awaitAnswer(widget.request, widget.ended);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = linkPairRequestName(widget.request);
    final gap = SizedBox(height: context.tokens.gapLg);
    final pairedAs = widget.pairedAs;
    return AppAlertDialog(
      title: Text(l10n.linkDesktopPairRequestTitle(name)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.linkDesktopPairCompareMessage(name, widget.request.address),
            ),
            gap,
            LinkPairingDigits(widget.request.code),
            if (pairedAs != null) ...[
              gap,
              Text(l10n.linkDesktopPairRequestReplaces(pairedAs)),
            ],
          ],
        ),
      ),
      actions: [
        AppDialogAction(
          key: const ValueKey('link-pair-request-deny'),
          onPressed: () => answer(false),
          child: Text(l10n.linkDesktopPairRequestDeny),
        ),
        AppDialogAction(
          key: const ValueKey('link-pair-request-allow'),
          filled: true,
          onPressed: () => answer(true),
          child: Text(l10n.linkDesktopPairRequestAllow),
        ),
      ],
    );
  }
}

/// Asks the owner about each phone that asks to pair without a PIN, one
/// dialog at a time, over whatever page is open. Watched at the app root on
/// desktop.
final linkPairRequestNoticesProvider = Provider<void>((ref) {
  final host = ref.watch(linkDesktopHostProvider.notifier);
  final waiting = Queue<LinkPairRequestAsked>();
  var asking = false;
  var disposed = false;

  Future<void> askNext() async {
    if (asking) return;
    asking = true;
    try {
      while (waiting.isNotEmpty && !disposed) {
        await _ask(ref, host, waiting.removeFirst());
      }
    } finally {
      asking = false;
    }
  }

  final subscription = host.pairRequests().listen((event) {
    switch (event) {
      case LinkPairRequestAsked():
        waiting.add(event);
        unawaited(askNext());
      case LinkPairRequestEnded(:final requestId):
        waiting.removeWhere((request) => request.requestId == requestId);
    }
  });
  ref.onDispose(() {
    disposed = true;
    waiting.clear();
    unawaited(subscription.cancel());
  });
});

Future<void> _ask(
  Ref ref,
  LinkDesktopHost host,
  LinkPairRequestAsked request,
) async {
  final context = AppNavigationService.rootNavigatorKey.currentContext;
  // With nowhere to ask, the request expires on the server.
  if (context == null || !context.mounted) return;
  final hostState = ref.read(linkDesktopHostProvider);
  final paired = hostState.devices
      .where((device) => device.deviceId == request.deviceId)
      .firstOrNull;
  final pairedAs = paired == null
      ? null
      : (paired.name.isEmpty ? paired.deviceId : paired.name);
  final onComputer = isDesktopPlatform && !context.isMornye;
  // Where the devices are in sight, the phone goes from the question there.
  final flight = onComputer
      ? DeskPhoneFlight(() => ref.read(deskDevicesProvider), request.deviceId)
      : null;
  final allow = await showAppDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => onComputer
        ? DeskPairRequest(
            request: request,
            events: host.pairRequests(),
            pairedAs: pairedAs,
            look: deskLookFor(hostState, request.deviceId),
            flight: flight,
          )
        : LinkPairRequestAllowDialog(
            request: request,
            ended: host.pairRequests(),
            pairedAs: pairedAs,
          ),
  );
  if (allow == null) return;
  var answered = false;
  try {
    answered = await host.answerPairRequest(request.requestId, allow: allow);
  } on Object catch (error) {
    _log.w('Could not answer a pairing request: $error');
  }
  flight?.finish(arrives: answered && allow);
  if (!context.mounted) return;
  final l10n = context.l10n;
  if (!answered) {
    showAppSnackBar(context, content: Text(l10n.linkDesktopPairRequestGone));
  } else if (allow) {
    showAppSnackBar(
      context,
      content: Text(
        l10n.linkDesktopPaired(
          onComputer
              ? deskDeviceName(linkPairRequestName(request), l10n)
              : linkPairRequestName(request),
        ),
      ),
    );
  }
}
