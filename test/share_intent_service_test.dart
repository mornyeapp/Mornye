import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/share_intent_service.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

SharedMediaFile _text(String text) =>
    SharedMediaFile(path: text, type: SharedMediaType.text);

void main() {
  final service = ShareIntentService();
  late List<String> texts;
  late List<String> urls;
  late List<StreamSubscription<String>> subscriptions;

  setUp(() {
    texts = [];
    urls = [];
    subscriptions = [
      service.sharedTextStream.listen(texts.add),
      service.sharedUrlStream.listen(urls.add),
    ];
  });

  tearDown(() async {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    service.consumePendingUrl();
    service.consumePendingText();
  });

  test('text without a link is offered as one search line', () async {
    service.handleSharedMedia([_text('  Blue Song\n Example   Artist ')]);
    await pumpEventQueue();
    expect(texts, ['Blue Song Example Artist']);
    expect(urls, isEmpty);
    expect(service.consumePendingText(), isNull);
  });

  test('text that started the app waits for the shell', () async {
    service.handleSharedMedia([_text('Blue Song')], isInitial: true);
    expect(service.consumePendingText(), 'Blue Song');
    expect(service.consumePendingText(), isNull);
  });

  test('a link in the text is opened, not searched for', () async {
    service.handleSharedMedia([
      _text('Blue Song by Example Artist https://example.com/song/1.'),
    ]);
    await pumpEventQueue();
    expect(urls, ['https://example.com/song/1']);
    expect(texts, isEmpty);
  });

  test('app links, blank text and other files are not searched for', () async {
    service
      ..handleSharedMedia([_text('mornye://search?q=blue')])
      ..handleSharedMedia([_text(' \n ')])
      ..handleSharedMedia([
        SharedMediaFile(path: '/files/photo.jpg', type: SharedMediaType.image),
      ]);
    await pumpEventQueue();
    expect(texts, isEmpty);
    expect(urls, isEmpty);
  });

  test('a long text is cut to a searchable length', () async {
    service.handleSharedMedia([_text('word ' * 200)]);
    await pumpEventQueue();
    expect(texts.single.length, lessThanOrEqualTo(200));
  });
}
