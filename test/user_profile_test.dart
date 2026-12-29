import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/profile_edit_page.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart'
    show profileDuration;
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/page_back.dart';
import 'support/tooltip_finder.dart';

/// The profile page with nothing heard and an empty Library, so it reads
/// no database.
final _emptyRecord = [
  profileOverviewProvider.overrideWith(
    (ref) async => ProfileOverview(
      allTime: ListeningRewind.compute(
        range: ListeningRewindRange(
          start: DateTime(2000),
          end: DateTime(2026, 11, 20),
          previousStart: DateTime(1999),
          previousEnd: DateTime(2000),
        ),
        summary: const ListeningSummary(),
        previousMilliseconds: 0,
      ),
      month: ListeningRewind.compute(
        range: ListeningRewindRange(
          start: DateTime(2026, 10, 21),
          end: DateTime(2026, 11, 20),
          previousStart: DateTime(2026, 9, 21),
          previousEnd: DateTime(2026, 10, 21),
        ),
        summary: const ListeningSummary(),
        previousMilliseconds: 0,
      ),
    ),
  ),
  libraryCountsProvider.overrideWith(
    (ref, request) async => const QueueLibraryCounts(
      allTrackCount: 0,
      albumCount: 0,
      singleTrackCount: 0,
    ),
  ),
  libraryGenresProvider.overrideWith((ref) async => const []),
];

