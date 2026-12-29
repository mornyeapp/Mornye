import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';

import 'support/fixed_settings.dart';

class _Round extends Notifier<int> {
  @override
  int build() => 0;
  void next() => state++;
}

final _round = NotifierProvider<_Round, int>(_Round.new);

/// Finds the colours of a cover only once the menu is on its way.
class _LateCover extends PlayerArtworkPalette {
  static final scheme = ColorScheme.fromSeed(
    seedColor: Colors.red,
    brightness: Brightness.dark,
  );

  @override
  ColorScheme? peek(String source, Brightness brightness) => null;

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) =>
      Future.delayed(const Duration(milliseconds: 60), () => scheme);
}

void main() {
  late List<String> ran;
  late ProviderContainer container;

  Future<void> open(WidgetTester tester) async {
    ran = [];
    tester.view
      ..physicalSize = const Size(411, 890)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PlayerArtworkTheme.debugPalette = _LateCover();
    addTearDown(() => PlayerArtworkTheme.debugPalette = null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.dark(),
          builder: (_, child) => MaterialMotionScope(
            tier: MaterialMotionTier.flagship,
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSongMenu(
                  context,
                  lifts: false,
                  menu: (_, ref) {
                    final round = ref.watch(_round);
                    return SongMenu(
                      subject: MenuSubject(
                        title: 'Harbor Lights',
                        art: '/covers/red.jpg',
                        arts: List.of(const []),
                      ),
                      groups: [
                        [
                          for (final label in ['Start radio', 'Not interested'])
                            ContextMenuAction(
                              icon: Icons.radio,
                              label: label,
                              onSelected: () => ran.add('$label $round'),
                            ),
                          ContextMenuAction(
                            icon: Icons.album,
                            label: 'Plays',
                            value: round < 2 ? 'few' : 'many',
                            onSelected: () {},
                          ),
                        ],
                      ],
                    );
                  },
                ),
                child: const Text('More'),
              ),
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(tester.element(find.text('More')));
    await tester.tap(find.text('More'));
    await tester.pump();
  }

  List<Widget> rows(WidgetTester tester) =>
      tester.widgetList(find.byType(SettingsItem)).toList();

  testWidgets('a menu read again keeps its rows and runs the newest action', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    final before = rows(tester);
    expect(before, hasLength(3));

    container.read(_round.notifier).next();
    await tester.pump();
    for (final (index, row) in rows(tester).indexed) {
      expect(row, same(before[index]));
    }

    container.read(_round.notifier).next();
    await tester.pump();
    expect(find.text('many'), findsOneWidget);

    container.read(_round.notifier).next();
    await tester.pump();
    await tester.tap(find.text('Start radio'));
    await tester.pumpAndSettle();
    expect(ran, ['Start radio 3']);
  });

  testWidgets('the rows take the accents of a late cover once at rest', (
    tester,
  ) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 50));
    Color accent() =>
        Theme.of(tester.element(find.text('Start radio'))).colorScheme.primary;
    final before = rows(tester).first;
    final first = accent();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      expect(rows(tester).first, same(before));
    }
    expect(accent(), first);
    await tester.pumpAndSettle();
    expect(accent(), _LateCover.scheme.primary);
    expect(first, isNot(accent()));
  });
}
