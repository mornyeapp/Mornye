import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/services/app_actions.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/platform_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/app_actions');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> sent;

  setUp(() {
    sent = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<Object?> ask(String method, [Object? arguments]) async {
    final reply = await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, arguments)),
      (_) {},
    );
    return channel.codec.decodeEnvelope(reply!);
  }

  test('opens a result of the system search by its id', () async {
    final opened = <String>[];
    Future<void> start(Future<bool> Function(String id)? onOpen) =>
        AppActionService().initialize(
          onAction: (_) async => true,
          onPlay: (_, _) async => true,
          onOpen: onOpen,
        );
    await start((id) async {
      opened.add(id);
      return true;
    });
    expect(await ask('open', 'song-1'), isTrue);
    expect(opened, ['song-1']);
    await start(null);
    expect(await ask('open', 'song-1'), isFalse);
  });

  test('opens the page a system notification is about', () async {
    final opened = <NotificationPage>[];
    await AppActionService().initialize(
      onAction: (_) async => true,
      onPlay: (_, _) async => true,
      onPage: (link) async {
        opened.add(link.page);
        return true;
      },
    );
    expect(await ask('page', 'downloads'), isTrue);
    expect(await ask('page', 'elsewhere'), isFalse);
    expect(opened, [NotificationPage.downloads]);
  });

  test('runs known actions and refuses the rest', () async {
    final ran = <AppAction>[];
    final spoken = <(String, Map<String, dynamic>)>[];
    final searched = <String>[];
    await AppActionService().initialize(
      onAction: (action) async {
        ran.add(action);
        if (action == AppAction.loved) throw StateError('no songs');
        return true;
      },
      onPlay: (query, extras) async {
        spoken.add((query, extras));
        return query != 'Unknown';
      },
      onSearch: searched.add,
    );
    expect(sent.single.method, 'ready');

    expect(await ask('run', 'shuffle'), isTrue);
    expect(await ask('run', 'loved'), isFalse);
    expect(await ask('run', 'delete'), isFalse);
    expect(await ask('run'), isFalse);
    expect(ran, [AppAction.shuffle, AppAction.loved]);

    expect(
      await ask('play', {
        'query': 'Blue',
        'extras': {'kind': 'album'},
      }),
      isTrue,
    );
    expect(await ask('play'), isTrue);
    expect(spoken.first.$1, 'Blue');
    expect(spoken.first.$2, {'kind': 'album'});
    expect(spoken.last.$1, isEmpty);
    expect(await ask('play', {'query': 'Unknown'}), isFalse);

    expect(await ask('search', 'Blue moon'), isTrue);
    expect(searched, ['Blue moon']);
  });

  test('answers an assistant before and after the pages are up', () async {
    final asked = <(String, Map<String, dynamic>)>[];
    final service = AppActionService();
    await service.answerAssistant((query, extras) async {
      asked.add((query, extras));
      if (query == 'Broken') throw StateError('no player');
      return query == 'Unknown' ? null : (title: query, artist: 'Artist');
    });
    expect(sent.single.method, 'playerReady');

    const blue = {
      'query': 'Blue',
      'extras': {'kind': 'album'},
    };
    const playing = {'title': 'Blue', 'artist': 'Artist'};
    expect(await ask('ask', blue), playing);
    expect(asked.single.$1, 'Blue');
    expect(asked.single.$2, {'kind': 'album'});
    expect(await ask('ask', {'query': 'Unknown'}), isNull);
    expect(await ask('ask', {'query': 'Broken'}), isNull);
    expect(await ask('run', 'shuffle'), isFalse, reason: 'no pages yet');

    await service.initialize(
      onAction: (_) async => true,
      onPlay: (_, _) async => true,
    );
    expect(await ask('ask', blue), playing);
    expect(await ask('run', 'shuffle'), isTrue);

    // A player that got ready late leaves the pages' requests alone.
    await service.answerAssistant((_, _) async => null);
    expect(await ask('run', 'shuffle'), isTrue);
    expect(await ask('ask', blue), isNull);
  });

  test('controls downloads, stops work and goes on with a song', () async {
    final controls = <DownloadControl>[];
    final songs = <(String, String, Duration)>[];
    final service = AppActionService();
    await service.initialize(
      onAction: (_) async => true,
      onPlay: (_, _) async => true,
      onContinue: (title, artist, position) async =>
          songs.add((title, artist, position)),
    );
    expect(await ask('downloads', 'pause'), isFalse, reason: 'no queue yet');
    service.onDownloads = (control) {
      controls.add(control);
      return control != DownloadControl.resume;
    };
    expect(await ask('downloads', 'pause'), isTrue);
    expect(await ask('downloads', 'resume'), isFalse);
    expect(await ask('downloads', 'erase'), isFalse);
    expect(controls, [DownloadControl.pause, DownloadControl.resume]);

    expect(
      await ask('continue', {
        'title': 'Song',
        'artist': 'Artist',
        'position': 61000,
      }),
      isTrue,
    );
    expect(songs, [('Song', 'Artist', const Duration(seconds: 61))]);

    const backend = MethodChannel('com.zarz.mornye/backend');
    messenger.setMockMethodCallHandler(backend, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
    var stopped = 0;
    await PlatformBridge.startBackgroundWork(
      'batch_1',
      title: 'Work',
      onCancel: () => stopped++,
    );
    expect(await ask('cancelWork', 'batch_2'), isFalse);
    expect(await ask('cancelWork', 'batch_1'), isTrue);
    expect(await ask('cancelWork', 'batch_1'), isFalse);
    expect(stopped, 1);
  });

  test('sends the titles once per language', () async {
    final service = AppActionService();
    await service.setTitles(AppLocalizationsEn());
    await service.setTitles(AppLocalizationsEn());
    expect(sent.single.method, 'titles');
    expect((sent.single.arguments as Map).keys, [
      'shuffle',
      'loved',
      'recognize',
      'search',
    ]);
  });
}
