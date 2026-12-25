import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_files.dart';

import 'support/preview_ink.dart';

LinkDevicesPreview _link({
  bool paired = true,
  bool connected = true,
  bool phone = false,
  bool gets = true,
  bool shares = true,
}) => LinkDevicesPreview(
  paired: paired,
  connected: connected,
  otherIsPhone: phone,
  phoneGets: gets,
  otherGets: shares,
);

/// The devices drawing in each state it rests in, as its page places it.
final _drawings = <String, Widget>{
  for (final (name, drawing) in [
    ('not paired', _link(paired: false, connected: false)),
    ('paired', _link(connected: false)),
    ('connected', _link()),
    ('connected, nothing shared', _link(gets: false, shares: false)),
    ('connected to a phone', _link(phone: true)),
  ])
    'devices $name': SettingsPreviewRow(
      height: LinkDevicesPreview.height,
      child: drawing,
    ),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The drawings' text and icons in the app's own fonts, as a phone shows.
  setUpAll(() async {
    for (final (family, asset) in [
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  for (final width in [360.0, 412.0]) {
    for (final MapEntry(key: name, value: drawing) in _drawings.entries) {
      testWidgets('$name fits its box at $width dp', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListView(
                children: [
                  SettingsGroup(children: [drawing]),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ink = await previewInk(tester, find.byType(SettingsPreviewRow));
        expectPreviewFits(ink, reason: name);
      });
    }
  }
}
