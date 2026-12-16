import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<T> _next<T extends BonsoirDiscoveryEvent>(
  StreamIterator<BonsoirDiscoveryEvent> events,
) async {
  while (await events.moveNext().timeout(const Duration(seconds: 20))) {
    final event = events.current;
    if (event is T) return event;
  }
  throw StateError('Discovery ended while waiting for $T');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android rediscovers a peer after losing a monitored service', (
    tester,
  ) async {
    if (!Platform.isAndroid) return;
    const type = '_mornye-test._tcp';
    final peer = BonsoirService(
      name: 'link-test-${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      port: 47710,
    );
    final discovery = BonsoirDiscovery(type: type);
    await discovery.initialize();
    final events = StreamIterator(
      discovery.eventStream!.where((event) => event.service?.name == peer.name),
    );
    await discovery.start();
    try {
      for (var round = 0; round < 2; round++) {
        final found = _next<BonsoirDiscoveryServiceFoundEvent>(events);
        final broadcast = BonsoirBroadcast(service: peer);
        await broadcast.initialize();
        await broadcast.start();
        try {
          final service = (await found).service;
          // Resolve twice to replace the active Android service-info callback.
          for (var attempt = 0; attempt < 2; attempt++) {
            await service.resolve(discovery.serviceResolver);
            final resolved = await _next<BonsoirDiscoveryServiceResolvedEvent>(
              events,
            );
            expect(resolved.service.port, peer.port);
          }
          if (round == 0) {
            await broadcast.stop();
            await _next<BonsoirDiscoveryServiceLostEvent>(events);
          } else {
            await Future.wait([broadcast.stop(), discovery.stop()]);
          }
        } finally {
          if (!broadcast.isStopped) await broadcast.stop();
        }
      }
    } finally {
      await events.cancel();
      if (!discovery.isStopped) await discovery.stop();
    }
  });
}
