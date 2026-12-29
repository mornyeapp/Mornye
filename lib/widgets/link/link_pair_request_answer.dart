import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';

/// The name to show for a phone asking to pair.
String linkPairRequestName(LinkPairRequestAsked request) =>
    request.name.isEmpty ? request.deviceId : request.name;

/// The question about a phone that asks to pair: it pops true for Allow,
/// false for Deny, and null when the request ends first, because the phone
/// gave up or its time is over.
mixin LinkPairRequestAnswer<T extends StatefulWidget> on State<T> {
  StreamSubscription<LinkPairRequestEvent>? _ended;
  Timer? _expiry;
  bool _closed = false;

  /// Whether the person has decided, so that nothing else ends the question.
  bool decided = false;

  void awaitAnswer(
    LinkPairRequestAsked request,
    Stream<LinkPairRequestEvent> events,
  ) {
    final requestId = request.requestId;
    _ended = events.listen((event) {
      if (event is LinkPairRequestEnded && event.requestId == requestId) {
        _end();
      }
    });
    final expiresMs = request.expiresMs;
    if (expiresMs > 0) {
      final left = DateTime.fromMillisecondsSinceEpoch(
        expiresMs,
      ).difference(DateTime.now());
      _expiry = Timer(left.isNegative ? Duration.zero : left, _end);
    }
  }

  void _end() {
    if (!decided) answer(null);
  }

  void answer(bool? allow) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(allow);
  }

  @override
  void dispose() {
    unawaited(_ended?.cancel());
    _expiry?.cancel();
    super.dispose();
  }
}
