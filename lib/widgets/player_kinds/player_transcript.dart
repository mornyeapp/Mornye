import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/transcript_provider.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopPushButtonScope;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/lyrics_text_scale.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_transcript_options.dart';
import 'package:mornye/widgets/player_lyrics.dart';

export 'package:mornye/widgets/player_kinds/player_transcript_options.dart'
    show TranscriptOptionsButton;

/// The transcript of the playing episode or book part, read as lyrics are:
/// the same timed view and text, with [options] over the end of the text.
/// Phones and both desktop players share it.
class PlayerTranscript extends ConsumerWidget {
  const PlayerTranscript({
    super.key,
    required this.seekPreview,
    required this.colorScheme,
    this.options,
  });

  final PlaybackSeekPreview seekPreview;

  /// The player's colors, which the lyrics use too.
  final ColorScheme colorScheme;

  /// Usually a [TranscriptOptionsButton]. Mornye phones place theirs in the
  /// player's header instead.
  final Widget? options;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(currentMediaItemProvider).value;
    if (media == null || !mediaKindOf(media).isSpoken) {
      return const SizedBox.shrink();
    }
    final item = transcriptItemOf(media);
    return _Reader(
      key: ValueKey(item),
      item: item,
      media: media,
      seekPreview: seekPreview,
      colorScheme: colorScheme,
      options: options,
    );
  }
}

class _Reader extends ConsumerStatefulWidget {
  const _Reader({
    super.key,
    required this.item,
    required this.media,
    required this.seekPreview,
    required this.colorScheme,
    required this.options,
  });

  final TranscriptItem item;
  final MediaItem media;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;
  final Widget? options;

  @override
  ConsumerState<_Reader> createState() => _ReaderState();
}

class _ReaderState extends ConsumerState<_Reader> {
  // The timed view keeps its place only while it gets the same lyrics.
  ParsedLyrics? _original;
  LyricsTranslationResult? _translation;
  ParsedLyrics? _display;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(transcriptProvider(widget.item));
    final data = state.value;
    final translation = data == null
        ? null
        : watchTranscriptTranslation(ref, data);
    if (_original != data || _translation != translation) {
      _original = data;
      _translation = translation;
      _display = data == null || translation == null
          ? data
          : applyLyricsTranslation(
              data,
              LyricsTranslationSource.cached(data),
              translation.translations,
            );
    }
    final display = _display;
    final showTranslation = ref.watch(
      settingsProvider.select((settings) => settings.playerShowTranslation),
    );
    if (display == null && state.isLoading) {
      return Padding(
        padding: LyricsRoomAbove.clearOf(context),
        child: const Center(child: AppLoadingIndicator()),
      );
    }
    final options = widget.options;
    final content = display == null
        ? _TranscriptEmpty(
            media: widget.media,
            colorScheme: widget.colorScheme,
            failed: state.hasError,
          )
        : display.synced
        ? SyncedLyricsView(
            lyrics: display,
            seekPreview: widget.seekPreview,
            colorScheme: widget.colorScheme,
            isActive: true,
            songKey: transcriptOffsetKey(widget.item),
            showPronunciation: false,
            showTranslation: showTranslation,
          )
        : _PlainTranscript(
            lines: display.lines,
            colorScheme: widget.colorScheme,
            showTranslation: showTranslation,
            roomForOptions: options != null,
          );
    if (options == null) return content;
    return Stack(
      fit: StackFit.expand,
      children: [
        content,
        PositionedDirectional(
          end: context.isMornye ? mornyeLyricsContentInset : 24,
          bottom: 8,
          child: options,
        ),
      ],
    );
  }
}

/// Untimed publisher text, set as plain lyrics are.
class _PlainTranscript extends StatelessWidget {
  const _PlainTranscript({
    required this.lines,
    required this.colorScheme,
    required this.showTranslation,
    required this.roomForOptions,
  });

