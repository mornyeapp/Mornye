import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';

/// The icon the app draws for an extension without a picture: its first
/// letter on a strong colour. The colour comes from the ID, so it is the same
/// on every device and stays when the extension is renamed.
@immutable
class ShelfLetter {
  const ShelfLetter(this.letter, this.colors);

  final String letter;
  final (Color ground, Color ink) colors;

  static const palette = [
    (Color(0xFFFF6B3D), Color(0xFFFFE0D1)),
    (Color(0xFFFFB91F), Color(0xFF7A3D00)),
    (Color(0xFFB7DD3A), Color(0xFF2C4700)),
    (Color(0xFF22A457), Color(0xFFD2FFDC)),
    (Color(0xFF0FA79C), Color(0xFFCFFFF7)),
    (Color(0xFF3BB2F5), Color(0xFFE2F5FF)),
    (Color(0xFF2C5BF0), Color(0xFFCDDAFF)),
    (Color(0xFF7A4BF0), Color(0xFFE7DCFF)),
    (Color(0xFFC23BD6), Color(0xFFFFD9FF)),
    (Color(0xFFF0408A), Color(0xFFFFDBE7)),
    (Color(0xFF5A2433), Color(0xFFFFB3C1)),
    (Color(0xFF1D3B3A), Color(0xFF8FE8D6)),
  ];

  /// The size of the letter in an icon of 1, and how high a capital stands
  /// in it.
  static const double size = .84;
  static const double capHeight = .72;

  static final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static String letterOf(String name) {
    final letter = _word.stringMatch(name) ?? name.characters.firstOrNull;
    return (letter ?? '?').toUpperCase();
  }

  /// FNV-1a with a last mix, so similar IDs land far apart.
  static int _hash(String id) {
    var hash = 2166136261;
    for (final unit in id.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0xFFFFFFFF;
    }
    hash ^= hash >> 15;
    hash = (hash * 2246822507) & 0xFFFFFFFF;
    return hash ^ (hash >> 13);
  }

  /// A letter for each of [items]. Two with the same letter never share a
  /// colour while there is another: the later ID takes the next one.
  static Map<String, ShelfLetter> assign(Iterable<ShelfItem> items) {
    final sorted = [...items]..sort((a, b) => a.key.compareTo(b.key));
    final taken = <String, Set<int>>{};
    final letters = <String, ShelfLetter>{};
    for (final item in sorted) {
      final letter = letterOf(item.name);
      final used = taken[letter] ??= {};
      if (used.length == palette.length) used.clear();
      var color = _hash(item.key) % palette.length;
      while (!used.add(color)) {
        color = (color + 5) % palette.length;
      }
      letters[item.key] = ShelfLetter(letter, palette[color]);
    }
    return letters;
  }

  @override
  bool operator ==(Object other) =>
      other is ShelfLetter && other.letter == letter && other.colors == colors;

  @override
  int get hashCode => Object.hash(letter, colors);
}
