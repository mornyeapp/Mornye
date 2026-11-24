import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/screens/queue_tab.dart';

void main() {
  test('download time left never reads 60 seconds in a minute', () {
    expect(formatDownloadEtaSeconds(12.4), '~12s');
    expect(formatDownloadEtaSeconds(59.6), '~1m00s');
    expect(formatDownloadEtaSeconds(65), '~1m05s');
    expect(formatDownloadEtaSeconds(119.6), '~2m00s');
    expect(formatDownloadEtaSeconds(3599.7), '~60m00s');
  });
}
