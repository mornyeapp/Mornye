import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/avplayer_formats.dart';
import 'package:mornye/services/cast_playback_deck.dart';
import 'package:mornye/services/network_storage_service.dart';

void main() {
  test('an .m4b book file is MP4 audio to the network proxy and to cast', () {
    expect(networkContentType('Chapter 1.m4b'), 'audio/mp4');
    expect(CastPlaybackDeck.mimeType('m4b'), 'audio/mp4');
  });

  test('AVPlayer opens .m4b without a copy', () {
    expect(avPlayerFormat(name: '/books/Novel.m4b'), isNull);
  });
}
