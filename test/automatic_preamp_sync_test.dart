import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/automatic_preamp_sync.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Settings extends FixedSettingsNotifier {
  _Settings(super.initial);

  @override
  Future<void> ensureLoaded() async {}

  void change(AppSettings Function(AppSettings) update) =>
      state = update(state);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();

  void load() =>
      state = state.copyWith(loadedIndexVersion: state.loadedIndexVersion + 1);
}

class _Scan extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();

  void scanning(bool value) => state = state.copyWith(isScanning: value);
}

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => const DownloadQueueState();

  void run({required bool processing}) =>
      state = state.copyWith(isProcessing: processing);
}

class _Index implements SongGainIndex {
  final did = <String>[];
  double highest = 6;
  Completer<void>? hold;

  @override
  Future<bool> refresh({
    required bool includeLocal,
    required bool Function() isCancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    did.add(includeLocal ? 'all' : 'downloads');
    onProgress?.call(0, 9);
    await hold?.future;
    return !isCancelled();
  }

  @override
  Future<LibraryGains> gains({required bool includeLocal}) async {
    final gain = LibraryGain(songs: 9, highest: highest, typical: -8);
    return (track: gain, album: gain);
  }

  @override
  Future<void> forget(String path) async => did.add('forget $path');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Host extends ConsumerStatefulWidget {
  const _Host(this.index);
  final SongGainIndex index;

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  late final AutomaticPreampSync sync;

  @override
  void initState() {
    super.initState();
    sync = AutomaticPreampSync(ref, index: widget.index);
  }

  @override
  void dispose() {
    sync.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> pump(
    WidgetTester tester,
    _Index index,
    AutomaticPreamp preamp, {
    required bool on,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => _Settings(
              AppSettings(
                localLibraryEnabled: true,
                playbackNormalization: true,
                playbackNormalizationAutomatic: on,
              ),
            ),
          ),
          downloadHistoryProvider.overrideWith(_History.new),
          downloadQueueProvider.overrideWith(_Queue.new),
          localLibraryProvider.overrideWith(_Scan.new),
          automaticPreampProvider.overrideWithValue(preamp),
        ],
        child: _Host(index),
      ),
    );
    return ProviderScope.containerOf(tester.element(find.byType(_Host)));
  }

  _Settings settings(ProviderContainer scope) =>
      scope.read(settingsProvider.notifier) as _Settings;

  testWidgets('reads nothing until it is turned on, then at once', (
    tester,
  ) async {
    final index = _Index();
    final preamp = AutomaticPreamp();
    final scope = await pump(tester, index, preamp, on: false);
    final history = scope.read(downloadHistoryProvider.notifier) as _History;
    await tester.pump(const Duration(seconds: 11));
    history.load();
    await tester.pump(const Duration(seconds: 30));
    expect(index.did, isEmpty);

    index.hold = Completer();
    settings(
      scope,
    ).change((s) => s.copyWith(playbackNormalizationAutomatic: true));
    await tester.pump(const Duration(milliseconds: 1));
    expect(index.did, ['all']);
    expect(preamp.value.reading, (done: 0, total: 9));
    index.hold!.complete();
    await tester.pump();
    expect(preamp.value.reading, isNull);
    expect(preamp.value.gains!.track.preampDb, -6);

    settings(
      scope,
    ).change((s) => s.copyWith(playbackNormalizationAutomatic: false));
    await tester.pump();
    expect(preamp.value.gains, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('turned off while it reads, it keeps nothing', (tester) async {
    final index = _Index()..hold = Completer();
    final preamp = AutomaticPreamp();
    final scope = await pump(tester, index, preamp, on: true);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 1));
    expect(index.did, ['all']);
    settings(
      scope,
    ).change((s) => s.copyWith(playbackNormalizationAutomatic: false));
    index.hold!.complete();
    await tester.pump();
    expect(preamp.value, (gains: null, reading: null));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('follows downloads, scans and tag edits once they settle', (
    tester,
  ) async {
    final index = _Index();
    final preamp = AutomaticPreamp();
    final scope = await pump(tester, index, preamp, on: true);
    final history = scope.read(downloadHistoryProvider.notifier) as _History;
    final queue = scope.read(downloadQueueProvider.notifier) as _Queue;
    final scan = scope.read(localLibraryProvider.notifier) as _Scan;

    // The first reading does not wait for a scan to end.
    scan.scanning(true);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 1));
    expect(index.did, ['all']);
    scan.scanning(false);

    index.did.clear();
    queue.run(processing: true);
    for (var song = 0; song < 3; song++) {
      history.load();
      await tester.pump(const Duration(seconds: 20));
    }
    expect(index.did, isEmpty);
    index.highest = 9;
    queue.run(processing: false);
    await tester.pump(const Duration(seconds: 6));
    expect(index.did, ['all']);
    expect(preamp.value.gains!.track.preampDb, -9);

    index.did.clear();
    preamp.noteEdit('/one.flac');
    await tester.pump(const Duration(seconds: 6));
    expect(index.did, ['forget /one.flac', 'all']);

    index.did.clear();
    settings(scope).change((s) => s.copyWith(localLibraryEnabled: false));
    await tester.pump(const Duration(seconds: 6));
    expect(index.did, ['downloads']);
    await tester.pumpWidget(const SizedBox());
  });
}
