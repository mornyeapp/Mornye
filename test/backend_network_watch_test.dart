import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/backend_network_watch.dart';

void main() {
  test('only a changed network drops the backend connections', () async {
    var cleanups = 0;
    final watch = BackendNetworkWatch(
      cleanup: () async {
        cleanups++;
        throw StateError('Backend is not running');
      },
    );
    watch.note([ConnectivityResult.wifi]);
    watch.note([ConnectivityResult.wifi]);
    expect(cleanups, 0);
    watch.note([ConnectivityResult.mobile]);
    await pumpEventQueue();
    expect(cleanups, 1);
  });
}
