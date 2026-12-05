import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/telegram_sync_provider.dart';
import 'package:mornye/services/backend/backend_channel.dart';
import 'package:mornye/services/telegram/telegram_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackend extends BackendChannel {
  _FakeBackend({this.available = true, this.signedIn = false});

  final bool available;
  bool signedIn;
  bool needsPassword = false;
  final calls = <(String, Object?)>[];

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    calls.add((method, arguments));
    if (!available) throw MissingPluginException(method);
    final Map<String, Object?> result = switch (method) {
      'telegramStatus' => {
        'configured': true,
        'signedIn': signedIn,
        'syncing': false,
      },
      'telegramConnect' => {'signedIn': signedIn},
      'telegramSubmitCode' =>
        needsPassword
            ? {'status': 'passwordRequired', 'hint': 'pet'}
            : {'status': 'signedIn'},
      'telegramSubmitPassword' => {'status': 'signedIn'},
      _ => {},
    };
    return result as T;
  }

  @override
  void setMethodCallHandler(BackendCallHandler? handler) {}
  @override
  Stream<dynamic> downloadProgressEvents() => const Stream.empty();
  @override
  Stream<dynamic> libraryScanProgressEvents() => const Stream.empty();
}

TelegramSyncService _service(
  _FakeBackend backend, [
  Map<String, String>? store,
]) {
  final values = store ?? <String, String>{};
  return TelegramSyncService(
    channel: backend,
    read: (key) async => values[key],
    write: (key, value) async {
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
      }
    },
    sessionPath: () async => '/data/telegram/session.json',
  );
}

