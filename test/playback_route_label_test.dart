import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/playback_route_label.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const castChannel = MethodChannel('route-label-cast-test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late StreamController<Object?> castEvents;
  late StreamController<String?> names;
  late CastOutput output;

  setUp(() {
    castEvents = StreamController<Object?>.broadcast(sync: true);
    names = StreamController<String?>();
    messenger.setMockMethodCallHandler(
      castChannel,
      (call) async => call.method == 'state' ? {'connected': false} : null,
    );
    output = CastOutput(channel: castChannel, events: castEvents.stream);
  });
  tearDown(() async {
    output.dispose();
    await castEvents.close();
    await names.close();
    messenger.setMockMethodCallHandler(castChannel, null);
  });

  Widget host({bool mornye = false}) => ProviderScope(
    overrides: [wirelessOutputNameProvider.overrideWith((ref) => names.stream)],
    child: MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.light) : null,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 200,
            child: PlaybackRouteLabel(
              color: const Color(0xff123456),
              output: output,
              idle: const Text('From the server'),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('names the wireless speaker and gives the row back after it', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await tester.pump();
    expect(find.text('From the server'), findsOneWidget);
    expect(find.byKey(const ValueKey('playback-route')), findsNothing);

    names.add('Kitchen speaker');
    await tester.pump();
    await tester.pump();
    expect(find.text('Playing on Kitchen speaker'), findsOneWidget);
    // Material lets the old line fade out in place first.
    expect(find.text('From the server'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('From the server'), findsNothing);
    expect(
      tester.widget<Text>(find.text('Playing on Kitchen speaker')).style?.color,
      const Color(0xff123456),
    );

    names.add(null);
    await tester.pump();
    await tester.pump();
    expect(find.text('From the server'), findsOneWidget);
    expect(find.byKey(const ValueKey('playback-route')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('playback-route')), findsNothing);
  });

  testWidgets('a Mornye label swaps at once', (tester) async {
    await tester.pumpWidget(host(mornye: true));
    await tester.pump();
    names.add('Kitchen speaker');
    await tester.pump();
    await tester.pump();
    expect(find.text('Playing on Kitchen speaker'), findsOneWidget);
    expect(find.text('From the server'), findsNothing);

    names.add(null);
    await tester.pump();
    await tester.pump();
    expect(find.text('From the server'), findsOneWidget);
    expect(find.byKey(const ValueKey('playback-route')), findsNothing);
  });

  testWidgets('a receiver comes before the paired speaker', (tester) async {
    // The player service starts the session in the app.
    await output.initialize();
    await tester.pumpWidget(host());
    names.add('Kitchen speaker');
    await tester.pump();
    await tester.pump();

    castEvents.add({'connected': true, 'deviceName': 'Living room TV'});
    await tester.pump();
    expect(find.text('Playing on Living room TV'), findsOneWidget);
    expect(find.byIcon(Icons.cast_connected), findsOneWidget);

    castEvents.add({'connected': false});
    await tester.pump();
    expect(find.text('Playing on Kitchen speaker'), findsOneWidget);
    expect(find.byIcon(Icons.cast_connected), findsNothing);
  });

  testWidgets('a long name is cut short inside the row', (tester) async {
    await tester.pumpWidget(host());
    names.add('A speaker with a very long name that someone typed in full');
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(const ValueKey('playback-route'))).width,
      lessThanOrEqualTo(200),
    );
  });
}
