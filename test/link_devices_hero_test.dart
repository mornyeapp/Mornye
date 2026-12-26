import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_controller.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/link/link_devices_hero.dart';

import 'support/link_fakes.dart';
import 'support/pump_frames.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));
const _phone = ValueKey('link-hero-phone');
const _other = ValueKey('link-hero-other');
const _together = ValueKey('link-hero-together');
const _song = MediaItem(id: 'a', title: 'Song', artist: 'Artist');

/// What the hero asked for, in order.
final _calls = <String>[];

class _Item extends CurrentMediaItemNotifier {
  _Item(this.item);

  final MediaItem? item;

  @override
  Stream<MediaItem?> build() => Stream.value(item);
}

class _LocalItem extends LocalMediaItemNotifier {
  @override
  Stream<MediaItem?> build() => Stream.value(_song);
}

class _Controller extends LinkClientController {
  _Controller(this.initial, this.client);

  final LinkClientState initial;
  final LinkClientApi client;

  @override
  LinkClientState build() => initial;

  @override
  LinkClientApi? clientFor(String serverId) => client;

  @override
  Future<void> setActive(String serverId) async {}

  @override
  void retryServer(String serverId) => _calls.add('retry $serverId');
}

class _OnDesktop extends LinkPlaysOnDesktop {
  _OnDesktop(this.initial);

  final bool initial;

  @override
  bool build() => initial;
}

class _Remote extends LinkDesktopRemote {
  @override
  LinkRemoteState build() => const LinkRemoteState(
    connection: LinkConnectionState.connected,
    player: LinkPlayerState(
      track: TrackRef(title: 'Song', artist: 'Artist'),
      playing: true,
      positionMs: 0,
      durationMs: 1000,
      updatedMs: 1,
      queue: [],
      index: 0,
      volume: 1,
    ),
  );
}

class _Devices extends LinkConnectDevices {
  _Devices(super.serverId);

  @override
  LinkConnectDevicesState build() => const LinkConnectDevicesState();
}

class _Handoff extends LinkHandoff {
  _Handoff(LinkClientApi client)
    : super(
        client: client,
        player: FakePhonePlayer(),
        refs: LinkTrackRefCache(lookup: FakeLibraryLookup()),
        resolver: LinkTrackResolver(lookup: FakeLibraryLookup()),
      );

  @override
  Future<LinkContinueResult> continueOnPhone({String? target}) async {
    _calls.add('to phone');
    return const LinkContinueResult(played: 1, skipped: []);
  }

  @override
  Future<LinkHandoffResult?> playOnDesktop({
    void Function(int sent, int total)? onSending,
    String? target,
  }) async {
    _calls.add('to device');
    return const LinkHandoffResult(queue: [], resolved: 1, missing: []);
  }
}

class _PlayTogether extends LinkPlayTogether {
  _PlayTogether(this.active);

  final bool active;

  @override
  LinkTogetherState build() => LinkTogetherState(
    phase: active ? LinkTogetherPhase.active : LinkTogetherPhase.idle,
  );

  @override
  Future<LinkTogetherStart> start() async {
    _calls.add('together');
    return LinkTogetherStart.started;
  }

  @override
  Future<void> stop({required bool onPhone}) async {
    _calls.add(onPhone ? 'only phone' : 'only device');
    state = state.copyWith(phase: LinkTogetherPhase.idle);
  }
}

