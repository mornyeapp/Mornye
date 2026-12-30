import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart'
    show FlutterMemoryAllocations, ObjectCreated, ObjectEvent;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/lyrics_editor_sheet.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';

import 'support/tooltip_finder.dart';

class _Player implements MusicPlayerController {
  final seeks = <Duration>[];
  int playPauseCalls = 0;

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<void> togglePlayPause(bool playing) async => playPauseCalls++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Events extends SourceMetadataEvents {
  final published = <String>[];

  @override
  Future<void> publish(String source) async => published.add(source);
}

const _source = '/music/Album/song.flac';

const _item = MediaItem(
  id: _source,
  title: 'Song',
  artist: 'Artist',
  duration: Duration(minutes: 3),
  extras: {'source': _source},
);

void main() {
  late StreamController<PlaybackState> playback;
  late _Player player;
  late _Events events;
  late List<String> saved;
  late List<String> savedSources;

  setUp(() {
    playback = StreamController<PlaybackState>.broadcast();
    player = _Player();
    events = _Events();
    saved = [];
    savedSources = [];
  });
  tearDown(() => playback.close());

  Future<PlayerMetadataController> open(
    WidgetTester tester,
    String lyrics, {
    bool desktop = false,
    bool mornye = false,
    Brightness brightness = Brightness.dark,
    MediaItem item = _item,
    Size phone = const Size(400, 860),
    Future<void> Function(PlayerMetadataController metadata)? beforeBuild,
  }) async {
    tester.view.physicalSize = desktop ? const Size(1280, 900) : phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDesktopPlatformOverride = desktop;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final metadata = PlayerMetadataController(
      readMetadata: (path) async => {
        'lyrics': path.contains('next') ? '[00:02.00]Next lyrics' : lyrics,
      },
      parseLyrics: (raw) async => LyricsParser.parse(raw),
      saveOnlineLyrics: (source, raw) async {
        savedSources.add(source);
        saved.add(raw);
      },
      metadataEvents: events,
    );
    addTearDown(metadata.dispose);
    await metadata.load(item);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
          musicPlayerControllerProvider.overrideWithValue(player),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(brightness) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openLyricsEditor(context, metadata),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 12)));
    await tester.pump();
    await tester.tap(find.text('open'));
    await beforeBuild?.call(metadata);
    await tester.pumpAndSettle();
    return metadata;
  }

  for (final source in [
    _source,
    'content://example.documents/tree/music/document/original.flac',
  ]) {
    for (final desktop in [false, true]) {
      testWidgets(
        'saves the original song after playback advances ($source, desktop: $desktop)',
        (tester) async {
          final original = _item.copyWith(
            extras: {
              'source': source,
              if (source.startsWith('content://'))
                'resolvedSource': '/cache/original.flac',
            },
          );
          final metadata = await open(
            tester,
            '[00:01.00]Original lyrics',
            desktop: desktop,
            item: original,
          );
          await tester.enterText(
            find.byType(TextField),
            'Edited original lyrics',
          );
          await tester.pump();
          final next = _item.copyWith(
            id: 'next',
            title: 'Next song',
            extras: const {
              'source': 'content://example.documents/next.flac',
              'resolvedSource': '/cache/next.flac',
            },
          );
          await metadata.load(next);
          await tester.pump();
          expect(find.text('Edited original lyrics'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
          await tester.pumpAndSettle();
          expect(savedSources, [source]);
          expect(saved, ['[00:01.00]Edited original lyrics']);
          expect(events.published, [source]);
          expect(metadata.item?.id, next.id);
          expect(metadata.rawLyrics, '[00:02.00]Next lyrics');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('the editor snapshots lyrics before its route builds', (
    tester,
  ) async {
    final metadata = await open(
      tester,
      '[00:01.00]Original lyrics',
      beforeBuild: (metadata) async {
        await metadata.load(
          _item.copyWith(
            id: 'next',
            title: 'Next song',
            extras: const {'source': '/music/next.flac'},
          ),
        );
      },
    );
    expect(metadata.rawLyrics, '[00:02.00]Next lyrics');
    expect(find.widgetWithText(TextField, 'Original lyrics'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Next lyrics'), findsNothing);
  });

  for (final mornye in [false, true]) {
    testWidgets('sync controls only affect the edited song (Mornye: $mornye)', (
      tester,
    ) async {
      final metadata = await open(
        tester,
        '[00:01.00]Original lyrics',
        mornye: mornye,
      );
      const notPlaying = 'This song is no longer playing';
      expect(find.textContaining(notPlaying), findsNothing);
      final oldPlay = tester
          .widgetList<AppIconButton>(find.byType(AppIconButton))
          .singleWhere((button) => button.tooltip == 'Play')
          .onPressed!;
      await metadata.load(
        _item.copyWith(
          id: 'next',
          title: 'Next song',
          extras: const {'source': '/music/next.flac'},
        ),
      );
      // A pointer release can arrive before the old icon has been replaced.
      oldPlay();
      expect(player.playPauseCalls, 0);
      playback.add(PlaybackState(updatePosition: const Duration(seconds: 90)));
      await tester.pumpAndSettle();
      // The greyed sync tools say why.
      expect(find.textContaining(notPlaying), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lyrics-editor-set-time')));
      await tester.tap(find.text('00:01.00'));
      await tester.tap(findByTooltip('Play'));
      await tester.pump();
      expect(find.text('00:01.00'), findsOneWidget);
      expect(find.text('01:30.00'), findsNothing);
      expect(player.seeks, isEmpty);
      expect(player.playPauseCalls, 0);
      final seek = tester.widget<PlaybackSeekSlider>(
        find.byType(PlaybackSeekSlider),
      );
      expect(seek.duration, Duration.zero);
      // A gesture that began before the change cannot seek the next song.
      await seek.onSeek(const Duration(seconds: 25));
      expect(player.seeks, isEmpty);
      // Manual timestamp adjustments and text edits remain usable.
      await tester.tap(find.text('+0.1'));
      await tester.pump();
      expect(find.text('00:01.10'), findsOneWidget);
      await metadata.load(_item);
      await tester.pumpAndSettle();
      expect(find.textContaining(notPlaying), findsNothing);
      await tester.tap(find.text('00:01.10'));
      await tester.tap(find.byKey(const ValueKey('lyrics-editor-set-time')));
      await tester.pump();
      expect(player.seeks, [const Duration(milliseconds: 1100)]);
      expect(find.text('01:30.00'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
      await tester.pumpAndSettle();
      expect(savedSources, [_source]);
    });
  }

  testWidgets('a draft can be saved after the queue is cleared', (
    tester,
  ) async {
    final metadata = await open(tester, '[00:01.00]Original lyrics');
    await tester.enterText(find.byType(TextField), 'Edited original lyrics');
    await metadata.load(null);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
    await tester.pumpAndSettle();
    expect(savedSources, [_source]);
    expect(saved, ['[00:01.00]Edited original lyrics']);
    expect(metadata.item, isNull);
    expect(metadata.lyrics.isEmpty, isTrue);
  });

  testWidgets(
    'a long song creates controls on demand and keeps distant edits',
    (tester) async {
      var controllers = 0;
      void allocated(ObjectEvent event) {
        if (event is ObjectCreated && event.object is TextEditingController) {
          controllers++;
        }
      }

      FlutterMemoryAllocations.instance.addListener(allocated);
      addTearDown(
        () => FlutterMemoryAllocations.instance.removeListener(allocated),
      );
      final lines = List.generate(240, (i) => 'Line $i');
      await open(tester, lines.join('\n'));
      final fields = find.byType(TextField);
      final opened = controllers;
      expect(opened, isPositive);
      expect(opened, lessThan(40));
      await tester.enterText(fields.first, 'Beginning');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(controllers, opened);

      final scroll = Scrollable.of(tester.element(fields.first)).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Beginning'), findsNothing);
      expect(
        tester.widget<TextField>(fields.last).controller!.text,
        'Line 239',
      );
      await tester.enterText(fields.last, 'Ending');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(fields.first).controller!.text,
        'Beginning',
      );
      expect(controllers, lessThan(100));
      await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
      await tester.pumpAndSettle();
      lines.first = 'Beginning';
      lines.last = 'Ending';
      expect(saved.single, lines.join('\n'));
    },
  );

  for (final desktop in [false, true]) {
    testWidgets(
      'jumping over wrapped lines preserves their height (desktop: $desktop)',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = desktop
            ? 1.0
            : 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final lyrics = List.generate(
          120,
          (i) => switch (i % 8) {
            2 => 'مقطع $i',
            5 => 'Long $i ${'word ' * 18}',
            6 => 'Text $i 🟦',
            _ => 'Line $i',
          },
        ).join('\n');
        Future<ScrollPosition> start() async {
          await open(tester, lyrics, desktop: desktop, mornye: desktop);
          return Scrollable.of(
            tester.element(find.byType(TextField).first),
          ).position;
        }

        final target = find.text('Line 56');
        final slow = await start();
        for (var i = 0; i < 80 && target.evaluate().isEmpty; i++) {
          slow.jumpTo(slow.pixels + slow.viewportDimension * .6);
          await tester.pump();
        }
        expect(target, findsOneWidget);
        final row = tester.getRect(target);
        final offset = slow.pixels;
        await tester.pumpWidget(const SizedBox());
        final direct = await start();
        direct.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.getRect(target), row);
      },
    );
  }

  testWidgets('play and pause leave an active edit in place', (tester) async {
    await open(tester, '[00:01.00]One\n[00:02.00]Two');
    final first = find.byType(TextField).first;
    await tester.enterText(first, 'Revised');
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(first);
    expect(field.focusNode!.hasFocus, isTrue);
    for (final playing in [true, false]) {
      playback.add(PlaybackState(playing: playing));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(findByTooltip(playing ? 'Pause' : 'Play'), findsOneWidget);
      expect(tester.widget<TextField>(first), same(field));
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.controller!.text, 'Revised');
    }
  });

  testWidgets('only the handle follows position ticks within a second', (
    tester,
  ) async {
    await open(tester, '[00:01.00]One\n[00:02.00]Two');
    Future<void> move(int ms) async {
      playback.add(PlaybackState(updatePosition: Duration(milliseconds: ms)));
      await tester.pumpAndSettle();
    }

    await move(1200);
    final elapsed = tester.widget<Text>(find.text('0:01'));
    final total = tester.widget<Text>(find.text('3:00'));
    await move(1800);
    expect(
      tester
          .widget<PlaybackSeekSlider>(find.byType(PlaybackSeekSlider))
          .position,
      const Duration(milliseconds: 1800),
    );
    expect(tester.widget<Text>(find.text('0:01')), same(elapsed));
    expect(tester.widget<Text>(find.text('3:00')), same(total));
    await move(2050);
    expect(find.text('0:02'), findsOneWidget);
    expect(tester.widget<Text>(find.text('3:00')), same(total));
  });

  for (final desktop in [false, true]) {
    testWidgets(
      'passing a timestamp only updates its time (desktop: $desktop)',
      (tester) async {
        await open(
          tester,
          '[00:01.00]One\n[00:02.00]Two\n[00:03.00]Three',
          desktop: desktop,
          mornye: desktop,
        );
        playback.add(PlaybackState(updatePosition: const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        final fields = find.byType(TextField);
        final before = tester.widgetList<TextField>(fields).toList();
        final first = tester.widget<Text>(find.text('00:01.00'));
        final second = tester.widget<Text>(find.text('00:02.00'));
        final third = tester.widget<Text>(find.text('00:03.00'));
        playback.add(PlaybackState(updatePosition: const Duration(seconds: 2)));
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(find.text('00:01.00')), isNot(same(first)));
        expect(tester.widget<Text>(find.text('00:02.00')), isNot(same(second)));
        expect(tester.widget<Text>(find.text('00:03.00')), same(third));
        expect(before, hasLength(3));
        expect(tester.widgetList<TextField>(fields), orderedEquals(before));
      },
    );
  }

  testWidgets('playback within one line leaves its text fields alone', (
    tester,
  ) async {
    await open(tester, '[00:01.00]One\n[00:02.00]Two');
    // Start the clock after the sheet has subscribed to the broadcast.
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 12)));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final before = tester.widgetList<TextField>(fields).toList();
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 15)));
    await tester.pumpAndSettle();
    final slider = tester.widget<PlaybackSeekSlider>(
      find.byType(PlaybackSeekSlider),
    );
    expect(slider.position, const Duration(seconds: 15));
    final after = tester.widgetList<TextField>(fields).toList();
    expect(after, hasLength(2));
    expect(after.first, same(before.first));
    expect(after.last, same(before.last));

    // Seeking back across a timestamp still moves the playing highlight.
    final first = find.text('00:01.00');
    Color? fill() => tester
        .widget<Material>(
          find.ancestor(of: first, matching: find.byType(Material)).first,
        )
        .color;
    expect(fill(), Colors.transparent);
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(
      fill(),
      Theme.of(tester.element(first)).colorScheme.primaryContainer,
    );
  });

  testWidgets('Set time syncs plain lyrics line by line and saves them', (
    tester,
  ) async {
    final metadata = await open(tester, 'First line\nSecond line');
    expect(find.text('Edit lyrics'), findsOneWidget);
    expect(find.text('--:--'), findsNWidgets(2));

    playback.add(
      PlaybackState(updatePosition: const Duration(milliseconds: 12345)),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lyrics-editor-set-time')));
    await tester.pump();
    expect(find.text('00:12.35'), findsOneWidget);

    // The next line is selected; nudge it after stamping.
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 15)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lyrics-editor-set-time')));
    await tester.pump();
    await tester.tap(find.text('+0.1'));
    await tester.pump();
    expect(find.text('00:15.10'), findsOneWidget);

    // A line's time plays from there.
    await tester.tap(find.text('00:12.35'));
    await tester.pump();
    expect(player.seeks, [const Duration(milliseconds: 12350)]);

    await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
    await tester.pumpAndSettle();
    expect(saved, ['[00:12.35]First line\n[00:15.10]Second line']);
    expect(events.published, [_source]);
    expect(find.text('Edit lyrics'), findsNothing);
    expect(find.text('Lyrics saved'), findsOneWidget);
    expect(metadata.lyrics.synced, isTrue);
    expect(metadata.rawLyrics, saved.single);
    expect(tester.takeException(), isNull);
  });

  testWidgets('undoing just one of two edits keeps only the other change', (
    tester,
  ) async {
    await open(
      tester,
      '[00:01.00]<00:01.00>One\n[x-translated:1000:A]\n[00:02.00]Two',
      desktop: true,
      mornye: true,
    );
    final fields = find.byType(TextField);
    final save = find.byKey(const ValueKey('lyrics-editor-save'));
    bool enabled() => tester.widget<DesktopPushButton>(save).onPressed != null;
    await tester.enterText(fields.first, 'Changed');
    await tester.enterText(fields.last, 'Second');
    await tester.pump();
    expect(enabled(), isTrue);
    await tester.enterText(fields.first, ' One ');
    await tester.pump();
    expect(enabled(), isTrue);
    await tester.enterText(fields.last, 'Two');
    await tester.pump();
    expect(enabled(), isFalse);
    await tester.enterText(fields.last, 'Last');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      saved.single,
      '[00:01.00]<00:01.00>One\n[x-translated:1000:A]\n[00:02.00]Last',
    );
  });

  testWidgets(
    'pasting both original lines in one field restores a clean draft',
    (tester) async {
      await open(tester, 'One\nTwo', desktop: true, mornye: true);
      final fields = find.byType(TextField);
      final save = find.byKey(const ValueKey('lyrics-editor-save'));
      bool enabled() =>
          tester.widget<DesktopPushButton>(save).onPressed != null;
      await tester.enterText(fields.first, '');
      await tester.pump();
      expect(enabled(), isTrue);
      await tester.enterText(fields.last, 'One\nTwo');
      await tester.pump();
      expect(enabled(), isFalse);
      await tester.enterText(fields.last, 'One\nOther');
      await tester.pump();
      expect(enabled(), isTrue);
    },
  );

  testWidgets('closing with changes asks before discarding them', (
    tester,
  ) async {
    await open(tester, '[00:01.00]Line');
    // Save waits for a change.
    await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
    await tester.pumpAndSettle();
    expect(find.text('Edit lyrics'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.enterText(find.byType(TextField), 'Edited line');
    await tester.pump();
    await tester.tap(findByTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit lyrics'), findsNothing);
    expect(saved, isEmpty);
  });

  testWidgets('scrolling over a line scrolls the list, not its text', (
    tester,
  ) async {
    await open(
      tester,
      [for (var i = 0; i < 40; i++) '[00:${(i + 10)}.00]Line $i'].join('\n'),
      desktop: true,
    );
    final field = find.widgetWithText(TextField, 'Line 3');
    final before = tester.getTopLeft(field).dy;
    final pointer = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(field));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(field).dy, before - 120);
    // The text keeps its place inside the row.
    final editable = tester.state<EditableTextState>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(editable.renderEditable.offset.pixels, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a line can be inserted and deleted from its menu', (
    tester,
  ) async {
    await open(tester, '[00:01.00]One\n[00:02.00]Two', desktop: true);
    expect(find.byKey(const ValueKey('app-sheet-dialog')), findsOneWidget);
    await tester.tap(findByTooltip('Line actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete line'));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('lyrics-editor-save')));
    await tester.pumpAndSettle();
    expect(saved, ['[00:02.00]Two']);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('a chosen line takes its fill (Mornye: $mornye)', (
      tester,
    ) async {
      await open(tester, 'First line\nSecond line', mornye: mornye);
      final chips = find.text('--:--');
      Color fill(int index) => tester
          .widget<Material>(
            find
                .ancestor(
                  of: chips.at(index),
                  matching: find.byWidgetPredicate(
                    (widget) =>
                        widget is Material &&
                        widget.shape is RoundedRectangleBorder,
                  ),
                )
                .first,
          )
          .color!;
      final scheme = Theme.of(tester.element(chips.first)).colorScheme;
      await tester.tap(chips.at(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 40));
      // Material eases the fill to the chosen line; Mornye swaps it.
      if (mornye) {
        expect(fill(1), scheme.secondaryContainer);
      } else {
        expect(fill(1), isNot(scheme.secondaryContainer));
        expect(fill(1), isNot(scheme.surfaceContainerHighest));
      }
      await tester.pumpAndSettle();
      expect(fill(1), scheme.secondaryContainer);
      expect(fill(0), isNot(scheme.secondaryContainer));
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [400.0, 277.0]) {
    testWidgets('Set time keeps its label $width dp wide', (tester) async {
      await open(tester, 'First line', phone: Size(width, 640));
      final setTime = find.byKey(const ValueKey('lyrics-editor-set-time'));
      final play = findByTooltip('Play');
      // A narrow window gives Set time a row above the round tools.
      expect(
        tester.getCenter(setTime).dy,
        width < 300
            ? lessThan(tester.getCenter(play).dy - 24)
            : closeTo(tester.getCenter(play).dy, 1),
      );
      final label = find.descendant(
        of: setTime,
        matching: find.text('Set time'),
      );
      expect(
        tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Save goes under Cancel where both do not fit', (tester) async {
    await open(tester, 'First line');
    final cancel = find.text('Cancel');
    final save = find.text('Save');
    // Side by side at the end of the sheet while there is room.
    expect(tester.getCenter(save).dy, tester.getCenter(cancel).dy);
    expect(tester.getRect(save).right, greaterThan(340));
    expect(
      tester.getRect(save).left,
      greaterThan(tester.getRect(cancel).right),
    );

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(save).top,
      greaterThan(tester.getRect(cancel).bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a light Mornye editor draws its seek bar in the panel\'s ink', (
    tester,
  ) async {
    await open(
      tester,
      'First line',
      desktop: true,
      mornye: true,
      brightness: Brightness.light,
    );
    final slider = find.byType(MornyePlayerSlider);
    final ink = Theme.of(tester.element(slider)).colorScheme.onSurface;
    // White, the player's color, would not show on the light panel.
    expect(tester.widget<MornyePlayerSlider>(slider).activeColor, ink);
    expect(ink, isNot(Colors.white));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye computer edits lines as plain rows with capsules', (
    tester,
  ) async {
    await open(tester, 'First line\nSecond line', desktop: true, mornye: true);
    expect(find.byKey(const ValueKey('app-sheet-dialog')), findsOneWidget);
    // Small text in rows of the panel's height, and no close button beside
    // Cancel.
    final field = tester.widget<TextField>(
      find.widgetWithText(TextField, 'First line'),
    );
    expect(field.style?.fontSize, 13);
    final first = tester.getRect(find.widgetWithText(TextField, 'First line'));
    final second = tester.getRect(
      find.widgetWithText(TextField, 'Second line'),
    );
    expect(second.top - first.top, 30);
    expect(findByTooltip('Close'), findsNothing);
    final save = find.byKey(const ValueKey('lyrics-editor-save'));
    expect(tester.widget(save), isA<DesktopPushButton>());
    expect(tester.getSize(save).height, DesktopPushButton.height);
    expect(tester.widget<DesktopPushButton>(save).onPressed, isNull);

    // The same tools: stamp a line, nudge it, play from it, save.
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 12)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lyrics-editor-set-time')));
    await tester.pump();
    expect(find.text('00:12.00'), findsOneWidget);
    await tester.tap(find.text('00:12.00'));
    await tester.pump();
    expect(player.seeks, [const Duration(seconds: 12)]);
    await tester.tap(find.text('+0.1'));
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, ['[00:12.10]First line\nSecond line']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye computer deletes a line from its small menu button', (
    tester,
  ) async {
    await open(
      tester,
      '[00:01.00]One\n[00:02.00]Two',
      desktop: true,
      mornye: true,
    );
    await tester.tap(findByTooltip('Line actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete line'));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
