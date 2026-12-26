import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';

/// The side of a pocket's front in the units every other measure is in.
const double pocketUnits = 120;

/// A cover behind a pocket's front.
class PocketCard {
  PocketCard(this.song, {double depth = 0, this.flown = false})
    : depth = StageSpring(depth, stiffness: 200, damping: .8);

  final Track song;

  /// Whether it came from the hand or is on its way there.
  final bool flown;

  /// How many covers are in front of it.
  final StageSpring depth;

  /// How far it is from its place, in [pocketUnits], and how much larger and
  /// turned, in degrees.
  final dx = StageSpring(0, stiffness: 190, damping: .82);
  final dy = StageSpring(0, stiffness: 170, damping: .74);
  final grow = StageSpring(0, stiffness: 200, damping: .9);
  final turn = StageSpring(0, stiffness: 170, damping: .7);

  bool _leaving = false;

  late final key = trackCollectionKey(song);

  late final _springs = [depth, dx, dy, grow, turn];
}

/// How a pocket stands now: how far it is open, and the covers in it. It
/// outlives the view that draws it, which moves it while it is on screen.
class PocketMotion extends ChangeNotifier {
  PocketMotion([Iterable<Track> newest = const []]) {
    for (final (index, song) in newest.take(covers).indexed) {
      cards.insert(0, PocketCard(song, depth: index.toDouble()));
    }
  }

  /// How many covers a pocket keeps; the last waits out of sight.
  static const covers = 3;

  final open = StageSpring(0, stiffness: 260, damping: .66);
  final bounce = StageSpring(1, stiffness: 420, damping: .5);
  final press = StageSpring(1, stiffness: 460, damping: .72);
  final check = StageSpring(0, stiffness: 420, damping: .58);

  /// The back one first.
  final cards = <PocketCard>[];

  late final _springs = [open, bounce, press, check];

  /// Where the cover with [depth] others in front of it rests: its side, and
  /// how far its upper edge stands over the front.
  static ({double side, double over}) rest(double depth, double open) =>
      (side: 104 - 12 * depth, over: 13 + 9 * depth + open * (13 + 4 * depth));

  /// How far the covers of a closed pocket stand over its front.
  static const double peek = 24;

  bool get resting =>
      _springs.every((spring) => spring.isResting) &&
      cards.every(
        (card) =>
            !card._leaving && card._springs.every((spring) => spring.isResting),
      );

  void step(double seconds) {
    for (final spring in _springs) {
      spring.step(seconds);
    }
    for (final card in cards) {
      for (final spring in card._springs) {
        spring.step(seconds);
      }
    }
    cards.removeWhere(
      (card) => card._leaving && card.depth.value > covers - 1.05,
    );
    notifyListeners();
  }

  /// Starts whatever was aimed somewhere else.
  void wake() => notifyListeners();

  /// Puts everything where it is going, for a pocket nobody sees.
  void settle() {
    for (final spring in _springs) {
      spring.jump(spring.target);
    }
    for (final card in cards) {
      for (final spring in card._springs) {
        spring.jump(spring.target);
      }
    }
    cards.removeWhere((card) => card._leaving);
  }

  void setOpen(bool value) {
    open.target = value ? 1 : 0;
    wake();
  }

  /// The small jump of a pocket that has closed on something.
  void jump() {
    bounce.velocity = 1.6;
    wake();
  }

  /// The covers stand up out of a pocket that has just come to its place.
  void rise() {
    for (final card in cards) {
      final depth = card.depth.target;
      card.dy.value = rest(depth, 0).over + 4 + 5 * depth;
    }
    wake();
  }

  /// A cover arrives in front of the others, [dx] and [dy] units from its
  /// place, and settles from there.
  PocketCard land(
    Track song, {
    double dx = 0,
    double dy = 0,
    double grow = 0,
    double turn = 0,
    double vx = 0,
    double vy = 0,
  }) {
    for (final card in cards) {
      card.depth.target += 1;
    }
    final card = PocketCard(song, flown: true)
      ..dx.value = dx
      ..dy.value = dy
      ..grow.value = grow
      ..turn.value = turn
      ..dx.velocity = vx
      ..dy.velocity = math.min(vy, 900);
    cards.add(card);
    while (cards.length > 7) {
      cards.removeAt(0);
    }
    wake();
    return card;
  }

  /// Lifts the cover of [song] out of the pocket, where it stands ready to
  /// go: a song under the newest ones comes up from the inside.
  PocketCard raise(Track song) {
    final key = trackCollectionKey(song);
    var card = cards.where((card) => card.key == key).lastOrNull;
    if (card == null) {
      card = PocketCard(song, flown: true)..dy.value = 40;
      cards.add(card);
    }
    card.dy.target = -58;
    wake();
    return card;
  }

  /// Lets go of [card], which went elsewhere; those behind it come forward.
  void release(PocketCard card) {
    final index = cards.indexOf(card);
    if (index < 0) return;
    cards.removeAt(index);
    for (final behind in cards.take(index)) {
      if (behind.depth.target > card.depth.target) behind.depth.target -= 1;
    }
    wake();
  }

  /// Follows a playlist that changed elsewhere: new covers drop in, and those
  /// that left sink behind the rest.
  void follow(List<Track> newest) {
    final wanted = newest.take(covers).toList();
    final keys = [for (final song in wanted) trackCollectionKey(song)];
    var changed = false;
    for (final card in cards) {
      final index = keys.indexOf(card.key);
      if (index < 0 && !card._leaving) {
        card._leaving = changed = true;
        card.depth.target = covers.toDouble();
      }
    }
    for (final (index, song) in wanted.indexed) {
      final card = cards
          .where((card) => !card._leaving && card.key == keys[index])
          .lastOrNull;
      if (card != null) {
        if (card.depth.target != index) {
          card.depth.target = index.toDouble();
          changed = true;
        }
        continue;
      }
      changed = true;
      cards.add(
        // The front one drops in; one behind the others comes out of them.
        PocketCard(song, depth: index == 0 ? 0 : index + 1)
          ..depth.target = index.toDouble()
          ..dy.value = index == 0 ? -34 : 0,
      );
    }
    if (!changed) return;
    mergeSort(
      cards,
      compare: (a, b) => b.depth.target.compareTo(a.depth.target),
    );
    wake();
  }
}
