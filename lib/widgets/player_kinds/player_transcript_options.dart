import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/transcript_provider.dart';
import 'package:mornye/screens/settings/lyrics_ai_translation_page.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/lyrics_translation_languages.dart';
import 'package:mornye/services/spoken_transcript.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/player_kinds/player_chapters_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';

/// What the transcript of [media] is stored and found under.
TranscriptItem transcriptItemOf(MediaItem media) => (
  id: media.id,
  source: media.extras?['source']?.toString() ?? '',
  episode: mediaKindOf(media) == MediaKind.episode,
);

/// The timing offset of one episode or book part.
String transcriptOffsetKey(TranscriptItem item) => 'spoken:${item.id}';

enum TranscriptAction {
  showTranslation,
  translate,
  chapters,
  import,
  transcribe,
  download,
  reset,
  display,
  remove,
  cancel,
}

/// The translation of [data] into the language chosen for it, once saved.
LyricsTranslationResult? watchTranscriptTranslation(
  WidgetRef ref,
  ParsedLyrics data,
) {
  final settings = ref.watch(settingsProvider);
  final remembered = ref
      .watch(
        transcriptLanguageProvider(LyricsTranslationSource.cached(data).hash),
      )
      .value;
  final target = remembered ?? lyricsTranslationTargetFor(settings);
  return ref
      .watch(
        translatedTranscriptProvider(
          transcriptTranslation(data, target, lyricsAiConfigFor(settings)),
        ),
      )
      .value;
}

typedef _MenuEntry = (TranscriptAction, String, IconData, bool);

/// The line a running job shows, with its progress.
String transcriptJobLabel(AppLocalizations l10n, TranscriptProgress job) =>
    switch (job.task) {
      TranscriptTask.download => l10n.transcriptDownloading(job.percent),
      TranscriptTask.translate => l10n.transcriptTranslating(job.percent),
      _ => l10n.transcriptTranscribing(job.percent),
    };

/// Runs [action] on the transcript of [media]. [data] is the transcript
/// shown, if any. Failures end in a snack bar.
Future<void> runTranscriptAction(
  BuildContext context,
  WidgetRef ref,
  TranscriptAction action, {
  required MediaItem media,
  ParsedLyrics? data,
}) async {
  final l10n = context.l10n;
  final item = transcriptItemOf(media);
  final jobs = ref.read(transcriptJobsProvider.notifier);
  Future<bool> confirm(
    String title,
    String message,
    String label, {
    bool destructive = false,
  }) => showAppConfirmDialog(
    context,
    title: title,
    message: message,
    confirmLabel: label,
    destructive: destructive,
  );
  try {
    switch (action) {
      case TranscriptAction.showTranslation:
        final notifier = ref.read(settingsProvider.notifier);
        notifier.setPlayerShowTranslation(
          !ref.read(settingsProvider).playerShowTranslation,
        );
      case TranscriptAction.translate:
        if (data != null) await _translate(context, ref, media, data);
      case TranscriptAction.chapters:
        await showPlayerChaptersSheet(context);
      case TranscriptAction.import:
        final imported = await _pickTranscript();
        if (imported == null || !context.mounted) return;
        await ref.read(transcriptStoreProvider).save(item.id, imported);
        ref.invalidate(transcriptProvider(item));
      case TranscriptAction.download:
        if (await confirm(
              l10n.transcriptDownload,
              l10n.transcriptDownloadInfo,
              l10n.dialogDownload,
            ) &&
            context.mounted) {
          await jobs.download();
        }
      case TranscriptAction.transcribe:
        if (await confirm(
              l10n.transcriptGenerate,
              l10n.transcriptGenerateInfo,
              l10n.transcriptGenerate,
            ) &&
            context.mounted) {
          await jobs.transcribe(item, media.title, media.duration);
        }
      case TranscriptAction.remove:
        if (await confirm(
              l10n.transcriptRemove,
              l10n.transcriptRemoveInfo,
              l10n.dialogRemove,
              destructive: true,
            ) &&
            context.mounted) {
          await jobs.remove();
        }
      case TranscriptAction.reset:
        if (!await confirm(
              l10n.transcriptReset,
              l10n.transcriptResetInfo,
              l10n.dialogRemove,
              destructive: true,
            ) ||
            !context.mounted) {
          return;
        }
        final file = await ref
            .read(transcriptStoreProvider)
            .file(item.id, TranscriptStore.selectedProvider);
        if (await file.exists()) await file.delete();
        ref.invalidate(transcriptProvider(item));
      case TranscriptAction.display:
        await _showDisplaySheet(context, item, media, synced: data?.synced);
      case TranscriptAction.cancel:
        jobs.cancel();
    }
  } on LyricsAiException catch (error) {
    if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(lyricsAiErrorMessage(l10n, error.kind)),
      );
    }
  } on Object {
    if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(switch (action) {
          TranscriptAction.download => l10n.transcriptModelError,
          TranscriptAction.transcribe => l10n.transcriptSpeechError,
          _ => l10n.transcriptFailed,
        }),
      );
    }
  }
}