void main() {
  group('TelegramSyncEvent.parse', () {
    test('reads every message the backend sends', () {
      expect(
        TelegramSyncEvent.parse({
          'type': 'planned',
          'uploads': 3,
          'downloads': 2,
        }),
        isA<TelegramPlanned>()
            .having((e) => e.uploads, 'uploads', 3)
            .having((e) => e.downloads, 'downloads', 2),
      );
      expect(
        TelegramSyncEvent.parse({
          'type': 'done',
          'uploaded': 1,
          'downloaded': 2,
          'failed': 0,
          'cancelled': true,
        }),
        isA<TelegramSyncDone>().having((e) => e.cancelled, 'cancelled', true),
      );
      expect(
        TelegramSyncEvent.parse({
          'type': 'failed',
          'path': 'a.mp3',
          'reason': 'x',
        }),
        isA<TelegramFileFailed>(),
      );
    });

    test('ignores messages it does not know', () {
      expect(TelegramSyncEvent.parse({'type': 'from-the-future'}), isNull);
      expect(TelegramSyncEvent.parse('nope'), isNull);
    });
  });

  test('progress folds into counts and a bounded failure list', () {
    var state = const TelegramSyncState(syncing: true);
    for (final event in [
      const TelegramPlanned(uploads: 2, downloads: 1),
      const TelegramFileDone(path: 'a.mp3', upload: true),
      const TelegramFileDone(path: 'b.mp3', upload: false),
      for (var i = 0; i < 30; i++)
        TelegramFileFailed(path: 'f$i.mp3', reason: 'offline'),
    ]) {
      state = state.apply(event);
    }
    expect(state.plannedTotal, 3);
    expect((state.uploaded, state.downloaded, state.failed), (1, 1, 30));
    expect(state.failures, hasLength(20));

    state = state.apply(
      const TelegramSyncDone(
        uploaded: 1,
        downloaded: 1,
        failed: 30,
        cancelled: false,
      ),
    );
    expect(state.syncing, isFalse);
    expect(state.finished, isTrue);
  });

  group('TelegramSyncService', () {
    test(
      'keeps credentials in the secure store and passes the session path',
      () async {
        final backend = _FakeBackend();
        final store = <String, String>{};
        final service = _service(backend, store);

        expect(await service.credentials(), isNull);
        await service.saveCredentials(
          const TelegramCredentials(apiId: 12345, apiHash: 'abcdef'),
        );
        final saved = await service.credentials();
        expect((saved!.apiId, saved.apiHash), (12345, 'abcdef'));

        await service.connect(saved);
        final connect = backend.calls.firstWhere(
          (c) => c.$1 == 'telegramConnect',
        );
        expect(connect.$2, {
          'apiId': 12345,
          'apiHash': 'abcdef',
          'sessionPath': '/data/telegram/session.json',
        });

        await service.forgetCredentials();
        expect(store, isEmpty);
      },
    );

    test('reports a backend without Telegram as unavailable', () async {
      expect(
        await _service(_FakeBackend(available: false)).isAvailable(),
        isFalse,
      );
      expect(await _service(_FakeBackend()).isAvailable(), isTrue);
    });

    test('sends the sync mode by name', () async {
      final backend = _FakeBackend();
      await _service(
        backend,
      ).startSync(folder: '/music', mode: TelegramSyncMode.download);
      expect(backend.calls.last.$1, 'telegramStartSync');
      expect(backend.calls.last.$2, {'root': '/music', 'mode': 'download'});
    });
  });

  group('TelegramSyncController', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    ProviderContainer container(
      _FakeBackend backend,
      Map<String, String> store,
    ) {
      final c = ProviderContainer(
        overrides: [
          telegramSyncServiceProvider.overrideWithValue(
            _service(backend, store),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 20));

    test(
      'asks for API keys first, then walks phone, code and password',
      () async {
        final backend = _FakeBackend()..needsPassword = true;
        final c = container(backend, {});
        c.read(telegramSyncProvider);
        await settle();
        expect(
          c.read(telegramSyncProvider).phase,
          TelegramPhase.needsCredentials,
        );

        final controller = c.read(telegramSyncProvider.notifier);
        await controller.saveCredentials(1, 'hash');
        expect(c.read(telegramSyncProvider).phase, TelegramPhase.needsPhone);

        await controller.requestCode('+31600000000');
        expect(c.read(telegramSyncProvider).phase, TelegramPhase.needsCode);

        await controller.submitCode('12345');
        expect(c.read(telegramSyncProvider).phase, TelegramPhase.needsPassword);
        expect(c.read(telegramSyncProvider).passwordHint, 'pet');

        await controller.submitPassword('secret');
        expect(c.read(telegramSyncProvider).phase, TelegramPhase.ready);
      },
    );

    test('opens ready when the saved session is still signed in', () async {
      final backend = _FakeBackend(signedIn: true);
      final c = container(backend, {
        'telegram_sync_api_id': '7',
        'telegram_sync_api_hash': 'h',
      });
      c.read(telegramSyncProvider);
      await settle();
      expect(c.read(telegramSyncProvider).phase, TelegramPhase.ready);
    });

    test(
      'does not start without a folder and remembers the one chosen',
      () async {
        final backend = _FakeBackend(signedIn: true);
        final c = container(backend, {
          'telegram_sync_api_id': '7',
          'telegram_sync_api_hash': 'h',
        });
        c.read(telegramSyncProvider);
        await settle();
        final controller = c.read(telegramSyncProvider.notifier);

        await controller.startSync();
        expect(
          backend.calls.where((c) => c.$1 == 'telegramStartSync'),
          isEmpty,
        );

        await controller.setFolder('/music');
        await controller.setMode(TelegramSyncMode.upload);
        await controller.startSync();
        expect(c.read(telegramSyncProvider).syncing, isTrue);
        expect(backend.calls.last.$1, 'telegramStartSync');
        expect(backend.calls.last.$2, {'root': '/music', 'mode': 'upload'});
        expect(
          (await SharedPreferences.getInstance()).getString(
            'telegram_sync_folder',
          ),
          '/music',
        );
      },
    );

    test('shows the backend error and stays on the step', () async {
      // A backend that refuses the login code.
      final failing = _ThrowingBackend();
      final c2 = ProviderContainer(
        overrides: [
          telegramSyncServiceProvider.overrideWithValue(
            _service(failing, {
              'telegram_sync_api_id': '1',
              'telegram_sync_api_hash': 'h',
            }),
          ),
        ],
      );
      addTearDown(c2.dispose);
      c2.read(telegramSyncProvider);
      await settle();
      await c2.read(telegramSyncProvider.notifier).requestCode('+1');
      expect(
        c2.read(telegramSyncProvider).error,
        contains('PHONE_NUMBER_INVALID'),
      );
      expect(c2.read(telegramSyncProvider).busy, isFalse);
    });
  });
}

class _ThrowingBackend extends _FakeBackend {
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) {
    if (method == 'telegramRequestCode') {
      throw PlatformException(code: 'failure', message: 'PHONE_NUMBER_INVALID');
    }
    return super.invokeMethod<T>(method, arguments);
  }
}
