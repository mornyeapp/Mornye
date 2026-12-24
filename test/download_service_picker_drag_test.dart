import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/settings_group.dart' show SettingsChoiceMark;
import 'package:mornye/widgets/song_action_sheet.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

class _Extensions extends ExtensionNotifier {
  _Extensions(
    this._qualityCount, {
    this.serviceCount = 1,
    this.hasHealth = false,
  });

  final int _qualityCount;
  final int serviceCount;
  final bool hasHealth;
  final healthRequests = <String>[];

  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      for (var service = 0; service < serviceCount; service++)
        Extension(
          id: service == 0 ? 'example' : 'example-$service',
          name: 'example',
          displayName: service == 0 ? 'Example' : 'Source $service',
          version: '1.0.0',
          description: '',
          enabled: true,
          status: 'loaded',
          hasDownloadProvider: true,
          serviceHealth: hasHealth
              ? const [ExtensionServiceHealthCheck()]
              : const [],
          qualityOptions: List.generate(
            _qualityCount,
            (index) => QualityOption(id: '$index', label: 'Quality $index'),
          ),
        ),
      if (hasHealth)
        const Extension(
          id: 'metadata-only',
          name: 'metadata-only',
          displayName: 'Metadata source',
          version: '1.0.0',
          description: '',
          enabled: true,
          status: 'loaded',
          hasMetadataProvider: true,
          serviceHealth: [ExtensionServiceHealthCheck()],
        ),
    ],
  );

  @override
  void refreshEnabledExtensionHealth({bool force = false}) {}

  void publishHealth(String id, String status) => state = state.copyWith(
    healthStatuses: {
      ...state.healthStatuses,
      id: ExtensionHealthStatus(status: status),
    },
  );

  @override
  Future<ExtensionHealthStatus?> checkExtensionHealth(
    String extensionId, {
    bool force = false,
  }) async {
    healthRequests.add(extensionId);
    return state.healthStatuses[extensionId];
  }
}

