import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/services/app_actions.dart';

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

  test('runs known actions and refuses the rest', () async {
    final ran = <AppAction>[];
    final spoken = <(String, Map<String, dynamic>)>[];
    await AppActionService().initialize(
      onAction: (action) async {
        ran.add(action);
        if (action == AppAction.loved) throw StateError('no songs');
        return true;
      },
      onPlay: (query, extras) async => spoken.add((query, extras)),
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
