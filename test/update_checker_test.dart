import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/update_dialog.dart';

Map<String, Object?> release(String version) => {
  'tag_name': 'v$version',
  'prerelease': false,
  'draft': false,
  'body': '- Release notes',
  'published_at': '2026-09-26T06:32:33Z',
  'html_url': 'https://github.com/mornyeapp/Mornye/releases/tag/v$version',
  'assets': [
    for (final abi in ['arm32', 'arm64'])
      {
        'name': 'Mornye-v$version-$abi.apk',
        'browser_download_url':
            'https://example.test/Mornye-v$version-$abi.apk',
        'digest': 'sha256:${List.filled(64, 'a').join()}',
      },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Future<Map<String, dynamic>> cached() async =>
      jsonDecode(
            await File(
              '${root.path}/preference_blobs/update_releases.json',
            ).readAsString(),
          )
          as Map<String, dynamic>;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('update-blob-');
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    SharedPreferences.setMockInitialValues({});
    LogBuffer().clear();
    LogBuffer.loggingEnabled = true;
  });
  tearDown(() async {
    LogBuffer.loggingEnabled = false;
    messenger.setMockMethodCallHandler(paths, null);
    await root.delete(recursive: true);
  });

  for (final (abi, asset) in [
    ('arm64-v8a', 'arm64'),
    ('armeabi-v7a', 'arm32'),
  ]) {
    test('5.0.0 discovers 5.0.5 despite a recent cache ($abi)', () async {
      SharedPreferences.setMockInitialValues({
        'update_checker_releases_json': jsonEncode([release('5.0.0')]),
        'update_checker_releases_fetched_at':
            DateTime.now().millisecondsSinceEpoch,
        'update_checker_releases_etag': '"old-release-list"',
      });
      var requests = 0;
      final checker = UpdateChecker(
        installedVersion: '5.0.0',
        isAndroid: true,
        supportedAbis: [abi],
        client: MockClient((request) async {
          requests++;
          expect(request.headers['If-None-Match'], '"old-release-list"');
          return http.Response(
            jsonEncode([release('5.0.5'), release('5.0.0')]),
            200,
            headers: {'etag': '"new-release-list"'},
          );
        }),
      );

      final update = await checker.checkForUpdate();
      expect(requests, 1);
      expect(update?.version, '5.0.5');
      expect(update?.apkDownloadUrl, endsWith('v5.0.5-$asset.apk'));
      expect(update?.releasesBehind, 1);
      expect(update?.apkSha256, List.filled(64, 'a').join());
      final prefs = await SharedPreferences.getInstance();
      expect(
        (await cached())['update_checker_releases_etag'],
        '"new-release-list"',
      );
      expect(
        (await cached())['update_checker_releases_json'],
        contains('v5.0.5'),
      );
      expect(prefs.getKeys(), isEmpty);
    });
  }

  test('discovers Mornye release assets after the app rename', () async {
    final renamedRelease = release('5.2.1')
      ..['assets'] = [
        for (final abi in ['arm32', 'arm64'])
          {
            'name': 'Mornye-5.2.1-$abi.apk',
            'browser_download_url':
                'https://example.test/Mornye-5.2.1-$abi.apk',
            'digest': 'sha256:${List.filled(64, 'a').join()}',
          },
      ];
    final checker = UpdateChecker(
      installedVersion: '5.2.0',
      isAndroid: true,
      supportedAbis: ['arm64-v8a'],
      client: MockClient(
        (_) async => http.Response(jsonEncode([renamedRelease]), 200),
      ),
    );
    final update = await checker.checkForUpdate();
    expect(
      update?.apkDownloadUrl,
      'https://example.test/Mornye-5.2.1-arm64.apk',
    );
    expect(update?.apkSha256, List.filled(64, 'a').join());
  });

  test(
    'checks again immediately and reuses the body only after GitHub 304',
    () async {
      var requests = 0;
      final checker = UpdateChecker(
        installedVersion: '5.0.0',
        isAndroid: true,
        supportedAbis: ['arm64-v8a'],
        client: MockClient((request) async {
          requests++;
          if (requests == 1) {
            expect(request.headers['If-None-Match'], isNull);
            return http.Response(
              jsonEncode([release('5.0.5')]),
              200,
              headers: {'etag': '"fresh"'},
            );
          }
          expect(request.headers['If-None-Match'], '"fresh"');
          return http.Response('', 304);
        }),
      );
      expect((await checker.checkForUpdate())?.version, '5.0.5');
      expect((await checker.checkForUpdate())?.version, '5.0.5');
      expect(requests, 2);
    },
  );

  test('a delayed 304 preserves a newer body and its matching ETag', () async {
    SharedPreferences.setMockInitialValues({
      'update_checker_releases_json': jsonEncode([release('5.0.1')]),
      'update_checker_releases_etag': '"old"',
    });
    final requestStarted = Completer<void>();
    final response = Completer<http.Response>();
    final delayed = UpdateChecker(
      isAndroid: true,
      installedVersion: '5.0.0',
      supportedAbis: ['arm64-v8a'],
      client: MockClient((request) {
        expect(request.headers['If-None-Match'], '"old"');
        requestStarted.complete();
        return response.future;
      }),
    );
    final waiting = delayed.checkForUpdate();
    await requestStarted.future;
    final newer = UpdateChecker(
      isAndroid: true,
      installedVersion: '5.0.0',
      supportedAbis: ['arm64-v8a'],
      client: MockClient(
        (_) async => http.Response(
          jsonEncode([release('5.0.6')]),
          200,
          headers: {'etag': '"new"'},
        ),
      ),
    );
    expect((await newer.checkForUpdate())?.version, '5.0.6');
    response.complete(http.Response('', 304));
    await waiting;
    final stored = await cached();
    expect(stored['update_checker_releases_json'], contains('5.0.6'));
    expect(stored['update_checker_releases_etag'], '"new"');
  });

  test(
    'replacing a body without an ETag removes the previous validator',
    () async {
      SharedPreferences.setMockInitialValues({
        'update_checker_releases_json': jsonEncode([release('5.0.0')]),
        'update_checker_releases_etag': '"old"',
      });
      final checker = UpdateChecker(
        installedVersion: '5.0.0',
        isAndroid: true,
        supportedAbis: ['arm64-v8a'],
        client: MockClient(
          (_) async => http.Response(jsonEncode([release('5.0.5')]), 200),
        ),
      );
      expect((await checker.checkForUpdate())?.version, '5.0.5');
      expect((await cached())['update_checker_releases_etag'], isNull);
    },
  );

  for (final failure in ['offline', 'rate limit', 'invalid JSON']) {
    test('$failure does not claim cached 5.0.0 is the latest online', () async {
      final cachedBody = jsonEncode([release('5.0.0')]);
      SharedPreferences.setMockInitialValues({
        'update_checker_releases_json': cachedBody,
        'update_checker_releases_etag': '"cached"',
      });
      final checker = UpdateChecker(
        installedVersion: '5.0.0',
        isAndroid: true,
        supportedAbis: ['arm64-v8a'],
        client: MockClient((_) async {
          if (failure == 'offline') throw http.ClientException('Offline');
          if (failure == 'rate limit') return http.Response('Limited', 403);
          return http.Response('{"message":"Invalid response"}', 200);
        }),
      );
      expect(await checker.checkForUpdate(), isNull);
      final messages = LogBuffer().entries
          .map((entry) => entry.message)
          .join('\n');
      expect(messages, contains('could not be verified'));
      expect(messages, isNot(contains('No update available')));
      final prefs = await SharedPreferences.getInstance();
      expect((await cached())['update_checker_releases_json'], cachedBody);
      expect((await cached())['update_checker_releases_etag'], '"cached"');
      expect(prefs.getKeys(), isEmpty);
    });
  }

  test(
    'an offline check can still offer a previously discovered update',
    () async {
      SharedPreferences.setMockInitialValues({
        'update_checker_releases_json': jsonEncode([release('5.0.5')]),
      });
      final checker = UpdateChecker(
        installedVersion: '5.0.0',
        isAndroid: true,
        supportedAbis: ['armeabi-v7a'],
        client: MockClient((_) async => throw http.ClientException('Offline')),
      );
      expect((await checker.checkForUpdate())?.version, '5.0.5');
    },
  );

  test(
    'invalid stored JSON does not send its ETag or block fresh releases',
    () async {
      SharedPreferences.setMockInitialValues({
        'update_checker_releases_json': '{broken',
        'update_checker_releases_etag': '"broken"',
      });
      final checker = UpdateChecker(
        installedVersion: '5.0.0',
        isAndroid: true,
        supportedAbis: ['arm64-v8a'],
        client: MockClient((request) async {
          expect(request.headers['If-None-Match'], isNull);
          return http.Response(jsonEncode([release('5.0.5')]), 200);
        }),
      );
      expect((await checker.checkForUpdate())?.version, '5.0.5');
    },
  );

  test('stable skips previews and counts only newer stable releases', () async {
    final checker = UpdateChecker(
      installedVersion: '4.9.5',
      isAndroid: true,
      supportedAbis: ['arm64-v8a'],
      client: MockClient(
        (_) async => http.Response(
          jsonEncode([
            {...release('5.0.6-preview'), 'prerelease': true},
            release('5.0.5'),
            release('5.0.0'),
            release('4.9.6'),
            release('4.9.5'),
          ]),
          200,
        ),
      ),
    );
    final stable = await checker.checkForUpdate();
    expect(stable?.version, '5.0.5');
    expect(stable?.releasesBehind, UpdateChecker.forceUpdateThreshold);
    expect(
      (await checker.checkForUpdate(channel: 'preview'))?.version,
      '5.0.6-preview',
    );
  });

  test('a preview build is offered only a later preview', () async {
    for (final (installed, latest, offered) in [
      ('3.0.0-alpha.4', '3.0.0-beta.1', true),
      ('3.0.0-beta.2', '3.0.0-beta.10', true),
      ('3.0.0-preview2', '3.0.0-preview10', true),
      ('3.0.0-beta', '3.0.0-beta.2', true),
      ('3.0.0-beta.1', '3.0.0-alpha.4', false),
      ('3.0.0-beta.1', '3.0.0-beta.1', false),
      ('3.0.0', '3.0.0-beta.1', false),
      ('3.0.0-beta.1', '3.0.0', true),
    ]) {
      final checker = UpdateChecker(
        installedVersion: installed,
        isAndroid: true,
        client: MockClient(
          (_) async => http.Response(
            jsonEncode([
              {...release(latest), 'prerelease': latest.contains('-')},
            ]),
            200,
          ),
        ),
      );
      expect(
        (await checker.checkForUpdate(channel: 'preview'))?.version,
        offered ? latest : isNull,
        reason: '$installed to $latest',
      );
    }
  });

  test(
    'an installed 5.0.5 does not prompt to reinstall the same version',
    () async {
      final checker = UpdateChecker(
        installedVersion: '5.0.5',
        isAndroid: true,
        client: MockClient(
          (_) async => http.Response(jsonEncode([release('5.0.5')]), 200),
        ),
      );
      expect(await checker.checkForUpdate(), isNull);
    },
  );

  test('non-Android platforms do not request or offer an APK', () async {
    final checker = UpdateChecker(
      installedVersion: '5.0.0',
      isAndroid: false,
      client: MockClient(
        (_) async => throw StateError('Unexpected network request'),
      ),
    );
    expect(await checker.checkForUpdate(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'freshly discovered release opens the update dialog ($mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final checker = UpdateChecker(
          installedVersion: '5.0.0',
          isAndroid: true,
          supportedAbis: ['arm64-v8a'],
          client: MockClient(
            (_) async => http.Response(jsonEncode([release('5.0.5')]), 200),
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [lowEndDeviceProvider.overrideWithValue(false)],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      final update = await checker.checkForUpdate();
                      if (context.mounted && update != null) {
                        await showUpdateDialog(
                          context,
                          updateInfo: update,
                          onDisableUpdates: () {},
                        );
                      }
                    },
                    child: const Text('Check now'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await tester.tap(find.text('Check now'));
          for (var i = 0; i < 100; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
            if (find.byType(UpdateDialog).evaluate().isNotEmpty) return;
          }
        });
        await tester.pumpAndSettle();
        expect(find.byType(UpdateDialog), findsOneWidget);
        expect(find.text('v5.0.5'), findsOneWidget);
        expect(find.textContaining('Release notes'), findsOneWidget);
        expect(find.text('Download & Install').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('installs without a package offer the release page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [lowEndDeviceProvider.overrideWithValue(false)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showUpdateDialog(
                  context,
                  updateInfo: UpdateInfo(
                    version: '5.3.0',
                    changelog: '- Desktop builds',
                    downloadUrl: 'https://example.test/releases/v5.3.0',
                    installKind: UpdateInstallKind.releasePage,
                  ),
                  onDisableUpdates: () {},
                ),
                child: const Text('Check now'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(find.text('View Release').hitTestable(), findsOneWidget);
    expect(find.text('Download & Install'), findsNothing);

    // No browser takes the link: the dialog stays and says so.
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      launcher,
      (_) async => false,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcher,
        null,
      ),
    );
    await tester.tap(find.text('View Release'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsOneWidget);
    expect(find.text('Unable to open link. Please try again.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone sheet lists the written notes whole as items', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notes = [
      for (var index = 0; index < 60; index++)
        '- **Item $index**: ${'a change described in plain words ' * 2}',
    ].join('\n');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [lowEndDeviceProvider.overrideWithValue(false)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showUpdateDialog(
                  context,
                  updateInfo: UpdateInfo(
                    version: '5.5.0',
                    changelog:
                        "## What's New\n\n### New\n\n$notes\n"
                        '- A *Style* pane, `URL` columns and 2 * 3 * 4\n\n---\n\n'
                        '<details>\n<summary>All changes</summary>\n\n'
                        '### New Features\n\n- **scope**: A commit subject\n\n'
                        '</details>\n\n---\n\n### Downloads\n',
                    downloadUrl: 'https://example.test/releases/v5.5.0',
                    installKind: UpdateInstallKind.releasePage,
                  ),
                  onDisableUpdates: () {},
                ),
                child: const Text('Check now'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    // One section, every item, each a line of its own.
    expect(find.text('New'), findsOneWidget);
    expect(
      find.text('Item 0: ${'a change described in plain words ' * 2}'.trim()),
      findsOneWidget,
    );
    expect(find.textContaining('Item 59: '), findsOneWidget);
    // Emphasis and code marks are dropped, a lone asterisk stays.
    expect(
      find.text('A Style pane, URL columns and 2 * 3 * 4'),
      findsOneWidget,
    );
    expect(find.textContaining('commit subject'), findsNothing);
    expect(find.textContaining('•'), findsNWidgets(61));
    expect(tester.takeException(), isNull);
  });

  testWidgets('written notes show whole, without the folded commit list', (
    tester,
  ) async {
    // A Mornye tablet keeps the dialog with the notes as one text; a
    // Material one lists them as the phone sheet does.
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notes = [
      for (var index = 0; index < 60; index++)
        '- **Item $index**: ${'a change described in plain words ' * 2}',
    ].join('\n');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [lowEndDeviceProvider.overrideWithValue(false)],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showUpdateDialog(
                  context,
                  updateInfo: UpdateInfo(
                    version: '5.5.0',
                    changelog:
                        "## What's New\n\n### New\n\n$notes\n"
                        '- A *Style* pane, `URL` columns and 2 * 3 * 4\n\n---\n\n'
                        '<details>\n<summary>All changes</summary>\n\n'
                        '### New Features\n\n- **scope**: A commit subject\n\n'
                        '</details>\n\n---\n\n### Downloads\n',
                    downloadUrl: 'https://example.test/releases/v5.5.0',
                    installKind: UpdateInstallKind.releasePage,
                  ),
                  onDisableUpdates: () {},
                ),
                child: const Text('Check now'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    final shown = tester
        .widget<Text>(find.textContaining('Item 0: a change'))
        .data!;
    // Well past the 2000 characters older versions stopped at.
    expect(shown.length, greaterThan(4000));
    expect(shown, startsWith('New\n• Item 0: a change'));
    expect(shown, contains('• Item 59: '));
    // Emphasis and code marks are dropped, a lone asterisk stays.
    expect(shown, endsWith('• A Style pane, URL columns and 2 * 3 * 4'));
    expect(shown, isNot(contains('commit subject')));
    expect(tester.takeException(), isNull);
  });
}
