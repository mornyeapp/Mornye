import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/conversion_size.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/convert_size_bars.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

import 'support/fixed_settings.dart';

class _Loved extends Notifier<bool> {
  @override
  bool build() => false;
  void turn() => state = !state;
}

final _loved = NotifierProvider<_Loved, bool>(_Loved.new);

void main() {
  late List<String> ran;

  Future<void> open(WidgetTester tester) async {
    ran = [];
    tester.view
      ..physicalSize = const Size(411, 890)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ContextMenuAction love(WidgetRef ref) => ContextMenuAction(
      icon: Icons.favorite_border,
      label: 'Add to Loved',
      kind: MenuKind.love,
      stays: true,
      checked: ref.watch(_loved),
      onSelected: () => ref.read(_loved.notifier).turn(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showContextMenu(
                  context,
                  position: Offset.zero,
                  subject: const MenuSubject(
                    title: 'Harbor Lights',
                    subtitle: 'Mara Lindqvist',
                  ),
                  groups: [
                    [
                      ContextMenuAction(
                        icon: Icons.playlist_play,
                        label: 'Play next',
                        kind: MenuKind.playNext,
                        onSelected: () => ran.add('next'),
                      ),
                      ContextMenuAction(
                        icon: Icons.favorite_border,
                        label: 'Add to Loved',
                        kind: MenuKind.love,
                        live: love,
                        stays: true,
                        onSelected: () {},
                      ),
                    ],
                    [
                      ContextMenuAction(
                        icon: Icons.edit_outlined,
                        label: 'Edit details',
                        kind: MenuKind.editDetails,
                        onSelected: () => ran.add('edit'),
                      ),
                      ContextMenuAction(
                        icon: Icons.swap_horiz,
                        label: 'Convert',
                        kind: MenuKind.convert,
                        onSelected: () => showAppModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (sheet) => BatchConvertSheet(
                            formats: const ['MP3', 'FLAC'],
                            title: 'Convert song',
                            confirmLabel: 'Go',
                            sources: const [
                              ConversionSource(
                                format: 'FLAC',
                                bytes: 60000000,
                                seconds: 240,
                              ),
                            ],
                            onConvert: (format, _, _, _, _) {
                              ran.add(format);
                              Navigator.pop(sheet);
                            },
                          ),
                        ),
                      ),
                      ContextMenuAction(
                        icon: Icons.folder_open,
                        label: 'Choose a folder',
                        kind: MenuKind.asks,
                        onSelected: () async => ran.add('folder'),
                      ),
                      ContextMenuAction(
                        icon: Icons.delete_outline,
                        label: 'Delete file',
                        kind: MenuKind.asks,
                        destructive: true,
                        onSelected: () async {
                          final yes = await showAppConfirmDialog(
                            context,
                            title: 'Delete this song?',
                            message: 'It cannot be undone.',
                            confirmLabel: 'Delete',
                            destructive: true,
                          );
                          ran.add('delete: $yes');
                        },
                      ),
                    ],
                  ],
                ),
                child: const Text('More'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
  }

  testWidgets('love answers in place and the menu stays', (tester) async {
    await open(tester);
    expect(find.text('Love'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('song-menu-love')));
    await tester.pumpAndSettle();
    expect(find.text('Loved'), findsOneWidget);
    expect(find.text('Harbor Lights'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Convert is a page of the same sheet, with a way back', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Convert song'), findsOneWidget);
    expect(find.byType(ConvertSizeBars), findsOneWidget);
    expect(find.text('About 9.2 MB'), findsOneWidget);
    await tester.tap(find.text('128k'));
    await tester.pumpAndSettle();
    expect(find.text('About 3.7 MB'), findsOneWidget);

    // Back twice: the tools, then the menu, all in the one sheet.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Edit details'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Delete file'), findsOneWidget);

    // Asked again it opens again, and its answer closes the whole sheet.
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(ran, ['MP3']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a removal asks inside the sheet', (tester) async {
    await open(tester);
    await tester.tap(find.text('Delete file'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Delete this song?'), findsOneWidget);
    // Turning back is a no, and the menu is there again.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(ran, ['delete: false']);
    await tester.tap(find.text('Delete file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(ran, ['delete: false', 'delete: true']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row that opens nothing here closes the menu', (tester) async {
    await open(tester);
    await tester.tap(find.text('Choose a folder'));
    await tester.pumpAndSettle();
    expect(ran, ['folder']);
    expect(find.byType(BottomSheet), findsNothing);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit details'));
    await tester.pumpAndSettle();
    expect(ran, ['folder', 'edit']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
