import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/backup_file_picker.dart';
import 'support/fixed_settings.dart';
import 'support/pump_frames.dart';

class _Settings extends FixedSettingsNotifier {
  @override
  Future<void> ensureLoaded() async {}

  @override
  Future<void> restoreFromBackup(Map<String, dynamic> json) async =>
      state = state.copyWith(locale: AppSettings.fromJson(json).locale);
}

const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    debugDesktopMusicDirectoryOverride = '/Users/listener/Music';
    messenger.setMockMethodCallHandler(_permissions, (_) async => 0);
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = BackupBytesPicker({
      'settings': const AppSettings(locale: 'de').toJson(),
      'choices': {
        themeBackupKey: jsonEncode({kUseAmoledKey: true}),
      },
    });
    addTearDown(() => FilePickerPlatform.instance = original);
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopMusicDirectoryOverride = null;
    messenger.setMockMethodCallHandler(_permissions, null);
  });

  for (final (mornye, desktop) in [
    (true, true),
    (false, true),
    (true, false),
    (false, false),
  ]) {
    testWidgets(
      'setup restores a backup and goes on '
      '(${mornye ? 'Mornye' : 'Material'} '
      '${desktop ? 'computer' : 'phone'})',
      (tester) async {
        debugDesktopPlatformOverride = desktop;
        tester.view.physicalSize = desktop
            ? const Size(1400, 800)
            : const Size(400, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [settingsProvider.overrideWith(_Settings.new)],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const SetupScreen(),
            ),
          ),
        );
        // The phone's setup never stands still.
        Future<void> settle() =>
            desktop ? tester.pumpAndSettle() : pumpFrames(tester);
        await settle();
        await settle();

        await tester.tap(find.text('Restore a backup'));
        await settle();
        expect(find.textContaining('is put on this device'), findsOneWidget);
        expect(find.text('App settings'), findsOneWidget);
        await tester.tap(find.text('Restore'));
        await settle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(SetupScreen)),
        );
        expect(container.read(settingsProvider).locale, 'de');
        expect(container.read(themeProvider).useAmoled, isTrue);
        expect(find.textContaining('Your backup is restored.'), findsOneWidget);
        expect(find.text('Restore a backup'), findsNothing);
        final draft = jsonDecode(prefs.getString('setup_progress_v1')!) as Map;
        expect(draft['backupRestored'], isTrue);

        await tester.tap(find.text(desktop ? 'Next' : 'Get Started'));
        await settle();
        expect(
          // The step speaks the language that came with the backup.
          desktop
              ? find.text('Choose Language')
              : find.bySemanticsLabel(RegExp('^Sprache auswählen')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(
        desktop ? TargetPlatform.macOS : TargetPlatform.iOS,
      ),
    );
  }
}
