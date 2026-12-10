import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/link/link_download_to_host.dart';

import 'support/fixed_settings.dart';
import 'support/link_fakes.dart';

const _nas = LinkServerRecord(
  serverId: 'nas',
  name: 'NAS',
  connectionId: 'conn-nas',
  address: 'https://192.0.2.20:8443',
  fingerprint: 'ef:01',
  platform: 'linux',
  features: [LinkHostFeatures.downloads],
);

const _track = Track(
  id: 'a',
  name: 'Song a',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);

const _note =
    'The server uses its own extensions and Settings (format, ALAC…); the '
    'quality and service chosen here apply only to this download.';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      Extension(
        id: 'example',
        name: 'example',
        displayName: 'Example',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasDownloadProvider: true,
        qualityOptions: [
          QualityOption(id: 'LOW', label: 'Low'),
          QualityOption(id: 'HIGH', label: 'High'),
        ],
      ),
    ],
  );

  @override
  void refreshEnabledExtensionHealth({bool force = false}) {}

  @override
  Future<ExtensionHealthStatus?> checkExtensionHealth(
    String extensionId, {
    bool force = false,
  }) async => null;
}

FakeLinkClient _host() => FakeLinkClient(
  server: _nas,
  onPost: (op, body) => {'queued': (body['tracks'] as List?)?.length ?? 0},
);

/// A button that opens the picker; [onHost] false leaves out the host
/// callback, as callers that cannot download on the host do.
Widget _app({
  required LinkClientApi? host,
  required List<(String, String)> onDevice,
  bool onHost = true,
  bool mornye = false,
}) => ProviderScope(
  overrides: [
    extensionProvider.overrideWith(_Extensions.new),
    settingsProvider.overrideWith(FixedSettingsNotifier.new),
    linkDownloadHostProvider.overrideWithValue(host),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => DownloadServicePicker.show(
            context,
            trackName: _track.name,
            onSelect: (quality, service) => onDevice.add((quality, service)),
            onSelectOnHost: onHost
                ? (quality, service) => linkDownloadTracksToHost(
                    context,
                    ref,
                    [_track],
                    service: service,
                    quality: quality,
                  )
                : null,
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  final destination = find.byKey(const ValueKey('download-picker-destination'));

  testWidgets('no destination switch without a download host', (tester) async {
    await tester.pumpWidget(_app(host: null, onDevice: []));
    await _open(tester);
    expect(destination, findsNothing);
    expect(find.text(_note), findsNothing);
    expect(find.text('High'), findsOneWidget);
  });

  testWidgets('no destination switch when the caller cannot use the host', (
    tester,
  ) async {
    await tester.pumpWidget(_app(host: _host(), onDevice: [], onHost: false));
    await _open(tester);
    expect(destination, findsNothing);
    expect(find.text('NAS'), findsNothing);
  });

  for (final mornye in [false, true]) {
    testWidgets('the server gets the chosen quality and service '
        '(Mornye: $mornye)', (tester) async {
      final host = _host();
      final onDevice = <(String, String)>[];
      await tester.pumpWidget(
        _app(host: host, onDevice: onDevice, mornye: mornye),
      );
      await _open(tester);
      expect(destination, findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text(_note), findsOneWidget);

      await tester.tap(find.text('NAS'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('High'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('High'));
      await tester.pumpAndSettle();

      expect(onDevice, isEmpty);
      final post = host.posts.single;
      expect(post.op, LinkOps.downloads);
      expect(post.body['quality'], 'HIGH');
      expect(post.body['service'], 'example');
      expect(
        [for (final t in post.body['tracks'] as List) (t as Map)['id']],
        ['a'],
      );
      expect(find.text('Queued 1 track on NAS'), findsOneWidget);
    });

    testWidgets('this device stays the default (Mornye: $mornye)', (
      tester,
    ) async {
      final host = _host();
      final onDevice = <(String, String)>[];
      await tester.pumpWidget(
        _app(host: host, onDevice: onDevice, mornye: mornye),
      );
      await _open(tester);
      await tester.ensureVisible(find.text('Low'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Low'));
      await tester.pumpAndSettle();
      expect(onDevice, [('LOW', 'example')]);
      expect(host.posts, isEmpty);
    });
  }
}
