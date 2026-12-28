part of 'audio_analysis_widget.dart';

class _AudioInfoCard extends StatelessWidget {
  final AudioAnalysisData data;
  final VoidCallback? onRescan;

  /// Opens the null test against another file; null hides the action.
  final VoidCallback? onCompare;

  const _AudioInfoCard({required this.data, this.onRescan, this.onCompare});

  /// The info window's group: labeled rows for the format, then the levels,
  /// then each channel, with Rescan as a glyph by the title. No card.
  Widget _buildDesktop(BuildContext context) {
    final l10n = context.l10n;
    final note = desktopInfoNoteStyle(context);
    final nyquist = data.sampleRate / 2;
    DesktopInfoRow row(String label, String value) =>
        DesktopInfoRow(label: label, value: value);
    Widget subheading(String title) => Padding(
      padding: const EdgeInsetsDirectional.only(
        start: desktopInfoLabelWidth + desktopInfoLabelGap,
        top: 12,
        bottom: 4,
      ),
      child: Text(
        title,
        style: desktopInfoValueStyle(
          context,
        ).copyWith(fontWeight: FontWeight.w600),
      ),
    );
    Widget aside(String text) => Padding(
      padding: const EdgeInsetsDirectional.only(
        start: desktopInfoLabelWidth + desktopInfoLabelGap,
        top: 2,
        bottom: 2,
      ),
      child: Text(text, style: note),
    );
    return DesktopInfoSection(
      title: l10n.audioAnalysisTitle,
      trailing: onRescan == null
          ? null
          : DesktopGlyphButton(
              icon: CupertinoIcons.refresh,
              label: l10n.audioAnalysisRescan,
              size: 22,
              onPressed: onRescan,
            ),
      children: [
        if (data.codec.isNotEmpty) row(l10n.audioAnalysisCodec, data.codec),
        if (data.container.isNotEmpty)
          row(l10n.audioAnalysisContainer, data.container),
        row(
          l10n.audioAnalysisSampleRate,
          '${(data.sampleRate / 1000).toStringAsFixed(1)} kHz',
        ),
        // Lossy formats store no bit depth.
        if (data.bitsPerSample > 0)
          row(l10n.audioAnalysisBitDepth, data.bitDepth),
        if (data.decodedSampleFormat.isNotEmpty)
          row(l10n.audioAnalysisDecodedFormat, data.decodedSampleFormat),
        if (data.bitrate > 0) ...[
          row(
            data.bitrateIsFileAverage
                ? l10n.audioAnalysisFileBitrate
                : l10n.trackConvertBitrate,
            formatAudioAnalysisBitrate(data.bitrate),
          ),
          if (data.bitrateIsFileAverage)
            aside(l10n.audioAnalysisFileBitrateHint),
        ],
        row(l10n.audioAnalysisChannels, _formatChannels(context, data)),
        row(l10n.audioAnalysisDuration, formatClock(data.duration)),
        row(
          l10n.audioAnalysisNyquist,
          '${(nyquist / 1000).toStringAsFixed(1)} kHz',
        ),
        if (data.fileSize > 0)
          row(l10n.audioAnalysisFileSize, formatBytes(data.fileSize)),
        const SizedBox(height: 12),
        row(
          l10n.audioAnalysisDynamicRange,
          '${data.dynamicRange.toStringAsFixed(2)} dB',
        ),
        row(
          l10n.audioAnalysisPeak,
          '${data.peakAmplitude.toStringAsFixed(2)} dB',
        ),
        row(l10n.audioAnalysisRms, '${data.rmsLevel.toStringAsFixed(2)} dB'),
        if (data.integratedLufs != null)
          row(
            l10n.audioAnalysisLufs,
            '${data.integratedLufs!.toStringAsFixed(1)} LUFS',
          ),
        if (data.truePeakDb != null)
          row(
            l10n.audioAnalysisTruePeak,
            '${data.truePeakDb!.toStringAsFixed(2)} dBTP',
          ),
        row(
          l10n.audioAnalysisClipping,
          _formatClipping(context, data.clippingSamples),
        ),
        row(
          l10n.audioAnalysisSpectralCutoff,
          formatAudioAnalysisSpectralCutoff(
            data.spectralCutoffHz,
            notDetectedLabel: l10n.audioAnalysisCutoffNotDetected,
          ),
        ),
        row(l10n.audioAnalysisSamples, _formatNumber(data.totalSamples)),
        if (data.channelStats.length > 1) ...[
          subheading(l10n.audioAnalysisChannelStats),
          for (final stats in data.channelStats)
            row(
              l10n.audioAnalysisChannelNumber(stats.channel),
              _formatChannelStats(stats),
            ),
        ],
        if (onCompare != null) ...[
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: desktopInfoLabelWidth + desktopInfoLabelGap,
              top: 12,
              bottom: 4,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SettingsFormPushButton(
                key: const ValueKey('audio-analysis-compare'),
                title: l10n.audioCompareAction,
                onPressed: onCompare,
              ),
            ),
          ),
          aside(l10n.audioCompareActionHint),
        ] else if (!audioCompareAvailable) ...[
          const SizedBox(height: 8),
          aside(l10n.audioCompareUnavailable),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (desktopInfoLayout(context)) return _buildDesktop(context);
    final cs = Theme.of(context).colorScheme;
    final nyquist = data.sampleRate / 2;

    return AppContentCard(
      elevation: 0,
      color: settingsGroupColor(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.audioAnalysisTitle,
                    style: TextStyle(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (onRescan != null)
                  AppIconButton(
                    icon: const Icon(Icons.refresh, size: 20),
                    tooltip: context.l10n.audioAnalysisRescan,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    color: cs.onSurfaceVariant,
                    onPressed: onRescan,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                if (data.codec.isNotEmpty)
                  _MetricChip(
                    icon: Icons.memory,
                    label: context.l10n.audioAnalysisCodec,
                    value: data.codec,
                    cs: cs,
                  ),
                if (data.container.isNotEmpty)
                  _MetricChip(
                    icon: Icons.inventory_2_outlined,
                    label: context.l10n.audioAnalysisContainer,
                    value: data.container,
                    cs: cs,
                  ),
                _MetricChip(
                  icon: Icons.graphic_eq,
                  label: context.l10n.audioAnalysisSampleRate,
                  value: '${(data.sampleRate / 1000).toStringAsFixed(1)} kHz',
                  cs: cs,
                ),
                // Lossy formats store no bit depth.
                if (data.bitsPerSample > 0)
                  _MetricChip(
                    icon: Icons.audio_file,
                    label: context.l10n.audioAnalysisBitDepth,
                    value: data.bitDepth,
                    cs: cs,
                  ),
                if (data.decodedSampleFormat.isNotEmpty)
                  _MetricChip(
                    icon: Icons.data_object,
                    label: context.l10n.audioAnalysisDecodedFormat,
                    value: data.decodedSampleFormat,
                    cs: cs,
                  ),
                if (data.bitrate > 0)
                  _MetricChip(
                    icon: Icons.speed,
                    label: data.bitrateIsFileAverage
                        ? context.l10n.audioAnalysisFileBitrate
                        : context.l10n.trackConvertBitrate,
                    value: formatAudioAnalysisBitrate(data.bitrate),
                    cs: cs,
                  ),
                _MetricChip(
                  icon: Icons.surround_sound,
                  label: context.l10n.audioAnalysisChannels,
                  value: _formatChannels(context, data),
                  cs: cs,
                ),
                _MetricChip(
                  icon: Icons.timer_outlined,
                  label: context.l10n.audioAnalysisDuration,
                  value: formatClock(data.duration),
                  cs: cs,
                ),
                _MetricChip(
                  icon: Icons.multiline_chart,
                  label: context.l10n.audioAnalysisNyquist,
                  value: '${(nyquist / 1000).toStringAsFixed(1)} kHz',
                  cs: cs,
                ),
                if (data.fileSize > 0)
                  _MetricChip(
                    icon: Icons.storage,
                    label: context.l10n.audioAnalysisFileSize,
                    value: formatBytes(data.fileSize),
                    cs: cs,
                  ),
              ],
            ),
            if (data.bitrate > 0 && data.bitrateIsFileAverage) ...[
              const SizedBox(height: 8),
              Text(
                context.l10n.audioAnalysisFileBitrateHint,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
            ],
            const SizedBox(height: 8),
            Divider(color: cs.outlineVariant),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _MetricChip(
                  icon: Icons.trending_up,
                  label: context.l10n.audioAnalysisDynamicRange,
                  value: '${data.dynamicRange.toStringAsFixed(2)} dB',
                  cs: cs,
                ),
                _MetricChip(
                  icon: Icons.show_chart,
                  label: context.l10n.audioAnalysisPeak,
                  value: '${data.peakAmplitude.toStringAsFixed(2)} dB',
                  cs: cs,
                ),
                _MetricChip(
                  icon: Icons.equalizer,
                  label: context.l10n.audioAnalysisRms,
                  value: '${data.rmsLevel.toStringAsFixed(2)} dB',
                  cs: cs,
                ),
                if (data.integratedLufs != null)
                  _MetricChip(
                    icon: Icons.volume_up_outlined,
                    label: context.l10n.audioAnalysisLufs,
                    value: '${data.integratedLufs!.toStringAsFixed(1)} LUFS',
                    cs: cs,
                  ),
                if (data.truePeakDb != null)
                  _MetricChip(
                    icon: Icons.warning_amber_outlined,
                    label: context.l10n.audioAnalysisTruePeak,
                    value: '${data.truePeakDb!.toStringAsFixed(2)} dBTP',
                    cs: cs,
                  ),
                _MetricChip(
                  icon: Icons.report_gmailerrorred_outlined,
                  label: context.l10n.audioAnalysisClipping,
                  value: _formatClipping(context, data.clippingSamples),
                  cs: cs,
                ),
                _MetricChip(
                  icon: Icons.filter_alt_outlined,
                  label: context.l10n.audioAnalysisSpectralCutoff,
                  value: formatAudioAnalysisSpectralCutoff(
                    data.spectralCutoffHz,
                    notDetectedLabel:
                        context.l10n.audioAnalysisCutoffNotDetected,
                  ),
                  cs: cs,
                ),
                _MetricChip(
                  icon: Icons.numbers,
                  label: context.l10n.audioAnalysisSamples,
                  value: _formatNumber(data.totalSamples),
                  cs: cs,
                ),
              ],
            ),
            if (data.channelStats.length > 1) ...[
              const SizedBox(height: 8),
              Divider(color: cs.outlineVariant),
              const SizedBox(height: 8),
              Text(
                context.l10n.audioAnalysisChannelStats,
                style: TextStyle(
                  color: cs.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: data.channelStats.map((stats) {
                  return _MetricChip(
                    icon: Icons.surround_sound,
                    label: context.l10n.audioAnalysisChannelNumber(
                      stats.channel,
                    ),
                    value: _formatChannelStats(stats),
                    cs: cs,
                  );
                }).toList(),
              ),
            ],
            if (onCompare != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: context.isMornye
                    ? AppActionButton(
                        key: const ValueKey('audio-analysis-compare'),
                        outlined: true,
                        tonal: true,
                        onPressed: onCompare,
                        icon: const Icon(Icons.compare_arrows),
                        label: Text(context.l10n.audioCompareAction),
                      )
                    : ExpressiveButton(
                        key: const ValueKey('audio-analysis-compare'),
                        tonal: true,
                        onPressed: onCompare,
                        icon: const Icon(Icons.compare_arrows, size: 20),
                        child: Text(context.l10n.audioCompareAction),
                      ),
              ),
              const SizedBox(height: 4),
              Text(
                context.l10n.audioCompareActionHint,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
            ] else if (!audioCompareAvailable) ...[
              const SizedBox(height: 16),
              Text(
                context.l10n.audioCompareUnavailable,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatChannels(BuildContext context, AudioAnalysisData data) {
    final layout = data.channelLayout.trim();
    if (layout.isNotEmpty && layout != 'unknown') {
      return data.channels > 0 ? '${data.channels} ($layout)' : layout;
    }
    if (data.channels == 2) return context.l10n.audioAnalysisStereo;
    if (data.channels == 1) return context.l10n.audioAnalysisMono;
    return data.channels > 0 ? '${data.channels}' : 'N/A';
  }

  String _formatClipping(BuildContext context, int samples) {
    if (samples <= 0) return context.l10n.audioAnalysisNoClipping;
    return _formatNumber(samples);
  }

  String _formatChannelStats(ChannelAnalysisStats stats) {
    final parts = <String>[];
    if (stats.peakDb != null) {
      parts.add('P ${stats.peakDb!.toStringAsFixed(1)}');
    }
    if (stats.rmsDb != null) {
      parts.add('R ${stats.rmsDb!.toStringAsFixed(1)}');
    }
    if (stats.dynamicRangeDb != null) {
      parts.add('DR ${stats.dynamicRangeDb!.toStringAsFixed(1)}');
    }
    if (stats.peakCount > 0 && (stats.peakDb ?? -100) >= -0.1) {
      parts.add('Clip ${_formatNumber(stats.peakCount)}');
    }
    return parts.isEmpty ? 'N/A' : parts.join(' / ');
  }

  String _formatNumber(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return n.toString();
  }
}

/// Match file metadata's whole-kbps precision without rounding it up by 1 kbps.
String formatAudioAnalysisBitrate(int bitsPerSecond) {
  if (bitsPerSecond >= 1000000) {
    return '${(bitsPerSecond / 1000000).toStringAsFixed(2)} Mbps';
  }
  return '${bitsPerSecond ~/ 1000} kbps';
}

class _MetricChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final ColorScheme cs;

  const _MetricChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.cs,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            context.adaptiveIcon(icon),
            size: 14,
            color: cs.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            '$label: ',
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
          ),
          Flexible(
            child: Text(
              value,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
