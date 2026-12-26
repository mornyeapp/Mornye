import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/home_stage/cover_kick.dart';
import 'package:mornye/widgets/home_stage/page_fold.dart';
import 'package:mornye/widgets/motion/mark_title_latch.dart';
import 'package:mornye/widgets/opening/app_opening.dart';
import 'package:mornye/widgets/opening/opening_beat.dart';
import 'package:mornye/widgets/opening/opening_keep.dart';
import 'package:mornye/widgets/opening/opening_places.dart';
import 'package:xml/xml.dart';

import 'support/fixed_settings.dart';

const _done = AppSettings(isFirstLaunch: false, hasCompletedTutorial: true);
const _field = ValueKey('app-opening');
const _phone = Size(400, 800);

/// Keeps the covers of the last start in memory.
class _Keep extends OpeningKeep {
  _Keep([this.pictures = const [], this.takes = Duration.zero]);

  final List<ui.Image> pictures;
  final Duration takes;
  final saved = <int>[];
  final reads = <int>[];

  @override
  Future<List<ui.Image>> load({int maxPictures = 12}) async {
    reads.add(maxPictures);
    if (takes > Duration.zero) await Future<void>.delayed(takes);
    return [for (final p in pictures.take(maxPictures)) p.clone()];
  }

  @override
  Future<void> save(List<ui.Image> pictures) async {
    saved.add(pictures.length);
    for (final picture in pictures) {
      picture.dispose();
    }
  }
}

Future<ui.Image> _picture(WidgetTester tester) async {
  final image = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
    return recorder.endRecording().toImage(8, 8);
  });
  addTearDown(image!.dispose);
  return image;
}

/// What the stage shows of a picture at its side.
class _Strip extends CustomClipper<Rect> {
  const _Strip();

  @override
  Rect getClip(Size size) => Rect.fromLTWH(70, 0, 40, size.height);

  @override
  bool shouldReclip(_Strip oldClipper) => false;
}

/// A Home with [covers] squares, a button and the app's mark in its head.
class _Home extends StatelessWidget {
  const _Home({this.covers = 0, this.image, this.onTap, this.hasMusic = true});

  final int covers;
  final ui.Image? image;
  final VoidCallback? onTap;
  final bool hasMusic;

  @override
  Widget build(BuildContext context) => OpeningSpot(
    place: OpeningPlace.home,
    hasMusic: hasMusic,
    child: Scaffold(
      body: Stack(
        children: [
          const Positioned(
            left: 16,
            top: 40,
            child: MarkTitle(
              progress: AlwaysStoppedAnimation(0),
              child: Text(
                'Home',
                style: TextStyle(fontSize: 20, color: Color(0xFF00FF00)),
              ),
            ),
          ),
          for (var i = 0; i < covers; i++)
            Positioned(
              left: 20 + i % 3 * 120,
              top: 120 + i ~/ 3 * 120,
              child: KickedCover(
                child: SizedBox.square(
                  dimension: 100,
                  child: RawImage(image: image, fit: BoxFit.cover),
                ),
              ),
            ),
          Positioned(
            left: 100,
            bottom: 40,
            child: FilledButton(onPressed: onTap, child: const Text('Tap')),
          ),
        ],
      ),
    ),
  );
}

Future<void> _open(
  WidgetTester tester,
  Widget home, {
  AppIconVariant? icon = AppIconVariant.brand,
  AppSettings settings = _done,
  bool mornye = false,
  bool lowEnd = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  bool still = false,
  bool reduceMotion = false,
  bool ticking = true,
  OpeningKeep? keep,
}) async {
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        openingIconProvider.overrideWithValue(icon),
        openingKeepProvider.overrideWithValue(keep ?? _Keep()),
        lowEndDeviceProvider.overrideWithValue(lowEnd),
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: still, reduceMotion: reduceMotion),
          child: MaterialMotionScope(
            tier: tier,
            child: TickerMode(
              enabled: ticking,
              child: AppOpening(child: child!),
            ),
          ),
        ),
        home: home,
      ),
    ),
  );
}

