import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/metadata_text_field.dart';

Future<void> _openSheet(
  WidgetTester tester,
  List<Map<String, String>> saved,
  List<bool?> results, {
  Map<String, String> initialValues = const {'title': 'Song'},
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                results.add(
                  await EditMetadataSheet(
                    colorScheme: Theme.of(context).colorScheme,
                    initialValues: initialValues,
                    filePath: '/music/song.flac',
                    durationMs: 0,
                    artistTagMode: 'all',
                    saveTags: (metadata) async {
                      saved.add(metadata);
                      return null;
                    },
                  ).show(context),
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
  expect(find.byType(EditMetadataSheet), findsOneWidget);
}

Finder get _titleField => find.byWidgetPredicate(
  (widget) => widget is EditableText && widget.controller.text == 'Song',
);

Future<void> _pressBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'lyrics lookup sends the song credits instead of the album artist',
    (tester) async {
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger = tester.binding.defaultBinaryMessenger;
      final requests = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getEnabledLyricsProviders') return '["example"]';
        if (call.method == 'getLyricsFromProvider') {
          requests.add(call.arguments);
          return '{"unavailable":true}';
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await _openSheet(
        tester,
        [],
        [],
        initialValues: const {
          'title': 'Song',
          'artist': 'Main, Guest',
          'album_artist': 'Collection',
        },
      );
      final button = find.byKey(const ValueKey('find-lyrics-online'));
      await tester.dragUntilVisible(
        button,
        find
            .descendant(
              of: find.byType(EditMetadataSheet),
              matching: find.byType(ListView),
            )
            .first,
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      final l10n = tester.element(button).l10n;
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(requests, [containsPair('artist_name', 'Main, Guest')]);
      expect(find.text(l10n.nowPlayingLyricsSearchFailed), findsOneWidget);
      expect(find.text(l10n.dialogRetry), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('opening the keyboard, editing and undoing keep the other '
      'metadata fields intact', (tester) async {
    await _openSheet(tester, [], []);
    await tester.tap(_titleField);
    await tester.pumpAndSettle();
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is MetadataTextField) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (final bottom in [100.0, 200.0, 300.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: bottom);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(builds, 0);
    for (final text in ['Edit', 'Edited', 'Song']) {
      tester.testTextInput.enterText(text);
      await tester.pump();
      expect(find.text(text), findsOneWidget);
    }
    expect(builds, 0);
    await _pressBack(tester);
    expect(find.byType(EditMetadataSheet), findsNothing);
  });

  testWidgets('back without edits closes the tag editor', (tester) async {
    final results = <bool?>[];
    await _openSheet(tester, [], results);
    await _pressBack(tester);
    expect(find.byType(EditMetadataSheet), findsNothing);
    expect(find.text('Discard Changes?'), findsNothing);
    expect(results, [null]);
  });

  testWidgets('back with edits asks before discarding them', (tester) async {
    final results = <bool?>[];
    await _openSheet(tester, [], results);
    await tester.enterText(_titleField, 'Edited song');
    await tester.pump();
    await _pressBack(tester);
    expect(find.text('Discard Changes?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(EditMetadataSheet), findsOneWidget);
    expect(find.text('Edited song'), findsOneWidget);

    await _pressBack(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(EditMetadataSheet), findsNothing);
    expect(results, [null]);
  });

  testWidgets(
    'a folded advanced edit still asks on Back and saves only the switch',
    (tester) async {
      final saved = <Map<String, String>>[];
      final results = <bool?>[];
      await _openSheet(tester, saved, results);
      final list = find
          .descendant(
            of: find.byType(EditMetadataSheet),
            matching: find.byType(ListView),
          )
          .first;
      final header = find.text('Advanced');
      await tester.dragUntilVisible(header, list, const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(header);
      await tester.pumpAndSettle();
      final explicit = find.text('Explicit');
      await tester.ensureVisible(explicit);
      await tester.pumpAndSettle();
      await tester.tap(explicit);
      await tester.pumpAndSettle();
      await tester.ensureVisible(header);
      await tester.pumpAndSettle();
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(explicit, findsNothing);
      await _pressBack(tester);
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved.single, {'explicit': '1'});
      expect(results, [true]);
    },
  );

  testWidgets('saving edits closes the editor without asking', (tester) async {
    final saved = <Map<String, String>>[];
    final results = <bool?>[];
    await _openSheet(tester, saved, results);
    await tester.enterText(_titleField, 'Edited song');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsNothing);
    expect(find.byType(EditMetadataSheet), findsNothing);
    expect(saved.single, {'title': 'Edited song'});
    expect(results, [true]);
  });

  testWidgets('a Material phone saves from a wide button at the bottom', (
    tester,
  ) async {
    await _openSheet(tester, [], []);
    final save = find.widgetWithText(ExpressiveButton, 'Save');
    // One Save only: the header no longer carries its own.
    expect(save, findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    final box = tester.getRect(save);
    expect(box.width, greaterThan(430 - 2 * 24));
    expect(box.bottom, greaterThan(932 - 96));
    expect(box.top, greaterThan(tester.getRect(_titleField).bottom));
    // The section is a quiet label over the fields, with no card around.
    expect(
      find.ancestor(
        of: find.text('Metadata'),
        matching: find.byType(AppContentCard),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  Future<void> pumpEditor(WidgetTester tester, {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: theme ?? AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: EditMetadataSheet(
                colorScheme: Theme.of(context).colorScheme,
                initialValues: const {'title': 'Song'},
                filePath: '/music/song.flac',
                durationMs: 0,
                artistTagMode: 'all',
              ),
            ),
          ),
        ),
      ),
    );
    // The embedded cover read never finishes here, so no pumpAndSettle.
    await tester.pump(const Duration(milliseconds: 500));
  }

  for (final (name, theme) in [
    ('dark', AppTheme.dark()),
    ('light', AppTheme.light()),
  ]) {
    testWidgets('a field has the box of the choices above it ($name)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpEditor(tester, theme: theme);
      final box = find
          .ancestor(
            of: find.text('Auto-fill from online'),
            matching: find.byType(Material),
          )
          .first;
      final choice = tester.widget<Material>(box);
      final field = find.ancestor(
        of: _titleField,
        matching: find.byType(InputDecorator),
      );
      final decoration = tester.widget<InputDecorator>(field).decoration;
      final border = decoration.enabledBorder! as OutlineInputBorder;
      expect(decoration.fillColor, choice.color);
      expect(border.borderRadius, choice.borderRadius);
      expect(border.borderSide, BorderSide.none);
      final rect = tester.getRect(field);
      final choiceRect = tester.getRect(box);
      expect(rect.size, choiceRect.size);
      expect(rect.left, choiceRect.left);
      // Its text starts where the choice's and its own label do.
      final start = tester.getRect(find.text('Auto-fill from online')).left;
      expect(tester.getRect(_titleField).left, start);
      expect(tester.getRect(find.text('Title')).left, start);
      final node = tester.getSemantics(_titleField);
      expect(node.label, 'Title');
      expect(node.flagsCollection.isTextField, isTrue);
      semantics.dispose();
    });

    testWidgets('auto-fill opens from the box a choice has ($name)', (
      tester,
    ) async {
      await pumpEditor(tester, theme: theme);
      Finder box(String text) => find
          .ancestor(of: find.text(text), matching: find.byType(Material))
          .first;
      final section = tester.widget<Material>(box('Auto-fill from online'));
      final sectionBox = tester.getRect(box('Auto-fill from online'));
      expect(sectionBox.height, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Auto-fill from online'));
      await tester.pump(const Duration(milliseconds: 500));
      const source = 'Automatic (provider priority)';
      final choice = tester.widget<Material>(box(source));
      expect(choice.color, section.color);
      expect(choice.borderRadius, section.borderRadius);
      final choiceBox = tester.getRect(box(source));
      expect(choiceBox.size, sectionBox.size);
      expect(choiceBox.left, sectionBox.left);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('opening auto-fill leaves the song fields alone', (tester) async {
    await pumpEditor(tester);
    var rebuilt = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is MetadataTextField) rebuilt++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    const frame = Duration(microseconds: 8333);
    final header = find.text('Auto-fill from online');
    await tester.tap(header);
    await tester.pump();
    await tester.pump(frame);
    expect(find.text('Automatic (provider priority)'), findsOneWidget);
    expect(rebuilt, 0);
    await tester.tap(header);
    await tester.pump();
    await tester.pump(frame);
    expect(rebuilt, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Find metadata with no field chosen says to choose one', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.text('Auto-fill from online'));
    await tester.pump(const Duration(milliseconds: 500));
    final findButton = find.text('Find metadata');
    await tester.ensureVisible(findButton);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(findButton);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Select at least one field to auto-fill'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
