import 'package:flutter/widgets.dart';
import 'package:mornye/utils/string_utils.dart';

/// Editable tags and request generations, independent of sheet navigation.
class MetadataEditorController {
  static const fieldKeys = <String>[
    'title',
    'artist',
    'album',
    'album_artist',
    'date',
    'track_number',
    'total_tracks',
    'disc_number',
    'total_discs',
    'genre',
    'isrc',
    'lyrics',
    'label',
    'copyright',
    'composer',
    'comment',
    'album_type',
    'explicit',
    'upc',
    'cover',
  ];

  final Map<String, TextEditingController> _fields;
  final Set<String> autoFillFields = {};
  bool explicit;
  int _generation = 0;
  bool _disposed = false;

  MetadataEditorController(Map<String, String> initialValues)
    : _fields = {
        for (final key in fieldKeys)
          if (key != 'explicit' && key != 'cover')
            key: TextEditingController(text: initialValues[key] ?? ''),
      },
      explicit = parseExplicitFlag(initialValues['explicit']) == true {
    for (final field in _fields.values) {
      var previousText = field.text;
      field.addListener(() {
        if (field.text == previousText) return;
        previousText = field.text;
        invalidateLookup();
      });
    }
    _initialValues = values;
  }

  late final Map<String, String> _initialValues;

  TextEditingController? operator [](String key) => _fields[key];

  Listenable get textChanges => Listenable.merge(_fields.values);

  /// Whether a field or the explicit flag differs from the opened values.
  bool get hasChanges {
    final current = values;
    return current.keys.any((key) => current[key] != _initialValues[key]);
  }

  Map<String, String> get values => {
    for (final entry in _fields.entries) entry.key: entry.value.text,
    'explicit': explicit ? '1' : '0',
  };

  int beginLookup() => ++_generation;
  void invalidateLookup() => _generation++;
  bool isCurrent(int generation) => !_disposed && generation == _generation;

  int apply(Map<String, String> values) {
    var filled = 0;
    for (final key in autoFillFields) {
      final value = values[key];
      if (value == null) continue;
      if (key == 'explicit') {
        final parsed = parseExplicitFlag(value);
        if (parsed == null) continue;
        explicit = parsed;
      } else {
        final field = _fields[key];
        if (field == null) continue;
        field.text = value;
      }
      filled++;
    }
    return filled;
  }

  void selectEmptyFields({required bool hasCover}) {
    autoFillFields
      ..clear()
      ..addAll(_fields.keys.where((key) => _fields[key]!.text.trim().isEmpty));
    if (!hasCover) autoFillFields.add('cover');
  }

  Map<String, String> saveMetadata({
    String? artistTagMode,
    bool changesOnly = false,
  }) {
    final tags = values;
    if (changesOnly) {
      // Empty fields from a partial read do not request deletion. Keep an
      // empty value only if the user cleared a field that had a value.
      tags.removeWhere((key, value) => value == _initialValues[key]);
    }
    if (tags.remove('total_tracks') case final total?) {
      tags['track_total'] = total;
    }
    if (tags.remove('total_discs') case final total?) {
      tags['disc_total'] = total;
    }
    if (tags['album_type'] case final type?) {
      tags['compilation'] = type.trim().toLowerCase() == 'compilation'
          ? '1'
          : '0';
    }
    if (artistTagMode != null) tags['artist_tag_mode'] = artistTagMode;
    return tags;
  }

  void dispose() {
    _disposed = true;
    for (final field in _fields.values) {
      field.dispose();
    }
  }
}
