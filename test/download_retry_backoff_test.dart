import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_result.dart';
import 'package:mornye/services/download_retry_backoff.dart';

void main() {
  test('legacy retry hints apply to the provider after the last attempt', () {
    final cooldown = DownloadProviderCooldown(clock: Stopwatch());
    const daily = 'HTTP 429 Retry-After: 86400';
    expect(DownloadRetryBackoff.rateLimitDelay(daily), isNull);
    cooldown.recordError('source', daily);
    expect(cooldown.remaining('source'), const Duration(days: 1));
    cooldown.recordError('other', 'HTTP error: 503 retry_after_seconds=17');
    expect(cooldown.remaining('other'), const Duration(seconds: 17));
    expect(
      DownloadRetryBackoff.rateLimitDelay('retry after 2'),
      const Duration(seconds: 5),
    );
  });

  test('oversized cooldowns do not overflow into an immediate retry', () {
    final cooldown = DownloadProviderCooldown(clock: Stopwatch());
    cooldown.recordError(
      'source',
      'HTTP error: 503',
      retryAfterSeconds: 0x7fffffffffffffff,
    );
    expect(cooldown.remaining('source'), greaterThan(const Duration(days: 1)));
  });

  testWidgets(
    'only the affected provider waits and a shorter hint cannot override a longer one',
    (tester) async {
      final backoff = DownloadProviderCooldown(
        clock: tester.binding.clock.stopwatch()..start(),
      );
      for (final seconds in [12, 3]) {
        backoff.record(
          'primary',
          DownloadResult.fromMap({
            'service': 'fallback',
            'error_type': 'server_busy',
            'retry_after_seconds': seconds,
          }).failure!,
        );
      }
      expect(backoff.remaining('primary'), Duration.zero);
      expect(backoff.remaining('fallback'), const Duration(seconds: 12));
      await tester.pump(const Duration(seconds: 12));
      expect(backoff.remaining('fallback'), Duration.zero);
    },
  );

  test(
    'cooldowns distinguish transport failures from catalog and verification errors',
    () {
      for (final (type, message, seconds) in [
        ('network', 'Connect: dns error: cached DNS lookup failure', 30),
        ('unknown', 'HTTP error: 503', 5),
        ('network', 'HTTP response header timeout exceeded', 5),
        ('rate_limited', 'Too many requests', 30),
        ('unknown', 'track 503 not available', 0),
        ('not_found', 'HTTP error: 503', 0),
        ('verification_required', 'Verify in browser', 0),
        ('cancelled', 'Cancelled', 0),
      ]) {
        final backoff = DownloadProviderCooldown(clock: Stopwatch());
        backoff.record(
          'example',
          DownloadResult.fromMap({
            'error_type': type,
            'error': message,
          }).failure!,
        );
        expect(
          backoff.remaining('example'),
          Duration(seconds: seconds),
          reason: type,
        );
      }
    },
  );

  test('elapsed delays allow retry and leave no cancellation behind', () async {
    final backoff = DownloadRetryBackoff();
    expect(await backoff.wait('item', Duration.zero), true);
    backoff.cancelItem('item');
    expect(await backoff.wait('item', Duration.zero), true);
  });

  test('cancellation releases only the selected long delay', () async {
    final backoff = DownloadRetryBackoff();
    final first = backoff.wait('first', const Duration(minutes: 5));
    final second = backoff.wait('second', Duration.zero);
    backoff.cancelItem('first');
    expect(await first, false);
    expect(await second, true);
  });

  testWidgets('the last wait for a provider releases its queue', (
    tester,
  ) async {
    final backoff = DownloadRetryBackoff();
    const delay = Duration(seconds: 15);
    final first = backoff.wait('one', delay, service: 'service');
    final second = backoff.wait('two', delay, service: 'service');
    backoff.cancelItem('one');
    expect(await first, isFalse);
    expect(backoff.waitingForService('service'), isTrue);
    expect(backoff.waitingForService('another'), isFalse);
    await tester.pump(delay);
    expect(await second, isTrue);
    expect(backoff.waitingForService('service'), isFalse);
  });

  test('replacement and disposal settle every pending waiter', () async {
    final backoff = DownloadRetryBackoff();
    final first = backoff.wait('item', const Duration(minutes: 5));
    final replacement = backoff.wait('item', const Duration(minutes: 5));
    final other = backoff.wait('other', const Duration(minutes: 5));
    expect(await first, false);
    backoff.cancelAll();
    expect(await replacement, false);
    expect(await other, false);
    backoff.cancelAll();
  });
}