/// A timed SRT, VTT or LRC file the person picks, or null when they cancel.
Future<ParsedLyrics?> _pickTranscript() async {
  final files = await FilePicker.pickFiles(type: FileType.any);
  if (files.isEmpty) return null;
  final file = files.first;
  final type = file.extension?.toLowerCase();
  if (!const ['srt', 'vtt', 'lrc'].contains(type) ||
      (await file.length() ?? 0) > maxTranscriptBytes) {
    throw const FormatException();
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (bytes.length + chunk.length > maxTranscriptBytes) {
      throw const FormatException();
    }
    bytes.add(chunk);
  }
  final data = await decodeTranscript(utf8.decode(bytes.takeBytes()), type!);
  if (data.isEmpty || !data.synced) throw const FormatException();
  return data;
}

Future<void> _translate(
  BuildContext context,
  WidgetRef ref,
  MediaItem media,
  ParsedLyrics data,
) async {
  final l10n = context.l10n;
  final settings = ref.read(settingsProvider);
  final remembered = ref
      .read(
        transcriptLanguageProvider(LyricsTranslationSource.cached(data).hash),
      )
      .value;
  final title = l10n.lyricsTranslateSheetTitle;
  final selected = (remembered ?? lyricsTranslationTargetFor(settings)).code;
  final jobs = ref.read(transcriptJobsProvider.notifier);
  Future<void> shown(Future<void> work) async {
    await work;
    if (!context.mounted) return;
    if (!ref.read(settingsProvider).playerShowTranslation) {
      ref.read(settingsProvider.notifier).setPlayerShowTranslation(true);
    }
  }

  // What is left to do once the sheet has closed.
  final then = await SheetFlow.run<Future<void> Function()?>(context, (
    flow,
  ) async {
    final languages = flow.step<String>(
      (_) => LyricsLanguagePage(title: title, selected: selected),
    );
    while (true) {
      final choice = await languages.ask();
      if (choice == null || !context.mounted) return null;
      final target = lyricsTranslationLanguageFor(choice);
      if (target == null) return null;
      final request = transcriptTranslation(
        data,
        target,
        lyricsAiConfigFor(settings),
      );
      final cached = await ref
          .read(lyricsTranslationCacheProvider)
          .read(request.key);
      if (!context.mounted) return null;
      if (cached != null && cached.missing == 0) {
        return () => shown(jobs.rememberLanguage(request));
      }
      final key = await ref.read(
        lyricsAiKeyProvider(settings.lyricsAiProvider).future,
      );
      if (!context.mounted) return null;
      if (!lyricsAiReady(settings, key)) {
        return () =>
            pushPage<void>(context, (_) => const LyricsAiTranslationPage());
      }
      final config = lyricsAiConfigFor(settings, apiKey: key);
      final provider = config.provider == LyricsAiProvider.custom
          ? Uri.parse(config.openAiBase).host
          : lyricsAiProviderName(l10n, config.provider);
      final message = l10n.transcriptTranslateInfo(provider);
      final confirmed = await flow
          .step<bool>(
            (_) => SheetQuestionPage(
              title: target.nativeName,
              content: Text(message),
              confirmLabel: l10n.lyricsAiTranslation,
              cancelLabel: l10n.dialogCancel,
              removes: false,
            ),
            otherwise: () => showAppConfirmDialog(
              context,
              title: target.nativeName,
              message: message,
              confirmLabel: l10n.lyricsAiTranslation,
            ),
          )
          .ask();
      if (confirmed == true) {
        return () => shown(jobs.translate(request, media.title, config));
      }
      if (confirmed == false) return null;
    }
  });
  if (then != null && context.mounted) await then();
}

