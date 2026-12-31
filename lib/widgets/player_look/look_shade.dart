import 'dart:math' as math;
import 'dart:ui';

import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/widgets/player_look/look_clock_painters.dart';

/// Whether the part at [slot] is text without a ground of its own.
bool lookTextIsBare(PlayerLook look, String slot, LookLayoutResult layout) =>
    switch (slot) {
      LookSlot.title || LookSlot.lyric || LookSlot.volume => true,
      // One around the cover has only its times to read.
      LookSlot.line => !layout.curved,
      LookSlot.buttons => look.buttons == LookButtons.plain,
      LookSlot.parts => look.buttons == LookButtons.plain && !layout.bareParts,
      LookSlot.date => look.clock?.date != LookDate.sheet,
      LookSlot.lock => true,
      // Only behind one that lies over a picture of the page.
      LookSlot.clock =>
        look.background != null && (look.clock?.face.fills ?? false),
      _ => false,
    };

bool _meets(LookItem item, Rect at, {required bool round}) {
  if (round) {
    final near = Offset(
      item.cx.clamp(at.left, at.right),
      item.cy.clamp(at.top, at.bottom),
    );
    return (near - Offset(item.cx, item.cy)).distance < item.w * .49;
  }
  return Rect.fromLTWH(
    item.left,
    item.top,
    item.w,
    item.h,
  ).deflate(math.min(item.w, item.h) * .04).overlaps(at);
}

/// How much of the page's color lies behind text on the cover or a picture.
const lookShadeStrength = .86;

/// The cover or the picture that the text at [slot] lies on, the uppermost one
/// under it. The page's color goes right over that one and not right under the
/// text: it is soft and reaches far, and would cover the parts beside it.
String? lookShadeOn(
  PlayerLook look,
  String slot, {
  required Map<String, LookItem> items,
  required LookLayoutResult layout,
  required LookArt art,
  required Iterable<LookSticker> stickers,
}) {
  final item = items[slot];
  if (item == null ||
      slot == LookSlot.clock ||
      !lookTextIsBare(look, slot, layout)) {
    return null;
  }
  var at = Rect.fromLTWH(item.left, item.top, item.w, item.h).deflate(4);
  // A line on the very edge of the cover needs nothing behind it.
  if (slot == LookSlot.line && look.isLock) {
    at = item.standing
        ? Rect.fromLTRB(at.left + 14, at.top, at.right - 14, at.bottom)
        : Rect.fromLTRB(at.left, at.top + 14, at.right, at.bottom + 20);
  }
  final pictures = {
    for (final sticker in stickers)
      if (sticker.picture != null) sticker.id,
  };
  String? on;
  for (final name in layout.order) {
    if (name == slot) return on;
    final below = items[name];
    if (below == null) continue;
    final cover = name == LookSlot.cover && art != LookArt.words;
    if (!cover && !pictures.contains(name)) continue;
    if (_meets(below, at, round: cover && art.round)) on = name;
  }
  return on;
}

/// How a clock with hands lies over the cover.
LookDialOn lookDialOn(Map<String, LookItem> items, LookArt art) {
  final clock = items[LookSlot.clock];
  final below = items[LookSlot.cover];
  if (clock == null || below == null || art == LookArt.words) {
    return (cover: false, past: true);
  }
  final away = Offset(clock.cx - below.cx, clock.cy - below.cy).distance;
  final cover = away < below.h / 2;
  return (cover: cover, past: !cover || clock.w * .465 > below.h / 2);
}
