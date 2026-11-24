import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/screens/track_metadata_screen.dart';

void main() {
  test('a song is offered its own format only when it can be lowered', () {
    expect(
      trackConversionTargetFormats(
        sourceFormat: 'FLAC',
        sourceBitDepth: 16,
        sourceSampleRate: 44100,
      ),
      ['ALAC', 'WAV', 'AIFF', 'AAC', 'MP3', 'Opus'],
    );
    expect(
      trackConversionTargetFormats(
        sourceFormat: 'FLAC',
        sourceBitDepth: 24,
        sourceSampleRate: 44100,
      ),
      contains('FLAC'),
    );
    expect(
      trackConversionTargetFormats(
        sourceFormat: 'FLAC',
        sourceBitDepth: 16,
        sourceSampleRate: 96000,
      ),
      contains('FLAC'),
    );
    // An unknown quality keeps every choice, as the sheet offers every cap.
    expect(trackConversionTargetFormats(sourceFormat: 'WAV'), contains('WAV'));
    expect(trackConversionTargetFormats(sourceFormat: 'MP3'), ['AAC', 'Opus']);
  });
}
