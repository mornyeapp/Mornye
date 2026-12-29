import 'dart:io';

import 'package:flutter/services.dart';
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
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/link/link_devices_hero.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_client_fakes.dart';
import 'support/page_back.dart';
import 'support/tooltip_finder.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));
const _phone = Size(390, 844);

Finder _row(String title) => find.text(title, skipOffstage: false);

Future<void> _settle(WidgetTester tester) async {
  // The search spinner never settles; pump past the reveals instead.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

/// A page transition needs frames, not one long pump.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<(LinkClientHarness, ProviderContainer)> _pump(
  WidgetTester tester, {
  bool mornye = false,
  Size size = _phone,
  double scale = 1,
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
        // Interface size, as the app applies it.
        builder: scale == 1
            ? null
            : (context, child) =>
                  AdaptiveUiScaler(userScale: scale, child: child!),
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

const _advancedKey = ValueKey('settings-advanced');

/// The switches the Sharing and sync part holds while one computer is paired.
final _sharingRows = [
  _l10n.linkShowComputerSongsTitle,
  _l10n.linkKeepComputerDownloads('Desktop a'),
  _l10n.linkShareSongsTitle,
  _l10n.linkFollowDesktopTitle,
  _l10n.linkSyncLibraryTitle,
  _l10n.linkSyncSoundTitle,
  _l10n.linkSyncProfileTitle,
  _l10n.linkSyncSettingsTitle,
];

Future<void> _openSharing(WidgetTester tester) async {
  final row = find.text(_l10n.linkPartSharing, skipOffstage: false);
  await tester.ensureVisible(row);
  await _settle(tester);
  await tester.tap(row);
  await _frames(tester);
  expect(find.text(_l10n.linkPartSharing), findsWidgets);
  expect(find.byType(SettingsCategoryRow), findsNothing);
}

void main() {
  testWidgets('the two devices open the page', (tester) async {
    final (harness, container) = await _pump(tester);
    // What pairing is for is said until there is a device.
    expect(find.byType(LinkDevicesHero), findsOneWidget);
    expect(find.text(_l10n.linkPageDescription), findsOneWidget);
    expect(find.byKey(const ValueKey('link-connect-device')), findsOneWidget);
    expect(find.byType(LinkDevicesPreview), findsNothing);

    await _pairAndConnect(tester, harness, container);
    expect(find.text(_l10n.linkPageDescription), findsNothing);
    expect(find.byKey(const ValueKey('link-hero-phone')), findsOneWidget);
    expect(find.byKey(const ValueKey('link-hero-other')), findsOneWidget);
    // Another device can still join, from its row.
    expect(
      find.byKey(const ValueKey('link-connect-device'), skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('the drawing follows the connection and sharing', (tester) async {
    final (harness, container) = await _pump(tester);
    await container
        .read(linkClientControllerProvider.notifier)
        .pair(linkTestTarget('a'), '123456');
    await _settle(tester);
    await _openSharing(tester);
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

  testWidgets('the public address shows under its device', (tester) async {
    final (harness, container) = await _pump(tester);
    await _pairAndConnect(tester, harness, container);
    final address = find.byKey(
      const ValueKey('link-public-address-a'),
      skipOffstage: false,
    );
    expect(address, findsOneWidget);
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    expect(
      tester.getTopLeft(address).dy,
      greaterThan(
        tester.getTopLeft(find.widgetWithText(SettingsItem, 'Desktop a')).dy,
      ),
    );
  });

  testWidgets('dependent switches show only with their parent', (tester) async {
    final (harness, container) = await _pump(tester);
    await _pairAndConnect(tester, harness, container);
    await _openSharing(tester);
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

  for (final size in [_phone, const Size(800, 1280)]) {
    testWidgets('every switch shows on Sharing and sync (${size.width})', (
      tester,
    ) async {
      final (harness, container) = await _pump(tester, size: size);
      await _pairAndConnect(tester, harness, container);
      // Tablets take the phone's page: no paragraph, the devices first.
      expect(find.text(_l10n.linkPageDescription), findsNothing);
      expect(find.byType(LinkDevicesHero), findsOneWidget);
      for (final title in _sharingRows) {
        expect(_row(title), findsNothing, reason: title);
      }
      expect(
        find.text(_l10n.linkPartSharingHint, skipOffstage: false),
        findsOneWidget,
      );
      await _openSharing(tester);
      expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
      for (final title in [
        _l10n.linkPartTheirSongs,
        _l10n.linkPartYourSongs,
        _l10n.linkPartKeepInSync,
        ..._sharingRows,
      ]) {
        expect(_row(title), findsOneWidget, reason: title);
      }
      // The devices and the network stay on the page behind it.
      expect(find.text(_l10n.linkNearbySection), findsNothing);
      await tester.scrollUntilVisible(
        findByTooltip('Back'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await pageBack(tester);
      await _frames(tester);
      expect(find.byType(SettingsCategoryRow), findsOneWidget);
      expect(_row(_l10n.linkFollowDesktopTitle), findsNothing);
    });
  }

  testWidgets('Mornye keeps the page as it was', (tester) async {
    final (harness, container) = await _pump(tester, mornye: true);
    await _pairAndConnect(tester, harness, container);
    expect(find.text(_l10n.linkPageDescription), findsOneWidget);
    expect(find.byType(LinkDevicesPreview), findsNothing);
    expect(find.byType(LinkDevicesHero), findsNothing);
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    expect(_row(_l10n.linkPartSharing), findsNothing);
    expect(
      find.byKey(const ValueKey('link-public-address-a'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('link-sync-library'), skipOffstage: false),
      findsOneWidget,
    );
  });

  group('in the app font', () {
    setUpAll(() async {
      final loader = FontLoader('Google Sans Flex')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/GoogleSansFlex.ttf').readAsBytesSync(),
            ),
          ),
        );
      await loader.load();
    });

    testWidgets('Sharing and sync stays short at 360 and Interface size 1.3', (
      tester,
    ) async {
      final (harness, container) = await _pump(
        tester,
        size: const Size(360, 800),
        scale: 1.3,
      );
      await _pairAndConnect(tester, harness, container);
      await _openSharing(tester);
      final position = tester
          .state<ScrollableState>(
            find
                .ancestor(
                  of: find.text(_l10n.linkPartKeepInSync, skipOffstage: false),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      // It was 2624 while every sync line ended in the same long phrase.
      expect(
        position.maxScrollExtent + position.viewportDimension,
        lessThan(2400),
      );
    });
  });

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