/// Frames until the opening is gone, or -1 after five seconds.
Future<int> _frames(WidgetTester tester) async {
  for (var frame = 0; frame < 300; frame++) {
    if (find.byKey(_field).evaluate().isEmpty) return frame;
    await tester.pump(const Duration(milliseconds: 16));
  }
  return -1;
}

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var at = 0; at < milliseconds; at += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// The colour in the middle of what the app shows at [at].
Future<Color> _colorAt(WidgetTester tester, Offset at) async {
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final data = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & _phone);
    final bytes = await image.toByteData();
    image.dispose();
    return bytes;
  });
  final start = (at.dy.toInt() * _phone.width.toInt() + at.dx.toInt()) * 4;
  return Color.fromARGB(
    data!.getUint8(start + 3),
    data.getUint8(start),
    data.getUint8(start + 1),
    data.getUint8(start + 2),
  );
}

void main() {
  testWidgets('without a splash screen before it the app is there at once', (
    tester,
  ) async {
    await _open(tester, const _Home(), icon: null);
    expect(find.byKey(_field), findsNothing);
  });

  testWidgets('goes on in the color of the splash screen', (tester) async {
    await _open(tester, const _Home(), icon: AppIconVariant.purple);
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      await _colorAt(tester, const Offset(20, 20)),
      AppIconVariant.purple.background,
    );
    await _frames(tester);
  });

  testWidgets('covers come out, land and leave the page as it is', (
    tester,
  ) async {
    final image = await _picture(tester);
    var taps = 0;
    await _open(tester, _Home(covers: 9, image: image, onTap: () => taps++));
    await _pass(tester, 100);
    // Still loading: the field holds every finger back.
    await tester.tap(find.text('Tap'), warnIfMissed: false);
    expect(taps, 0);

    // They stand around the mark, on the field.
    await _pass(tester, 350);
    expect(
      await _colorAt(tester, const Offset(20, 20)),
      AppIconVariant.brand.background,
    );

    // The page takes a finger before the opening is over.
    await _pass(tester, 700);
    expect(find.byKey(_field), findsOneWidget);
    await tester.tap(find.text('Tap'));
    expect(taps, 1);

    expect(await _frames(tester), greaterThan(0));
    expect(find.byKey(_field), findsNothing);
    expect(tester.takeException(), isNull);
    // The page's own picture is untouched.
    expect(image.debugDisposed, isFalse);
  });

  testWidgets('the page stays still while covers fly over it', (tester) async {
    final image = await _picture(tester);
    await _open(tester, _Home(covers: 9, image: image));
    await _pass(tester, 300);
    final transform = find
        .ancestor(of: find.byType(Navigator), matching: find.byType(Transform))
        .first;
    var previous = tester.widget<Transform>(transform);
    var replacements = 0;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final next = tester.widget<Transform>(transform);
      if (previous != next) replacements++;
      previous = next;
    }
    expect(find.byKey(_field), findsOneWidget);
    await _frames(tester);
    expect(replacements, 0);
  });

  testWidgets('a soft shape stays inside the strip it lands in', (
    tester,
  ) async {
    final image = await _picture(tester);
    final picture = SizedBox.square(
      dimension: 150,
      child: RawImage(image: image, fit: BoxFit.cover),
    );
    await _open(
      tester,
      OpeningSpot(
        place: OpeningPlace.home,
        child: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 100,
                top: 200,
                child: FoldCover(
                  shape: SoftShape.cookie9,
                  part: (size) => (
                    whole: const _Strip().getClip(size),
                    heart: Offset.zero & size,
                  ),
                  child: ClipRect(clipper: const _Strip(), child: picture),
                ),
              ),
              // Fewer than three covers do not come out.
              for (final top in [420.0, 600.0])
                Positioned(
                  left: 100,
                  top: top,
                  child: KickedCover(child: picture),
                ),
            ],
          ),
        ),
      ),
    );
    // 0.75 s of waiting for more of them, then they have just landed.
    await _pass(tester, 750 + 1040);
    expect(find.byKey(_field), findsOneWidget);
    const red = Color(0xFFFF0000);
    expect(await _colorAt(tester, const Offset(190, 275)), red);
    expect(await _colorAt(tester, const Offset(130, 275)), isNot(red));
    await _frames(tester);
  });

  testWidgets('does not wait long for covers that do not come', (tester) async {
    await _open(tester, const _Home(covers: 9));
    final frames = await _frames(tester);
    // At most 0.75 s of waiting, then 1.3 s through the shape.
    expect(frames * 16, inInclusiveRange(1900, 2100));
  });

  for (final tier in MaterialMotionTier.values) {
    testWidgets('the ${tier.name} opening only loads the covers it can show', (
      tester,
    ) async {
      final image = await _picture(tester);
      final keep = _Keep(List.filled(12, image));
      await _open(
        tester,
        _Home(covers: 9, image: image),
        keep: keep,
        tier: tier,
      );
      final elapsed = await _frames(tester) * 16;
      switch (tier) {
        case MaterialMotionTier.low:
          expect(elapsed, inInclusiveRange(300, 450));
          expect(keep.reads, isEmpty);
          expect(keep.saved, isEmpty);
        case MaterialMotionTier.mid:
          expect(elapsed, inInclusiveRange(1300, 1500));
          expect(keep.reads, isEmpty);
          expect(keep.saved, isEmpty);
        case MaterialMotionTier.high:
          expect(keep.reads, [6]);
          expect(keep.saved, [6]);
        case MaterialMotionTier.flagship:
          expect(keep.reads, [12]);
          expect(keep.saved, [8]);
      }
      expect(find.byKey(_field), findsNothing);
      expect(image.debugDisposed, isFalse);
    });
  }

  for (final change in ['disable animations', 'reduce motion', 'low tier']) {
    testWidgets('$change during launch releases the page immediately', (
      tester,
    ) async {
      final image = await _picture(tester);
      final keep = _Keep([image, image, image], const Duration(seconds: 1));
      var taps = 0;
      final home = _Home(covers: 9, image: image, onTap: () => taps++);
      await _open(tester, home, keep: keep);
      await _pass(tester, 400);
      expect(find.byKey(_field), findsOneWidget);
      await _open(
        tester,
        home,
        still: change == 'disable animations',
        reduceMotion: change == 'reduce motion',
        tier: change == 'low tier'
            ? MaterialMotionTier.low
            : MaterialMotionTier.flagship,
        keep: keep,
      );
      expect(find.byKey(_field), findsNothing);
      await tester.tap(find.text('Tap'));
      expect(taps, 1);
      await tester.pump(const Duration(seconds: 4));
      expect(keep.saved, isEmpty);
      expect(image.debugDisposed, isFalse);
    });
  }

  testWidgets(
    'a late software renderer report cancels the pending cover save',
    (tester) async {
      final image = await _picture(tester);
      final keep = _Keep();
      await _open(tester, const _Home(covers: 9), keep: keep);
      await _frames(tester);
      await _open(
        tester,
        _Home(covers: 9, image: image),
        tier: MaterialMotionTier.low,
        keep: keep,
      );
      await tester.pump(const Duration(seconds: 4));
      expect(keep.saved, isEmpty);
      expect(image.debugDisposed, isFalse);
    },
  );

  testWidgets('the covers of the last start circle until Home has its own', (
    tester,
  ) async {
    final image = await _picture(tester);
    final keep = _Keep(List.filled(6, image));
    await _open(tester, const _Home(covers: 9), keep: keep);
    await _pass(tester, 800);
    // The first of the circle, which has turned a little by then.
    expect(
      await _colorAt(tester, const Offset(400 / 2 - 14, 400 - 122)),
      const Color(0xFFFF0000),
    );
    expect(
      await _colorAt(tester, const Offset(20, 20)),
      AppIconVariant.brand.background,
    );
    await _open(tester, _Home(covers: 9, image: image), keep: keep);
    final frames = await _frames(tester);
    expect(frames * 16, inInclusiveRange(1100, 1300));
    expect(keep.saved, [8]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the covers of the last start go when Home has none', (
    tester,
  ) async {
    final image = await _picture(tester);
    final keep = _Keep(List.filled(8, image));
    await _open(tester, const _Home(covers: 9), keep: keep);
    // At most 1.2 s in the circle, then 1.3 s through the shape.
    expect(await _frames(tester) * 16, inInclusiveRange(2350, 2600));
    expect(keep.saved, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kept covers still come out when reading them is slow', (
    tester,
  ) async {
    final image = await _picture(tester);
    final keep = _Keep(
      List.filled(6, image),
      const Duration(milliseconds: 800),
    );
    await _open(tester, const _Home(covers: 9), keep: keep);
    await _pass(tester, 1100);
    expect(
      await _colorAt(tester, const Offset(400 / 2 - 30, 400 - 116)),
      const Color(0xFFFF0000),
    );
    await _frames(tester);
  });

  testWidgets('covers that were late are kept for the next start', (
    tester,
  ) async {
    final image = await _picture(tester);
    final keep = _Keep();
    await _open(tester, const _Home(covers: 9), keep: keep);
    await _frames(tester);
    await _open(tester, _Home(covers: 9, image: image), keep: keep);
    await tester.pump(const Duration(seconds: 4));
    expect(keep.saved, [8]);
  });

  testWidgets('late covers wait while hidden and save once on return', (
    tester,
  ) async {
    final image = await _picture(tester);
    final keep = _Keep();
    await _open(tester, const _Home(covers: 9), keep: keep);
    expect(await _frames(tester), greaterThan(0));
    await _open(tester, _Home(covers: 9, image: image), keep: keep);
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    try {
      // Timers still run without a frame to update Home's visibility.
      await binding.delayed(const Duration(seconds: 4));
      expect(keep.saved, isEmpty);
    } finally {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pump();
    expect(find.byKey(_field), findsNothing);
    expect(keep.saved, isEmpty);
    await tester.pump(const Duration(seconds: 4));
    expect(keep.saved, [8]);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 4));
    expect(keep.saved, [8]);
    expect(keep.reads, [12]);
    expect(image.debugDisposed, isFalse);
  });

  testWidgets('late covers wait for TickerMode to return', (tester) async {
    final keep = _Keep();
    final home = _Home(covers: 9, image: await _picture(tester));
    await _open(tester, const _Home(covers: 9), keep: keep);
    await _frames(tester);
    await _open(tester, home, keep: keep, ticking: false);
    await tester.pump(const Duration(seconds: 4));
    expect(keep.saved, isEmpty);
    await _open(tester, home, keep: keep);
    await tester.pump(const Duration(seconds: 4));
    expect(keep.saved, [8]);
  });

  testWidgets('reduce motion cancels a muted cover save', (tester) async {
    final keep = _Keep();
    final home = _Home(covers: 9, image: await _picture(tester));
    await _open(tester, const _Home(covers: 9), keep: keep);
    await _frames(tester);
    await _open(tester, home, keep: keep, ticking: false);
    await _open(tester, home, keep: keep, ticking: false, reduceMotion: true);
    await _open(tester, home, keep: keep);
    await tester.pump(const Duration(seconds: 4));
    expect(keep.saved, isEmpty);
    expect(keep.reads, [12]);
  });

  testWidgets('covers are kept small, in order, and a torn file is none', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('opening');
    addTearDown(() => directory.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => directory.path,
    );
    await tester.runAsync(() async {
      const keep = OpeningKeep();
      expect(await keep.load(), isEmpty);
      Future<ui.Image> plain(Color color) {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        return recorder.endRecording().toImage(640, 640);
      }

      const colors = [Color(0xFFFF0000), Color(0xFF0000FF)];
      await keep.save([for (final color in colors) await plain(color)]);
      final first = await keep.load(maxPictures: 1);
      expect(first, hasLength(1));
      first.single.dispose();
      final kept = await keep.load();
      expect([for (final picture in kept) picture.width], [192, 192]);
      final last = (await kept.last.toByteData())!;
      expect([for (var i = 0; i < 3; i++) last.getUint8(i)], [0, 0, 255]);

      final file = File('${directory.path}/opening_covers');
      file.writeAsBytesSync(file.readAsBytesSync().sublist(0, 40));
      expect(await keep.load(), isEmpty);
    });
  });

  testWidgets('a Home without music opens without waiting', (tester) async {
    var taps = 0;
    await _open(tester, _Home(hasMusic: false, onTap: () => taps++));
    await _pass(tester, 900);
    // Inside the hole the page is there already.
    await tester.tap(find.text('Tap'));
    expect(taps, 1);
    final frames = await _frames(tester);
    expect(frames, greaterThan(0));
    // 0.12 s for the splash screen to go and 1.3 s through the shape.
    expect(900 + frames * 16, lessThan(1450));
  });

  testWidgets('another first page opens too', (tester) async {
    await _open(tester, const Scaffold(body: Text('Library')));
    expect(await _frames(tester) * 16, inInclusiveRange(1100, 1700));
    expect(tester.takeException(), isNull);
  });

  testWidgets('survives a page that goes while it opens', (tester) async {
    final image = await _picture(tester);
    await _open(tester, _Home(covers: 9, image: image));
    await _pass(tester, 700);
    await _open(tester, const Scaffold(body: Text('Library')));
    expect(await _frames(tester), greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  for (final (name, open) in <(String, Future<void> Function(WidgetTester))>[
    (
      'the first run',
      (tester) => _open(
        tester,
        const _Home(covers: 9),
        settings: const AppSettings(isFirstLaunch: true),
      ),
    ),
    (
      'an open tutorial',
      (tester) => _open(
        tester,
        const _Home(covers: 9),
        settings: const AppSettings(
          isFirstLaunch: false,
          hasCompletedTutorial: false,
        ),
      ),
    ),
    (
      'the Mornye style',
      (tester) => _open(tester, const _Home(covers: 9), mornye: true),
    ),
    (
      'a slow device',
      (tester) => _open(tester, const _Home(covers: 9), lowEnd: true),
    ),
    (
      'reduced motion',
      (tester) => _open(tester, const _Home(covers: 9), still: true),
    ),
  ]) {
    testWidgets('$name only fades', (tester) async {
      await open(tester);
      expect(await _frames(tester) * 16, inInclusiveRange(300, 450));
    });
  }

  testWidgets('the status bar follows the field until the page is there', (
    tester,
  ) async {
    await _open(
      tester,
      const _Home(hasMusic: false),
      icon: AppIconVariant.white,
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      SystemChrome.latestStyle?.statusBarIconBrightness,
      Brightness.dark,
      reason: 'dark icons on the white field',
    );
    await _frames(tester);
  });

  test('the first screen of Android plays the same beat', () {
    final vector = XmlDocument.parse(
      File(
        'android/app/src/main/res/drawable/opening_mark_playing.xml',
      ).readAsStringSync(),
    );
    final drawing = XmlDocument.parse(
      File(
        'android/app/src/main/res/drawable/opening_mark.xml',
      ).readAsStringSync(),
    );
    double length(String name) {
      final path = drawing
          .findAllElements('path')
          .firstWhere((path) => path.getAttribute('android:name') == name)
          .getAttribute('android:pathData')!;
      final numbers = [
        for (final match in RegExp(r'[\d.]+').allMatches(path))
          double.parse(match[0]!),
      ];
      return numbers[3] - numbers[1];
    }

    final targets = vector.findAllElements('target').toList();
    expect(targets, hasLength(3));
    for (final target in targets) {
      final name = target.getAttribute('android:name')!;
      final keys = switch (name) {
        'left' => OpeningBeat.left,
        'right' => OpeningBeat.right,
        _ => OpeningBeat.stem,
      };
      // The strokes are drawn ten units longer than they show at rest.
      for (final values in target.findAllElements('propertyValuesHolder')) {
        final end =
            values.getAttribute('android:propertyName') == 'trimPathEnd';
        final frames = values.findAllElements('keyframe').toList();
        expect(frames, hasLength(keys.length));
        for (final (index, (at, reach)) in keys.indexed) {
          double read(String key) =>
              double.parse(frames[index].getAttribute('android:$key')!);
          expect(read('fraction'), closeTo(at / OpeningBeat.length, 1e-4));
          final trim = (10 - reach) / length(name);
          expect(read('value'), closeTo(end ? 1 - trim : trim, 1e-4));
        }
      }
    }
  });

  test('the first screen of Android has a theme for every icon', () {
    final themes = {
      for (final style in XmlDocument.parse(
        File('android/app/src/main/res/values/opening.xml').readAsStringSync(),
      ).findAllElements('style'))
        style.getAttribute('name')!: {
          for (final item in style.findElements('item'))
            item.getAttribute('name')!: item.innerText,
        },
    };
    final chosen = File(
      'android/app/src/main/kotlin/com/zarz/mornye/OpeningTheme.kt',
    ).readAsStringSync();
    String hex(Color color) =>
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}'
            .toUpperCase();
    const brand = AppIconVariant.brand;
    expect(themes['LaunchTheme']!['openingField'], hex(brand.background));
    expect(themes['LaunchTheme']!['openingMark'], hex(brand.mark));
    for (final icon in AppIconVariant.values) {
      if (icon == brand || icon == AppIconVariant.holiday) continue;
      final name = icon.id[0].toUpperCase() + icon.id.substring(1);
      final theme = themes['LaunchTheme.$name'];
      final colors = '@color/app_icon_${icon.id}';
      expect(theme?['openingField'], '${colors}_background', reason: name);
      expect(theme?['openingMark'], '${colors}_mark', reason: name);
      expect(chosen, contains('"${icon.id}" to R.style.LaunchTheme_$name'));
    }
  });
}
