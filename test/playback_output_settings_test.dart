import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/models/playback_output.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/usb_output.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _route = MethodChannel('com.zarz.mornye/audio_route');
const _spatial = EventChannel('com.zarz.mornye/spatial_audio');
const _dac = UsbOutput(connected: true, name: 'Example DAC');
final _l10n = lookupAppLocalizations(const Locale('en'));

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
}) async {
  SharedPreferences.setMockInitialValues({});
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockStreamHandler(
    _spatial,
    MockStreamHandler.inline(onListen: (_, events) => events.success(null)),
  );
  messenger.setMockMethodCallHandler(
    _route,
    (call) async => {
      'platform': 'android',
      'mixerSampleRate': 48000,
      'framesPerBuffer': 192,
      'device': {
        'type': 'usb',
        'name': 'Example DAC',
        'sampleRates': [44100, 96000],
        'bitPerfectRates': [44100, 96000],
        'bitPerfectDepths': [16, 24],
      },
    },
  );
  addTearDown(() {
    messenger.setMockStreamHandler(_spatial, null);
    messenger.setMockMethodCallHandler(_route, null);
  });
  // Tall enough for the whole page.
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [initialSettingsProvider.overrideWithValue(settings)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const PlaybackSettingsPage(
          section: PlaybackSettingsSection.output,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

SettingsItem _row(WidgetTester tester, String title) =>
    tester.widget<SettingsItem>(
      find.byWidgetPredicate(
        (widget) => widget is SettingsItem && widget.title == title,
      ),
    );

bool _shows(String title) => find.text(title).evaluate().isNotEmpty;

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

/// The first choice; the rows below say "Automatic" of their values too.
Future<void> _chooseAutomatic(WidgetTester tester) async {
  await tester.tap(find.text(_l10n.outputAutomatic).first);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    debugAndroidAudioSettingsOverride = null;
    debugDesktopPlatformOverride = null;
    usbOutput.value = null;
    usbHardwareVolume.value = null;
    usbAudioStatus.value = const UsbAudioStatus();
  });

  group('on Android', () {
    setUp(() => debugAndroidAudioSettingsOverride = true);

    test('software volume search leads to the DAC in both styles', () {
      for (final mornye in [true, false]) {
        final entries = SettingsSearchCatalog(
          _l10n,
          androidAudio: true,
          mornye: mornye,
        ).playback;
        final entry = entries.singleWhere(
          (item) =>
              item.title ==
              (mornye ? _l10n.usbBitPerfect : _l10n.outputUsbDirect),
        );
        expect(
          entry.matches(SettingsSearchQuery(_l10n.usbSoftwareVolume)),
          isTrue,
        );
        expect(
          playbackSectionFor(_l10n, entry.title),
          PlaybackSettingsSection.output,
        );
      }
    });

    testWidgets('a DAC asks for its volume before it is chosen', (
      tester,
    ) async {
      usbOutput.value = _dac;
      final container = await _pump(tester);
      PlaybackOutput chosen() =>
          PlaybackOutput.onAndroid(container.read(settingsProvider));
      expect(_row(tester, _l10n.outputAutomatic).selected, isTrue);
      // The attached DAC is named on the way that fits it.
      expect(_shows(_l10n.outputConnected('Example DAC')), isTrue);
      expect(_shows(_l10n.audioInfoBitDepth), isFalse);

      await _tap(tester, _l10n.outputUsbDac);
      expect(find.byType(AppAlertDialog), findsOneWidget);
      expect(chosen(), PlaybackOutput.automatic);
      await _tap(tester, _l10n.outputNotNow);
      expect(chosen(), PlaybackOutput.automatic);

      await _tap(tester, _l10n.outputUsbDac);
      await _tap(tester, _l10n.outputVolumeDown);
      expect(chosen(), PlaybackOutput.usbDac);
      expect(_row(tester, _l10n.outputUsbDac).selected, isTrue);
      expect(_shows(_l10n.audioInfoBitDepth), isTrue);
      expect(find.textContaining(_l10n.outputRests), findsOneWidget);

      // Between the two ways to one DAC the volume is down already.
      await _tap(tester, _l10n.outputUsbDirect);
      expect(find.byType(AppAlertDialog), findsNothing);
      expect(chosen(), PlaybackOutput.usbDirect);

      await _tap(tester, _l10n.outputHiResPlayer);
      expect(chosen(), PlaybackOutput.hiResPlayer);
      expect(container.read(settingsProvider).usbDirect, isFalse);

      await _chooseAutomatic(tester);
      expect(chosen(), PlaybackOutput.automatic);
      expect(_shows(_l10n.outputSharing), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('software volume can be chosen before opening the DAC', (
      tester,
    ) async {
      const channel = MethodChannel('com.zarz.mornye/usb_pcm');
      final messenger = tester.binding.defaultBinaryMessenger;
      var access = false;
      var enabled = false;
      var db = -48.0;
      final changes = <bool>[];
      final writes = <Map<dynamic, dynamic>>[];
      final unexpected = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map;
        switch (call.method) {
          case 'volumeProfile':
            if (args['request'] == true) {
              access = args['deviceId'] == 11;
            }
          case 'setSoftwareVolume':
            writes.add(args);
            if (args['db'] case final double requested) {
              if (enabled && access) db = requested;
            } else {
              enabled = args['enabled'] as bool;
              changes.add(enabled);
            }
          default:
            unexpected.add(call.method);
        }
        return {
          'deviceId': 11,
          'access': access,
          'software': enabled,
          if (enabled)
            'volume': {
              'deviceId': 11,
              'software': true,
              'available': true,
              'minDb': -96.0,
              'maxDb': 0.0,
              'currentDb': db,
              'stepDb': 0.5,
            },
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      usbOutput.value = _dac;
      await _pump(
        tester,
        settings: const AppSettings(usbBitPerfect: true, usbDirect: true),
      );
      expect(access, isFalse);
      expect(_shows(_l10n.usbSoftwareVolumeAccess), isTrue);
      await _tap(tester, _l10n.usbSoftwareVolume);
      expect(access, isTrue);
      expect(changes, isEmpty);
      expect(_shows(_l10n.usbSoftwareVolumeHint), isTrue);
      await _tap(tester, _l10n.usbSoftwareVolume);
      expect(changes, [true]);
      expect(find.textContaining('-48.0 dB'), findsWidgets);
      final slider = tester.widget<AppSlider>(
        find.descendant(
          of: find.byType(PlayerVolumeControl),
          matching: find.byType(AppSlider),
        ),
      );
      slider.onChanged!(0.25);
      slider.onChangeEnd?.call(0.25);
      await tester.pumpAndSettle();
      expect(db, -72.0);
      expect(find.textContaining('-72.0 dB'), findsWidgets);
      expect(usbHardwareVolume.value, isNull);
      await _tap(tester, _l10n.usbSoftwareVolume);
      expect(_shows(_l10n.usbSoftwareVolumeOff), isTrue);
      await _tap(tester, _l10n.dialogCancel);
      expect(changes, [true]);
      await _tap(tester, _l10n.usbSoftwareVolume);
      await _tap(tester, _l10n.usbVolumeAccept);
      expect(changes, [true, false]);
      expect(writes, [
        {'deviceId': 11, 'enabled': true},
        {'deviceId': 11, 'db': -72.0},
        {'deviceId': 11, 'enabled': false},
      ]);
      expect(unexpected, isEmpty);
      expect(usbHardwareVolume.value, isNull);
    });

    testWidgets('Direct USB refreshes a second DAC with the same name', (
      tester,
    ) async {
      const channel = MethodChannel('com.zarz.mornye/usb_pcm');
      final messenger = tester.binding.defaultBinaryMessenger;
      UsbOutput attached(int id) => UsbOutput.fromMap({
        'connected': true,
        'name': 'Mixer DAC',
        'directName': 'Direct DAC',
        'directId': id,
      });
      final requested = <int?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final id = usbOutput.value?.directId;
        requested.add(id);
        return {'deviceId': id, 'access': id == 9, 'software': false};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      usbOutput.value = attached(9);
      await _pump(
        tester,
        settings: const AppSettings(usbBitPerfect: true, usbDirect: true),
      );
      expect(_shows('Direct DAC'), isTrue);
      expect(_shows(_l10n.usbSoftwareVolumeHint), isTrue);
      usbOutput.value = attached(10);
      await tester.pumpAndSettle();
      expect(requested, [9, 10]);
      expect(_shows(_l10n.usbSoftwareVolumeAccess), isTrue);
    });

    testWidgets('Direct USB shows the current software level and mute', (
      tester,
    ) async {
      usbOutput.value = _dac;
      void adjust(double db) {
        usbHardwareVolume.value = UsbVolumeState({
          'deviceId': 42,
          'token': 234,
          'minDb': -96,
          'maxDb': 0,
          'currentDb': db,
          'stepDb': 0.5,
          'software': true,
          'available': true,
        });
      }

      adjust(-48.0);
      await _pump(
        tester,
        settings: const AppSettings(usbBitPerfect: true, usbDirect: true),
      );
      expect(_shows(_l10n.usbHardwareVolume), isFalse);
      expect(find.textContaining('-48.0 dB'), findsWidgets);
      adjust(-96.0);
      await tester.pumpAndSettle();
      expect(find.textContaining('−∞ dB'), findsWidgets);
      expect(find.textContaining('-48.0 dB'), findsNothing);
    });

    testWidgets('each way has the values that work for it', (tester) async {
      usbOutput.value = _dac;
      final direct = [
        _l10n.usbSoftwareVolume,
        _l10n.usbHardwareVolume,
        _l10n.usbMaxSampleRate,
        _l10n.usbDsdOverPcm,
        _l10n.outputFilter,
        _l10n.usbDitherType,
        _l10n.outputUsbTransfers,
        _l10n.usbFixedVolume,
      ];
      final aaudio = [
        _l10n.outputSharing,
        _l10n.outputSampleFormat,
        _l10n.outputBursts,
      ];
      await _pump(
        tester,
        settings: const AppSettings(usbBitPerfect: true, usbDirect: true),
      );
      for (final title in [...direct, _l10n.audioInfoBitDepth]) {
        expect(_shows(title), isTrue, reason: title);
      }
      for (final title in aaudio) {
        expect(_shows(title), isFalse, reason: title);
      }

      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        settings: const AppSettings(usbBitPerfect: true, dapExclusive: true),
      );
      for (final title in aaudio) {
        expect(_shows(title), isTrue, reason: title);
      }
      for (final title in direct) {
        expect(_shows(title), isFalse, reason: title);
      }
    });

    testWidgets('a value is picked in a sheet and reset in one step', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        settings: const AppSettings(usbBitPerfect: true, dapExclusive: true),
      );
      OutputTuning tuning() => container.read(settingsProvider).outputTuning;
      expect(_shows(_l10n.outputReset), isFalse);
      // Android gives an exclusive stream in one performance mode only.
      expect(_shows(_l10n.outputPerformance), isFalse);

      await _tap(tester, _l10n.outputSharing);
      await _tap(tester, _l10n.outputShared);
      expect(tuning().aaudioSharing, AAudioSharing.shared);
      await _tap(tester, _l10n.outputPerformance);
      await _tap(tester, _l10n.outputPerformancePower);
      expect(tuning().aaudioPerformance, AAudioPerformance.powerSaving);
      await _tap(tester, _l10n.outputSampleFormat);
      await _tap(tester, '24-bit PCM');
      expect(tuning().aaudioFormat, OutputSampleFormat.pcm24);
      // The row says what is set.
      expect(find.text('24-bit PCM'), findsOneWidget);

      await _tap(tester, _l10n.outputReset);
      expect(tuning(), const OutputTuning());
      expect(_shows(_l10n.outputReset), isFalse);
      expect(
        PlaybackOutput.onAndroid(container.read(settingsProvider)),
        PlaybackOutput.hiResPlayer,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the new engine brings the format and buffer of AudioTrack', (
      tester,
    ) async {
      final container = await _pump(tester);
      expect(_shows(_l10n.outputBuffer), isFalse);
      await _tap(tester, _l10n.newPlaybackEngine);
      await _tap(tester, _l10n.outputBuffer);
      await _tap(tester, '500 ms');
      expect(container.read(settingsProvider).outputTuning.trackBufferMs, 500);
      expect(_shows(_l10n.outputSampleFormat), isTrue);
    });

    testWidgets('Android 13 and older leave a DAC to the direct driver', (
      tester,
    ) async {
      usbOutput.value = const UsbOutput(
        connected: true,
        name: 'Example DAC',
        androidPassesSongs: false,
      );
      final container = await _pump(tester);
      expect(_shows(_l10n.outputUsbDacNeedsAndroid), isTrue);
      await _tap(tester, _l10n.outputUsbDac);
      expect(find.byType(AppAlertDialog), findsNothing);
      expect(container.read(settingsProvider).usbBitPerfect, isFalse);
    });

    testWidgets('the chosen way says what it does now', (tester) async {
      usbOutput.value = const UsbOutput(connected: false);
      await _pump(tester, settings: const AppSettings(usbBitPerfect: true));
      expect(_shows(_l10n.usbBitPerfectNoDevice), isTrue);
      usbOutput.value = _dac;
      await tester.pumpAndSettle();
      expect(_shows(_l10n.usbBitPerfectPending), isTrue);
      usbAudioStatus.value = const UsbAudioStatus(
        reason: 'active',
        device: 'Example DAC',
        sampleRate: 96000,
        bitDepth: 24,
      );
      await tester.pumpAndSettle();
      expect(_shows('Example DAC · 24-bit PCM · 96.0 kHz'), isTrue);
    });

    testWidgets('the hi-res player never speaks of a USB output', (
      tester,
    ) async {
      await _pump(
        tester,
        settings: const AppSettings(usbBitPerfect: true, dapExclusive: true),
      );
      for (final reason in ['idle', 'preparing', 'ready', 'route_changed']) {
        usbAudioStatus.value = UsbAudioStatus(reason: reason);
        await tester.pumpAndSettle();
        expect(_shows(_l10n.exclusiveOutputPending), isTrue, reason: reason);
      }
    });

    testWidgets('the page lists what the device can do', (tester) async {
      await _pump(tester);
      expect(_shows(_l10n.outputThisDevice), isTrue);
      expect(_shows('4.0 ms · 192 frames'), isTrue);
      expect(_shows('16, 24-bit · 44.1, 96 kHz'), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
    'a computer has its values only while it holds the output',
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
    (tester) async {
      debugDesktopPlatformOverride = true;
      final container = await _pump(tester);
      final values = [
        _l10n.audioInfoSampleRate,
        _l10n.outputSampleFormat,
        _l10n.outputBuffer,
      ];
      for (final title in values) {
        expect(_shows(title), isFalse, reason: title);
      }
      await _tap(tester, _l10n.outputExclusive);
      expect(container.read(settingsProvider).exclusiveOutput, isTrue);
      for (final title in values) {
        expect(_shows(title), isTrue, reason: title);
      }
      expect(
        _shows(_l10n.outputDeviceBuffer),
        debugDefaultTargetPlatformOverride != TargetPlatform.macOS,
      );
      // A song at its own rate passes no filter.
      expect(_shows(_l10n.outputFilterLength), isFalse);
      await _tap(tester, _l10n.audioInfoSampleRate);
      await _tap(tester, '96 kHz');
      expect(_shows(_l10n.outputFilterLength), isTrue);
      expect(container.read(settingsProvider).outputTuning.computerRate, 96000);

      await _chooseAutomatic(tester);
      expect(container.read(settingsProvider).exclusiveOutput, isFalse);
      expect(_shows(_l10n.outputFilterLength), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
