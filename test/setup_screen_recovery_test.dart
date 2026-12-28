import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/utils/android_tv.dart';

import 'support/fake_extension_backend.dart';
import 'support/pump_frames.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  Future<void> ensureLoaded() async {}
}

const _backend = MethodChannel('com.zarz.mornye/backend');
const _device = MethodChannel('dev.fluttercommunity.plus/device_info');
const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
const _treeUri =
    'content://com.android.externalstorage.documents/tree/primary%3AMusic';
const _selection = '{"tree_uri":"$_treeUri","display_name":"Music"}';

/// Records the folders setup hands to the Library and the scans it starts.
class _Library extends LocalLibraryNotifier {
  final added = <(String path, String name)>[];
  final scanned = <String>[];

  @override
  LocalLibraryState build() => LocalLibraryState();

  @override
  Future<LocalLibrarySource> addSource({
    required String path,
    required String displayName,
    String? bookmark,
    String? volumeId,
    bool isRemovable = false,
  }) async {
    added.add((path, displayName));
    return LocalLibrarySource(
      id: 'setup',
      path: path,
      displayName: displayName,
    );
  }

  @override
  Future<void> startSourceScan(
    String sourceId, {
    bool forceFullScan = false,
    bool notify = true,
    bool waitForCurrentScan = false,
  }) async => scanned.add(sourceId);
}

class _RefusingLibrary extends _Library {
  @override
  Future<LocalLibrarySource> addSource({
    required String path,
    required String displayName,
    String? bookmark,
    String? volumeId,
    bool isRemovable = false,
  }) => Future.error(StateError('The library database is closed'));
}

