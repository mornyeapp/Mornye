import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mornye/models/equalizer_settings.dart';

/// Most outputs that keep a [HeadphoneCorrection]; past it the one chosen
/// longest ago goes.
const int kMaxHeadphoneCorrections = 50;

/// A measured correction for one pair of headphones. It lies under the
/// listener's own sound and belongs to the output it was chosen for.
@immutable
class HeadphoneCorrection {
  const HeadphoneCorrection({
    required this.model,
    required this.path,
    required this.source,
    required this.filters,
    this.overEar = true,
    this.enabled = true,
  });

  /// The most filters a profile may have.
  static const maxFilters = 12;

  /// Maker and model, such as "Maker HP-1".
  final String model;

  /// Where the profile lies in its collection, which tells two measurements
  /// of one model apart.
  final String path;

  /// Who measured the headphones.
  final String source;
  final List<EqualizerFilter> filters;

  /// Headphones rather than earphones, for the icon.
  final bool overEar;

  /// Off keeps the choice while the headphones play as they are.
  final bool enabled;

  HeadphoneCorrection withEnabled(bool enabled) => HeadphoneCorrection(
    model: model,
    path: path,
    source: source,
    filters: filters,
    overEar: overEar,
    enabled: enabled,
  );

  Map<String, dynamic> toJson() => {
    'model': model,
    'path': path,
    'source': source,
    'overEar': overEar,
    'enabled': enabled,
    'filters': [for (final filter in filters) filter.toJson()],
  };

  /// Null for a damaged entry.
  static HeadphoneCorrection? fromJson(Object? json) {
    if (json is! Map) return null;
    final model = json['model'], path = json['path'], source = json['source'];
    final filters = json['filters'];
    if (model is! String || model.isEmpty) return null;
    if (path is! String || source is! String || filters is! List) return null;
    final parsed = filters
        .map(EqualizerFilter.fromJson)
        .nonNulls
        .take(maxFilters)
        .toList(growable: false);
    if (parsed.isEmpty) return null;
    return HeadphoneCorrection(
      model: model,
      path: path,
      source: source,
      filters: List.unmodifiable(parsed),
      overEar: json['overEar'] != false,
      enabled: json['enabled'] != false,
    );
  }
}

/// Parses the stored corrections by output, skipping anything damaged.
Map<String, HeadphoneCorrection> decodeHeadphoneCorrections(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  final Object? json;
  try {
    json = jsonDecode(raw);
  } on FormatException {
    return const {};
  }
  if (json is! Map) return const {};
  return {
    for (final MapEntry(:key, :value) in json.entries)
      if (key is String) key: ?HeadphoneCorrection.fromJson(value),
  };
}

String encodeHeadphoneCorrections(
  Map<String, HeadphoneCorrection> corrections,
) => jsonEncode({
  for (final MapEntry(:key, :value) in corrections.entries) key: value.toJson(),
});
