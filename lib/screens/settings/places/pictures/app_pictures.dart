import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart' show StartupTab;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/widgets/account_logo.dart';

enum _Tab { home, library, radio, extensions, search, settings }

/// Bits that fly off where something was cleared.
class _Burst {
  _Burst(this.middle, this.radius, this.seed);

  static const length = .5;

  final Offset middle;
  final double radius;
  final int seed;
  double time = 0;
}

/// The app itself: its bar, storage, backups, accounts and version.
class AppPictures {
  AppPictures(this.kit);

  final PictureCanvas kit;

  PictureFacts get _facts => kit.facts;

  // ---- general

  final _tabs = <_Tab, PicturePiece>{};

  List<_Tab> get _shownTabs => [
    _Tab.home,
    _Tab.library,
    if (_facts.radioTab) _Tab.radio,
    if (_facts.extensionTab) _Tab.extensions,
    _Tab.search,
    if (!_facts.radioTab || kit.look.computer) _Tab.settings,
  ];

  static IconData _iconOf(_Tab tab) => switch (tab) {
    _Tab.home => Icons.home,
    _Tab.library => Icons.library_music,
    _Tab.radio => Icons.radio,
    _Tab.extensions => Icons.extension,
    _Tab.search => Icons.search,
    _Tab.settings => Icons.settings,
  };

  String _nameOf(_Tab tab) {
    final words = _facts.words;
    return switch (tab) {
      _Tab.home => words.home,
      _Tab.library => words.library,
      _Tab.radio => words.radio,
      _Tab.extensions => words.extensions,
      _Tab.search => words.search,
      _Tab.settings => words.settings,
    };
  }

  /// The app's bar with the tabs it has, open on the one the app starts with.
  void general(Rect room, double open) {
    final scheme = kit.scheme;
    final tabs = _shownTabs;
    final start = switch (_facts.startTab) {
      StartupTab.home => _Tab.home,
      StartupTab.library => _Tab.library,
      StartupTab.radio => _Tab.radio,
      StartupTab.search => _Tab.search,
    };
    final at = math.max(0, tabs.indexOf(start));
    final height = clamped(room.height * .24, 42, 70);
    final margin = clamped(room.width * .12, 24, 36);
    final width = math.min(room.width - margin, 460.0);
    if (width <= 20) return;
    final left = room.center.dx - width / 2;
    final y = room.center.dy;
    double along(double x) => kit.isRtl ? left + width - x : left + x;

    // Grow the pill and reveal its name together as the room opens.
    // Only changing the startup tab moves the target of the spring.
    final most = math.min(width * .33, 126.0);
    final textRoom = math.max(0.0, most - height * .4 - 26);
    const maxLabel = 64.0;
    final needed = kit.spring(
      'start tab label',
      math.min(maxLabel, kit.widthOf(_nameOf(tabs[at]), 15, 660)),
    );
    final named = smooth(1 + (textRoom - needed) / 18);
    // Scale the whole word with the pill. Fitting it to the partial
    // width would add and remove an ellipsis during the reveal.
    final labelRoom = math.max(maxLabel, textRoom);
    final wide = mix(math.min(most, height * .82), most, named);
    final free = math.max(0.0, width - 20 - wide);
    final others = tabs.length - 1;
    final selected = kit.spring(
      'start tab',
      at / others,
      stiffness: 190,
      damping: .74,
    );
    kit
      ..box(left, y - height / 2, width, height, height / 2, scheme.surface)
      ..box(
        along(10 + free * selected + wide / 2) - wide / 2,
        y - height * .38,
        wide,
        height * .76,
        height * .38,
        scheme.primary,
      );
    final fresh = _tabs.isEmpty;
    for (final tab in _Tab.values) {
      final i = tabs.indexOf(tab);
      final here = i == at;
      // Two shares locate each icon: how much of the unselected space
      // and how much of the pill are before it. Neither depends on size.
      final pill = here
          ? .5
          : i > at
          ? 1.0
          : 0.0;
      final place = (i + .5 - pill) / others;
      final piece = _tabs[tab] ??= PicturePiece(
        place,
        pill,
        there: fresh && i >= 0,
      );
      kit.aim(piece, i >= 0, i >= 0 ? place : null, i >= 0 ? pill : null);
      // A hidden Radio tab can return already selected. Keep its label
      // spring at zero until then so it comes in with the icon.
      final front = clamped(
        kit.spring(('tab', tab), here ? 1 : 0, stiffness: 260, damping: .9),
      );
      final shown = piece.shown.value;
      if (shown < .02) continue;
      final x = 10 + free * piece.x.value + wide * piece.y.value;
      final name = _nameOf(tab);
      final icon = math.min(height * .4, free / others * .7);
      final label = named * front;
      final long = label > 0
          ? math.min(kit.widthOf(name, 15, 660), labelRoom)
          : 0;
      kit.glyph(
        _iconOf(tab),
        along(x - (long / 2 + 3) * label),
        y,
        icon * shown,
        Color.lerp(scheme.onSurfaceVariant, scheme.onPrimary, front)!,
      );
      if (label > 0) {
        kit.faded(
          label,
          () => kit.text(
            name,
            along(x + icon / 2 + 4 * named),
            y + 5.3 * named,
            15 * named,
            660,
            scheme.onPrimary,
            centered: true,
            maxWidth: (labelRoom + 1) * named,
          ),
        );
      }
    }
  }