Widget _setup([_Library? library]) => ProviderScope(
  overrides: [
    settingsProvider.overrideWith(_Settings.new),
    extensionProvider.overrideWith(FakeExtensionBackend.new),
    if (library != null) localLibraryProvider.overrideWith(() => library),
  ],
  child: const MaterialApp(
    locale: Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: SetupScreen(),
  ),
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late SharedPreferences prefs;
  late Completer<String?> picker;
  String? retainedSelection;
  var pickerCalls = 0;
  var permissionRequests = 0;
  var audioGranted = true;
  var notificationsGranted = true;
  var allFilesGranted = false;
  int? nativeSdkVersion;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    retainedSelection = null;
    pickerCalls = permissionRequests = 0;
    audioGranted = notificationsGranted = true;
    allFilesGranted = false;
    nativeSdkVersion = null;
    messenger.setMockMethodCallHandler(
      _device,
      (_) async => {
        'version': {
          'sdkInt': 33,
          'release': '13',
          'codename': 'REL',
          'incremental': '1',
        },
        for (final key in [
          'board',
          'bootloader',
          'brand',
          'device',
          'display',
          'fingerprint',
          'hardware',
          'host',
          'id',
          'manufacturer',
          'model',
          'product',
          'tags',
          'type',
        ])
          key: 'test',
        'isPhysicalDevice': false,
        'time': 0,
        'isLowRamDevice': false,
        'freeDiskSize': 1000,
        'totalDiskSize': 2000,
        'physicalRamSize': 8000,
        'availableRamSize': 4000,
      },
    );
    messenger.setMockMethodCallHandler(_permissions, (call) async {
      if (call.method == 'checkPermissionStatus') {
        final granted = call.arguments == Permission.notification.value
            ? notificationsGranted
            : call.arguments == Permission.manageExternalStorage.value
            ? allFilesGranted
            : audioGranted;
        return granted
            ? PermissionStatus.granted.index
            : PermissionStatus.denied.index;
      }
      if (call.method == 'requestPermissions') {
        permissionRequests++;
        return {
          for (final permission
              in (call.arguments as List<Object?>).cast<int>())
            permission: PermissionStatus.denied.index,
        };
      }
      throw StateError('Unexpected permission request: ${call.method}');
    });
    messenger.setMockMethodCallHandler(_backend, (call) async {
      switch (call.method) {
        case 'getAndroidSdkVersion':
          return nativeSdkVersion;
        case 'pickSafTree':
          picker = Completer<String?>();
          pickerCalls++;
          expect(call.arguments, {'for_setup': true});
          final draft =
              jsonDecode(prefs.getString('setup_progress_v1')!)
                  as Map<String, dynamic>;
          expect(draft['page'], 'folder');
          return picker.future;
        case 'readSetupFolderSelection':
          return retainedSelection;
        case 'acknowledgeSetupFolderSelection':
          expect((call.arguments as Map)['payload'], retainedSelection);
          if (retainedSelection == _selection) {
            // The native copy must not be removed before the Dart draft is safe.
            final draft =
                jsonDecode(prefs.getString('setup_progress_v1')!)
                    as Map<String, dynamic>;
            expect(draft['treeUri'], _treeUri);
          }
          retainedSelection = null;
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    for (final channel in [_device, _permissions, _backend]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  void phone(WidgetTester tester, [Size size = const Size(430, 1000)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Opens setup at the step where the last run stopped.
  Future<void> open(
    WidgetTester tester, {
    String? page,
    _Library? library,
  }) async {
    if (page != null) {
      await prefs.setString('setup_progress_v1', jsonEncode({'page': page}));
    }
    phone(tester);
    await tester.pumpWidget(_setup(library));
    await pumpFrames(tester, 40);
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.text('Next'));
    await pumpFrames(tester, 26);
  }

  Finder step(String title) => find.bySemanticsLabel(RegExp('^$title'));
  late final permissionStep = step('(One|Two|Three) quick permission');
  late final folderStep = step('Give your music a home');
  late final chosenMusic = find.bySemanticsLabel(
    'Music. New songs are saved here',
  );
  Finder ticket(String name, String state) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.label == name &&
        widget.properties.value == state,
  );
  late final allowed = ticket('Storage', 'Allowed');
  late final refused = ticket('Storage', 'Save songs on this phone');

  Future<void> openFolderStep(WidgetTester tester, [_Library? library]) async {
    await open(tester, library: library);
    await tester.tap(find.text('Get Started'));
    // Later the wheel shows other languages by itself.
    await pumpFrames(tester);
    expect(step('Choose your language'), findsOneWidget);
    await next(tester);
    expect(permissionStep, findsOneWidget);
    await next(tester);
    expect(folderStep, findsOneWidget);
  }

  testWidgets(
    'TV setup uses writable app storage without permission or picker',
    (tester) async {
      debugAndroidTvOverride = true;
      addTearDown(() => debugAndroidTvOverride = null);
      final directory = Directory.systemTemp.createTempSync('mornye-tv-setup-');
      addTearDown(() => directory.deleteSync(recursive: true));
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      audioGranted = notificationsGranted = false;
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_setup());
      await tester.pumpAndSettle();
      expect(find.text('1/3'), findsOneWidget);
      for (var step = 0; step < 2; step++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('${directory.path}/Mornye'), findsOneWidget);
      expect(find.text('Get Started'), findsOneWidget);
      expect(permissionRequests, 0);
      expect(pickerCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Next asks for a folder until one is chosen', (tester) async {
    await openFolderStep(tester);
    expect(chosenMusic, findsNothing);
    await tester.tap(find.text('Next'));
    await pumpFrames(tester);
    expect(pickerCalls, 1);
    expect(folderStep, findsOneWidget);
    retainedSelection = _selection;
    picker.complete(_selection);
    await pumpFrames(tester);
    expect(chosenMusic, findsOneWidget);
    await next(tester);
    expect(folderStep, findsNothing);
    expect(step('Add what you need'), findsOneWidget);
  });

  testWidgets('normal picker return saves folder without restarting setup', (
    tester,
  ) async {
    await openFolderStep(tester);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    retainedSelection = _selection;
    picker.complete(_selection);
    await pumpFrames(tester);
    expect(folderStep, findsOneWidget);
    expect(chosenMusic, findsOneWidget);
    expect(retainedSelection, isNull);
    expect(pickerCalls, 1);
    expect(permissionRequests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'recreated setup recovers folder even when the old reply is lost',
    (tester) async {
      await openFolderStep(tester);
      await tester.tap(find.text('Select Folder'));
      await tester.pump();
      expect(pickerCalls, 1);
      await tester.pumpWidget(const SizedBox());
      retainedSelection = _selection;
      await tester.pumpWidget(_setup());
      await pumpFrames(tester);
      expect(folderStep, findsOneWidget);
      expect(chosenMusic, findsOneWidget);
      expect(retainedSelection, isNull);
      expect(permissionRequests, 0);
      // A late reply must not call setState on the disposed setup screen.
      picker.complete(_selection);
      await pumpFrames(tester);
      expect(tester.takeException(), isNull);
      // Check the next cold start as well, after native acknowledgement.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_setup());
      await pumpFrames(tester);
      expect(folderStep, findsOneWidget);
      expect(chosenMusic, findsOneWidget);
    },
  );

  testWidgets('result arriving after recreation is recovered by native event', (
    tester,
  ) async {
    await open(tester, page: 'folder');
    expect(folderStep, findsOneWidget);
    expect(chosenMusic, findsNothing);
    retainedSelection = _selection;
    await messenger.handlePlatformMessage(
      _backend.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('setupFolderSelectionChanged'),
      ),
      (_) {},
    );
    await pumpFrames(tester);
    expect(chosenMusic, findsOneWidget);
    expect(retainedSelection, isNull);
  });

  testWidgets('cancelled result preserves step and permits a new selection', (
    tester,
  ) async {
    retainedSelection = '{}';
    await open(tester, page: 'folder');
    expect(folderStep, findsOneWidget);
    expect(chosenMusic, findsNothing);
    expect(retainedSelection, isNull);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    expect(pickerCalls, 1);
    picker.complete(_selection);
    await pumpFrames(tester);
    expect(chosenMusic, findsOneWidget);
  });

  testWidgets(
    'iOS setup opens without waiting for notification settings after boot',
    (tester) async {
      final pending = Completer<int>();
      var checks = 0;
      messenger.setMockMethodCallHandler(_permissions, (call) async {
        checks++;
        return pending.future;
      });
      addTearDown(() => pending.complete(PermissionStatus.denied.index));

      await open(tester);
      expect(find.text('Get Started'), findsOneWidget);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpFrames(tester);
      expect(find.text('Get Started'), findsOneWidget);
      expect(checks, 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('resume rechecks granted permissions without requesting again', (
    tester,
  ) async {
    audioGranted = false;
    await open(tester, page: 'permissions');
    expect(refused, findsOneWidget);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    audioGranted = true;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpFrames(tester);
    expect(allowed, findsOneWidget);
    expect(permissionRequests, 0);
    expect(permissionStep, findsOneWidget);
  });

  testWidgets('Android 17 accepts existing all-files access during setup', (
    tester,
  ) async {
    nativeSdkVersion = 37;
    audioGranted = false;
    allFilesGranted = true;
    await open(tester, page: 'permissions');
    expect(allowed, findsOneWidget);
    expect(step('Three quick permissions'), findsOneWidget);
    await next(tester);
    expect(folderStep, findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('returning from settings recognises all-files access', (
    tester,
  ) async {
    audioGranted = false;
    await open(tester, page: 'permissions');
    expect(refused, findsOneWidget);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    allFilesGranted = true;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpFrames(tester);
    expect(allowed, findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('the storage ticket rechecks existing all-files access first', (
    tester,
  ) async {
    audioGranted = false;
    await open(tester, page: 'permissions');
    allFilesGranted = true;
    await tester.tap(refused);
    await pumpFrames(tester);
    expect(allowed, findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('denied storage access still prevents continuing setup', (
    tester,
  ) async {
    audioGranted = false;
    await open(tester, page: 'permissions');
    await tester.tap(find.text('Next'));
    await pumpFrames(tester);
    expect(permissionRequests, 1);
    expect(permissionStep, findsOneWidget);
    // Neither does a swipe.
    await tester.drag(find.byType(SetupScreen), const Offset(-300, 0));
    await pumpFrames(tester);
    expect(permissionStep, findsOneWidget);
    expect(folderStep, findsNothing);
  });

  testWidgets('refused notifications do not hold setup back', (tester) async {
    notificationsGranted = false;
    await open(tester, page: 'permissions');
    expect(ticket('Notifications', 'See when a song is ready'), findsOneWidget);
    await next(tester);
    expect(folderStep, findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('SDK detection survives unavailable full device information', (
    tester,
  ) async {
    nativeSdkVersion = 37;
    messenger.setMockMethodCallHandler(_device, (_) async {
      throw PlatformException(code: 'device_info_unavailable');
    });
    await open(tester, page: 'permissions');
    expect(step('Three quick permissions'), findsOneWidget);
    expect(allowed, findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('default folder setup does not owe the storage update prompt', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('mornye-setup-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final folder = '${directory.path}/Mornye';
    await prefs.setString(
      'setup_progress_v1',
      jsonEncode({'page': 'folder', 'directory': folder, 'treeUri': ''}),
    );
    final library = _Library();
    await open(tester, library: library);
    await tester.tap(find.text('Next'));
    // The folder is created on disk, which fake time does not run.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await pumpFrames(tester, 8);
    }
    expect(prefs.getBool('saf_migration_prompt_shown'), isTrue);
    // The app's own folder holds no music yet, so it is not scanned.
    expect(library.added, isEmpty);
    final settings = ProviderScope.containerOf(
      tester.element(find.byType(SetupScreen)),
    ).read(settingsProvider);
    expect(settings.localLibraryEnabled, isFalse);
  });

  testWidgets('a folder the person chose joins the Library and is scanned', (
    tester,
  ) async {
    final library = _Library();
    await openFolderStep(tester, library);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    retainedSelection = _selection;
    picker.complete(_selection);
    await pumpFrames(tester);
    expect(library.added, isEmpty);

    await next(tester);
    expect(library.added, [(_treeUri, 'Music')]);
    expect(library.scanned, ['setup']);
    final settings = ProviderScope.containerOf(
      tester.element(find.byType(SetupScreen)),
    ).read(settingsProvider);
    expect(settings.localLibraryEnabled, isTrue);
    expect(settings.downloadTreeUri, _treeUri);
    // The tour is still ahead, so the next start goes on here.
    expect(settings.isFirstLaunch, isTrue);
    final draft = jsonDecode(prefs.getString('setup_progress_v1')!) as Map;
    expect(draft['page'], 'extensions');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a folder the Library refuses does not hold setup back', (
    tester,
  ) async {
    final library = _RefusingLibrary();
    await openFolderStep(tester, library);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    retainedSelection = _selection;
    picker.complete(_selection);
    await pumpFrames(tester);
    await next(tester);
    expect(library.scanned, isEmpty);
    expect(step('Add what you need'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('system back goes to the previous step', (tester) async {
    await open(tester, page: 'permissions');
    expect(permissionStep, findsOneWidget);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(step('Choose your language'), findsOneWidget);
  });
}
