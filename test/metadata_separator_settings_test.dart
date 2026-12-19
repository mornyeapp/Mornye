import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/metadata_separator_settings_page.dart';
import 'package:mornye/screens/settings/metadata_settings_page.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/fixed_settings.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final mornye in [false, true]) {
    testWidgets(
      'download comment and genre switches are independent ($mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(900, 2000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final container = ProviderContainer(
          overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(extensions: [if (mornye) const MornyeTheme()]),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const MetadataSettingsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final label in ['Comment', 'Genre', 'Comment']) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
        expect(container.read(settingsProvider).excludedDownloadTags, [
          'genre',
        ]);
        expect(container.read(settingsProvider).embedMetadata, isTrue);
      },
    );

    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      testWidgets(
        'separator preview, save, cancel and reset ($mornye, $size)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final container = ProviderContainer(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData(extensions: [if (mornye) const MornyeTheme()]),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const MetadataSeparatorSettingsPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (!mornye && size.width < 600) {
            // A Material phone's intro is the quiet note colour.
            final intro = tester.widget<Text>(
              find.text(
                lookupAppLocalizations(
                  const Locale('en'),
                ).metadataSeparatorsDescription,
              ),
            );
            expect(
              intro.style?.color,
              Theme.of(
                tester.element(find.byType(MetadataSeparatorSettingsPage)),
              ).colorScheme.onSurfaceVariant,
            );
          }
          Future<void> tap(String text) async {
            final target = find.text(text).last;
            await tester.ensureVisible(target);
            await tester.pumpAndSettle();
            await tester.tap(target);
            await tester.pumpAndSettle();
          }

          await tap('Artist');
          expect(find.byType(AppSheetHandle).hitTestable(), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(AppBottomSheet),
              matching: find.byType(SettingsGroup),
            ),
            findsOneWidget,
          );
          await tap('Semicolon (;)');
          expect(find.text('Artist A; Artist B'), findsOneWidget);
          // Every choice row keeps a mark slot; only the picked one is on.
          final marks = tester
              .widgetList<SettingsChoiceMark>(find.byType(SettingsChoiceMark))
              .toList();
          expect(marks, hasLength(5));
          expect(marks.where((mark) => mark.selected), hasLength(1));
          expect(marks[2].selected, isTrue);
          await tap('Save');
          expect(
            container.read(settingsProvider).metadataSeparators.artist,
            '; ',
          );
          expect(container.read(settingsProvider).metadataSeparators.genre, '');
          await tap('Artist');
          await tap('Custom separator');
          await tester.enterText(find.byType(EditableText), ' | ');
          await tester.pumpAndSettle();
          tester.view.viewInsets = FakeViewPadding(
            bottom: size.height > size.width ? 300 : 150,
          );
          await tester.pumpAndSettle();
          expect(find.byType(AppSheetHandle).hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(find.text('Artist A | Artist B'), findsOneWidget);
          await tap('Save');
          tester.view.viewInsets = const FakeViewPadding();
          await tester.pumpAndSettle();
          expect(
            container.read(settingsProvider).metadataSeparators.artist,
            ' | ',
          );
          await tap('Artist');
          await tap('Slash (/)');
          // Dismissing a draft must not overwrite the saved preference.
          await tester.fling(
            find.byType(AppSheetHandle),
            Offset(0, size.height * 0.6),
            1200,
          );
          await tester.pumpAndSettle();
          expect(
            container.read(settingsProvider).metadataSeparators.artist,
            ' | ',
          );
          await tap('Artist');
          await tap('Keep source formatting');
          await tap('Save');
          expect(
            container.read(settingsProvider).metadataSeparators.isDefault,
            isTrue,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('the desktop form picks separators from pop-up buttons', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MornyeSettingsForm(
            child: MetadataSeparatorSettingsPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SettingsFormChoiceRow), findsNWidgets(4));
    final artist = find.descendant(
      of: find.widgetWithText(SettingsFormChoiceRow, 'Artist:'),
      matching: find.byType(SettingsFormPopUp),
    );

    await tester.tap(artist);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comma (,)').last);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).metadataSeparators.artist, ', ');
    expect(find.text('Artist A, Artist B'), findsOneWidget);

    // The last item opens the custom editor on its text field.
    await tester.tap(artist);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom separator…').last);
    await tester.pumpAndSettle();
    expect(find.byType(AppBottomSheet), findsOneWidget);
    await tester.enterText(find.byType(EditableText), ' | ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).metadataSeparators.artist, ' | ');

    // A custom separator is listed as its own, chosen item.
    await tester.tap(artist);
    await tester.pumpAndSettle();
    expect(find.text('" | "'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