void main() {
  testWidgets('a whole hour of listening has no decimal', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (inner) {
            context = inner;
            return const SizedBox();
          },
        ),
      ),
    );
    const hour = 3600000;
    expect(profileDuration(context, 59 * 60000), '59 min');
    expect(profileDuration(context, 2 * hour), '2 h');
    expect(profileDuration(context, 2 * hour + hour ~/ 2), '2.5 h');
    expect(profileDuration(context, 12 * hour + hour ~/ 4), '12 h');
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late UserProfileStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('profile-test-');
    store = UserProfileStore(documents: () async => directory);
  });

  tearDown(() async => directory.delete(recursive: true));

  test(
    'profile persists locally and replaces/removes only its previous photo',
    () async {
      expect((await store.read()).name, isEmpty);
      final first = await store.save(
        name: '  Listener  ',
        photo: Uint8List.fromList([1, 2, 3]),
      );
      expect((await store.read()).name, 'Listener');
      expect(await File(first.photoPath!).readAsBytes(), [1, 2, 3]);
      final renamed = await store.save(name: 'New name');
      expect(renamed.photoPath, first.photoPath);
      final second = await store.save(
        name: 'New name',
        photo: Uint8List.fromList([4, 5]),
      );
      expect(await File(first.photoPath!).exists(), isFalse);
      expect(await File(second.photoPath!).exists(), isTrue);
      await store.save(name: 'New name', removePhoto: true);
      final restored = await store.read();
      expect(restored.name, 'New name');
      expect(restored.photoPath, isNull);
      expect(await File(second.photoPath!).exists(), isFalse);
    },
  );

  test('a profile without a photo is ready on the first frame', () async {
    await store.save(name: 'Listener');
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        userProfileStoreProvider.overrideWithValue(store),
        initialProfilePreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(userProfileProvider).value?.name, 'Listener');
    await store.save(name: 'Updated');
    container.invalidate(userProfileProvider);
    expect(container.read(userProfileNameProvider), 'Updated');
  });

  for (final missing in [false, true]) {
    test(
      'the greeting does not wait for avatar I/O (missing: $missing)',
      () async {
        final saved = await store.save(
          name: 'Listener',
          photo: Uint8List(1),
          shape: 'flower',
        );
        if (missing) await File(saved.photoPath!).delete();
        final directoryReady = Completer<Directory>();
        var requests = 0;
        final slow = UserProfileStore(
          documents: () {
            requests++;
            return directoryReady.future;
          },
        );
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [
            userProfileStoreProvider.overrideWithValue(slow),
            initialProfilePreferencesProvider.overrideWithValue(prefs),
          ],
        );
        addTearDown(container.dispose);
        final greetings = <String>[];
        container.listen(
          userProfileNameProvider,
          (_, name) => greetings.add(name),
          fireImmediately: true,
        );
        expect(greetings, ['Listener']);
        expect(container.read(userProfileProvider).isLoading, isTrue);
        expect(container.read(userProfileProvider).hasValue, isFalse);
        // The initial already stands in the photo's shape.
        expect(container.read(userProfileShapeProvider), 'flower');
        final ready = container.read(userProfileProvider.future);
        directoryReady.complete(directory);
        final verified = await ready;
        expect(verified.photoPath, missing ? isNull : saved.photoPath);
        expect(verified.photoEditedMs, saved.photoEditedMs);
        expect(requests, 1);
        await container.pump();
        expect(greetings, ['Listener']);
        await container.read(userProfileProvider.notifier).save(name: '');
        await container.pump();
        expect(greetings, ['Listener', '']);
      },
    );
  }

  test('stored photo follows relocated documents directory', () async {
    final profile = await store.save(
      name: 'Listener',
      photo: Uint8List.fromList([1]),
    );
    final relocated = await Directory(
      p.join(directory.path, 'new-container'),
    ).create();
    final photoDirectory = await Directory(
      p.join(relocated.path, 'profile'),
    ).create();
    await File(
      profile.photoPath!,
    ).copy(p.join(photoDirectory.path, p.basename(profile.photoPath!)));
    final restored = await UserProfileStore(
      documents: () async => relocated,
    ).read();
    expect(restored.photoPath, startsWith(relocated.path));
    expect(restored.name, 'Listener');
  });

  test('backup restores profile and photo into a new app directory', () async {
    final sourcePreferences = await SharedPreferences.getInstance();
    final sourceStore = UserProfileStore(
      preferences: () async => sourcePreferences,
      documents: () async => directory,
    );
    SharedPreferences.setMockInitialValues({});
    final destinationPreferences = await SharedPreferences.getInstance();
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(16, 16);
    final photo = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    image.dispose();
    picture.dispose();

    final destination = Directory(p.join(directory.path, 'restored-app'));
    final destinationStore = UserProfileStore(
      preferences: () async => destinationPreferences,
      documents: () async => destination,
    );
    final container = ProviderContainer(
      overrides: [userProfileStoreProvider.overrideWithValue(destinationStore)],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(userProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(userProfileProvider.future);

    for (final withPhoto in [true, false]) {
      final source = await sourceStore.save(
        name: 'Backed up listener',
        photo: withPhoto ? photo : null,
        removePhoto: !withPhoto,
        shape: 'clover',
      );
      final file = await BackupService.writeBackupArchive(
        settings: {'theme': 'dark'},
        profile: source,
        includeHistory: false,
        loadHistoryPage: (_, _) async => [],
        collections: {},
        playlistCoverFiles: {},
        extensions: {},
        outputDirectory: directory,
        temporaryDirectory: directory,
      );
      final bundle = (await BackupService.parseFile(
        file.path,
        temporaryDirectory: directory,
      ))!;
      final restoredPhoto = bundle.profile!.photoPath;
      expect(restoredPhoto != null, withPhoto);
      final previousPhoto = (await destinationStore.read()).photoPath;
      await container
          .read(userProfileProvider.notifier)
          .restoreFromBackup(bundle.profile!);
      await bundle.cleanup();
      final restored = await destinationStore.read();
      expect(restored.name, 'Backed up listener');
      expect(restored.shape, 'clover');
      expect(container.read(userProfileProvider).value!.name, restored.name);
      if (withPhoto) {
        expect(restored.photoPath, startsWith(destination.path));
        expect(await File(restored.photoPath!).readAsBytes(), photo);
        expect(await File(restoredPhoto!).exists(), isFalse);
      } else {
        expect(restored.photoPath, isNull);
        expect(await File(previousPhoto!).exists(), isFalse);
      }
    }
  });

  test('invalid backup photo leaves the current profile intact', () async {
    await store.save(name: 'Keep me');
    final invalid = File(p.join(directory.path, 'invalid.png'));
    await invalid.writeAsBytes([0, 1]);
    final container = ProviderContainer(
      overrides: [userProfileStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    await expectLater(
      container
          .read(userProfileProvider.notifier)
          .restoreFromBackup(
            UserProfile(name: 'Do not save', photoPath: invalid.path),
          ),
      throwsException,
    );
    expect((await store.read()).name, 'Keep me');
  });

  test('malformed profile and foreign photo paths fall back safely', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_profile_v1', 'broken JSON');
    expect((await store.read()).name, isEmpty);
    await prefs.setString(
      'user_profile_v1',
      jsonEncode({'name': 'Listener', 'photo': '../music.flac'}),
    );
    final profile = await store.read();
    expect(profile.name, 'Listener');
    expect(profile.photoPath, isNull);
  });

  test('photo decoding bounds dimensions and preserves aspect ratio', () async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final input = await picture.toImage(1600, 800);
    final bytes = (await input.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    input.dispose();
    picture.dispose();
    final png = await prepareProfilePhoto(bytes);
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    expect(image.width, 512);
    expect(image.height, 256);
    image.dispose();
    codec.dispose();
    await expectLater(
      prepareProfilePhoto(Uint8List.fromList([0, 1])),
      throwsException,
    );
  });

  testWidgets(
    'profile card stays separate, saves the name, and cancel keeps it',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          userProfileStoreProvider.overrideWithValue(store),
          ..._emptyRecord,
        ],
      );
      addTearDown(container.dispose);
      await container.read(userProfileProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: SettingsTab()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.ancestor(
        of: find.text('Set up your profile'),
        matching: find.byType(SettingsGroup),
      );
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('Extensions')),
        findsNothing,
      );
      // The row opens the profile, whose Edit profile opens the form.
      await tester.tap(find.text('Set up your profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Listener');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      // Save returns to the profile, which shows the new name.
      expect(find.text('Listener'), findsOneWidget);
      expect(find.text('Edit profile'), findsOneWidget);
      expect(container.read(userProfileProvider).value?.name, 'Listener');
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Unsaved');
      await tester.pageBack();
      await tester.pumpAndSettle();
      // The unsaved name is thrown away only once the dialog says so.
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Listener'), findsOneWidget);
      expect(container.read(userProfileProvider).value?.name, 'Listener');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the Settings profile row names the listener type', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await store.save(name: 'Listener');
    final container = ProviderContainer(
      overrides: [
        userProfileStoreProvider.overrideWithValue(store),
        ..._emptyRecord,
        profileTraitsProvider.overrideWith(
          (ref) async => const [
            (trait: ProfileTrait.nightOwl, share: 0.6, count: 0, subject: ''),
            (
              trait: ProfileTrait.devotee,
              share: 0.7,
              count: 0,
              subject: 'Jazz',
            ),
            (trait: ProfileTrait.onRepeat, share: 0, count: 9, subject: 'Song'),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(userProfileProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsTab()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The two leading types, under the name.
    expect(find.text('Listener'), findsOneWidget);
    expect(find.text('Night owl · Jazz at heart'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop Settings keeps the profile page open after Save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final container = ProviderContainer(
      overrides: [
        userProfileStoreProvider.overrideWithValue(store),
        ..._emptyRecord,
      ],
    );
    addTearDown(container.dispose);
    await container.read(userProfileProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsTab()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-category:profile')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Listener');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(container.read(userProfileProvider).value?.name, 'Listener');
    // The detail pane is back on the profile, not left empty.
    expect(find.text('Save'), findsNothing);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('leaving Edit profile with changes asks first ($mornye)', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [userProfileStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const ProfileEditPage(profile: UserProfile(name: 'A')),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byType(ProfileEditPage), findsOneWidget);
      }

      // Without a change, Back leaves at once.
      await open();
      await pageBack(tester);
      await tester.pumpAndSettle();
      expect(find.byType(ProfileEditPage), findsNothing);

      await open();
      await tester.enterText(find.byType(TextField), 'Listener');
      await tester.pump();
      await pageBack(tester);
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Listener'), findsOneWidget);

      // System back asks too.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileEditPage), findsNothing);
      expect(
        container.read(userProfileProvider).value?.name,
        isNot('Listener'),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the profile initial stays until the first decoded photo', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final photo = File(p.join(directory.path, 'avatar-1.png'));
    final provider = ResizeImage.resizeIfNeeded(40, null, FileImage(photo));
    final key = await provider.obtainKey(ImageConfiguration.empty);
    final cache = PaintingBinding.instance.imageCache;
    final ready = Completer<ImageInfo>();
    cache.putIfAbsent(key, () => OneFrameImageStreamCompleter(ready.future));
    addTearDown(() => cache.evict(key));
    Widget avatar(String? path) => MaterialApp(
      home: Center(
        child: ProfileAvatar(name: 'Listener', photoPath: path),
      ),
    );
    await tester.pumpWidget(avatar(null));
    final before = tester.getRect(find.byType(ClipOval));
    expect(find.text('L'), findsOneWidget);
    await tester.pumpWidget(avatar(photo.path));
    expect(find.text('L'), findsOneWidget);
    expect(tester.getRect(find.byType(ClipOval)), before);

    final image = (await tester.runAsync(
      () => createTestImage(width: 40, height: 40),
    ))!;
    ready.complete(ImageInfo(image: image));
    await tester.pump();
    await tester.pump();
    // The photo comes in over the initial.
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('L'), findsOneWidget);
    final fade = find.ancestor(
      of: find.byType(RawImage),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(fade).opacity, inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    expect(find.text('L'), findsNothing);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(tester.getRect(find.byType(ClipOval)), before);
  });

  testWidgets('Home avatar opens Settings and reflects the saved name', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [userProfileStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    await container.read(userProfileProvider.future);
    final owner = Object();
    ShellTab? requested;
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: (tab) => requested = tab,
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(owner),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: HomeProfileButton()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Settings'));
    expect(requested, ShellTab.settings);
    await container.read(userProfileProvider.notifier).save(name: 'Listener');
    await tester.pumpAndSettle();
    expect(find.text('L'), findsOneWidget);
  });
}
