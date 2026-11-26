import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/custom_font_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('native font validation', () {
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Directory directory;
    late Uint8List font;
    late CustomFontService service;
    late List<Uint8List> loaded;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('font-worker-');
      font = await File('assets/fonts/InterVariable.ttf').readAsBytes();
      loaded = [];
      service = CustomFontService(
        directory: () async => directory,
        loadFont: (_, bytes) async => loaded.add(bytes),
      );
    });
    tearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    });

    test('registration and storage use the verified snapshot', () async {
      final id = sha256.convert(font).toString();
      final source = Uint8List.fromList(font);
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'runNativeDataJob');
        final args = call.arguments as Map<Object?, Object?>;
        expect(jsonDecode(args['request_json'] as String), {
          'operation': 'validate_custom_font',
        });
        expect(args['bytes'], orderedEquals(font));
        calls++;
        return {'sha256': id};
      });
      final imported = service.import(source);
      source[0] ^= 0xff;
      expect(await imported, id);
      expect(loaded.single, orderedEquals(font));
      final stored = File('${directory.path}/$id.font');
      expect(await stored.readAsBytes(), orderedEquals(font));
      expect(await service.restore(id), 'ImportedFont_$id');
      expect(calls, 2);
      expect(loaded, hasLength(1));
      final file = await stored.open(mode: FileMode.append);
      try {
        await file.truncate(CustomFontService.maxBytes + 1);
      } finally {
        await file.close();
      }
      expect(await service.restore(id), isNull);
      expect(calls, 2);
    });

    test(
      'concurrent imports publish one complete copy and register once',
      () async {
        final id = sha256.convert(font).toString();
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => {'sha256': id},
        );
        final bothReady = Completer<void>();
        var writers = 0;
        service = CustomFontService(
          directory: () async {
            if (++writers == 2) bothReady.complete();
            await bothReady.future;
            return directory;
          },
          loadFont: (_, bytes) async => loaded.add(bytes),
        );
        expect(
          await Future.wait([service.import(font), service.import(font)]),
          [id, id],
        );
        expect(loaded, hasLength(1));
        final stored = (await directory.list().toList()).single as File;
        expect(stored.path, '${directory.path}/$id.font');
        expect(await stored.readAsBytes(), orderedEquals(font));
      },
    );

    test(
      'size bounds, native rejection and worker errors keep their meaning',
      () async {
        var calls = 0;
        Object? response;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls++;
          if (response == null) throw PlatformException(code: 'FAILED');
          return response;
        });
        for (final length in [11, CustomFontService.maxBytes + 1]) {
          await expectLater(
            service.import(Uint8List(length)),
            throwsFormatException,
          );
        }
        expect(calls, 0);
        response = {'invalid': 'Truncated font table'};
        await expectLater(
          service.import(font),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              'Truncated font table',
            ),
          ),
        );
        response = {'sha256': 'BAD'};
        await expectLater(service.import(font), throwsFormatException);
        response = null;
        await expectLater(
          service.import(font),
          throwsA(isA<PlatformException>()),
        );
        expect(loaded, isEmpty);
      },
    );
  });

  test(
    'import persists a private copy, restores after restart, rejects damage',
    () async {
      final directory = await Directory.systemTemp.createTemp('font-import-');
      addTearDown(() => directory.delete(recursive: true));
      final bytes = await File('assets/fonts/InterVariable.ttf').readAsBytes();
      var loads = 0;
      CustomFontService service() => CustomFontService(
        directory: () async => directory,
        loadFont: (_, data) async {
          loads++;
          expect(data, bytes);
        },
      );
      final importer = service();
      final id = await importer.import(bytes);
      expect(await importer.restore(id), 'ImportedFont_$id');
      expect(loads, 1);
      expect(await service().restore(id), 'ImportedFont_$id');
      expect(loads, 2);
      await File('${directory.path}/$id.font').writeAsBytes([1, 2]);
      expect(await service().restore(id), isNull);
      expect(await service().restore('../outside'), isNull);
      expect(
        () => CustomFontService.validate(Uint8List(12)),
        throwsFormatException,
      );
      expect(
        () => CustomFontService.validate(bytes.sublist(0, 32)),
        throwsFormatException,
      );
    },
  );

  test(
    'restore validates and hashes a large font off the UI isolate',
    () async {
      final directory = await Directory.systemTemp.createTemp('font-restore-');
      addTearDown(() => directory.delete(recursive: true));
      final font = await File('assets/fonts/InterVariable.ttf').readAsBytes();
      // Trailing bytes keep the table directory valid.
      final bytes = Uint8List(CustomFontService.maxBytes)..setAll(0, font);
      final hashing = Stopwatch()..start();
      final id = sha256.convert(bytes).toString();
      hashing.stop();
      await File('${directory.path}/$id.font').writeAsBytes(bytes);
      final service = CustomFontService(
        directory: () async => directory,
        loadFont: (_, data) async => expect(data.length, bytes.length),
      );

      var longestStall = Duration.zero;
      final ticks = Stopwatch()..start();
      final timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
        if (ticks.elapsed > longestStall) longestStall = ticks.elapsed;
        ticks.reset();
      });
      addTearDown(timer.cancel);
      expect(await service.restore(id), 'ImportedFont_$id');
      // A tick after the last stall records it.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      timer.cancel();

      // On the UI isolate the stall was the whole hash (110 of 123 ms here).
      expect(longestStall * 3, lessThan(hashing.elapsed));
    },
  );

  test('font choice survives bootstrap, export and reset', () async {
    SharedPreferences.setMockInitialValues({kUseSystemFontKey: true});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(themeProvider.notifier);
    await notifier.setCustomFont('selected-font', 'My font.ttf');
    final prefs = await SharedPreferences.getInstance();
    final theme = loadBootstrapThemeSettings(prefs);
    expect(theme.customFontId, 'selected-font');
    expect(theme.customFontName, 'My font.ttf');
    expect(ThemeSettings.fromJson(theme.toJson()), theme);
    await notifier.setCustomFont('', '');
    expect(loadBootstrapThemeSettings(prefs).customFontId, isEmpty);
    expect(loadBootstrapThemeSettings(prefs).useSystemFont, isTrue);
  });

  testWidgets(
    'custom typography survives Mornye local surface reconstruction',
    (tester) async {
      final theme = MornyeTheme.build(
        Brightness.dark,
        fontFamily: 'ImportedFont_test',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) {
              final surface = MornyeTheme.fromContext(
                context,
                chromeSurface: Colors.red,
              );
              expect(
                surface.textTheme.bodyLarge!.fontFamily,
                'ImportedFont_test',
              );
              expect(
                surface.textTheme.headlineSmall!.fontFamily,
                'ImportedFont_test',
              );
              return const SizedBox();
            },
          ),
        ),
      );
      expect(
        AppTheme.light(
          fontFamily: 'ImportedFont_test',
        ).textTheme.bodyMedium!.fontFamily,
        'ImportedFont_test',
      );
      expect(
        AppTheme.dark(
          fontFamily: 'ImportedFont_test',
        ).textTheme.bodyMedium!.fontFamily,
        'ImportedFont_test',
      );
      expect(
        MornyeTheme.build(Brightness.dark).textTheme.bodyLarge!.fontFamily,
        isNot('ImportedFont_test'),
      );
    },
  );
}
