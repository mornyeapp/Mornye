import 'package:material_ui/material_ui.dart' show Color;

final _hex = RegExp(r'^#?([0-9a-f]{3}|[0-9a-f]{6})$', caseSensitive: false);
final _rgb = RegExp(
  r'^(?:rgb\s*\()?\s*(\d{1,3})[\s,]+(\d{1,3})[\s,]+(\d{1,3})\s*\)?$',
  caseSensitive: false,
);

/// The color a person wrote or pasted: `#1DB954`, `1db954`, `#1db`,
/// `29, 185, 84` or `rgb(29 185 84)`; null for anything else.
Color? parseColorCode(String text) {
  final code = text.trim();
  final hex = _hex.firstMatch(code)?[1];
  if (hex != null) {
    final full = hex.length == 6
        ? hex
        : [for (final digit in hex.split('')) digit * 2].join();
    return Color(0xFF000000 | int.parse(full, radix: 16));
  }
  final rgb = _rgb.firstMatch(code);
  if (rgb == null) return null;
  final parts = [for (var i = 1; i <= 3; i++) int.parse(rgb[i]!)];
  if (parts.any((part) => part > 255)) return null;
  return Color.fromARGB(255, parts[0], parts[1], parts[2]);
}

/// `#1DB954`, without the transparency.
String colorCode(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
