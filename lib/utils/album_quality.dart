import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/string_utils.dart';

/// Reuse the summary across header rebuilds until the album or label changes.
class AlbumQualityCache<T> {
  AlbumQualityCache(this._item);

  final UnifiedLibraryItem Function(T) _item;
  List<T>? _source;
  String? _mode;
  AlbumQualitySummary? _summary;

  AlbumQualitySummary? read(List<T> tracks, String mode) {
    if (!identical(tracks, _source) || mode != _mode) {
      _summary = AlbumQualitySummary.fromTracks(tracks.map(_item), mode);
      _source = tracks;
      _mode = mode;
    }
    return _summary;
  }
}

class AlbumQualitySummary {
  AlbumQualitySummary._(this.counts, this._label);

  /// The full quality of each group, including tracks with missing tags.
  final Map<String?, int> counts;
  final String Function(AppLocalizations) _label;

  String label(AppLocalizations l10n) => _label(l10n);

  static AlbumQualitySummary? fromTracks(
    Iterable<UnifiedLibraryItem> tracks,
    String mode,
  ) {
    final counts = <String?, int>{};
    final formats = <String>{};
    final labels = <String?>{};
    final byBitrate =
        mode == AppSettings.libraryQualityLabelBitrate ||
        mode == AppSettings.libraryQualityLabelBitDepthBitrate;
    final byRate = mode == AppSettings.libraryQualityLabelBitDepth;
    String? highest;
    int? best;
    var bestDepth = 0;
    var comparable = true;
    for (final item in tracks) {
      final history = item.historyItem;
      final local = item.localItem;
      final format = libraryTrackFileFormat(
        history?.format ?? local?.format,
        item.filePath,
        fileName: history?.safFileName,
      );
      if (format != null) formats.add(format);
      final lossy = isLossyAudioFormat(format);
      final depth = history?.bitDepth ?? local?.bitDepth ?? 0;
      final rate = history?.sampleRate ?? local?.sampleRate ?? 0;
      final bitrate = history?.bitrate ?? local?.bitrate ?? 0;
      final label = item.qualityForMode(mode);
      labels.add(label);

      final specs = !lossy && depth > 0
          ? (rate > 0
                ? '$depth-bit/${formatSampleRateKHz(rate)}'
                : '$depth-bit')
          : null;
      final detail = [
        ?format,
        ?specs,
        if (bitrate > 0 && (specs == null || byBitrate))
          '${bitrate}kbps'
        else if (specs == null && label != null)
          ?albumTrackQuality(label, format),
      ].join(' ');
      final key = detail.isEmpty ? null : detail;
      counts[key] = (counts[key] ?? 0) + 1;

      // Compare the selected measurement and retain a real track's label.
      // A high sample rate and a high bit depth may be on different tracks.
      final value = lossy || byBitrate ? bitrate : (byRate ? rate : depth);
      // Without a bit depth the detailed label can fall back to kbps.
      if (label == null || value <= 0 || (byRate && !lossy && depth <= 0)) {
        comparable = false;
      } else if (best == null ||
          value > best ||
          (value == best && depth > bestDepth)) {
        best = value;
        bestDepth = depth;
        highest = albumTrackQuality(label, format) ?? label;
      }
    }
    if (formats.length > 1) {
      return AlbumQualitySummary._(counts, (l10n) => l10n.albumMixedFormats);
    }
    if (labels.isEmpty || (labels.length == 1 && labels.first == null)) {
      return null;
    }
    if (labels.length == 1) {
      final label = labels.first!;
      return AlbumQualitySummary._(counts, (_) => label);
    }
    if (comparable && highest != null) {
      final quality = highest;
      return AlbumQualitySummary._(
        counts,
        (l10n) => l10n.albumQualityUpTo(quality),
      );
    }
    return AlbumQualitySummary._(counts, (l10n) => l10n.albumMixedQuality);
  }
}
