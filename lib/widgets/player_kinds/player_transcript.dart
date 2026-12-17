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
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart';
import 'package:mornye/widgets/lyrics_text_scale.dart';
import 'package:mornye/widgets/player_kinds/player_chapters_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_lyrics.dart';

enum _Action {
  import,
  transcribe,
  download,
  remove,
  reset,
  display,
  translate,
  settings,
}

/// The same panel is used on the phone and in both desktop players.
class PlayerTranscript extends ConsumerWidget {
  const PlayerTranscript({super.key, required this.seekPreview});
  final PlaybackSeekPreview seekPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(currentMediaItemProvider).value;
    if (media == null || !mediaKindOf(media).isSpoken) {
      return const SizedBox.shrink();
    }
    final item = (
      id: media.id,
      source: media.extras?['source']?.toString() ?? '',
      episode: mediaKindOf(media) == MediaKind.episode,
    );
    return _Reader(
      key: ValueKey(item),
      item: item,
      media: media,
      seekPreview: seekPreview,
    );
  }
}

class _Reader extends ConsumerStatefulWidget {
  const _Reader({
    super.key,
    required this.item,
    required this.media,
    required this.seekPreview,
  });
  final TranscriptItem item;
  final MediaItem media;
  final PlaybackSeekPreview seekPreview;

  @override
  ConsumerState<_Reader> createState() => _ReaderState();
}

class _ReaderState extends ConsumerState<_Reader> {
  bool _chapters = false;
  bool _bilingual = true;
  ParsedLyrics? _original;
  LyricsTranslationResult? _translation;
  ParsedLyrics? _display;
  String get _offsetKey => 'spoken:${widget.item.id}';

