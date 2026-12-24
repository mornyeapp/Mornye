import 'dart:convert';

import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/services/lyrics_output.dart';

/// Most outputs that keep their own equalizer setting; past it the one bound
/// longest ago gives its setting up.
const int kMaxEqualizerOutputs = 50;

/// An audio output's own equalizer setting, with the output it belongs to.
class EqualizerOutput {
  const EqualizerOutput(this.output, this.settings);

  final LyricsOutput output;
  final EqualizerSettings settings;
}

/// Parses the stored settings, skipping anything damaged.
Map<String, EqualizerOutput> decodeEqualizerOutputs(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  final Object? json;
  try {
    json = jsonDecode(raw);
  } on FormatException {
    return const {};
  }
  if (json is! Map) return const {};
  final outputs = <String, EqualizerOutput>{};
  for (final MapEntry(:key, :value) in json.entries) {
    if (value is! Map) continue;
    final type = value['type'], name = value['name'];
    final settings = value['settings'];
    if (type is! String || name is! String || settings is! Map) continue;
    final output = LyricsOutput(type, name);
    if (output.key != key) continue;
    try {
      outputs[output.key] = EqualizerOutput(
        output,
        EqualizerSettings.fromJson(Map<String, dynamic>.from(settings)),
      );
    } catch (_) {
      // Damaged: this output follows the general setting.
    }
  }
  return outputs;
}

String encodeEqualizerOutputs(Map<String, EqualizerOutput> outputs) =>
    jsonEncode({
      for (final MapEntry(:key, :value) in outputs.entries)
        key: {
          'type': value.output.type,
          'name': value.output.name,
          'settings': value.settings.toJson(),
        },
    });