void main() {
  for (final (qualityCount, mornye) in [
    (3, false),
    (16, false),
    (3, true),
    (16, true),
  ]) {
    testWidgets(
      'picker fits $qualityCount options and dismisses (Mornye=$mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        (String, String)? selection;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              extensionProvider.overrideWith(() => _Extensions(qualityCount)),
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : ThemeData(platform: TargetPlatform.iOS),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => DownloadServicePicker.show(
                      context,
                      trackName: 'Example track',
                      onSelect: (quality, service) =>
                          selection = (quality, service),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        if (qualityCount == 3) {
          final sheetBottom = tester.getBottomLeft(find.byType(BottomSheet)).dy;
          final lastOptionBottom = tester
              .getBottomLeft(find.text('Quality 2'))
              .dy;
          expect(sheetBottom - lastOptionBottom, lessThan(100));
        }
        if (qualityCount == 16) {
          final scroll = find.descendant(
            of: find.byType(DownloadServicePicker),
            matching: find.byType(SingleChildScrollView),
          );
          await tester.drag(scroll, const Offset(0, -300));
          await tester.pumpAndSettle();
          expect(find.byType(DownloadServicePicker), findsOneWidget);
          await tester.drag(scroll, const Offset(0, 1500));
          await tester.pumpAndSettle();
        }
        final sheetTop = tester.getTopLeft(find.byType(BottomSheet));
        final sheetWidth = tester.getSize(find.byType(BottomSheet)).width;
        await tester.dragFrom(
          sheetTop + Offset(sheetWidth / 2, 16),
          const Offset(0, 600),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DownloadServicePicker), findsNothing);
        expect(selection, isNull);
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final lastQuality = find.text('Quality ${qualityCount - 1}');
        await tester.ensureVisible(lastQuality);
        await tester.pumpAndSettle();
        await tester.tap(lastQuality);
        await tester.pumpAndSettle();
        expect(selection, ('${qualityCount - 1}', 'example'));
        expect(find.byType(DownloadServicePicker), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'a provider without quality choices still downloads (Mornye=$mornye)',
      (tester) async {
        (String, String)? selection;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              extensionProvider.overrideWith(() => _Extensions(0)),
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => DownloadServicePicker.show(
                      context,
                      trackName: 'Example track',
                      onSelect: (quality, service) =>
                          selection = (quality, service),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(
          find.text('This provider has no quality choices'),
          findsOneWidget,
        );
        await tester.tap(find.text('Download'));
        await tester.pumpAndSettle();
        expect(selection, (const AppSettings().audioQuality, 'example'));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'source status stays local and checkmark space appears only on selection in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final extensions = _Extensions(3, serviceCount: 2, hasHealth: true);
        (String, String)? selection;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              extensionProvider.overrideWith(() => extensions),
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
            child: MaterialApp(
              theme: MornyeTheme.build(brightness),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => DownloadServicePicker.show(
                      context,
                      trackName: 'Example track',
                      onSelect: (quality, service) =>
                          selection = (quality, service),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final qualityBefore = tester.widget(find.text('Quality 0'));
        expect(extensions.healthRequests, ['example', 'example-1']);
        final titleBefore = tester.widget(find.text('Example track'));
        final source1 = find.ancestor(
          of: find.text('Example'),
          matching: find.byType(CupertinoButton),
        );
        final source2 = find.ancestor(
          of: find.text('Source 1'),
          matching: find.byType(CupertinoButton),
        );
        final sourceRects = [tester.getRect(source1), tester.getRect(source2)];
        expect(
          tester.getTopLeft(find.text('Source 1')).dx - sourceRects[1].left,
          16,
        );
        extensions.publishHealth('example', 'offline');
        await tester.pumpAndSettle();
        expect(findByTooltip('Service offline'), findsOneWidget);
        expect(
          identical(tester.widget(find.text('Quality 0')), qualityBefore),
          isTrue,
        );
        expect(
          identical(tester.widget(find.text('Example track')), titleBefore),
          isTrue,
        );
        expect([tester.getRect(source1), tester.getRect(source2)], sourceRects);
        await tester.tap(find.text('Example'));
        await tester.pumpAndSettle();
        expect(
          identical(tester.widget(find.text('Quality 0')), qualityBefore),
          isTrue,
        );
        expect(extensions.healthRequests, ['example', 'example-1']);
        await tester.tap(find.text('Source 1'));
        await tester.pumpAndSettle();
        expect(tester.getSize(source1).width, sourceRects[0].width - 26);
        expect(tester.getSize(source2).width, sourceRects[1].width + 26);
        expect(
          tester.getTopLeft(find.text('Source 1')).dx -
              tester.getTopLeft(source2).dx,
          42,
        );
        await tester.tap(find.text('Quality 1'));
        await tester.pumpAndSettle();
        expect(selection, ('1', 'example-1'));
        expect(find.byType(DownloadServicePicker), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a phone swaps the qualities with the service and marks a pick before '
    'closing',
    (tester) async {
      final selections = await _openPhonePicker(tester);
      final chips = find.byType(AppChoiceChip);
      expect(chips, findsNWidgets(2));
      expect(
        tester.widget<AppChoiceChip>(chips.first).selected,
        isTrue,
        reason: 'the first service starts chosen',
      );
      // The suggested service carries the chip's own mark, not label text.
      expect(tester.widget<AppChoiceChip>(chips.first).recommended, isTrue);
      expect(tester.widget<AppChoiceChip>(chips.last).recommended, isFalse);
      expect(find.textContaining('(Recommended)'), findsNothing);
      // One group holds the services, so the chosen fill travels between.
      expect(
        find.descendant(
          of: find.byType(AppChoiceChipGroup),
          matching: find.byType(AppChoiceChip),
        ),
        findsNWidgets(2),
      );
      // Quality rows act at once, so none ends in a page arrow.
      expect(
        find.byWidgetPredicate((w) => _isMark(w, Icons.chevron_right)),
        findsNothing,
      );
      final fullHeight = tester.getSize(find.byType(BottomSheet)).height;

      await tester.tap(find.text('Second'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // The old rows are still leaving while the new ones come in.
      expect(find.text('Full 0'), findsOneWidget);
      expect(find.text('Small 0'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Full 0'), findsNothing);
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        lessThan(fullHeight),
      );

      await tester.tap(find.text('Small 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // A check answers the pick while the sheet is still up.
      expect(
        tester
            .widgetList<SettingsChoiceMark>(find.byType(SettingsChoiceMark))
            .where((mark) => mark.selected),
        hasLength(1),
      );
      expect(selections, isEmpty);
      await tester.tap(find.text('Small 0'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(selections, [('s1', 'second')]);
      expect(find.byType(DownloadServicePicker), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (name, size, computer) in [
    ('tablet', const Size(800, 1280), false),
    ('computer', const Size(1280, 800), true),
  ]) {
    testWidgets('a Material $name shows the refreshed sheet and its keys', (
      tester,
    ) async {
      debugDesktopPlatformOverride = computer;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final selections = await _openPhonePicker(tester, size: size);
      expect(find.byType(AppChoiceChip), findsNWidgets(2));
      expect(find.byType(SongSheetHeader), findsOneWidget);
      // The sheet keeps a readable width on a wide screen.
      expect(
        tester.getSize(find.byType(DownloadServicePicker)).width,
        lessThanOrEqualTo(640),
      );

      // A focused row takes Enter as a tap.
      Focus.of(tester.element(find.text('Full 1'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selections, [('f1', 'first')]);
      expect(find.byType(DownloadServicePicker), findsNothing);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(DownloadServicePicker), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a service picture still loading holds a tile, not a hole', (
    tester,
  ) async {
    await _openPhonePicker(tester, services: _PictureLoading.new);
    final chip = find.widgetWithText(AppChoiceChip, 'Second');
    final tile = find.descendant(
      of: chip,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox &&
            widget.color.a > 0 &&
            widget.color.a < 0.5 &&
            tester.getSize(find.byWidget(widget)) == const Size(18, 18),
      ),
    );
    expect(tile, findsOneWidget);
  });

  testWidgets('a phone with reduced motion closes at once', (tester) async {
    final selections = await _openPhonePicker(tester, reduceMotion: true);
    await tester.tap(find.text('Second'));
    await tester.pump();
    expect(find.text('Full 0'), findsNothing);
    await tester.tap(find.text('Small 0'));
    expect(selections, [('s0', 'second')]);
    // A second tap while the sheet leaves picks nothing more.
    await tester.tap(find.text('Small 1'), warnIfMissed: false);
    await tester.pump();
    expect(selections, [('s0', 'second')]);
    await tester.pumpAndSettle();
    expect(find.byType(DownloadServicePicker), findsNothing);
  });
}

/// [_TwoServices] with a picture for the second that never finishes loading.
class _PictureLoading extends _TwoServices {
  @override
  ExtensionState build() {
    final state = super.build();
    return state.copyWith(
      extensions: [
        state.extensions.first,
        state.extensions.last.copyWith(iconPath: 'service-picture.png'),
      ],
    );
  }
}

/// Two services whose quality lists differ.
class _TwoServices extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      Extension(
        id: 'first',
        name: 'first',
        displayName: 'First',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasDownloadProvider: true,
        qualityOptions: [
          QualityOption(id: 'f0', label: 'Full 0'),
          QualityOption(id: 'f1', label: 'Full 1'),
          QualityOption(id: 'f2', label: 'Full 2'),
        ],
      ),
      Extension(
        id: 'second',
        name: 'second',
        displayName: 'Second',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasDownloadProvider: true,
        qualityOptions: [
          QualityOption(id: 's0', label: 'Small 0'),
          QualityOption(id: 's1', label: 'Small 1'),
        ],
      ),
    ],
  );

  @override
  void refreshEnabledExtensionHealth({bool force = false}) {}

  @override
  Future<ExtensionHealthStatus?> checkExtensionHealth(
    String extensionId, {
    bool force = false,
  }) async => null;
}

Future<List<(String, String)>> _openPhonePicker(
  WidgetTester tester, {
  bool reduceMotion = false,
  Size size = const Size(393, 852),
  ExtensionNotifier Function() services = _TwoServices.new,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final selections = <(String, String)>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        extensionProvider.overrideWith(services),
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => DownloadServicePicker.show(
                context,
                trackName: 'Example track',
                recommendedService: 'first',
                onSelect: (quality, service) =>
                    selections.add((quality, service)),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return selections;
}

bool _isMark(Widget widget, IconData icon) =>
    widget is AppIcon && widget.icon == icon;
