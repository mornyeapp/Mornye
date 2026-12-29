import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

/// How a clock's digits stand in the room it is given: in one line, the hour
/// over the minutes, or one under the other.
enum LookFlow {
  row,
  two,
  column;

  static LookFlow of(Size size) {
    final share = size.width / size.height;
    return share > 1.2
        ? row
        : share < .36
        ? column
        : two;
  }
}

/// What a clock is made of.
enum LookFace {
  round,
  tall,
  flip,
  tubes,
  dots,
  hands;

  /// Its height for a width of 1. Null for the one that stretches freely.
  double? ratio(LookFlow flow) => switch (this) {
    LookFace.round => const [.275, 1.18, 5.19][flow.index],
    LookFace.tall => null,
    LookFace.flip => const [.437, 1.89, 6.35][flow.index],
    LookFace.tubes => const [.44, 2.05, 2.05][flow.index],
    LookFace.dots => const [.28, 1.364, 6.2][flow.index],
    LookFace.hands => 1,
  };

  /// Two cards of a flip clock stay under each other in a narrower room.
  LookFlow flowIn(Size size) {
    final share = size.width / size.height;
    if (this == tubes && share <= 1.2) return LookFlow.two;
    if (this == flip && share > .3 && share <= 1.2) return LookFlow.two;
    return LookFlow.of(size);
  }

  /// Whether its digits take a [LookFill] and a thickness.
  bool get fills => this == round || this == tall || this == dots;
  bool get weighs => this == round || this == tall;
}

/// What a clock's digits are filled with. With [song] they fill up as it
/// plays.
enum LookFill { color, plain, cover, song }

enum LookCard { dark, light, color }

enum LookGlow { warm, color }

enum LookDial { marks, numbers, only }

/// The day in words, in short, or as the sheet of a calendar.
enum LookDate { long, short, sheet }

/// The time and the day of a lock screen people put together.
@immutable
class LookClock {
  const LookClock({
    this.face = LookFace.round,
    this.fill = LookFill.color,
    this.weight = .85,
    this.card = LookCard.dark,
    this.glow = LookGlow.warm,
    this.dial = LookDial.marks,
    this.date = LookDate.long,
  });

  final LookFace face;
  final LookFill fill;

  /// How thick the digits are, from 0 to 1.
  final double weight;
  final LookCard card;
  final LookGlow glow;
  final LookDial dial;
  final LookDate date;

  /// A calendar's sheet is this many letters wide, and this tall for a width
  /// of 1.
  static const sheetWide = 4.3;
  static const sheetTall = 1.12;

  /// How tall the day is in letters of [size].
  double dateHeight(double size) =>
      date == LookDate.sheet ? size * sheetWide * sheetTall : size * 1.3;

  LookClock copyWith({
    LookFace? face,
    LookFill? fill,
    double? weight,
    LookCard? card,
    LookGlow? glow,
    LookDial? dial,
    LookDate? date,
  }) => LookClock(
    face: face ?? this.face,
    fill: fill ?? this.fill,
    weight: weight ?? this.weight,
    card: card ?? this.card,
    glow: glow ?? this.glow,
    dial: dial ?? this.dial,
    date: date ?? this.date,
  );

  Map<String, Object> toJson() => {
    'face': face.name,
    'fill': fill.name,
    'weight': weight,
    'card': card.name,
    'glow': glow.name,
    'dial': dial.name,
    'date': date.name,
  };

  static LookClock? fromJson(Object? json) {
    if (json is! Map) return null;
    T named<T extends Enum>(List<T> values, String key) => values.firstWhere(
      (value) => value.name == json[key],
      orElse: () => values.first,
    );
    final weight = json['weight'];
    return LookClock(
      face: named(LookFace.values, 'face'),
      fill: named(LookFill.values, 'fill'),
      weight: weight is num && weight.isFinite
          ? weight.toDouble().clamp(0, 1)
          : .85,
      card: named(LookCard.values, 'card'),
      glow: named(LookGlow.values, 'glow'),
      dial: named(LookDial.values, 'dial'),
      date: named(LookDate.values, 'date'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LookClock &&
      other.face == face &&
      other.fill == fill &&
      other.weight == weight &&
      other.card == card &&
      other.glow == glow &&
      other.dial == dial &&
      other.date == date;

  @override
  int get hashCode => Object.hash(face, fill, weight, card, glow, dial, date);
}
