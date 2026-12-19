import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/link_pairing_dialogs.dart';
import 'package:mornye/screens/settings/link_settings_page.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_client_fakes.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));
const _phone = Size(390, 844);

Finder _row(String title) => find.text(title, skipOffstage: false);

Future<void> _settle(WidgetTester tester) async {
  // The search spinner never settles; pump past the reveals instead.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

Future<(LinkClientHarness, ProviderContainer)> _pump(
  WidgetTester tester, {
  bool mornye = false,
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final harness = LinkClientHarness();
  await tester.pumpWidget(
    ProviderScope(
      overrides: harness.overrides,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const LinkSettingsPage(),
      ),
    ),
  );
  await _settle(tester);
  final container = ProviderScope.containerOf(
    tester.element(find.byType(LinkSettingsPage)),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  return (harness, container);
}

Future<void> _pairAndConnect(
  WidgetTester tester,
  LinkClientHarness harness,
  ProviderContainer container,
) async {
  await container
      .read(linkClientControllerProvider.notifier)
      .pair(linkTestTarget('a'), '123456');
  await _settle(tester);
  harness.sessions.single.emit(LinkConnectionState.connected);
  await _settle(tester);
}

LinkDevicesPreview _drawing(WidgetTester tester) =>
    tester.widget(find.byType(LinkDevicesPreview, skipOffstage: false));

void main() {
  testWidgets('the drawing follows pairing, the connection and sharing', (
    tester,
  ) async {
    final (harness, container) = await _pump(tester);
    // It opens the page, in place of the old paragraph.
    expect(find.text(_l10n.linkPageDescription), findsNothing);
    expect(_drawing(tester).paired, isFalse);
    expect(_drawing(tester).connected, isFalse);

    await container
        .read(linkClientControllerProvider.notifier)
        .pair(linkTestTarget('a'), '123456');
    await _settle(tester);
    expect(_drawing(tester).paired, isTrue);
    expect(_drawing(tester).connected, isFalse);
    expect(_drawing(tester).otherIsPhone, isFalse);

    harness.sessions.single.emit(LinkConnectionState.connected);
    await _settle(tester);
    expect(_drawing(tester).connected, isTrue);
    final options = container.read(linkPhoneOptionsProvider);
    expect(_drawing(tester).phoneGets, options.showComputerSongs);
    expect(_drawing(tester).otherGets, options.shareSongs);

    container.read(linkPhoneOptionsProvider.notifier).setShareSongs(false);
    await _settle(tester);
    expect(_drawing(tester).otherGets, isFalse);
    expect(
      find.byType(LinkDevicesPreview, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('the public address waits behind Advanced', (tester) async {
    final (harness, container) = await _pump(tester);
    await _pairAndConnect(tester, harness, container);
    final address = find.byKey(
      const ValueKey('link-public-address-a'),
      skipOffstage: false,
    );
    expect(address, findsNothing);
    await tester.tap(find.text(_l10n.settingsAdvanced).first);
    await _settle(tester);
    expect(address, findsOneWidget);
  });

  testWidgets('dependent switches show only with their parent', (tester) async {
    final (harness, container) = await _pump(tester);
    await _pairAndConnect(tester, harness, container);
    final options = container.read(linkPhoneOptionsProvider.notifier);
    options.setShowComputerSongs(true);
    options.setShareSongs(true);
    await _settle(tester);
    expect(_row(_l10n.linkHideDisconnectedTitle), findsOneWidget);
    expect(_row(_l10n.linkCompressUploadsTitle), findsOneWidget);
    expect(_row(_l10n.linkShowComputerSongsHint), findsOneWidget);

    options.setShowComputerSongs(false);
    options.setShareSongs(false);
    await _settle(tester);
    expect(_row(_l10n.linkHideDisconnectedTitle), findsNothing);
    expect(_row(_l10n.linkCompressUploadsTitle), findsNothing);
    // Saving the computer's downloads stays with what this phone shows.
    expect(_row(_l10n.linkKeepComputerDownloads('Desktop a')), findsOneWidget);
  });

  testWidgets('the sync details wait behind Advanced', (tester) async {
    final (harness, container) = await _pump(tester);
    await _pairAndConnect(tester, harness, container);
    expect(_row(_l10n.linkFollowDesktopTitle), findsOneWidget);
    for (final title in [
      _l10n.linkSyncLibraryTitle,
      _l10n.linkSyncSoundTitle,
      _l10n.linkSyncProfileTitle,
      _l10n.linkSyncSettingsTitle,
    ]) {
      expect(_row(title), findsNothing, reason: title);
    }
    final advanced = find.text(_l10n.settingsAdvanced, skipOffstage: false);
    expect(advanced, findsNWidgets(2));
    await tester.ensureVisible(advanced.last);
    await _settle(tester);
    await tester.tap(advanced.last);
    await _settle(tester);
    for (final title in [
      _l10n.linkSyncLibraryTitle,
      _l10n.linkSyncSoundTitle,
      _l10n.linkSyncProfileTitle,
      _l10n.linkSyncSettingsTitle,
    ]) {
      expect(_row(title), findsOneWidget, reason: title);
    }
  });

  for (final mornye in [false, true]) {
    testWidgets('${mornye ? 'Mornye' : 'A tablet'} keeps the page as it was', (
      tester,
    ) async {
      final (harness, container) = await _pump(
        tester,
        mornye: mornye,
        size: mornye ? _phone : const Size(800, 2400),
      );
      await _pairAndConnect(tester, harness, container);
      expect(find.text(_l10n.linkPageDescription), findsOneWidget);
      expect(find.byType(LinkDevicesPreview), findsNothing);
      expect(_row(_l10n.settingsAdvanced), findsNothing);
      expect(
        find.byKey(
          const ValueKey('link-public-address-a'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('link-sync-library'), skipOffstage: false),
        findsOneWidget,
      );
    });
  }

  group('typed fields in the pairing dialogs', () {
    Future<void> open(WidgetTester tester, Widget dialog, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showAppDialog<void>(
                    context: context,
                    builder: (_) => dialog,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
    }

    InputBorder? restingBorder(WidgetTester tester, Key key) => tester
        .widget<TextField>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(TextField),
          ),
        )
        .decoration!
        .enabledBorder;

    testWidgets('a phone outlines them and fills the confirming action', (
      tester,
    ) async {
      await open(tester, const LinkManualAddDialog(), _phone);
      final scheme = AppTheme.dark().colorScheme;
      for (final key in [
        LinkManualAddDialog.hostKey,
        LinkManualAddDialog.portKey,
      ]) {
        final border = restingBorder(tester, key);
        expect(border, isA<OutlineInputBorder>());
        expect(border!.borderSide.color, scheme.outline);
        expect(border.borderSide.width, greaterThan(0));
      }
      expect(
        tester
            .widget<AppDialogAction>(
              find.widgetWithText(AppDialogAction, _l10n.linkContinue),
            )
            .filled,
        isTrue,
      );
      expect(
        tester
            .widget<AppDialogAction>(
              find.widgetWithText(AppDialogAction, _l10n.dialogCancel),
            )
            .filled,
        isFalse,
      );
    });

    testWidgets('a phone outlines the public address field', (tester) async {
      await open(
        tester,
        const LinkPublicUrlDialog(currentAddress: null, suggestedAddress: null),
        _phone,
      );
      final border = restingBorder(tester, LinkPublicUrlDialog.fieldKey);
      expect(border, isA<OutlineInputBorder>());
      expect(border!.borderSide.color, AppTheme.dark().colorScheme.outline);
    });

    testWidgets('a tablet keeps the theme border', (tester) async {
      await open(tester, const LinkManualAddDialog(), const Size(800, 1280));
      expect(restingBorder(tester, LinkManualAddDialog.hostKey), isNull);
    });
  });
}
