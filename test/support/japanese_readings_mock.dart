import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void mockJapaneseReadings(
  Map<String, Object?> Function(List<String> lines)? read,
) {
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  if (read == null) {
    messenger.setMockMethodCallHandler(channel, null);
    return;
  }
  messenger.setMockMethodCallHandler(channel, (call) async {
    final arguments = call.arguments;
    if (call.method != 'runNativeDataJob' ||
        arguments is! Map ||
        arguments['operation'] != 'japanese_readings') {
      throw MissingPluginException();
    }
    final request = jsonDecode(arguments['request_json'] as String) as Map;
    expect(request['operation'], 'japanese_readings');
    expect(request['cache_directory'], isNotEmpty);
    return jsonEncode(read((request['lines'] as List).cast<String>()));
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}
