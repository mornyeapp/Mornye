import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/batch_work.dart';
import 'package:mornye/services/hires_check_service.dart';
import 'package:mornye/services/network_audio_analysis_input.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/hires_check_card.dart';
import 'package:mornye/widgets/hires_report_content.dart';
import 'package:mornye/widgets/hires_report_view.dart';
import 'package:mornye/widgets/settings_form.dart' show SettingsFormPushButton;
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/settings_group.dart'
    show ConnectedGroupRow, materialRefreshedLayout;
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;
import 'package:share_plus/share_plus.dart';

/// The songs among [items] the check can read: FLAC, ALAC and WAV files.
List<UnifiedLibraryItem> hiResCheckableItems(List<UnifiedLibraryItem> items) =>
    [
      for (final item in items)
        if (!isCueVirtualPath(item.filePath) &&
            HiResCheckCard.isCandidate(
              item.filePath,
              item.localItem?.format ?? item.historyItem?.format,
            ))
          item,
    ];

/// Checks the FLAC, ALAC and WAV files among [items] one after another, each
/// read whole, and lists every song with its outcome. Closing the sheet stops
/// before the next song. [onLeave] ends the selection once nothing leads
/// back to it.
Future<void> showHiResBatchCheckSheet(
  BuildContext context,
  List<UnifiedLibraryItem> items, {
  VoidCallback? onLeave,
}) async {
  final songs = hiResCheckableItems(items);
  final paged = materialRefreshedLayout(context);
  if (!paged) onLeave?.call();
  final left = await SheetFlow.leavesMenu(
    () => showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.hiResCheckTitle,
      dialogSize: AppDialogSize.wide,
      builder: (context, controller) => HiResBatchCheck(
        songs: songs,
        skipped: items.length - songs.length,
        controller: controller,
      ),
    ),
  );
  if (paged && left) onLeave?.call();
}

class _Entry {
  _Entry(this.item);

  final UnifiedLibraryItem item;
  HiResCheckResult? result;
  String? error;

  /// Its place among the songs on the shared chart; null without a spectrum.
  int? slot;

  String get name => '${item.artistName} - ${item.trackName}';
}

/// The body of [showHiResBatchCheckSheet]. [check] reads one file; tests
/// replace it.
class HiResBatchCheck extends StatefulWidget {
  const HiResBatchCheck({
    super.key,
    required this.songs,
    this.skipped = 0,
    this.controller,
    this.check,
  });

  final List<UnifiedLibraryItem> songs;

  /// Songs left out because the check cannot read their format.
  final int skipped;
  final ScrollController? controller;
  final Future<HiResCheckResult> Function(String filePath)? check;

  @override
  State<HiResBatchCheck> createState() => _HiResBatchCheckState();
}

class _HiResBatchCheckState extends State<HiResBatchCheck> {
  late final _entries = [for (final item in widget.songs) _Entry(item)];
  final _networkInput = NetworkAudioAnalysisInput();

  /// The song being read; the number of songs once all are done.
  int _current = 0;
  String? _expandedId;

  /// Songs read so far that have a spectrum to draw.
  int _charted = 0;

  /// Cancelled from the notification: the songs left stay unread.
  bool _stopped = false;

  bool get _done => _stopped || _current >= _entries.length;

  /// One song has nothing to be compared with, so the shared chart and the
  /// colors that go with it wait for a second.
  bool get _showsChart => _charted > 1;