  final List<LyricLine> lines;
  final ColorScheme colorScheme;
  final bool showTranslation;
  final bool roomForOptions;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.titleMedium?.copyWith(
      height: 1.6,
      color: colorScheme.onSurface,
    );
    final supplement = textTheme.bodyLarge?.copyWith(
      height: 1.4,
      color: colorScheme.onSurfaceVariant,
    );
    final clear = LyricsRoomAbove.clearOf(context);
    final bottom = (roomForOptions ? 80 : 32) + clear.bottom;
    return LyricsTextScale(
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(24, 16 + clear.top, 24, bottom),
        itemCount: lines.length,
        itemBuilder: (context, index) {
          final line = lines[index];
          final translation = line.translation?.trim();
          return LyricEdgeFade(
            topFade: plainLyricsTopFade,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(line.text, style: style),
                  if (showTranslation && translation?.isNotEmpty == true)
                    Text(translation!, style: supplement),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// No transcript yet: what to do about it, or the progress of making one.
/// Laid out as the lyrics page says a song has no lyrics.
class _TranscriptEmpty extends ConsumerWidget {
  const _TranscriptEmpty({
    required this.media,
    required this.colorScheme,
    required this.failed,
  });

  final MediaItem media;
  final ColorScheme colorScheme;
  final bool failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(transcriptJobsProvider);
    // The model is shared; a transcript is only this item's when it is.
    final ownJob =
        job != null &&
        (job.task == TranscriptTask.download || job.title == media.title);
    final installed = ref.watch(speechModelInstalledProvider).value == true;
    final content = context.isMornye && isDesktopPlatform
        ? _desktop(context, ref, job, ownJob ? job : null, installed)
        : _phone(context, ref, job, ownJob ? job : null, installed);
    // Centered in the part the controls leave visible, and scrolls when a
    // short screen leaves too little room for the buttons.
    return LayoutBuilder(
      builder: (context, constraints) {
        final clear = LyricsRoomAbove.clearOf(context);
        final covered = clear.vertical;
        return SingleChildScrollView(
          padding: clear,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: constraints.maxWidth,
              minHeight: constraints.hasBoundedHeight
                  ? (constraints.maxHeight - covered).clamp(0, double.infinity)
                  : 0,
            ),
            child: Center(child: content),
          ),
        );
      },
    );
  }

  void _run(BuildContext context, WidgetRef ref, TranscriptAction action) =>
      runTranscriptAction(context, ref, action, media: media);

  String _cancelLabel(AppLocalizations l10n, TranscriptProgress job) =>
      job.task == TranscriptTask.translate
      ? l10n.nowPlayingCancelTranslation
      : l10n.dialogCancel;

  Widget _bar(BuildContext context, TranscriptProgress job) {
    final value = job.percent == 0 ? null : job.percent / 100;
    if (!context.isMornye) {
      return AppProgressIndicator.linear(
        key: const ValueKey('transcript-job-bar'),
        value: value,
        color: colorScheme.primary,
        trackColor: colorScheme.secondaryContainer,
      );
    }
    // Mornye's thin capsule, as the timeline under it.
    return AppProgressIndicator.linear(
      key: const ValueKey('transcript-job-bar'),
      value: value,
      color: colorScheme.onSurface,
      trackColor: colorScheme.onSurface.withValues(alpha: 0.16),
      minHeight: 4,
      borderRadius: BorderRadius.circular(2),
      wavy: false,
    );
  }

  Widget _phone(
    BuildContext context,
    WidgetRef ref,
    TranscriptProgress? busy,
    TranscriptProgress? job,
    bool installed,
  ) {
    final l10n = context.l10n;
    final enabled = busy == null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon.adaptive(
            Icons.subtitles_outlined,
            size: 40,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            job != null
                ? transcriptJobLabel(l10n, job)
                : failed
                ? l10n.transcriptFailed
                : l10n.transcriptEmpty,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (job != null) ...[
            const SizedBox(height: 16),
            SizedBox(width: 220, child: _bar(context, job)),
            const SizedBox(height: 8),
            ExpressiveButton(
              key: const ValueKey('transcript-cancel'),
              text: true,
              onPressed: () => _run(context, ref, TranscriptAction.cancel),
              child: Text(_cancelLabel(l10n, job)),
            ),
          ] else ...[
            const SizedBox(height: 16),
            ExpressiveButton(
              key: const ValueKey('transcript-model'),
              tonal: true,
              onPressed: enabled
                  ? () => _run(
                      context,
                      ref,
                      installed
                          ? TranscriptAction.transcribe
                          : TranscriptAction.download,
                    )
                  : null,
              icon: Icon(
                installed ? Icons.graphic_eq : Icons.download_outlined,
              ),
              child: Text(
                installed ? l10n.transcriptGenerate : l10n.transcriptDownload,
              ),
            ),
            const SizedBox(height: 8),
            ExpressiveButton(
              key: const ValueKey('transcript-import'),
              text: true,
              onPressed: enabled
                  ? () => _run(context, ref, TranscriptAction.import)
                  : null,
              icon: const Icon(Icons.file_open_outlined),
              child: Text(l10n.transcriptImport),
            ),
          ],
        ],
      ),
    );
  }

  // A computer says it in one gray line with small capsules under it.
  Widget _desktop(
    BuildContext context,
    WidgetRef ref,
    TranscriptProgress? busy,
    TranscriptProgress? job,
    bool installed,
  ) {
    final l10n = context.l10n;
    final enabled = busy == null;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            job != null
                ? transcriptJobLabel(l10n, job)
                : failed
                ? l10n.transcriptFailed
                : l10n.transcriptEmpty,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
              fontSize: 13,
              height: 16 / 13,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (job != null) ...[
            const SizedBox(height: 10),
            SizedBox(width: 200, child: _bar(context, job)),
          ],
          const SizedBox(height: 12),
          // The capsules take the player's colors, not the page's.
          Theme(
            data: Theme.of(context).copyWith(colorScheme: colorScheme),
            child: DesktopPushButtonScope(
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: job != null
                    ? [
                        ExpressiveButton(
                          key: const ValueKey('transcript-cancel'),
                          tonal: true,
                          onPressed: () =>
                              _run(context, ref, TranscriptAction.cancel),
                          child: Text(_cancelLabel(l10n, job)),
                        ),
                      ]
                    : [
                        ExpressiveButton(
                          key: const ValueKey('transcript-model'),
                          tonal: true,
                          onPressed: enabled
                              ? () => _run(
                                  context,
                                  ref,
                                  installed
                                      ? TranscriptAction.transcribe
                                      : TranscriptAction.download,
                                )
                              : null,
                          child: Text(
                            installed
                                ? l10n.transcriptGenerate
                                : l10n.transcriptDownload,
                          ),
                        ),
                        ExpressiveButton(
                          key: const ValueKey('transcript-import'),
                          tonal: true,
                          onPressed: enabled
                              ? () =>
                                    _run(context, ref, TranscriptAction.import)
                              : null,
                          child: Text(l10n.transcriptImport),
                        ),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
