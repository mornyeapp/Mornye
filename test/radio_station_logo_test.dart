import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';

void main() {
  // Every tile waits for this answer; one that never came left the name in
  // the place of a logo that had loaded.
  testWidgets('a logo lookup ends and can be asked again', (tester) async {
    const url = 'https://logos.example.com/none.png';
    Future<bool> ends() => RadioLogos.resolve(url)
        .then((look) => look == null)
        .timeout(const Duration(seconds: 5), onTimeout: () => false);

    expect(await tester.runAsync(ends), isTrue);
    expect(await tester.runAsync(ends), isTrue);
  });
}
