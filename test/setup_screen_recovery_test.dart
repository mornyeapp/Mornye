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
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/expressive_button.dart';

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
const _libraryNote = 'Music already in this folder is added to your Library.';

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
          expect(draft['step'], 4);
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

  Future<void> openFolderStep(WidgetTester tester, [_Library? library]) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_setup(library));
    await tester.pumpAndSettle();
    expect(find.text('1/5'), findsOneWidget);
    for (var step = 0; step < 4; step++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('5/5'), findsOneWidget);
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

  testWidgets('Get Started waits for a folder on the last step', (
    tester,
  ) async {
    await openFolderStep(tester);
    // Until a folder is chosen, the step's one button chooses it.
    expect(find.text('Get Started'), findsNothing);
    expect(find.text('Select Folder'), findsOneWidget);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    retainedSelection = _selection;
    picker.complete(_selection);
    await tester.pumpAndSettle();
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Select Folder'), findsNothing);
    expect(find.text('Get Started'), findsOneWidget);
  });

  testWidgets('normal picker return saves folder without restarting setup', (
    tester,
  ) async {
    await openFolderStep(tester);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    retainedSelection = _selection;
    picker.complete(_selection);
    await tester.pumpAndSettle();
    expect(find.text('5/5'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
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
      await tester.pumpAndSettle();
      expect(find.text('5/5'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
      expect(retainedSelection, isNull);
      expect(permissionRequests, 0);
      // A late reply must not call setState on the disposed setup screen.
      picker.complete(_selection);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Check the next cold start as well, after native acknowledgement.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_setup());
      await tester.pumpAndSettle();
      expect(find.text('5/5'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
    },
  );

  testWidgets('result arriving after recreation is recovered by native event', (
    tester,
  ) async {
    await prefs.setString('setup_progress_v1', '{"step":4}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('5/5'), findsOneWidget);
    retainedSelection = _selection;
    await messenger.handlePlatformMessage(
      _backend.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('setupFolderSelectionChanged'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Music'), findsOneWidget);
    expect(retainedSelection, isNull);
  });

  testWidgets('cancelled result preserves step and permits a new selection', (
    tester,
  ) async {
    await prefs.setString('setup_progress_v1', '{"step":4}');
    retainedSelection = '{}';
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('5/5'), findsOneWidget);
    expect(find.text('Select Folder'), findsOneWidget);
    expect(retainedSelection, isNull);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    expect(pickerCalls, 1);
    picker.complete(_selection);
    await tester.pumpAndSettle();
    expect(find.text('Music'), findsOneWidget);
  });

  testWidgets('resume rechecks granted permissions without requesting again', (
    tester,
  ) async {
    await prefs.setString('setup_progress_v1', '{"step":2}');
    audioGranted = false;
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('Grant Permission'), findsOneWidget);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    audioGranted = true;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Storage Permission Granted!'), findsOneWidget);
    expect(permissionRequests, 0);
    expect(find.text('3/5'), findsOneWidget);
  });

  testWidgets('Android 17 accepts existing all-files access during setup', (
    tester,
  ) async {
    nativeSdkVersion = 37;
    audioGranted = false;
    allFilesGranted = true;
    await prefs.setString('setup_progress_v1', '{"step":2}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('Storage Permission Granted!'), findsOneWidget);
    expect(find.text('3/6'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('4/6'), findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('returning from settings recognises all-files access', (
    tester,
  ) async {
    audioGranted = false;
    await prefs.setString('setup_progress_v1', '{"step":2}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('Grant Permission'), findsOneWidget);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    allFilesGranted = true;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Storage Permission Granted!'), findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('Grant Permission rechecks existing all-files access first', (
    tester,
  ) async {
    audioGranted = false;
    await prefs.setString('setup_progress_v1', '{"step":2}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    allFilesGranted = true;
    await tester.tap(find.text('Grant Permission'));
    await tester.pumpAndSettle();
    expect(find.text('Storage Permission Granted!'), findsOneWidget);
    expect(permissionRequests, 0);
  });

  testWidgets('denied storage access still prevents continuing setup', (
    tester,
  ) async {
    audioGranted = false;
    await prefs.setString('setup_progress_v1', '{"step":2}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grant Permission'));
    await tester.pumpAndSettle();
    expect(find.text('Storage Permission Required'), findsOneWidget);
    expect(permissionRequests, 1);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('3/5'), findsOneWidget);
  });

  testWidgets('SDK detection survives unavailable full device information', (
    tester,
  ) async {
    nativeSdkVersion = 37;
    messenger.setMockMethodCallHandler(_device, (_) async {
      throw PlatformException(code: 'device_info_unavailable');
    });
    await prefs.setString('setup_progress_v1', '{"step":2}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('3/6'), findsOneWidget);
    expect(find.text('Storage Permission Granted!'), findsOneWidget);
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
      jsonEncode({'step': 4, 'directory': folder, 'treeUri': ''}),
    );
    final library = _Library();
    await tester.pumpWidget(_setup(library));
    await tester.pumpAndSettle();
    expect(find.text(folder), findsOneWidget);
    expect(find.text(_libraryNote), findsNothing);
    await tester.tap(find.text('Get Started'));
    // The folder is created on disk, which fake time does not run.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 400));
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
    expect(find.text(_libraryNote), findsNothing);
    await tester.tap(find.text('Select Folder'));
    await tester.pump();
    retainedSelection = _selection;
    picker.complete(_selection);
    await tester.pumpAndSettle();
    // The folder's card says so before the person goes on.
    expect(find.text(_libraryNote), findsOneWidget);
    expect(library.added, isEmpty);

    await tester.tap(find.text('Get Started'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(library.added, [(_treeUri, 'Music')]);
    expect(library.scanned, ['setup']);
    final settings = ProviderScope.containerOf(
      tester.element(find.byType(SetupScreen)),
    ).read(settingsProvider);
    expect(settings.localLibraryEnabled, isTrue);
    expect(settings.downloadTreeUri, _treeUri);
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
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get Started'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(library.scanned, isEmpty);
    expect(prefs.getString('setup_progress_v1'), isNull);
    expect(tester.takeException(), isNull);
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a phone step offers its request as the one action until done', (
    tester,
  ) async {
    phone(tester);
    audioGranted = false;
    await prefs.setString('setup_progress_v1', '{"step":2}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    // No floating Next: the foot button is the step's only action.
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).floatingActionButton,
      isNull,
    );
    expect(find.text('Grant Permission'), findsOneWidget);
    expect(find.text('Next'), findsNothing);
    await tester.tap(find.text('Grant Permission'));
    await tester.pumpAndSettle();
    expect(permissionRequests, 1);
    // A refusal leaves the request in place, never Next.
    expect(find.text('Next'), findsNothing);
    expect(find.text('Grant Permission'), findsOneWidget);
    expect(find.text('3/5'), findsOneWidget);
  });

  testWidgets('a phone puts Skip under Enable Notifications', (tester) async {
    phone(tester);
    notificationsGranted = false;
    await prefs.setString('setup_progress_v1', '{"step":3}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('Enable Notifications'), findsNWidgets(2));
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    expect(find.text('Skip for now'), findsNothing);
    expect(
      find.text(
        'Notifications are off. You can turn them on later in system settings.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('5/5'), findsOneWidget);
  });

  testWidgets('a phone keeps every language clear of the foot button', (
    tester,
  ) async {
    phone(tester);
    await prefs.setString('setup_progress_v1', '{"step":1}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    Finder checkedRow(String name) => find.ancestor(
      of: find.byIcon(Icons.check_circle),
      matching: find.ancestor(
        of: find.text(name),
        matching: find.byType(InkWell),
      ),
    );
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(checkedRow('System Default'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(checkedRow('English'), findsOneWidget);
    // At the end of the list the last language sits above the foot button.
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    final lastRow = tester.getRect(
      find
          .descendant(of: find.byType(ListView), matching: find.byType(InkWell))
          .last,
    );
    final next = tester.getRect(find.widgetWithText(ExpressiveButton, 'Next'));
    expect(lastRow.bottom, lessThanOrEqualTo(next.top));
  });

  testWidgets('a phone setup step fits a narrow scaled screen', (tester) async {
    tester.view.physicalSize = const Size(277, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    notificationsGranted = false;
    await prefs.setString('setup_progress_v1', '{"step":3}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('Skip for now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('system back goes to the previous step', (tester) async {
    await prefs.setString('setup_progress_v1', '{"step":2}');
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('3/5'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(find.text('2/5'), findsOneWidget);
  });

  testWidgets('skipping notifications survives reopening setup', (
    tester,
  ) async {
    await prefs.setString('setup_progress_v1', '{"step":3}');
    notificationsGranted = false;
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    expect(find.text('Notification Permission Granted!'), findsNothing);
    expect(
      find.text(
        'Notifications are off. You can turn them on later in system settings.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_setup());
    await tester.pumpAndSettle();
    expect(find.text('Notification Permission Granted!'), findsNothing);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('5/5'), findsOneWidget);
    expect(permissionRequests, 0);
  });
}