  // ---- storage

  static const _bubbles = [
    SoftShape.sun,
    SoftShape.clover,
    SoftShape.hexagon,
    SoftShape.flower,
  ];
  static const _power = .34;

  /// What the bubbles are measured against where the songs are not known.
  static const _someSongs = 8e9;

  final _bursts = <_Burst>[];
  List<int>? _before;
  final _at = List<({Offset middle, double radius})?>.filled(4, null);

  /// The songs in the middle, and round them what can be cleared.
  void storage(Rect room, double open, {Size? tile, Size? head}) {
    final scheme = kit.scheme;
    final storage = _facts.storage;
    final middle = room.center;
    final radius = math.min(
      room.height * mix(.42, .34, open),
      room.width * .27,
    );
    final songs = storage?.songs;
    _songs(middle, radius, open, songs);

    final sizes = storage?.clearable;
    _burstFrom(sizes);
    final measure = math.max(1e9, songs?.toDouble() ?? _someSongs);
    final unit = 1.12 / math.pow(measure, _power);

    // A short tile holds the bubbles at its sides. Follow the opening
    // between the two layouts, leaving the springs to storage changes.
    double tall(Size size) => smooth(segment(size.height, 128, 172));
    double wide(Size size) => smooth(segment(size.aspectRatio, 1.2, 1.4));
    final from = tile ?? head ?? room.size;
    final to = head ?? room.size;
    final startWide = wide(from);
    final progress = smooth(open);
    final ring = mix(tall(from) * (1 - startWide), tall(to), progress);
    final spread = 1 + .12 * mix(startWide, wide(to), progress);
    const sides = [-2.78, -.36, 2.78, .42];
    var angle = -2.5;
    for (var i = 0; i < _bubbles.length; i++) {
      final bytes = sizes?[i] ?? 0;
      final share = sizes == null
          ? const [.3, .25, .2, .16][i]
          : bytes == 0
          ? 0.0
          : clamped(math.pow(bytes, _power) * unit, .1, .6);
      final size =
          radius *
          kit.spring(('bubble', i), share, stiffness: 170, damping: .7);
      final around = kit.spring(
        ('bubble angle', i),
        angle,
        stiffness: 60,
        damping: .9,
      );
      if (share > 0) angle += 1.32;
      if (size < 1) continue;
      final turn = mix(sides[i], around, ring);
      final away = radius * .93 + size + 5;
      final at = Offset(
        middle.dx + math.cos(turn) * away * spread,
        clamped(
          middle.dy +
              math.sin(turn) * away * .92 +
              math.sin(kit.now * 1.3 + i * 2) * 3,
          room.top + math.min(size + 6, room.height / 2),
          room.bottom - math.min(size + 6, room.height / 2),
        ),
      );
      _at[i] = (middle: at, radius: size);
      kit.shape(
        _bubbles[i],
        at.dx,
        at.dy,
        size,
        Color.lerp(
          i.isOdd ? scheme.secondary : scheme.primary,
          i.isOdd ? scheme.tertiary : kit.onGround2,
          open,
        )!,
        kit.now * .2 * (i.isOdd ? 1 : -1),
      );
    }
    for (final burst in _bursts) {
      _fly(burst);
    }
  }

