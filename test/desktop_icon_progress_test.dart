import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/services/desktop_icon_progress.dart';

DownloadItem _item(
  String id, [
  DownloadStatus status = DownloadStatus.queued,
  double progress = 0,
]) => DownloadItem(
  id: id,
  track: Track(
    id: id,
    name: id,
    artistName: 'Artist',
    albumName: 'Album',
    duration: 180,
  ),
  service: 'example-provider',
  createdAt: DateTime.utc(2026),
  status: status,
  progress: progress,
);

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => const DownloadQueueState();

  ({int completed, int failed}) _results = (completed: 0, failed: 0);

  @override
  ({int completed, int failed}) runResults() => _results;

  void show(
    List<DownloadItem> items, {
    bool processing = true,
    bool paused = false,
  }) => state = state.copyWith(
    items: items,
    isProcessing: processing,
    isPaused: paused,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const downloading = DownloadStatus.downloading;

  /// Runs [body] with what the runner was sent, as "state percent".
  void run(
    void Function(FakeAsync time, _Queue queue, List<String> sent) body,
  ) {
    final sent = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setDownloadProgress');
      final arguments = call.arguments as Map;
      sent.add('${arguments['state']} ${arguments['percent']}');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    fakeAsync((time) {
      final queue = _Queue();
      final container = ProviderContainer(
        overrides: [downloadQueueProvider.overrideWith(() => queue)],
      );
      container.listen(desktopIconProgressProvider, (_, _) {});
      time.flushMicrotasks();
      body(time, queue, sent);
      container.dispose();
      time.flushMicrotasks();
      expect(time.pendingTimers, isEmpty);
    });
  }

  test('follows the whole run at most twice a second, then clears', () {
    run((time, queue, sent) {
      queue.show([_item('a', downloading, 0.5), _item('b')]);
      time.elapse(const Duration(milliseconds: 1));
      expect(sent, ['running 25']);

      for (var step = 1; step <= 40; step++) {
        queue.show([_item('a', downloading, 0.5 + step / 100), _item('b')]);
        time.elapse(const Duration(milliseconds: 25));
      }
      expect(sent, hasLength(lessThanOrEqualTo(4)));
      time.elapse(const Duration(seconds: 1));
      expect(sent.last, 'running 45');

      // The same percent again is not sent.
      final count = sent.length;
      queue.show([_item('a', downloading, 0.9), _item('b')]);
      time.elapse(const Duration(seconds: 1));
      expect(sent, hasLength(count));

      queue._results = (completed: 1, failed: 0);
      queue.show([_item('a', DownloadStatus.completed, 1), _item('b')]);
      time.elapse(const Duration(seconds: 1));
      expect(sent.last, 'running 50');

      queue._results = (completed: 2, failed: 0);
      queue.show([_item('b', DownloadStatus.completed, 1)]);
      time.elapse(const Duration(seconds: 1));
      expect(sent.last, 'none 0');
    });
  });

  test('a paused run keeps its place for a minute', () {
    run((time, queue, sent) {
      queue.show([_item('a', downloading, 0.8), _item('b')]);
      time.elapse(const Duration(seconds: 1));
      queue.show([_item('a'), _item('b')], processing: false, paused: true);
      time.elapse(const Duration(seconds: 1));
      expect(sent, ['running 40', 'paused 40']);
      time.elapse(const Duration(minutes: 1));
      expect(sent.last, 'none 0');

      // Another song added meanwhile does not bring the bar back.
      queue.show(
        [_item('a'), _item('b'), _item('c')],
        processing: false,
        paused: true,
      );
      time.elapse(const Duration(seconds: 1));
      expect(sent, hasLength(3));

      queue.show([_item('a', downloading, 0.5), _item('b')]);
      time.elapse(const Duration(minutes: 2));
      expect(sent.last, 'running 25');
    });
  });

  test('a queue restored paused shows nothing', () {
    run((time, queue, sent) {
      queue.show([_item('a')], processing: false, paused: true);
      time.elapse(const Duration(minutes: 2));
      expect(sent, isEmpty);
    });
  });

  test('says so while nothing comes through, and clears at the end', () {
    run((time, queue, sent) {
      queue._results = (completed: 0, failed: 1);
      queue.show([_item('a', DownloadStatus.failed), _item('b')]);
      time.elapse(const Duration(seconds: 1));
      queue._results = (completed: 1, failed: 1);
      queue.show([_item('a', DownloadStatus.failed), _item('c')]);
      time.elapse(const Duration(seconds: 1));
      queue.show([_item('a', DownloadStatus.failed)], processing: false);
      time.elapse(const Duration(seconds: 1));
      expect(sent, ['failing 50', 'running 66', 'none 0']);
    });
  });

  test('takes the bar away when it stops following', () {
    late final List<String> all;
    run((time, queue, sent) {
      all = sent;
      queue.show([_item('a', downloading, 0.5)]);
      time.elapse(const Duration(milliseconds: 100));
    });
    expect(all, ['running 50', 'none 0']);
  });
}
