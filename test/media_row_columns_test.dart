import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/radio/radio_common.dart';

void main() {
  for (final across in [true, false]) {
    testWidgets(
      'scrolling keeps mounted media rows, resizing reflows them (across: $across)',
      (tester) async {
        final desktop = switch (defaultTargetPlatform) {
          TargetPlatform.macOS ||
          TargetPlatform.linux ||
          TargetPlatform.windows => true,
          _ => false,
        };
        debugDesktopPlatformOverride = desktop;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(desktop ? 1000 : 412, 720);
        addTearDown(tester.view.reset);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        var builds = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: CustomScrollView(
                controller: scroll,
                slivers: [
                  MediaRowColumns(
                    count: 40,
                    across: across,
                    itemBuilder: (context, index) {
                      if (index >= 2 && index < 10) builds++;
                      return SizedBox(height: 60, child: Text('Song $index'));
                    },
                  ),
                ],
              ),
            ),
          ),
        );
        double left(int index) =>
            tester.getTopLeft(find.text('Song $index')).dx;
        bool split() => left(across ? 3 : 22) > left(2);
        if (desktop) expect(split(), isTrue);
        final first = tester.getTopLeft(find.text('Song 2'));
        final before = builds;
        expect(before, 8);
        for (var i = 1; i <= 12; i++) {
          scroll.jumpTo(i * 8);
          await tester.pump(const Duration(milliseconds: 8));
        }
        expect(tester.getTopLeft(find.text('Song 2')).dy, first.dy - 96);
        expect(builds - before, 0);
        tester.view.physicalSize = Size(desktop ? 800 : 1000, 720);
        await tester.pump();
        if (desktop) {
          expect(left(2), left(3));
          expect(
            tester.getTopLeft(find.text('Song 3')).dy,
            tester.getTopLeft(find.text('Song 2')).dy + 60,
          );
        } else {
          expect(split(), isTrue);
        }
      },
      variant: TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      }),
    );
  }
}
