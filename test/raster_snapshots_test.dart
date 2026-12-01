import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/raster_snapshots.dart';

const _surface = MethodChannel('com.zarz.mornye/surface');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;

  Future<void> start(Object? Function(MethodCall call) answer) {
    messenger.setMockMethodCallHandler(_surface, (call) async => answer(call));
    return RasterSnapshots.start();
  }

  Future<void> display(bool displayed) => messenger.handlePlatformMessage(
    _surface.name,
    _surface.codec.encodeMethodCall(MethodCall('displayed', displayed)),
    (_) {},
  );

  setUp(() {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_surface, null);
    RasterSnapshots.debugReset();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  test('allows snapshots until it follows a surface', () {
    expect(RasterSnapshots.ready, isTrue);
  });

  test('takes the shown state the platform reports at start', () async {
    await start((_) => false);
    expect(RasterSnapshots.ready, isFalse);

    RasterSnapshots.debugReset();
    await start((_) => true);
    expect(RasterSnapshots.ready, isTrue);
  });

  test(
    'opens once a frame shows on the surface, and closes without one',
    () async {
      await start((_) => false);
      final changes = <bool>[];
      void listener() => changes.add(RasterSnapshots.ready);
      RasterSnapshots.readiness.addListener(listener);
      addTearDown(() => RasterSnapshots.readiness.removeListener(listener));

      await display(true);
      expect(RasterSnapshots.ready, isTrue);
      await display(false);
      expect(RasterSnapshots.ready, isFalse);
      expect(changes, [true, false]);
    },
  );

  test('closes while the app is hidden, even with a surface', () async {
    await start((_) => true);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
      expect(RasterSnapshots.ready, isFalse, reason: '$state');
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(RasterSnapshots.ready, isTrue, reason: '$state');
    }
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(RasterSnapshots.ready, isTrue);
  });

  test('a resume waits for a frame on the new surface', () async {
    await start((_) => true);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await display(false);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(RasterSnapshots.ready, isFalse);
    await display(true);
    expect(RasterSnapshots.ready, isTrue);
  });

  test('a platform without the channel allows snapshots', () async {
    await RasterSnapshots.start();
    expect(RasterSnapshots.ready, isTrue);

    RasterSnapshots.debugReset();
    await start((_) => throw PlatformException(code: 'error'));
    expect(RasterSnapshots.ready, isTrue);
  });
}