/// Text size and the item's own timing, laid out as the lyrics timing sheet.
Future<void> _showDisplaySheet(
  BuildContext context,
  TranscriptItem item,
  MediaItem media, {
  bool? synced,
}) {
  final l10n = context.l10n;
  return showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    title: l10n.transcriptAppearance,
    maxHeightFactor: 0.85,
    dialogSize: AppDialogSize.compact,
    builder: (_) => SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: SettingsGroup(
        connected: true,
        children: [
          const LyricsSizeSetting(),
          if (synced == true)
            SongLyricsOffsetSetting(
              songKey: transcriptOffsetKey(item),
              title: l10n.transcriptTiming,
              subtitle: media.title.trim().isEmpty ? null : media.title,
            ),
        ],
      ),
    ),
  );
}

/// The transcript's menu, a round button over the end of the text as the
/// lyrics options are. It shows a running job's progress in place of its
/// glyph. Hidden while there is neither a transcript nor chapters.
class TranscriptOptionsButton extends ConsumerStatefulWidget {
  const TranscriptOptionsButton({
    super.key,
    required this.colorScheme,
    this.onOpenChanged,
  });

  final ColorScheme colorScheme;

  /// Reports the menu opening and closing, so auto-hiding controls wait.
  final ValueChanged<bool>? onOpenChanged;

  @override
  ConsumerState<TranscriptOptionsButton> createState() =>
      _TranscriptOptionsButtonState();
}

