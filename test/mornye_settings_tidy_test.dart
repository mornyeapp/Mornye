import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/screens/settings/donate_page.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/metadata_editor_fields.dart';
import 'package:mornye/widgets/metadata_text_field.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_metadata_row.dart';
import 'package:mornye/widgets/settings_group.dart';

class _OfflineConfig extends AppRemoteConfigService {
  @override
  Future<RemoteConfigSnapshot?> readCachedConfig() async => null;

  @override
  Future<RemoteConfigSnapshot?> fetchConfigSnapshot({String? locale}) async =>
      null;
}

void main() {
  setUp(() => debugDesktopPlatformOverride = false);
  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> pump(WidgetTester tester, Widget child, {bool mornye = true}) {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      ),
    );
  }

  Widget page(List<Widget> children) =>
      Scaffold(body: Column(children: children));

  testWidgets('a note is plain text on the edge of the rows above it', (
    tester,
  ) async {
    await pump(
      tester,
      page([
        SettingsGroup(
          children: [SettingsItem(title: 'A row', onTap: () {})],
        ),
        const SettingsInfoCard(glass: true, message: 'About this group'),
      ]),
    );
    expect(find.byType(MornyeGlassPanel), findsNothing);
    expect(
      tester.getTopLeft(find.text('About this group')).dx,
      tester.getTopLeft(find.text('A row')).dx,
    );
    final colors = Theme.of(tester.element(find.text('A row'))).colorScheme;
    expect(
      tester.widget<Text>(find.text('About this group')).style?.color,
      colors.onSurfaceVariant,
    );
  });

  testWidgets('a warning is a group with only its glyph in color', (
    tester,
  ) async {
    await pump(
      tester,
      page([
        const SettingsInfoCard(
          tone: SettingsInfoTone.warning,
          icon: Icons.info_outline,
          message: 'Mind this',
        ),
      ]),
    );
    expect(
      find.ancestor(
        of: find.text('Mind this'),
        matching: find.byType(SettingsGroup),
      ),
      findsOneWidget,
    );
    final context = tester.element(find.text('Mind this'));
    expect(
      tester.widget<Icon>(find.byType(Icon)).color,
      MornyeTheme.warningColor(context),
    );
  });

  testWidgets('a group draws no line under its last row', (tester) async {
    await pump(
      tester,
      page([
        SettingsGroup(
          children: [
            const SettingsCustomRow(child: Text('Custom')),
            // Left at its default, which asks for a line.
            SettingsSwitchItem(title: 'Switch', value: true, onChanged: (_) {}),
          ],
        ),
      ]),
    );
    final line = find.byType(Divider);
    expect(line, findsOneWidget);
    expect(
      tester.getTopLeft(line).dy,
      lessThan(tester.getTopLeft(find.text('Switch')).dy),
    );
  });

  testWidgets('a hand-built row adds no line in Material', (tester) async {
    await pump(
      tester,
      page([const SettingsCustomRow(child: Text('Custom'))]),
      mornye: false,
    );
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('Donate lists its links as one group of settings rows', (
    tester,
  ) async {
    await pump(tester, DonatePage(remoteConfigService: _OfflineConfig()));
    await tester.pumpAndSettle();
    expect(find.byType(AppContentCard), findsNothing);
    final methods = DonateConfig.fallback().methods;
    final group = find.ancestor(
      of: find.text(methods.first.title),
      matching: find.byType(SettingsGroup),
    );
    expect(group, findsOneWidget);
    expect(
      find.descendant(of: group, matching: find.byType(Divider)),
      findsNWidgets(methods.length - 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long value goes under its label, a short one beside it', (
    tester,
  ) async {
    final long = List.filled(12, 'folder').join('/');
    await pump(
      tester,
      page([
        MornyeFactSection(
          title: 'File',
          rows: [
            const MornyeMetadataRow(label: 'Format', value: 'FLAC'),
            MornyeMetadataRow(label: 'Path', value: long, showDivider: false),
          ],
        ),
      ]),
    );
    expect(
      tester.getCenter(find.text('FLAC')).dy,
      tester.getCenter(find.text('Format')).dy,
    );
    expect(
      tester.getTopLeft(find.text(long)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Path')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the fields of a section share its edge and end in no line', (
    tester,
  ) async {
    final controllers = [TextEditingController(), TextEditingController()];
    addTearDown(() {
      for (final controller in controllers) {
        controller.dispose();
      }
    });
    await pump(
      tester,
      Builder(
        builder: (context) {
          final colors = Theme.of(context).colorScheme;
          return page([
            MetadataEditorSectionCard(
              colorScheme: colors,
              icon: Icons.lyrics_outlined,
              title: 'Words',
              children: [
                MetadataTextField(colors, 'Writer', controllers.first),
                MetadataTextField(
                  colors,
                  'Words',
                  controllers.last,
                  mornyeLabel: false,
                ),
              ],
            ),
          ]);
        },
      ),
    );
    // The section's title alone names the last field.
    expect(find.text('Words'), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Writer')).dx,
      tester.getTopLeft(find.byType(Icon)).dx,
    );
  });
}
