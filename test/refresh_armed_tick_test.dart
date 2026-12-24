import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart' show debugAndroidTvOverride;
import 'package:mornye/widgets/app_refresh_indicator.dart';

const _list = Key('list');

void main() {
  late int refreshes;
  late List<Object?> played;

  setUp(() {
    refreshes = 0;
    played = [];
  });
  tearDown(() => debugAndroidTvOverride = null);

  Future<void> pumpPage(
    WidgetTester tester, {
    bool mornye = false,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') played.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: AppRefreshIndicator(
            onRefresh: () async {
              refreshes++;
              await Future<void>.delayed(const Duration(milliseconds: 300));
            },
            child: ListView.builder(
              key: _list,
              itemCount: 40,
              itemBuilder: (_, i) =>
                  SizedBox(height: 80, child: Text('row $i')),
            ),
          ),
        ),
      ),
    );
  }

  /// Pulls the list down [steps] times 4 px, a frame each, and lets go.
  /// Returns the step on which the first tick played, if one did.
  Future<int?> pull(WidgetTester tester, int steps) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_list)),
    );
    int? tickedAt;
    for (var i = 1; i <= steps; i++) {
      await gesture.moveBy(const Offset(0, 4));
      await tester.pump(const Duration(milliseconds: 16));
      if (tickedAt == null && played.isNotEmpty) tickedAt = i;
    }
    await gesture.up();
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    return tickedAt;
  }

  testWidgets('Material: the tick plays where letting go refreshes', (
    tester,
  ) async {
    await pumpPage(tester);
    final at = await pull(tester, 80);
    expect(at, isNotNull);
    expect(played, ['HapticFeedbackType.lightImpact']);
    expect(refreshes, 1);

    // Let go on the step the tick played: it refreshes, with no second
    // tick on the release.
    played.clear();
    await pumpPage(tester);
    await pull(tester, at!);
    expect(refreshes, 2);
    expect(played, ['HapticFeedbackType.lightImpact']);

    // One step short: no tick and no refresh, as before.
    played.clear();
    await pumpPage(tester);
    await pull(tester, at - 1);
    expect(played, isEmpty);
    expect(refreshes, 2);
  });

  testWidgets('Material: pushed back after the tick, letting go neither '
      'refreshes nor ticks again', (tester) async {
    await pumpPage(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_list)),
    );
    Future<void> move(double dy, int steps) async {
      for (var i = 0; i < steps; i++) {
        await gesture.moveBy(Offset(0, dy));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await move(4, 80);
    expect(played, hasLength(1));
    await move(-4, 80);
    await gesture.up();
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(refreshes, 0);
    expect(played, hasLength(1));
  });

  // Reduced motion keeps the plain indicator, which reports no armed state.
  for (final (name, mornye, tv, still) in [
    ('Mornye', true, false, false),
    ('TV', false, true, false),
    ('Material with reduced motion', false, false, true),
  ]) {
    testWidgets('$name refreshes with no tick', (tester) async {
      debugAndroidTvOverride = tv;
      await pumpPage(tester, mornye: mornye, still: still);
      await pull(tester, 80);
      expect(refreshes, 1);
      expect(played, isEmpty);
    });
  }
}