  void _songs(Offset middle, double radius, double open, int? bytes) {
    final scheme = kit.scheme;
    kit.shape(
      SoftShape.cookie9,
      middle.dx,
      middle.dy,
      radius,
      Color.lerp(scheme.tertiary, scheme.primary, open)!,
      kit.now * .1,
    );
    if (radius <= 34) return;
    final ink = Color.lerp(scheme.onTertiary, scheme.onPrimary, open)!;
    final color = ink.withValues(
      alpha: ink.a * smooth(segment(radius, 34, 42)),
    );
    final named = smooth(segment(radius, 52, 64));
    if (bytes == null) {
      final count = _facts.songCount;
      final lift = count == null ? 0.0 : named;
      kit.glyph(
        Icons.music_note,
        middle.dx,
        middle.dy - radius * .16 * lift,
        radius * mix(.72, .56, lift),
        color,
      );
      if (count != null && named > 0) {
        kit.text(
          _facts.words.songs(count),
          middle.dx,
          middle.dy + radius * .4,
          radius * .19,
          640,
          color.withValues(alpha: color.a * named),
          centered: true,
          maxWidth: radius * 1.4,
        );
      }
      return;
    }
    kit.text(
      _bytes(bytes),
      middle.dx,
      middle.dy + radius * mix(.12, .08, named),
      radius * .34,
      740,
      color,
      centered: true,
      maxWidth: radius * 1.6,
    );
    if (named > 0) {
      kit.text(
        _facts.words.yourSongs,
        middle.dx,
        middle.dy + radius * .32,
        radius * .17,
        560,
        color.withValues(alpha: color.a * named),
        centered: true,
        maxWidth: radius * 1.4,
      );
    }
  }

  ({int bytes, String locale, String text})? _written;

