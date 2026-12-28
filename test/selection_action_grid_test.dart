import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton;
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/selection_action_button.dart';

import 'support/tooltip_finder.dart';

Widget _app(bool mornye, Widget child) => ProviderScope(
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: child),
    ),
  ),
);

void main() {
  for (final mornye in [false, true]) {
    for (final (width, columns, itemWidth) in [
      (360.0, 2, 176.0),
      (960.0, 3, 944 / 3),
      (1280.0, 4, 314.0),
    ]) {
      testWidgets('selection grid geometry ($mornye, $columns columns)', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var tapped = -1;
        await tester.pumpWidget(
          _app(
            mornye,
            Builder(
              builder: (context) => SelectionActionGrid(
                children: [
                  for (var index = 0; index < 5; index++)
                    SelectionActionButton(
                      key: ValueKey(index),
                      icon: Icons.edit,
                      label: 'Action $index',
                      onPressed: () => tapped = index,
                      colorScheme: Theme.of(context).colorScheme,
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final first = tester.getRect(find.byKey(const ValueKey(0)));
        for (var index = 0; index < 5; index++) {
          final rect = tester.getRect(find.byKey(ValueKey(index)));
          expect(rect.width, closeTo(itemWidth, 0.001));
          expect(
            rect.left,
            closeTo((index % columns) * (itemWidth + 8), 0.001),
          );
          expect(
            rect.top,
            closeTo(first.top + (index ~/ columns) * (first.height + 8), 0.001),
          );
        }
        await tester.tap(find.text('Action 4'));
        expect(tapped, 4);
        expect(tester.takeException(), isNull);
      });
    }

    if (!mornye) {
      testWidgets('selection grid retains conditional actions', (tester) async {
        // Material shows the panel only on a TV; elsewhere it has the
        // floating bar.
        debugAndroidTvOverride = true;
        addTearDown(() => debugAndroidTvOverride = null);
        var queued = false;
        var converted = false;
        for (final (selectedCount, eligibleCount, canQueue) in [
          (0, 0, true),
          (1, 0, true),
          (1, 1, false),
          (1, 1, true),
          (0, 0, true),
        ]) {
          converted = false;
          await tester.pumpWidget(
            _app(
              false,
              LibraryTrackSelectionBar(
                selectedCount: selectedCount,
                allSelected: false,
                onClose: () {},
                onToggleSelectAll: () {},
                bottomPadding: 0,
                onReEnrich: (_) {},
                onConvert: () => converted = true,
                onReplayGain: ({required remove}) {},
                onDelete: () {},
                flacEligibleCount: eligibleCount,
                onQueueFlac: canQueue ? () => queued = true : null,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final queue = find.byWidgetPredicate(
            (widget) =>
                widget is SelectionActionButton &&
                widget.icon == Icons.download_for_offline_outlined,
          );
          final hasQueue = eligibleCount > 0 && canQueue;
          expect(queue, hasQueue ? findsOneWidget : findsNothing);
          expect(
            find.byType(SelectionActionButton),
            findsNWidgets(hasQueue ? 7 : 6),
          );
          await tester.tap(
            find.byWidgetPredicate(
              (widget) =>
                  widget is SelectionActionButton &&
                  widget.icon == Icons.swap_horiz,
            ),
          );
          expect(converted, selectedCount > 0);
          if (hasQueue) {
            await tester.tap(queue);
            expect(queued, isTrue);
          }
          expect(tester.takeException(), isNull);
        }
      });
    }

    if (mornye) {
      testWidgets('Mornye keeps every action in its bar, More or the bin', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final done = <String>[];
        await tester.pumpWidget(
          _app(
            mornye,
            Align(
              alignment: Alignment.bottomCenter,
              child: LibraryTrackSelectionBar(
                selectedCount: 1,
                allSelected: false,
                onClose: () {},
                onToggleSelectAll: () {},
                bottomPadding: 0,
                onReEnrich: (_) => done.add('tags'),
                onConvert: () => done.add('convert'),
                onReplayGain: ({required remove}) =>
                    done.add(remove ? 'gain off' : 'gain'),
                onDelete: () => done.add('delete'),
                flacEligibleCount: 1,
                onQueueFlac: () => done.add('flac'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = lookupAppLocalizations(const Locale('en'));
        Future<void> run(String label) async {
          var action = find.text(label);
          if (action.evaluate().isEmpty) {
            await tester.tap(find.text('More'));
            await tester.pumpAndSettle();
            action = find.text(label);
          }
          await tester.tap(action);
          await tester.pumpAndSettle();
        }

        await run(l10n.trackConvertFormat);
        await run(l10n.trackReplayGain);
        await run(l10n.trackRemoveReplayGain);
        await run(l10n.queueFlacAction);
        await tester.tap(findByTooltip('Delete'));
        await tester.pumpAndSettle();
        expect(done, ['convert', 'gain', 'gain off', 'flac', 'delete']);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a Mornye computer has one line of glass ($mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var closed = false;
      var toggled = false;
      var deleted = false;
      await tester.pumpWidget(
        _app(
          mornye,
          Align(
            alignment: Alignment.bottomCenter,
            child: LibraryTrackSelectionBar(
              selectedCount: 2,
              allSelected: false,
              onClose: () => closed = true,
              onToggleSelectAll: () => toggled = true,
              bottomPadding: 0,
              onReEnrich: (_) {},
              onConvert: () {},
              onReplayGain: ({required remove}) {},
              onDelete: () => deleted = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final line = find.byKey(const ValueKey('mornye-selection-line'));
      if (!mornye) {
        expect(line, findsNothing);
        expect(find.byType(DesktopGlyphButton), findsNothing);
        return;
      }
      expect(tester.getSize(line).height, 44);
      await tester.tap(findByTooltip('Delete'));
      expect(deleted, isTrue);
      expect(tester.widget<Text>(find.text('2 selected')).style?.fontSize, 13);
      await tester.tap(findByTooltip('Close'));
      // Select All is the last row of the line's menu.
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(toggled, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
