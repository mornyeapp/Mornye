import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/download_verification_retry_guard.dart';

void main() {
  test(
    'one browser, separate provider decisions, and independent cancellation',
    () async {
      final coordinator = DownloadVerificationWaitCoordinator();
      final grant = Completer<bool>();
      var browsers = 0;
      var decisions = 0;
      Future<bool> request(String item, String service) =>
          coordinator.waitForGrant(
            itemId: item,
            service: service,
            serializeBrowser: true,
            startFlow: (_) async {
              decisions++;
              if (service == 'example.b') return true;
              browsers++;
              return grant.future;
            },
          );
      final a = request('1', 'example.a');
      final duplicate = request('2', 'example.a');
      final cancelled = request('3', 'example.c');
      final b = request('4', 'example.b');
      coordinator.cancelItem('3');
      expect(await cancelled, isFalse);
      expect(decisions, 1);
      grant.complete(true);
      expect(await Future.wait([a, duplicate, b]), [true, true, true]);
      expect(decisions, 2);
      expect(browsers, 1);
    },
  );

  test(
    'a failed browser flow releases the next provider without granting it',
    () async {
      final coordinator = DownloadVerificationWaitCoordinator();
      final grant = Completer<bool>();
      final first = coordinator.waitForGrant(
        itemId: '1',
        service: 'example.a',
        serializeBrowser: true,
        startFlow: (_) => grant.future,
      );
      final second = coordinator.waitForGrant(
        itemId: '2',
        service: 'example.b',
        serializeBrowser: true,
        startFlow: (_) async => true,
      );
      grant.complete(false);
      expect(await first, isFalse);
      expect(await second, isTrue);
    },
  );

  group('DownloadVerificationRetryGuard', () {
    test('failed challenge attempts do not consume the granted retry', () {
      final guard = DownloadVerificationRetryGuard();

      guard.recordVerificationResult('item-1', 'provider-a', granted: false);

      expect(guard.hasRetriedAfterGrant('item-1', 'provider-a'), isFalse);
    });

    test('completed grants allow only one automatic retry per service', () {
      final guard = DownloadVerificationRetryGuard();

      guard.recordVerificationResult('item-1', ' PROVIDER-A ', granted: true);

      expect(guard.hasRetriedAfterGrant('item-1', 'provider-a'), isTrue);
      expect(guard.hasRetriedAfterGrant('item-1', 'provider-b'), isFalse);
      expect(guard.hasRetriedAfterGrant('item-2', 'provider-a'), isFalse);
    });

    test('manual retry clears every service marker for an item', () {
      final guard = DownloadVerificationRetryGuard()
        ..recordVerificationResult('item-1', 'provider-a', granted: true)
        ..recordVerificationResult('item-1', 'provider-b', granted: true)
        ..recordVerificationResult('item-2', 'provider-a', granted: true);

      guard.clearItem('item-1');

      expect(guard.hasRetriedAfterGrant('item-1', 'provider-a'), isFalse);
      expect(guard.hasRetriedAfterGrant('item-1', 'provider-b'), isFalse);
      expect(guard.hasRetriedAfterGrant('item-2', 'provider-a'), isTrue);
    });

    test('queue cleanup retains markers only for remaining items', () {
      final guard = DownloadVerificationRetryGuard()
        ..recordVerificationResult('removed', 'provider-a', granted: true)
        ..recordVerificationResult('remaining', 'provider-a', granted: true);

      guard.retainItems({'remaining'});

      expect(guard.hasRetriedAfterGrant('removed', 'provider-a'), isFalse);
      expect(guard.hasRetriedAfterGrant('remaining', 'provider-a'), isTrue);
    });
  });

  group('DownloadVerificationWaitCoordinator', () {
    test(
      'cancelling an item releases its verification wait immediately',
      () async {
        final coordinator = DownloadVerificationWaitCoordinator();
        final flowStarted = Completer<void>();
        final flowCancelled = Completer<void>();

        final result = coordinator.waitForGrant(
          itemId: 'item-1',
          service: 'provider-a',
          startFlow: (cancellationSignal) async {
            flowStarted.complete();
            await cancellationSignal;
            flowCancelled.complete();
            return false;
          },
        );
        await flowStarted.future;

        coordinator.cancelItem('item-1');

        expect(await result.timeout(const Duration(seconds: 1)), isFalse);
        await flowCancelled.future.timeout(const Duration(seconds: 1));
      },
    );

    test('a new item does not join an abandoned verification flow', () async {
      final coordinator = DownloadVerificationWaitCoordinator();
      var starts = 0;

      final first = coordinator.waitForGrant(
        itemId: 'item-1',
        service: 'provider-a',
        startFlow: (cancellationSignal) async {
          starts++;
          await cancellationSignal;
          return false;
        },
      );
      coordinator.cancelItem('item-1');
      expect(await first, isFalse);

      final second = coordinator.waitForGrant(
        itemId: 'item-2',
        service: 'provider-a',
        startFlow: (_) async {
          starts++;
          return true;
        },
      );

      expect(await second, isTrue);
      expect(starts, 2);
    });

    test(
      'cancelling one waiter keeps a shared flow alive for another',
      () async {
        final coordinator = DownloadVerificationWaitCoordinator();
        final grant = Completer<bool>();
        final flowCancelled = Completer<void>();
        var starts = 0;

        Future<bool> startFlow(Future<void> cancellationSignal) async {
          starts++;
          cancellationSignal.then((_) {
            if (!flowCancelled.isCompleted) flowCancelled.complete();
          });
          return grant.future;
        }

        final first = coordinator.waitForGrant(
          itemId: 'item-1',
          service: ' PROVIDER-A ',
          startFlow: startFlow,
        );
        final second = coordinator.waitForGrant(
          itemId: 'item-2',
          service: 'provider-a',
          startFlow: startFlow,
        );

        coordinator.cancelItem('item-1');
        expect(await first, isFalse);
        expect(flowCancelled.isCompleted, isFalse);

        grant.complete(true);
        expect(await second, isTrue);
        expect(starts, 1);
      },
    );
  });
}