  BatchWork? _work;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_work != null) return;
    final work = _work = BatchWork(
      l10n: context.l10n,
      title: context.l10n.hiResCheckTitle,
      total: _entries.length,
      onCancel: _networkInput.cancel,
    );
    unawaited(work.run(() => _run(work)));
  }

  @override
  void dispose() {
    _work?.cancel();
    super.dispose();
  }

  Future<void> _run(BatchWork work) async {
    final check =
        widget.check ??
        (String path) => HiResCheckService.check(
          path,
          networkInput: _networkInput,
          detailed: true,
        );
    for (final entry in _entries) {
      if (work.cancelled) {
        if (mounted) setState(() => _stopped = true);
        return;
      }
      work.update(
        current: _current + 1,
        detail: entry.item.trackName,
        cover: entry.item.localCoverPath ?? entry.item.coverUrl,
      );
      try {
        final result = await check(entry.item.filePath);
        final report = result.report;
        if (result.supported && report != null) {
          entry.result = result;
          // Taken in reading order and never given away, so a song keeps
          // its color while the others are still being read.
          if (report.spectrumDb.length > 1) entry.slot = _charted++;
        } else {
          entry.error = '';
        }
      } on AudioAnalysisCancelled {
        work.cancel();
        if (mounted) setState(() => _stopped = true);
        return;
      } on StateError catch (e) {
        entry.error = e.message;
      } catch (e) {
        entry.error = mounted ? context.friendlyError(e) : '';
      }
      if (!mounted) return;
      setState(() => _current++);
    }
    work.failed = _entries.every((entry) => entry.error != null);
    work.summary = _summary().join('\n');
  }

  HiResReportContent? _content(_Entry entry) {
    final result = entry.result;
    final report = result?.report;
    if (result == null || report == null) return null;
    return HiResReportContent.of(context.l10n, result, report);
  }

  /// What the songs have in common and where they differ, once all are
  /// read.
  List<String> _summary() {
    final l10n = context.l10n;
    var flagged = 0;
    var failed = 0;
    final formats = <String, int>{};
    for (final entry in _entries.take(_current)) {
      final content = _content(entry);
      if (content == null) {
        failed++;
        continue;
      }
      if (content.level == HiResLevel.warning ||
          content.level == HiResLevel.bad) {
        flagged++;
      }
      final result = entry.result!;
      final format = buildDisplayAudioQuality(
        bitDepth: result.declaredBitDepth,
        sampleRate: result.declaredSampleRate,
      );
      if (format != null) formats[format] = (formats[format] ?? 0) + 1;
    }
    final checked = _current - failed;
    return [
      if (_stopped) l10n.linkFileJobCancelled,
      if (checked > 0) l10n.hiResBatchSummary(flagged, checked),
      if (failed > 0) l10n.hiResBatchFailed(failed),
      if (widget.skipped > 0) l10n.hiResBatchSkipped(widget.skipped),
      if (formats.length > 1)
        l10n.hiResBatchMixedFormats(
          [
            for (final MapEntry(:key, :value) in formats.entries)
              '${spacedAudioUnits(key)} ($value)',
          ].join(', '),
        ),
    ];
  }

  void _share() {
    final l10n = context.l10n;
    final text = [
      l10n.hiResCheckTitle,
      ..._summary(),
      for (final (index, entry) in _entries.take(_current).indexed) ...[
        '',
        _content(entry)?.text(name: '${index + 1}. ${entry.name}') ??
            '${index + 1}. ${entry.name}\n${_failure(entry)}',
      ],
    ].join('\n');
    SharePlus.instance.share(
      ShareParams(text: text, subject: l10n.hiResCheckTitle),
    );
  }

  String _failure(_Entry entry) {
    final error = entry.error ?? '';
    return error.isEmpty
        ? context.l10n.hiResCheckUnsupported
        : context.l10n.hiResCheckFailed(error);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final tokens = context.tokens;
    final mornye = context.isMornye;
    final info = desktopInfoLayout(context);
    final total = _entries.length;
    final secondary = info
        ? desktopInfoNoteStyle(context)
        : TextStyle(color: cs.onSurfaceVariant, fontSize: 15, height: 1.35);
    // The Material style boxes the songs as one connected run at every size,
    // fills its bar on and unfolds a song's report.
    final refreshed = materialRefreshedLayout(context);
    final fill = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final unfold = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return CustomScrollView(
      controller: widget.controller,
      shrinkWrap: _entries.length <= 8,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            // In line with the sheet title and the rows below.
            padding: EdgeInsets.fromLTRB(tokens.gapXl, 0, tokens.gapXl, 8),
            child: StepSwap(
              value: _done,
              child: _done
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final line in _summary())
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(line, style: secondary),
                          ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.hiResBatchProgress(_current + 1, total),
                          style: secondary,
                        ),
                        SizedBox(height: info ? 8 : 10),
                        if (refreshed)
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: _current / total),
                            duration: fill.duration,
                            curve: fill.curve,
                            builder: (context, value, _) =>
                                AppProgressIndicator.linear(value: value),
                          )
                        else
                          AppProgressIndicator.linear(value: _current / total),
                      ],
                    ),
            ),
          ),
        ),
        if (_showsChart)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.gapXl,
                tokens.gapSm,
                tokens.gapXl,
                tokens.gapSm,
              ),
              child: HiResSpectrumOverlay(
                lines: [
                  for (final entry in _entries)
                    if (entry.slot case final slot?)
                      (
                        db: entry.result!.report!.spectrumDb,
                        stepHz: entry.result!.report!.spectrumStepHz,
                        color: HiResSongColors.of(context, slot),
                      ),
                ],
              ),
            ),
          ),
        SliverList.builder(
          itemCount: _entries.length,
          itemBuilder: (context, index) {
            final row = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: info
                  ? _desktopRow(context, index, _entries[index])
                  : _row(context, index, _entries[index]),
            );
            if (!refreshed) return row;
            return ConnectedGroupRow(
              index: index,
              count: _entries.length,
              // A zero-length AnimatedSize re-dirties itself during layout.
              child: unfold.duration == Duration.zero
                  ? row
                  : AnimatedSize(
                      duration: unfold.duration,
                      curve: unfold.curve,
                      alignment: Alignment.topCenter,
                      child: row,
                    ),
            );
          },
        ),
        if (_done && _entries.any((entry) => entry.result != null))
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.gapXl,
                tokens.gapMd,
                tokens.gapXl,
                0,
              ),
              child: info
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SettingsFormPushButton(
                        title: l10n.hiResReportShare,
                        onPressed: _share,
                      ),
                    )
                  : mornye
                  ? AppActionButton(
                      outlined: true,
                      tonal: true,
                      onPressed: _share,
                      icon: const Icon(Icons.share_outlined),
                      label: Text(l10n.hiResReportShare),
                    )
                  : ExpressiveButton(
                      tonal: true,
                      onPressed: _share,
                      icon: const Icon(Icons.share_outlined, size: 20),
                      child: Text(l10n.hiResReportShare),
                    ),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: tokens.gapLg)),
      ],
    );
  }

  /// A plain list row of a computer's info window: a 16pt gray glyph, the
  /// title with its legend dot, the outcome in 11pt and a small disclosure.
  List<Widget> _desktopRow(BuildContext context, int index, _Entry entry) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final content = _content(entry);
    final result = entry.result;
    final reading = !_stopped && index == _current;
    final waiting = index >= _current;
    final expanded = content != null && _expandedId == entry.item.id;
    final IconData icon;
    final String status;
    var statusColor = cs.onSurfaceVariant;
    if (content != null) {
      icon = context.adaptiveIcon(HiResLevelIcon.iconOf(content.level));
      status = content.title;
      if (content.level == HiResLevel.warning ||
          content.level == HiResLevel.bad) {
        statusColor = cs.error;
      }
    } else if (reading) {
      icon = CupertinoIcons.waveform;
      status = l10n.hiResBatchReading;
    } else if (waiting) {
      icon = CupertinoIcons.clock;
      status = _stopped ? l10n.linkFileJobCancelled : l10n.hiResBatchWaiting;
    } else {
      icon = CupertinoIcons.exclamationmark_circle;
      status = _failure(entry);
      statusColor = cs.error;
    }
    final slot = _showsChart ? entry.slot : null;
    final color = slot == null ? null : HiResSongColors.of(context, slot);
    final gutter = context.tokens.gapXl;
    return [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: DesktopPlainRow(
          icon: icon,
          title: entry.item.trackName,
          // The dot is the chart's legend: the song's line has this color.
          titleTrailing: color == null
              ? null
              : ExcludeSemantics(
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
          footer: Text(
            status,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: desktopInfoNoteStyle(
              context,
            ).copyWith(fontSize: 11, height: 14 / 11, color: statusColor),
          ),
          trailing: reading && content == null
              ? const AppLoadingIndicator(size: 12, strokeWidth: 1.5)
              : content == null
              ? null
              : Icon(
                  expanded
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  size: 12,
                  color: cs.onSurfaceVariant,
                ),
          rule: !expanded && index < _entries.length - 1,
          onTap: content == null
              ? null
              : () => setState(
                  () => _expandedId = expanded ? null : entry.item.id,
                ),
        ),
      ),
      if (expanded && result != null)
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(gutter + 30, 4, gutter, 16),
          child: HiResReportView(
            result: result,
            report: result.report!,
            spectrumColor: color,
          ),
        ),
    ];
  }

  List<Widget> _row(BuildContext context, int index, _Entry entry) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final content = _content(entry);
    final result = entry.result;
    final reading = !_stopped && index == _current;
    final waiting = index >= _current;
    final expanded = content != null && _expandedId == entry.item.id;
    final Widget leading;
    final String status;
    var statusColor = cs.onSurfaceVariant;
    if (content != null) {
      leading = AppIcon(
        HiResLevelIcon.iconOf(content.level),
        color: HiResLevelIcon.colorOf(cs, content.level),
      );
      status = content.title;
      if (content.level == HiResLevel.warning ||
          content.level == HiResLevel.bad) {
        statusColor = cs.error;
      }
    } else if (reading) {
      leading = const SizedBox(
        width: 24,
        height: 24,
        child: Center(child: AppLoadingIndicator(size: 20, strokeWidth: 2.5)),
      );
      status = l10n.hiResBatchReading;
    } else if (waiting) {
      leading = AppIcon(
        Icons.history_toggle_off_outlined,
        color: cs.onSurfaceVariant,
      );
      status = _stopped ? l10n.linkFileJobCancelled : l10n.hiResBatchWaiting;
    } else {
      leading = AppIcon(Icons.error_outline, color: cs.error);
      status = _failure(entry);
      statusColor = cs.error;
    }
    final slot = _showsChart ? entry.slot : null;
    final color = slot == null ? null : HiResSongColors.of(context, slot);
    final title = Text(
      entry.item.trackName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final turn = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return [
      AppSheetOption(
        // Each outcome pops in as the song's check ends. Mornye's sheet row
        // swaps a bare glyph for its symbol, so it gets the glyph alone.
        leading: materialRefreshedLayout(context)
            ? GlyphSwap(
                value:
                    content?.level ??
                    (reading
                        ? 'reading'
                        : waiting
                        ? 'waiting'
                        : 'failed'),
                child: leading,
              )
            : leading,
        // The dot is the chart's legend: the song's line has this color.
        title: color == null
            ? title
            : Row(
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: title),
                ],
              ),
        subtitle: Text(status, style: TextStyle(color: statusColor)),
        trailing: content == null
            ? null
            : materialRefreshedLayout(context)
            // The chevron turns over as the report unfolds.
            ? AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: turn.duration,
                curve: turn.curve,
                child: AppIcon(Icons.expand_more, color: cs.onSurfaceVariant),
              )
            : AppIcon(
                expanded ? Icons.expand_less : Icons.expand_more,
                color: cs.onSurfaceVariant,
              ),
        onTap: content == null
            ? null
            : () =>
                  setState(() => _expandedId = expanded ? null : entry.item.id),
      ),
      if (expanded && result != null)
        Padding(
          padding: EdgeInsets.fromLTRB(
            context.tokens.gapXl,
            4,
            context.tokens.gapXl,
            context.tokens.gapLg,
          ),
          child: HiResReportView(
            result: result,
            report: result.report!,
            spectrumColor: color,
          ),
        ),
    ];
  }
}
