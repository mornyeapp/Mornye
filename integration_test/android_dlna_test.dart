import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/dlna_provider.dart';
import 'package:mornye/screens/settings/dlna_section.dart';
import 'package:mornye/services/dlna/upnp.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/history_schema.dart';
import 'package:sqflite/sqflite.dart';
import 'package:xml/xml.dart';

// Run on Wi-Fi with local network access granted. Only a temporary download is shared.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android serves a sample on its own Wi-Fi address and stops', (
    tester,
  ) async {
    if (!Platform.isAndroid) return;
    final dir = await Directory.systemTemp.createTemp('dlna-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File(
      '${dir.path}/song.flac',
    ).writeAsString('fLaC123456789');
    final db = await openDatabase(
      '${dir.path}/history.db',
      version: HistoryDatabase.schemaVersion,
      onCreate: (db, version) async {
        await HistorySchema.create(db, version);
      },
    );
    HistoryDatabase.debugReplaceDatabaseForTest(db);
    addTearDown(() async {
      HistoryDatabase.debugReplaceDatabaseForTest(null);
      await db.close();
    });
    await db.insert('history', {
      'id': 'sample',
      'file_path': file.path,
      'track_name': 'Sample',
      'album_name': 'Music',
      'artist_name': 'Artist',
      'service': 'test',
      'downloaded_at': DateTime.now().toIso8601String(),
    });
    var version = 0;
    final container = ProviderContainer(
      overrides: [dlnaDownloadsProvider.overrideWith((ref) => version)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: Scaffold(body: SafeArea(child: DlnaSection())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final controller = container.read(dlnaProvider.notifier);
    addTearDown(controller.stop);
    await tester.tap(find.text('DLNA / UPnP media server'));
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (container.read(dlnaProvider).phase != DlnaPhase.starting) break;
    }
    final state = container.read(dlnaProvider);
    expect(state.phase, DlnaPhase.sharing, reason: state.error);
    expect(state.count, 1);
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final local = interfaces
        .firstWhere((it) => it.name.startsWith('wlan'))
        .addresses
        .first;
    final socket = await RawDatagramSocket.bind(local, 0);
    addTearDown(socket.close);
    final reply = socket
        .where((e) => e == RawSocketEvent.read)
        .map((_) => socket.receive()!)
        .first;
    socket.send(
      ascii.encode(
        'M-SEARCH * HTTP/1.1\r\nMAN: "ssdp:discover"\r\n'
        'ST: $mediaServerType\r\nMX: 1\r\n\r\n',
      ),
      local,
      1900,
    );
    final packet = ascii.decode(
      (await reply.timeout(const Duration(seconds: 5))).data,
    );
    final location = Uri.parse(
      RegExp(r'LOCATION: (\S+)').firstMatch(packet)![1]!,
    );
    expect(location.host, local.address);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    final request = await client.postUrl(location.resolve('content'));
    request.write(
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
      '<u:Browse xmlns:u="$contentDirectory"><ObjectID>songs</ObjectID>'
      '<BrowseFlag>BrowseDirectChildren</BrowseFlag></u:Browse></s:Body></s:Envelope>',
    );
    final xml = XmlDocument.parse(
      await (await request.close()).transform(utf8.decoder).join(),
    );
    final list = XmlDocument.parse(
      xml.findAllElements('Result').single.innerText,
    );
    final audio = Uri.parse(list.findAllElements('res').single.innerText);
    final get = await client.getUrl(audio);
    get.headers.set('Range', 'bytes=4-6');
    final response = await get.close();
    expect(response.statusCode, 206);
    expect(await response.transform(utf8.decoder).join(), '123');
    await db.delete('history', where: 'id = ?', whereArgs: ['sample']);
    version++;
    container.invalidate(dlnaDownloadsProvider);
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (container.read(dlnaProvider).count == 0) break;
    }
    expect(container.read(dlnaProvider).count, 0);
    final removed = await (await client.getUrl(audio)).close();
    expect(removed.statusCode, 404);
    await removed.drain<void>();
    await tester.tap(find.text('DLNA / UPnP media server'));
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (container.read(dlnaProvider).phase == DlnaPhase.off) break;
    }
    expect(container.read(dlnaProvider).phase, DlnaPhase.off);
    await expectLater(
      Socket.connect(local, location.port),
      throwsA(isA<SocketException>()),
    );
  });
}
