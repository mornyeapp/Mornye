/// File and folder naming rules the audiobook scan follows.
abstract final class AudiobookNames {
  /// Audio files a book can be made of. `.mp4` counts only when it sits
  /// beside no other audio, as it is more often a video.
  static const audioExtensions = {
    'm4b',
    'm4a',
    'mp3',
    'aac',
    'flac',
    'ogg',
    'opus',
    'oga',
    'wav',
  };

  static const imageExtensions = {'jpg', 'jpeg', 'png', 'webp'};

  /// Files smaller than this are left out: sample clips, broken copies.
  static const minimumAudioBytes = 16 * 1024;

  static final _disc = RegExp(
    r'^(?:cd|disc|disk|part|pt|vol|volume)[\s._-]*\d+\b',
    caseSensitive: false,
  );
  static final _coverName = RegExp(
    r'^(?:cover|folder|front)$',
    caseSensitive: false,
  );
  static final _leadingNumber = RegExp(r'^\s*(\d+)');
  static final _chunks = RegExp(r'\d+|\D+');

  static String extension(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  static String withoutExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  static bool isHidden(String name) => name.startsWith('.');

  /// Whether a folder named [name] is a disc or part of the book around it.
  static bool isDiscFolder(String name) => _disc.hasMatch(name.trim());

  /// Whether [name] is a folder image the book's cover can come from.
  static bool isCoverImage(String name) =>
      imageExtensions.contains(extension(name)) &&
      _coverName.hasMatch(withoutExtension(name).trim());

  /// Play order of two file names: a leading track number wins, then the
  /// names compare with their digit runs as numbers, so `Chapter 2` comes
  /// before `Chapter 10`.
  static int compare(String a, String b) {
    final leadA = _leadingNumber.firstMatch(a);
    final leadB = _leadingNumber.firstMatch(b);
    if (leadA != null && leadB == null) return -1;
    if (leadA == null && leadB != null) return 1;
    if (leadA != null && leadB != null) {
      final byNumber = BigInt.parse(
        leadA.group(1)!,
      ).compareTo(BigInt.parse(leadB.group(1)!));
      if (byNumber != 0) return byNumber;
    }
    return natural(a, b);
  }

  /// Case-insensitive comparison with digit runs compared as numbers.
  static int natural(String a, String b) {
    final left = _chunks.allMatches(a.toLowerCase()).toList();
    final right = _chunks.allMatches(b.toLowerCase()).toList();
    for (var i = 0; i < left.length && i < right.length; i++) {
      final x = left[i].group(0)!;
      final y = right[i].group(0)!;
      final xDigits = _isDigits(x);
      final yDigits = _isDigits(y);
      final int order;
      if (xDigits && yDigits) {
        order = BigInt.parse(x).compareTo(BigInt.parse(y));
        if (order == 0 && x.length != y.length) {
          return x.length.compareTo(y.length);
        }
      } else {
        order = x.compareTo(y);
      }
      if (order != 0) return order;
    }
    final byLength = left.length.compareTo(right.length);
    return byLength != 0 ? byLength : a.compareTo(b);
  }

  static bool _isDigits(String value) {
    final unit = value.codeUnitAt(0);
    return unit >= 0x30 && unit <= 0x39;
  }

  /// A part title from a file [name]: no extension and no leading track
  /// number. Keeps the number when nothing else is left.
  static String partTitle(String name) {
    final base = tidy(withoutExtension(name));
    final stripped = base
        .replaceFirst(RegExp(r'^\d+(?:\s*[-._)\]]\s*|\s+)'), '')
        .trim();
    return stripped.isEmpty ? base : stripped;
  }

  /// A book title from a folder or file [name].
  static String bookTitle(String name) => tidy(name);

  /// [name] with underscores as spaces and runs of spaces collapsed.
  static String tidy(String name) {
    var value = name.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ');
    value = value.trim();
    return value.isEmpty ? name.trim() : value;
  }

  /// The year a date tag such as `2004-05-01` begins with.
  static int? year(String? date) {
    final match = RegExp(r'(?:^|\D)(\d{4})(?:\D|$)').firstMatch(date ?? '');
    final value = match == null ? null : int.tryParse(match.group(1)!);
    return value != null && value >= 1000 && value <= 2999 ? value : null;
  }
}