class _TranscriptOptionsButtonState
    extends ConsumerState<TranscriptOptionsButton> {
  bool _open = false;

  void _setOpen(bool open) {
    if (!mounted) {
      if (!open) widget.onOpenChanged?.call(false);
      return;
    }
    setState(() => _open = open);
    widget.onOpenChanged?.call(open);
  }

  @override
  Widget build(BuildContext context) {
    final media = ref.watch(currentMediaItemProvider).value;
    if (media == null || !mediaKindOf(media).isSpoken) {
      return const SizedBox.shrink();
    }
    final data = ref.watch(transcriptProvider(transcriptItemOf(media))).value;
    final chapters = ref.watch(playerChaptersProvider).isNotEmpty;
    final job = ref.watch(transcriptJobsProvider);
    if (data == null && !chapters) return const SizedBox.shrink();
    // Read now, so the menu knows it the first time it opens.
    ref.watch(speechModelInstalledProvider);
    final translation = data == null
        ? null
        : watchTranscriptTranslation(ref, data);
    final translated = translation?.translations.any(
      (line) => line?.trim().isNotEmpty == true,
    );
    final l10n = context.l10n;
    // Tinted as the lyrics options button, easing while the menu is open.
    return PlayerOptionsTint(
      colorScheme: widget.colorScheme,
      open: _open,
      builder: (buttonContext, foreground, background) =>
          AppIconButton.filledTonal(
            key: const ValueKey('transcript-options'),
            tooltip: job == null
                ? l10n.transcriptOptions
                : transcriptJobLabel(l10n, job),
            icon: job == null
                ? const AppIcon.adaptive(Icons.tune_rounded)
                : SizedBox.square(
                    dimension: 20,
                    child: AppProgressIndicator.circular(
                      key: const ValueKey('transcript-job-progress'),
                      value: job.percent == 0 ? null : job.percent / 100,
                      color: foreground,
                      strokeWidth: 2.5,
                      wavy: false,
                    ),
                  ),
            style: IconButton.styleFrom(
              foregroundColor: foreground,
              backgroundColor: background,
            ),
            onPressed: () => _showMenu(
              buttonContext,
              media,
              data,
              chapters: chapters,
              translated: translated == true,
              job: job,
            ),
          ),
    );
  }

  Future<void> _showMenu(
    BuildContext buttonContext,
    MediaItem media,
    ParsedLyrics? data, {
    required bool chapters,
    required bool translated,
    required TranscriptProgress? job,
  }) async {
    final l10n = context.l10n;
    final installed = ref.read(speechModelInstalledProvider).value == true;
    final shown = ref.read(settingsProvider).playerShowTranslation;
    final busy = job != null;
    // Reading the text, where it comes from, how it looks, the model.
    final groups = <List<_MenuEntry>>[
      [
        if (job != null)
          (
            TranscriptAction.cancel,
            job.task == TranscriptTask.translate
                ? l10n.nowPlayingCancelTranslation
                : l10n.dialogCancel,
            Icons.close_rounded,
            false,
          ),
        if (translated && job?.task != TranscriptTask.translate)
          (
            TranscriptAction.showTranslation,
            shown
                ? l10n.nowPlayingHideTranslation
                : l10n.nowPlayingShowTranslation,
            Icons.translate_rounded,
            false,
          ),
        if (data != null && !busy)
          (
            TranscriptAction.translate,
            l10n.nowPlayingTranslateInto,
            Icons.auto_awesome_outlined,
            false,
          ),
        if (chapters)
          (
            TranscriptAction.chapters,
            l10n.playerChapters,
            Icons.format_list_numbered,
            false,
          ),
      ],
      if (!busy)
        [
          (
            TranscriptAction.import,
            l10n.transcriptImport,
            Icons.file_open_outlined,
            false,
          ),
          if (installed)
            (
              TranscriptAction.transcribe,
              l10n.transcriptGenerate,
              Icons.graphic_eq,
              false,
            )
          else
            (
              TranscriptAction.download,
              l10n.transcriptDownload,
              Icons.download_outlined,
              false,
            ),
          if (data?.provider == TranscriptStore.selectedProvider)
            (
              TranscriptAction.reset,
              l10n.transcriptReset,
              Icons.restore,
              false,
            ),
        ],
      if (data != null)
        [
          (
            TranscriptAction.display,
            l10n.transcriptAppearance,
            Icons.text_fields,
            false,
          ),
        ],
      if (installed && !busy)
        [
          (
            TranscriptAction.remove,
            l10n.transcriptRemove,
            Icons.delete_outline,
            true,
          ),
        ],
    ]..removeWhere((group) => group.isEmpty);
    // Wide enough that no label wraps: a dense row's 16 pt label after its
    // 22 pt glyph, a 12 pt gap and 16 pt margins.
    var menuWidth = 240.0;
    for (final group in groups) {
      for (final (_, label, _, _) in group) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(fontSize: 16),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = painter.width.ceilToDouble() + 22 + 12 + 32 + 4;
        if (width > menuWidth) menuWidth = width;
        painter.dispose();
      }
    }
    _setOpen(true);
    TranscriptAction? action;
    try {
      final anchor = mornyeMenuAnchor(buttonContext);
      if (context.isMornye) {
        action = await showMornyeContextMenu<TranscriptAction>(
          context: buttonContext,
          anchor: anchor,
          preferAbove: true,
          maxWidth: menuWidth,
          builder: (menuContext) => MornyeContextMenu(
            dense: true,
            groups: [
              for (final group in groups)
                [
                  for (final (value, label, icon, destructive) in group)
                    MornyeMenuAction(
                      icon: icon,
                      label: label,
                      destructive: destructive,
                      onPressed: () => Navigator.of(menuContext).pop(value),
                    ),
                ],
            ],
          ),
        );
      } else if (materialRefreshedLayout(context)) {
        await showSongMenu(
          buttonContext,
          at: anchor?.topRight,
          aboveEnd: true,
          lifts: false,
          menu: (_, _) => SongMenu(
            flat: true,
            subject: MenuSubject(
              title: media.title,
              subtitle: media.artist,
              art: media.artUri?.toString(),
              icon: Icons.podcasts,
            ),
            groups: [
              [
                for (final group in groups)
                  for (final (value, label, icon, destructive) in group)
                    ContextMenuAction(
                      icon: icon,
                      label: label,
                      kind: _kindOf(value),
                      destructive: destructive,
                      onSelected: () => runTranscriptAction(
                        context,
                        ref,
                        value,
                        media: media,
                        data: data,
                      ),
                    ),
              ],
            ],
          ),
        );
      } else {
        action = await showAppMenuPopup<TranscriptAction>(
          context: buttonContext,
          preferAbove: true,
          fallbackAnchor: anchor,
          subject: MenuSubject(
            title: media.title,
            subtitle: media.artist,
            art: media.artUri?.toString(),
            icon: Icons.podcasts,
          ),
          items: [
            for (final group in groups)
              for (final (value, label, icon, destructive) in group)
                AppMenuItem(
                  value: value,
                  label: label,
                  destructive: destructive,
                  leading: AppIcon(icon, size: 20),
                ),
          ],
        );
      }
      if (action != null && mounted) {
        await runTranscriptAction(
          context,
          ref,
          action,
          media: media,
          data: data,
        );
      }
    } finally {
      _setOpen(false);
    }
  }
}

/// The actions that go on in the menu's own sheet.
MenuKind? _kindOf(TranscriptAction action) => switch (action) {
  TranscriptAction.translate ||
  TranscriptAction.chapters ||
  TranscriptAction.display => MenuKind.hostedTool,
  TranscriptAction.download ||
  TranscriptAction.transcribe ||
  TranscriptAction.reset ||
  TranscriptAction.remove => MenuKind.asks,
  TranscriptAction.import ||
  TranscriptAction.showTranslation ||
  TranscriptAction.cancel => null,
};
