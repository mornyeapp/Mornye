import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/playlist_screen.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/collection_header_actions.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

void main() {
  for (final mornye in [false, true]) {
    testWidgets('the albums and songs of an artist dissolve in '
        '(Mornye: $mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      const backend = MethodChannel('com.zarz.mornye/backend');
      final messenger = tester.binding.defaultBinaryMessenger;
      final answer = Completer<String>();
      messenger.setMockMethodCallHandler(
        backend,
        (call) async =>
            call.method == 'getProviderMetadata' ? answer.future : null,
      );
      addTearDown(() async {
        await PlatformBridge.clearTrackCache();
        messenger.setMockMethodCallHandler(backend, null);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ArtistScreen(
              extensionId: 'example-metadata',
              artistId: 'arrival-$mornye',
              artistName: 'Example Artist',
            ),
          ),
        ),
      );
      await tester.pump();
      answer.complete(
        jsonEncode({
          'artist_info': {'name': 'Example Artist'},
          'albums': [
            {'id': 'one', 'name': 'An Album', 'album_type': 'album'},
          ],
          'top_tracks': [
            {'id': 'one', 'name': 'A Song', 'artists': 'Example Artist'},
          ],
        }),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final fade = tester.widget<SliverFadeTransition>(
        find
            .ancestor(
              of: find.text('An Album', skipOffstage: false),
              matching: find.byType(SliverFadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, lessThan(0.9));
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(fade.opacity.value, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 6));
      expect(tester.takeException(), isNull);
    });

    for (final album in [false, true]) {
      testWidgets('the songs of ${album ? 'an album' : 'a playlist'} dissolve '
          'in and leave the header where it is (Mornye: $mornye)', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(390, 920);
        addTearDown(tester.view.reset);
        const backend = MethodChannel('com.zarz.mornye/backend');
        final messenger = tester.binding.defaultBinaryMessenger;
        final answer = Completer<String>();
        messenger.setMockMethodCallHandler(
          backend,
          (call) async =>
              call.method == 'getProviderMetadata' ? answer.future : null,
        );
        addTearDown(() async {
          await PlatformBridge.clearTrackCache();
          messenger.setMockMethodCallHandler(backend, null);
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: album
                  ? AlbumScreen(
                      extensionId: 'example-metadata',
                      albumId: 'arrival-$mornye',
                      albumName: 'Example Album',
                    )
                  : const PlaylistScreen(
                      metadataProviderId: 'example-metadata',
                      playlistId: 'arrival',
                      playlistName: 'Example List',
                      tracks: [],
                    ),
            ),
          ),
        );
        await tester.pump();
        final actions = find.byType(CollectionHeaderActions).last;
        final late = find.byType(HeaderLateLine);
        final headerBones = find.descendant(
          of: late,
          matching: find.byType(SkeletonBox),
        );
        final line = find.descendant(
          of: late,
          matching: find.text(album ? 'Example Artist' : '1 song'),
        );
        expect(headerBones, findsNWidgets(album ? 2 : 1));
        expect(line, findsNothing);
        final place = tester.getRect(actions);
        // The buttons of the large Material cover, by fill and glyph.
        final buttons = find.byType(HeroRowButton);
        List<Color?> tones() => [
          for (var i = 0; i < buttons.evaluate().length; i++) ...[
            tester
                .widgetList<Material>(
                  find.descendant(
                    of: buttons.at(i),
                    matching: find.byType(Material),
                  ),
                )
                .last
                .color,
            IconTheme.of(
              tester.element(
                find
                    .descendant(of: buttons.at(i), matching: find.byType(Icon))
                    .last,
              ),
            ).color,
          ],
        ];
        final off = tones();
        expect(off, mornye ? isEmpty : isNotEmpty);

        final info = {'name': 'Example Album', 'release_date': '2025-01-02'};
        answer.complete(
          jsonEncode({
            'album_info': info,
            'playlist_info': {'name': 'Example List'},
            'track_list': [
              {
                'id': 'one',
                'name': 'A Song',
                'artists': 'Example Artist',
                'album_artist': 'Example Artist',
                'release_date': '2025-01-02',
              },
            ],
          }),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        // The words and the first song come up through their bones.
        expect(line, findsOneWidget);
        expect(headerBones, findsNWidgets(album ? 2 : 1));
        final song = tester.widget<SliverFadeTransition>(
          find
              .ancestor(
                of: find.text('A Song'),
                matching: find.byType(SliverFadeTransition),
              )
              .first,
        );
        expect(song.opacity.value, lessThan(0.9));
        await tester.pump(const Duration(milliseconds: 48));
        final waking = tones();
        for (var frame = 0; frame < 60; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getRect(actions), place);
        }
        for (final (i, tone) in tones().indexed) {
          expect(tone, isNot(off[i]));
          expect(waking[i], isNot(anyOf(off[i], tone)));
        }
        expect(song.opacity.value, 1);
        expect(find.byType(SkeletonBox), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