void main() {
  setUp(_calls.clear);

  Future<void> pump(
    WidgetTester tester, {
    bool paired = true,
    LinkConnectionState connection = LinkConnectionState.connected,
    MediaItem? item = _song,
    bool playing = true,
    bool onDesktop = false,
    bool together = false,
    Size size = const Size(412, 915),
    double textScale = 1,
    bool still = false,
    ScrollController? scroll,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = FakeLinkClient(connectionState: connection);
    final id = linkTestServer.serverId;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          linkClientControllerProvider.overrideWith(
            () => _Controller(
              paired
                  ? LinkClientState(
                      loaded: true,
                      servers: const [linkTestServer],
                      activeServerId: id,
                      connection: connection,
                      connections: {id: connection},
                    )
                  : const LinkClientState(loaded: true),
              client,
            ),
          ),
          linkPhoneClientProvider.overrideWithValue(client),
          currentMediaItemProvider.overrideWith(() => _Item(item)),
          localMediaItemProvider.overrideWith(_LocalItem.new),
          playbackPlayingProvider.overrideWithValue(playing),
          linkPlaysOnDesktopProvider.overrideWith(() => _OnDesktop(onDesktop)),
          linkDesktopRemoteProvider.overrideWith(_Remote.new),
          linkConnectDevicesProvider.overrideWith2(_Devices.new),
          linkHandoffProvider.overrideWithValue(_Handoff(client)),
          linkPlayTogetherProvider.overrideWith(() => _PlayTogether(together)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: CustomScrollView(
              controller: scroll,
              slivers: [
                LinkDevicesHero.sliver(onConnect: () => _calls.add('connect')),
                if (scroll != null)
                  const SliverToBoxAdapter(child: SizedBox(height: 1200)),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.tap(find.byKey(key), warnIfMissed: false);
    await pumpFrames(tester);
  }

  testWidgets('without a device both the shape and the button connect one', (
    tester,
  ) async {
    await pump(tester, paired: false);
    expect(find.text(_l10n.linkPageDescription), findsOneWidget);
    expect(find.byKey(_together), findsNothing);
    await tap(tester, const ValueKey('link-connect-device'));
    await tap(tester, _other);
    expect(_calls, ['connect', 'connect']);
  });

  testWidgets('a tap moves the music to the other device', (tester) async {
    await pump(tester);
    expect(find.text(_l10n.linkDevicePlaying), findsOneWidget);
    expect(find.text(_l10n.linkDeviceTapToPlay), findsOneWidget);
    // The phone plays already.
    await tap(tester, _phone);
    expect(_calls, isEmpty);
    await tap(tester, _other);
    expect(_calls, ['to device']);
  });

  testWidgets('a tap brings the music back to the phone', (tester) async {
    await pump(tester, onDesktop: true);
    await tap(tester, _other);
    expect(_calls, isEmpty);
    await tap(tester, _phone);
    expect(_calls, ['to phone']);
  });

  testWidgets('Play together starts from its button', (tester) async {
    await pump(tester);
    await tap(tester, _together);
    expect(_calls, ['together']);
  });

  testWidgets('while both play, a tap keeps only that device', (tester) async {
    await pump(tester, together: true);
    expect(find.text(_l10n.linkDevicePlaying), findsNWidgets(2));
    await tap(tester, _other);
    expect(_calls, ['only device']);
  });

  testWidgets('a paused song says so', (tester) async {
    await pump(tester, playing: false);
    expect(find.text(_l10n.linkDevicePaused), findsOneWidget);
    expect(find.text(_l10n.linkDevicePlaying), findsNothing);
  });

  testWidgets('without a song there is nothing to play together', (
    tester,
  ) async {
    await pump(tester, item: null, playing: false);
    expect(find.byKey(_together), findsNothing);
    expect(find.text(_l10n.linkDevicePlaying), findsNothing);
  });

  testWidgets('a device that is away is tried again on a tap', (tester) async {
    await pump(tester, connection: LinkConnectionState.disconnected);
    expect(find.text(_l10n.linkStateDisconnected), findsOneWidget);
    expect(find.byKey(_together), findsNothing);
    await tap(tester, _other);
    expect(_calls, ['retry ${linkTestServer.serverId}']);
  });

  testWidgets('a device on its way takes no tap', (tester) async {
    await pump(tester, connection: LinkConnectionState.connecting);
    expect(find.text(_l10n.linkStateConnecting), findsOneWidget);
    await tap(tester, _other);
    expect(_calls, isEmpty);
  });

  testWidgets('scrolling past the devices stops just their animation', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pump(tester, scroll: scroll);
    final stage = find.byType(LinkDevicesStage, skipOffstage: false);
    final state = tester.state(stage);
    expect(tester.binding.hasScheduledFrame, isTrue);
    scroll.jumpTo(480);
    await tester.pumpAndSettle();
    expect(tester.state(stage), same(state));
    expect(tester.binding.hasScheduledFrame, isFalse);
    scroll.jumpTo(120);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.state(stage), same(state));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tap(tester, _other);
    expect(_calls, isNotEmpty);
  });

  testWidgets('with reduced motion nothing keeps moving', (tester) async {
    await pump(tester, still: true);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final tier in MaterialMotionTier.values) {
    testWidgets('the device labels move only for a handoff on ${tier.name}', (
      tester,
    ) async {
      final place = ValueNotifier(LinkHeroPlace.phone);
      addTearDown(place.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MaterialMotionScope(
              tier: tier,
              child: ValueListenableBuilder<LinkHeroPlace>(
                valueListenable: place,
                builder: (_, target, _) => LinkDevicesStage(
                  place: target,
                  playing: true,
                  artwork: null,
                  connection: LinkConnectionState.connected,
                  otherIsPhone: false,
                  phone: (name: 'Phone', state: '', onTap: () {}),
                  other: (
                    name: 'Computer',
                    state: '',
                    onTap: () => place.value = LinkHeroPlace.other,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester, 38);
      final labels = find.descendant(
        of: find.byKey(_phone),
        matching: find.byType(Transform),
      );
      final label = tester.widget<Transform>(labels.first);
      final art = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byType(LinkDevicesStage),
              matching: find.byType(CustomPaint),
            ),
          )
          .firstWhere((paint) => paint.painter != null)
          .painter!;
      var paints = 0;
      void count() => paints++;
      art.addListener(count);
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      art.removeListener(count);
      expect(tester.widget<Transform>(labels.first), same(label));
      expect(paints, switch (tier) {
        MaterialMotionTier.low => 0,
        MaterialMotionTier.flagship => 120,
        _ => inInclusiveRange(28, 30),
      });
      final before = tester.getCenter(find.text('Phone'));
      await tester.tap(find.byKey(_other));
      await tester.pump();
      await pumpFrames(tester, 2);
      final during = tester.getCenter(find.text('Phone'));
      await pumpFrames(tester, 42);
      final after = tester.getCenter(find.text('Phone'));
      expect(during.dx, inExclusiveRange(after.dx, before.dx));
      expect(place.value, LinkHeroPlace.other);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(360, 640), 2.0),
    (const Size(1280, 800), 1.3),
  ]) {
    testWidgets('it fits $size at text $textScale', (tester) async {
      await pump(tester, size: size, textScale: textScale);
      expect(tester.takeException(), isNull);
      await pump(tester, size: size, textScale: textScale, paired: false);
      expect(tester.takeException(), isNull);
    });
  }
}