  void _message(String text) {
    if (mounted) showAppSnackBar(context, content: Text(text));
  }

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty || !mounted) return;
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
    if (!mounted) return;
    await ref.read(transcriptStoreProvider).save(widget.item.id, data);
    if (mounted) ref.invalidate(transcriptProvider(widget.item));
  }

  Future<void> _translate(ParsedLyrics data) async {
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider);
    final remembered = ref
        .read(
          transcriptLanguageProvider(LyricsTranslationSource.cached(data).hash),
        )
        .value;
    final choice = await showLyricsLanguagePicker(
      context,
      title: l10n.lyricsTranslateSheetTitle,
      selected: (remembered ?? lyricsTranslationTargetFor(settings)).code,
    );
    if (choice == null || !mounted) return;
    final target = lyricsTranslationLanguageFor(choice);
    if (target == null) return;
    final request = transcriptTranslation(
      data,
      target,
      lyricsAiConfigFor(settings),
    );
    final cached = await ref
        .read(lyricsTranslationCacheProvider)
        .read(request.key);
    if (!mounted) return;
    if (cached == null || cached.missing > 0) {
      final key = await ref.read(
        lyricsAiKeyProvider(settings.lyricsAiProvider).future,
      );
      if (!mounted) return;
      if (!lyricsAiReady(settings, key)) {
        await pushPage<void>(context, (_) => const LyricsAiTranslationPage());
        return;
      }
      final config = lyricsAiConfigFor(settings, apiKey: key);
      final provider = config.provider == LyricsAiProvider.custom
          ? Uri.parse(config.openAiBase).host
          : lyricsAiProviderName(l10n, config.provider);
      final confirmed = await showAppConfirmDialog(
        context,
        title: target.nativeName,
        message: l10n.transcriptTranslateInfo(provider),
        confirmLabel: l10n.lyricsAiTranslation,
      );
      if (!confirmed || !mounted) return;
      await ref
          .read(transcriptJobsProvider.notifier)
          .translate(request, widget.media.title, config);
    } else {
      await ref.read(transcriptJobsProvider.notifier).rememberLanguage(request);
    }
    if (mounted) setState(() => _bilingual = true);
  }

  Future<void> _act(_Action action, ParsedLyrics? data) async {
    final l10n = context.l10n;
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
        case _Action.import:
          await _import();
        case _Action.download:
          if (await confirm(
                l10n.transcriptDownload,
                l10n.transcriptDownloadInfo,
                l10n.dialogDownload,
              ) &&
              mounted) {
            await jobs.download();
          }
        case _Action.transcribe:
          if (await confirm(
                l10n.transcriptGenerate,
                l10n.transcriptGenerateInfo,
                l10n.transcriptGenerate,
              ) &&
              mounted) {
            await jobs.transcribe(
              widget.item,
              widget.media.title,
              widget.media.duration,
            );
          }
        case _Action.remove:
          if (await confirm(
                l10n.transcriptRemove,
                l10n.transcriptRemoveInfo,
                l10n.dialogRemove,
                destructive: true,
              ) &&
              mounted) {
            await jobs.remove();
          }
        case _Action.reset:
          if (!await confirm(
                l10n.transcriptReset,
                l10n.transcriptResetInfo,
                l10n.dialogRemove,
                destructive: true,
              ) ||
              !mounted) {
            return;
          }
          final file = await ref
              .read(transcriptStoreProvider)
              .file(widget.item.id, 'selected');
          if (await file.exists()) await file.delete();
          if (mounted) ref.invalidate(transcriptProvider(widget.item));
        case _Action.translate:
          if (data != null) await _translate(data);
        case _Action.settings:
          await pushPage<void>(context, (_) => const LyricsAiTranslationPage());
        case _Action.display:
          await showAppScrollableBottomSheet<void>(
            context: context,
            title: l10n.transcriptAppearance,
            builder: (context, controller) => ListView(
              controller: controller,
              shrinkWrap: true,
              padding: const EdgeInsets.all(20),
              children: [
                const LyricsSizeSetting(),
                if (data?.synced == true)
                  SongLyricsOffsetSetting(
                    songKey: _offsetKey,
                    title: l10n.transcriptTiming,
                    subtitle: widget.media.title,
                  ),
              ],
            ),
          );
      }
    } on LyricsAiException catch (error) {
      _message(lyricsAiErrorMessage(l10n, error.kind));
    } on Object {
      _message(switch (action) {
        _Action.download => l10n.transcriptModelError,
        _Action.transcribe => l10n.transcriptSpeechError,
        _ => l10n.transcriptFailed,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hasChapters = ref.watch(playerChaptersProvider).isNotEmpty;
    final chapters = hasChapters && _chapters;
    final state = ref.watch(transcriptProvider(widget.item));
    final data = state.value;
    final installed = ref.watch(speechModelInstalledProvider).value == true;
    final job = ref.watch(transcriptJobsProvider);
    final modelAction = installed ? _Action.transcribe : _Action.download;
    final modelLabel = installed
        ? l10n.transcriptGenerate
        : l10n.transcriptDownload;
    final settings = ref.watch(settingsProvider);
    final remembered = data == null
        ? null
        : ref
              .watch(
                transcriptLanguageProvider(
                  LyricsTranslationSource.cached(data).hash,
                ),
              )
              .value;
    final target = remembered ?? lyricsTranslationTargetFor(settings);
    final translation = data == null
        ? null
        : ref
              .watch(
                translatedTranscriptProvider(
                  transcriptTranslation(
                    data,
                    target,
                    lyricsAiConfigFor(settings),
                  ),
                ),
              )
              .value;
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
    final hasTranslation = display != null && lyricsHaveTranslation(display);
    final busy = job != null;
    final bottom = LyricsCoveredBottom.of(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: hasChapters
                  ? ChoiceChipRow(
                      labels: [l10n.nowPlayingTranscript, l10n.playerChapters],
                      selected: chapters ? 1 : 0,
                      onSelected: (index) =>
                          setState(() => _chapters = index == 1),
                      inset: 12,
                    )
                  : Padding(
                      padding: const EdgeInsetsDirectional.only(start: 16),
                      child: Text(
                        l10n.nowPlayingTranscript,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
            ),
            if (data != null && !chapters)
              AppIconButton(
                icon: const AppIcon(Icons.translate),
                tooltip: !hasTranslation
                    ? l10n.lyricsTranslateSheetTitle
                    : _bilingual
                    ? l10n.nowPlayingHideTranslation
                    : l10n.nowPlayingShowTranslation,
                isSelected: hasTranslation && _bilingual,
                onPressed: hasTranslation
                    ? () => setState(() => _bilingual = !_bilingual)
                    : busy
                    ? null
                    : () => _act(_Action.translate, data),
              ),
            AppMenuButton<_Action>(
              icon: const AppIcon(Icons.more_horiz),
              tooltip: l10n.nowPlayingTranscript,
              items: [
                if (!busy) ...[
                  AppMenuItem(
                    value: _Action.import,
                    label: l10n.transcriptImport,
                  ),
                  AppMenuItem(value: modelAction, label: modelLabel),
                  if (installed)
                    AppMenuItem(
                      value: _Action.remove,
                      label: l10n.transcriptRemove,
                      destructive: true,
                    ),
                  if (data != null) ...[
                    AppMenuItem(
                      value: _Action.translate,
                      label: l10n.lyricsTranslateSheetTitle,
                    ),
                    if (data.provider == TranscriptStore.selectedProvider)
                      AppMenuItem(
                        value: _Action.reset,
                        label: l10n.transcriptReset,
                      ),
                  ],
                ],
                AppMenuItem(
                  value: _Action.display,
                  label: l10n.transcriptAppearance,
                ),
                AppMenuItem(
                  value: _Action.settings,
                  label: l10n.lyricsAiTranslation,
                ),
              ],
              onSelected: (action) => _act(action, data),
            ),
          ],
        ),
        if (job != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  job.title.isEmpty ? l10n.transcriptDownload : job.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('${job.percent}%'),
              AppIconButton(
                icon: const AppIcon(Icons.close),
                tooltip: l10n.dialogCancel,
                onPressed: ref.read(transcriptJobsProvider.notifier).cancel,
              ),
            ],
          ),
        Expanded(
          child: chapters
              ? const PlayerChaptersList()
              : display != null && display.synced
              ? SyncedLyricsView(
                  lyrics: display,
                  seekPreview: widget.seekPreview,
                  colorScheme: Theme.of(context).colorScheme,
                  isActive: true,
                  songKey: _offsetKey,
                  showPronunciation: false,
                  showTranslation: _bilingual,
                )
              : display != null
              ? LyricsTextScale(
                  child: ListView.builder(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + bottom),
                    itemCount: display.lines.length,
                    itemBuilder: (context, i) {
                      final line = display.lines[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              line.text,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (_bilingual && line.translation != null)
                              Text(line.translation!),
                          ],
                        ),
                      );
                    },
                  ),
                )
              : state.isLoading
              ? const Center(child: AppLoadingIndicator())
              : Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottom),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          state.hasError
                              ? l10n.transcriptFailed
                              : l10n.transcriptEmpty,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        ExpressiveButton(
                          onPressed: busy
                              ? null
                              : () => _act(_Action.import, null),
                          icon: const AppIcon(Icons.subtitles_outlined),
                          child: Text(l10n.transcriptImport),
                        ),
                        const SizedBox(height: 8),
                        ExpressiveButton(
                          tonal: true,
                          onPressed: busy
                              ? null
                              : () => _act(modelAction, null),
                          icon: AppIcon(
                            installed
                                ? Icons.graphic_eq
                                : Icons.download_outlined,
                          ),
                          child: Text(modelLabel),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
