import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/player_look/look_arrival.dart';
import 'package:mornye/widgets/player_look/look_art.dart';
import 'package:mornye/widgets/player_look/look_art_painters.dart';
import 'package:mornye/widgets/player_look/look_page.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_preview.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';
import 'package:mornye/widgets/player_look/look_title.dart';

const _song = MediaItem(
  id: 'song',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 3),
);

void main() {
  const top = 52.0;
  const bottom = 24.0;

  Future<List<Offset>> places(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(_song),
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playQueueProvider.overrideWith((ref) => Stream.value([_song])),
        ],
        child: MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LookPlaybackScope(next: const [], child: page),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    return [
      for (final part in [LookArtView, LookTitleView, LookTimeline])
        tester.getCenter(find.byType(part).first),
      tester.getCenter(
        find.byWidgetPredicate(
          (widget) => widget is AppIcon && widget.icon == Icons.more_vert,
        ),
      ),
    ];
  }

  group('a turntable that plays', () {
    final look = readyPlayerLooks.firstWhere(
      (look) => look.art == LookArt.deck,
    );

    Widget app(Widget home) => ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(_song),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(
            PlaybackState(
              playing: true,
              processingState: AudioProcessingState.ready,
            ),
          ),
        ),
        playQueueProvider.overrideWith((ref) => Stream.value([_song])),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LookPlaybackScope(next: const [], child: home),
      ),
    );

    // How far the arm has come down.
    double arm(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint, skipOffstage: false))
        .map((paint) => paint.painter)
        .whereType<LookArmPainter>()
        .single
        .on
        .value;

    Widget preview() => LookPreview(
      look: look,
      form: LookForm.phone,
      app: AppTheme.light().colorScheme,
    );

    for (final (entrance, starts) in const [(0.0, 1.0), (1.0, 0.0)]) {
      testWidgets('shows with its arm at $starts, $entrance on its way', (
        tester,
      ) async {
        final shown = ValueNotifier(false);
        addTearDown(shown.dispose);
        await tester.pumpWidget(
          app(
            ValueListenableBuilder(
              valueListenable: shown,
              builder: (context, shown, _) => LookArrival(
                entrance: AlwaysStoppedAnimation(entrance),
                window: const Size(800, 600),
                top: 56,
                bottom: 0,
                child: shown ? preview() : const SizedBox(),
              ),
            ),
          ),
        );
        await tester.pump();
        shown.value = true;
        await tester.pump();
        expect(arm(tester), starts);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        expect(arm(tester), 1);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('keeps its arm down where a page above it closes', (
      tester,
    ) async {
      final shown = ValueNotifier(false);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        app(
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, shown, _) =>
                shown ? preview() : const SizedBox(),
          ),
        ),
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator))
        ..push(MaterialPageRoute<void>(builder: (_) => const SizedBox()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      shown.value = true;
      navigator.pop();
      await tester.pump();
      expect(arm(tester), 1);
      await tester.pumpWidget(const SizedBox());
    });
  });

  for (final size in const [
    Size(411.4, 923.4),
    Size(393, 852),
    Size(480, 860),
    Size(1280, 800),
    Size(820, 1180),
  ]) {
    testWidgets('a card starts with every part in its place, $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final look = readyPlayerLooks.firstWhere(
        (look) => look.art == LookArt.deck,
      );
      final form = lookFormFor(size, computer: false);
      final app = AppTheme.light().colorScheme;

      final own = await places(
        tester,
        OwnPlayerPage(
          look: look,
          cover: app,
          computer: false,
          insets: const EdgeInsets.only(top: top, bottom: bottom),
          header: const LookHeader(
            leading: SizedBox.square(dimension: 48),
            trailing: [
              SizedBox.square(dimension: 48, child: AppIcon(Icons.more_vert)),
            ],
          ),
        ),
      );
      Future<List<Offset>> card(double entrance) => places(
        tester,
        LookArrival(
          entrance: AlwaysStoppedAnimation(entrance),
          window: size,
          top: top + 56,
          bottom: bottom,
          child: LookPreview(look: look, form: form, app: app),
        ),
      );
      final start = await card(0);
      final end = await card(1);
      for (var i = 0; i < 3; i++) {
        expect((start[i] - own[i]).distance, lessThan(1), reason: '$i');
      }
      // Its buttons keep their size and a set distance from the edge.
      if (size.width < 500) {
        expect((start.last - own.last).distance, lessThan(6));
      }
      expect((end.last - own.last).distance, greaterThan(10));
    });
  }
}
