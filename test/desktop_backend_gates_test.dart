import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/backend/ffi_backend_transport.dart';
import 'package:mornye/services/backend/native_backend_transport.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTransport implements NativeBackendTransport {
  final methods = <String>[];
  final results = <String, Object?>{};
  final initialOutputs = <String>[];
  final outputChanges = <String>[];
  final firstAllowedOutput = Completer<String>();
  String? forbiddenOutput;
  late NativeMessageListener listener;

  @override
  void init(Uint8List configJson, NativeMessageListener listener) =>
      this.listener = listener;

  @override
  void call(int id, String method, Uint8List argsJson, Uint8List? bytes) {
    methods.add(method);
    if (method == 'initExtensionSystem' || method == 'setDownloadDirectory') {
      final args = jsonDecode(utf8.decode(argsJson)) as Map<String, dynamic>;
      final outputs = method == 'initExtensionSystem'
          ? (args['allowed_directories'] as List<Object?>).cast<String>()
          : [args['path'] as String];
      (method == 'initExtensionSystem' ? initialOutputs : outputChanges).addAll(
        outputs,
      );
      if (outputs.contains(forbiddenOutput)) {
        scheduleMicrotask(
          () => listener(
            id,
            NativeMessageKind.error,
            utf8.encode(
              jsonEncode({
                'code': 'error',
                'message': 'Output directory overlaps extension storage',
              }),
            ),
          ),
        );
        return;
      }
      if (outputs.isNotEmpty &&
          outputs.first.isNotEmpty &&
          !firstAllowedOutput.isCompleted) {
        firstAllowedOutput.complete(outputs.first);
      }
    }
    scheduleMicrotask(
      () => listener(
        id,
        NativeMessageKind.result,
        utf8.encode(jsonEncode(results[method])),
      ),
    );
  }

  @override
  void subscribe(int kind) {}

  @override
  void unsubscribe(int kind) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secure = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(
    () => messenger.setMockMethodCallHandler(secure, (call) async => null),
  );
  tearDownAll(() => messenger.setMockMethodCallHandler(secure, null));

  tearDown(() {
    debugDesktopPlatformOverride = null;
    RustFfiBackend.debugShared = null;
  });

  test('desktop builds use the core backend and extension system', () {
    debugDesktopPlatformOverride = true;
    expect(PlatformBridge.supportsCoreBackend, isTrue);
    expect(PlatformBridge.supportsExtensionSystem, isTrue);

    // The test host is neither Android nor iOS.
    debugDesktopPlatformOverride = false;
    expect(PlatformBridge.supportsCoreBackend, isFalse);
    expect(PlatformBridge.supportsExtensionSystem, isFalse);
  });

  _FakeTransport useDesktopBackend() {
    debugDesktopPlatformOverride = true;
    final transport = _FakeTransport()
      ..results.addAll({
        'loadExtensionsFromDir': {'loaded': 0, 'errors': <String>[]},
        'getInstalledExtensions': <Object?>[],
        'getProviderPriority': <String>[],
        'getMetadataProviderPriority': <String>[],
      });
    RustFfiBackend.debugShared = RustFfiBackend(
      openTransport: () => transport,
      loadConfig: () async => const DesktopBackendConfig(
        appSupportDir: '/support',
        documentsDir: '/documents',
        tempDir: '/tmp',
      ),
    );
    return transport;
  }

  for (final rejected in [true, false]) {
    test('desktop repository starts independently of the saved output folder '
        '(rejected=$rejected)', () async {
      const url = 'https://example.com/registry.json';
      final root = await Directory.systemTemp.createTemp('store-output-');
      addTearDown(() => root.delete(recursive: true));
      final music = await Directory('${root.path}/music').create();
      final output = rejected ? root.path : music.path;
      SharedPreferences.setMockInitialValues({
        'app_settings': jsonEncode(
          AppSettings(downloadDirectory: output).toJson(),
        ),
        if (!rejected) 'store_registry_url': url,
      });
      // The parent of the extension storage cannot also be a download grant.
      final transport = useDesktopBackend()..forbiddenOutput = root.path;
      transport.results['resolveRepoRegistryUrl'] = url;
      transport.results['getRepoCatalog'] = {
        'sources': [
          {'registry_url': url, 'name': 'Example'},
        ],
        'extensions': <Map<String, dynamic>>[],
      };
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container
          .read(extensionProvider.notifier)
          .initialize(
            '${root.path}/extensions',
            '${root.path}/data',
            masterKey: 'key',
          );
      expect(container.read(extensionProvider).isInitialized, isTrue);
      expect(container.read(extensionProvider).error, isNull);
      expect(container.read(settingsProvider).downloadDirectory, output);
      expect(transport.initialOutputs, isEmpty);
      expect(transport.outputChanges, rejected ? [output, ''] : [output]);
      final repository = container.read(repoProvider.notifier);
      await repository.initialize('${root.path}/cache');
      if (rejected) {
        expect((await repository.addRegistryUrl(url)).added, isTrue);
        await container
            .read(settingsProvider.notifier)
            .useAppFolderStorage(music.path);
      }
      expect(
        await transport.firstAllowedOutput.future.timeout(
          const Duration(seconds: 3),
        ),
        music.path,
      );
      expect(
        transport.methods.where((m) => m == 'initExtensionSystem'),
        hasLength(1),
      );
      expect(
        transport.methods.where((m) => m == 'getRepoCatalog'),
        hasLength(1),
      );
      expect(container.read(repoProvider).isInitialized, isTrue);
      expect(container.read(repoProvider).error, isNull);
      expect(await RepoNotifier.savedRegistryUrls(), [url]);
    });
  }

  test(
    'native desktop keeps repository access but refuses overlapping output grants',
    () async {
      final root = await Directory.systemTemp.createTemp('store-native-');
      addTearDown(() => root.delete(recursive: true));
      debugDesktopPlatformOverride = true;
      RustFfiBackend.debugShared = RustFfiBackend(
        openTransport: FfiBackendTransport.open,
        loadConfig: () async => DesktopBackendConfig(
          appSupportDir: root.path,
          documentsDir: root.path,
          tempDir: root.path,
        ),
      );
      SharedPreferences.setMockInitialValues({
        'app_settings': jsonEncode(
          AppSettings(downloadDirectory: root.path).toJson(),
        ),
      });
      final sources = await Directory('${root.path}/extensions').create();
      final data = await Directory('${root.path}/data').create();
      final music = await Directory('${root.path}/music').create();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      addTearDown(PlatformBridge.cleanupExtensions);
      await container
          .read(extensionProvider.notifier)
          .initialize(
            sources.path,
            data.path,
            masterKey: base64Encode(List.filled(32, 1)),
          );
      expect(container.read(extensionProvider).isInitialized, isTrue);
      await container
          .read(repoProvider.notifier)
          .initialize('${root.path}/cache');
      expect(container.read(repoProvider).isInitialized, isTrue);
      await PlatformBridge.setRepoRegistryUrls([
        'https://example.com/registry.json',
      ]);
      for (final denied in [root, sources, data]) {
        await expectLater(
          PlatformBridge.acquireDownloadDirectory(denied.path),
          throwsA(
            isA<PlatformException>().having(
              (error) => error.message,
              'message',
              contains('overlaps extension storage'),
            ),
          ),
        );
      }
      final token = await PlatformBridge.acquireDownloadDirectory(music.path);
      expect(token, isNotEmpty);
      await PlatformBridge.releaseDownloadDirectory(token);
    },
    skip: (Platform.environment[desktopBackendLibraryEnvironmentKey] ?? '')
        .isEmpty,
  );

  test('desktop initializes extensions through the Rust backend and drains '
      'callbacks queued at launch', () async {
    final transport = useDesktopBackend();
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container
        .read(extensionProvider.notifier)
        .initialize('/support/extensions', '/support/data', masterKey: 'key');

    final state = container.read(extensionProvider);
    expect(state.isInitialized, isTrue);
    expect(state.error, isNull);
    expect(
      transport.methods,
      containsAllInOrder([
        'initExtensionSystem',
        'loadExtensionsFromDir',
        'getInstalledExtensions',
        'processPendingExtensionCallbacks',
      ]),
    );
    // Android restores its process state natively; desktop has none.
    expect(transport.methods, isNot(contains('prepareRuntimeState')));
  });
}