  /// [bytes] as a few digits, such as 18.4 GB.
  String _bytes(int bytes) {
    final locale = _facts.words.locale;
    final known = _written;
    if (known != null && known.bytes == bytes && known.locale == locale) {
      return known.text;
    }
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = bytes.toDouble();
    var unit = 0;
    while (size >= 1000 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    final digits = NumberFormat(unit > 2 && size < 100 ? '0.0' : '0', locale);
    final text = '${digits.format(size)} ${units[unit]}';
    _written = (bytes: bytes, locale: locale, text: text);
    return text;
  }

  void _burstFrom(List<int>? sizes) {
    final before = _before;
    _before = sizes;
    if (before == null || sizes == null || kit.look.still) return;
    for (var i = 0; i < sizes.length; i++) {
      final at = _at[i];
      if (before[i] > 0 && sizes[i] == 0 && at != null) {
        _bursts.add(_Burst(at.middle, at.radius, i));
      }
    }
  }

  void _fly(_Burst burst) {
    final along = burst.time / _Burst.length;
    final away = burst.radius * (1 + easeOut(along) * 1.1);
    for (var i = 0; i < 9; i++) {
      final angle = i / 9 * fullTurn + burst.seed;
      kit.dot(
        burst.middle.dx + math.cos(angle) * away,
        burst.middle.dy + math.sin(angle) * away,
        4.5 * (1 - along),
        kit.scheme.tertiary,
      );
    }
  }

  // ---- backup

  /// Whether the last backup is safe, or one that is being saved now.
  void backup(Rect room, double open) {
    final scheme = kit.scheme;
    final facts = _facts;
    final size = math.min(room.height * mix(.4, .3, open), 88.0);
    final x = room.center.dx;
    final y = room.top + room.height * mix(.53, .47, open);
    final running = facts.backupRunning;
    final busy = clamped(kit.flag('backing up', running));
    final lit = clamped(
      kit.flag(
        'backed up',
        running || facts.backupOn || facts.lastBackup != null,
      ),
    );
    final round = size * mix(1.14, 1.24, open);
    final ring = Rect.fromCircle(center: Offset(x, y), radius: round);
    if (busy > .01) {
      kit.canvas
        ..drawArc(
          ring,
          0,
          fullTurn,
          false,
          kit.linePaint(scheme.surface.withValues(alpha: .8 * busy), 7),
        )
        ..drawArc(
          ring,
          kit.now * 2.4 % fullTurn,
          fullTurn * (.3 + .14 * math.sin(kit.now * 1.7)),
          false,
          kit.linePaint(scheme.primary.withValues(alpha: busy), 7),
        );
    }
    kit.shape(
      kit.morph('backup', running ? SoftShape.cookie12 : SoftShape.cookie9),
      x,
      y,
      size,
      Color.lerp(scheme.surface, scheme.primary, lit)!,
      kit.now * (running ? .4 : .15),
    );
    for (var i = 0; i < 6 && busy > .01; i++) {
      final along = (kit.now * .7 + i / 6) % 1;
      final angle = i * 1.9;
      kit.cover(
        i,
        x + math.cos(angle) * mix(size * 2.3, 0, along * along),
        y + math.sin(angle) * mix(size * 1.8, 0, along * along),
        14 * math.sin(along * math.pi) * busy,
        corner: 6,
      );
    }
    final IconData icon;
    if (running) {
      icon = Icons.save_alt;
    } else if (facts.backupFailed) {
      icon = Icons.priority_high;
    } else if (facts.lastBackup != null) {
      icon = Icons.check;
    } else {
      icon = Icons.backup;
    }
    kit
      ..glyph(
        icon,
        x,
        y,
        size * mix(1, .86, open),
        Color.lerp(scheme.onSurfaceVariant, scheme.onPrimary, lit)!,
      )
      ..caption(
        room,
        open,
        'backup',
        running ? facts.words.backupRunning : _lastBackup(),
      );
  }

  ({DateTime time, String locale, String text})? _dated;

  String _lastBackup() {
    final time = _facts.lastBackup;
    final locale = _facts.words.locale;
    if (time == null) return _facts.words.backupNone;
    final known = _dated;
    if (known != null && known.time == time && known.locale == locale) {
      return known.text;
    }
    String text;
    try {
      text = DateFormat.yMMMd(locale).add_jm().format(time.toLocal());
    } catch (_) {
      // The app's localizations have not loaded this locale's dates yet.
      return '';
    }
    _dated = (time: time, locale: locale, text: text);
    return text;
  }

  // ---- accounts

  static const _accounts = [
    (logo: AccountLogo.lastfm, shape: SoftShape.hexagon),
    (logo: AccountLogo.librefm, shape: SoftShape.sun),
    (logo: AccountLogo.listenBrainz, shape: SoftShape.clover),
    (logo: AccountLogo.discord, shape: SoftShape.cookie9),
  ];

  /// The song that plays, and the accounts that hear about it.
  void accounts(Rect room, double open) {
    final scheme = kit.scheme;
    final facts = _facts.accounts;
    final connected = [
      facts.lastfm,
      facts.librefm,
      facts.listenBrainz,
      facts.discord,
    ];
    final size = math.min(
      math.min(room.height * mix(.35, .23, open), room.width * .2),
      66.0,
    );
    final x = room.left + room.width * mix(.28, .3, open);
    final y = room.center.dy + room.height * .03 * (1 - open);
    final radius = math.min(
      math.min(room.height * mix(.17, .105, open), room.width * .09),
      32.0,
    );
    final step = math.min(room.height * .225, 76.0);
    for (var i = 0; i < _accounts.length; i++) {
      final account = _accounts[i];
      final on = clamped(kit.flag(('account', i), connected[i]));
      // Two by two on a tile, under each other on the page.
      final other =
          room.left + room.width * mix(i.isEven ? .62 : .83, .74, open);
      final row =
          y + mix((i < 2 ? -1 : 1) * radius * 1.22, (i - 1.5) * step, open);
      for (var j = 0; j < 4 && on > .01; j++) {
        final along = (j / 4 + kit.now * .3 + i * .13) % 1;
        kit.dot(
          mix(x + size, other - radius, along),
          mix(y, row, smooth(along)),
          3.4 * math.sin(along * math.pi) * on,
          scheme.primary,
        );
      }
      kit
        ..shape(
          account.shape,
          other,
          row,
          radius * mix(.86, 1, on),
          Color.lerp(scheme.surface, scheme.primary, on)!,
          kit.now * .2 * on,
        )
        ..logo(
          account.logo,
          other,
          row,
          radius * .98,
          Color.lerp(scheme.onSurfaceVariant, scheme.onPrimary, on)!,
        );
    }
    kit.cover(0, x, y, size, round: 1, turn: kit.now * .3);
  }

  // ---- about

  static const _about = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.flower,
  ];

  /// The app's mark on a shape that turns into others.
  void about(Rect room, double open) {
    final scheme = kit.scheme;
    final size = math.min(room.height * mix(.41, .32, open), 96.0);
    final x = room.center.dx;
    final y = room.top + room.height * mix(.53, .47, open);
    kit
      ..shape(
        kit.morph('about', _about[(kit.now / 2.6).floor() % _about.length]),
        x,
        y,
        size,
        scheme.primary,
        kit.now * .25,
      )
      ..mark(x, y, size * .7, scheme.onPrimary);
    if (_facts.version.isNotEmpty) {
      kit.caption(room, open, 'about', _facts.words.version(_facts.version));
    }
  }

  // ---- shared

  bool get isSettling =>
      _bursts.isNotEmpty ||
      _tabs.values.any((tab) => !PictureCanvas.isPieceResting(tab));

  void step(double seconds) {
    for (final tab in _tabs.values) {
      kit.stepPiece(tab, seconds);
    }
    for (final burst in _bursts) {
      burst.time += seconds;
    }
    _bursts.removeWhere((burst) => burst.time >= _Burst.length);
  }
}
