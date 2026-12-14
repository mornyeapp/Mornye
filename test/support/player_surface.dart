import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/raster_snapshots.dart';

const _surface = MethodChannel('com.zarz.mornye/surface');

Future<void> startPlayerSurface({required bool displayed}) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_surface, (_) async => displayed);
  addTearDown(() {
    messenger.setMockMethodCallHandler(_surface, null);
    RasterSnapshots.debugReset();
  });
  await RasterSnapshots.start();
}

Future<void> displayPlayerSurface(bool displayed) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          _surface.name,
          _surface.codec.encodeMethodCall(MethodCall('displayed', displayed)),
          (_) {},
        );
