import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/string_utils.dart';

typedef AlbumHeaderDetails = ({
  int minutes,
  String? genre,
  String? releaseDate,
  AlbumQualitySummary? quality,
});

class AlbumQualitySummary {
  AlbumQualitySummary._(this.counts, this._label);

  /// The full quality of each group, including tracks with missing tags.
  final Map<String?, int> counts;
  final String Function(AppLocalizations) _label;

  String label(AppLocalizations l10n) => _label(l10n);
}

/// Rows are replaced as a list when their metadata or sort order changes.
/// Selection updates reuse the summary without revisiting the album.
class AlbumDetailsCache {
  Iterable<UnifiedLibraryItem>? _source;
  String? _mode;
  late AlbumHeaderDetails _summary;

  AlbumHeaderDetails read(Iterable<UnifiedLibraryItem> tracks, String mode) {
    if (!identical(tracks, _source) || mode != _mode) {
      _summary = _summarize(tracks, mode);
      _source = tracks;
      _mode = mode;
    }
    return _summary;
  }

  AlbumHeaderDetails _summarize(
    Iterable<UnifiedLibraryItem> tracks,
    String mode,
  ) {
    var seconds = 0;
    String? genre;
    String? releaseDate;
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
      final duration = history?.duration ?? local?.duration ?? 0;
      if (duration > 0) seconds += duration;
      genre ??= history?.genre ?? local?.genre;
      releaseDate ??= history?.releaseDate ?? local?.releaseDate;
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
      final key = detail.isEmpty ? null : spacedAudioUnits(detail);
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
    AlbumQualitySummary? quality;
    if (formats.length > 1) {
      quality = AlbumQualitySummary._(counts, (l10n) => l10n.albumMixedFormats);
    } else if (labels.length == 1) {
      final label = labels.first;
      if (label != null) quality = AlbumQualitySummary._(counts, (_) => label);
    } else if (labels.length > 1) {
      final bestLabel = highest;
      quality = AlbumQualitySummary._(
        counts,
        comparable && bestLabel != null
            ? (l10n) => l10n.albumQualityUpTo(bestLabel)
            : (l10n) => l10n.albumMixedQuality,
      );
    }
    return (
      minutes: (seconds / 60).round(),
      genre: genre,
      releaseDate: releaseDate,
      quality: quality,
    );
  }
}
