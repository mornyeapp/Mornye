import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/word_timing_provider.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/eased_size.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/prompt_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_choice_settle.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/word_timing/word_timing_picture.dart';

/// What to tell the person about [problem].
String wordTimingProblemText(
  AppLocalizations l10n,
  WordTimingProblem problem,
) => switch (problem) {
  WordTimingProblem.download => l10n.wordTimingDownloadFailed,
  WordTimingProblem.song => l10n.wordTimingSongFailed,
  WordTimingProblem.voice => l10n.wordTimingMissed,
};

/// What the running [job] does, for a line under its row; null without one.
String? wordTimingJobText(
  AppLocalizations l10n,
  WordTimingJob? job,
  WordTimingPacksState packs,
) => switch (job?.step) {
  null => null,
  WordTimingStep.listen => l10n.wordTimingListening,
  WordTimingStep.download => l10n.wordTimingDownloading(
    packs.percentOf(job!.pack),
  ),
};

/// Offers to time the words of the song [metadata] shows: gets the language
/// it is sung in, then listens. A page of the lyrics menu, or a sheet.
Future<void> showWordTimingPage(
  BuildContext context,
  PlayerMetadataController metadata,
) => showAppBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  title: context.l10n.wordTimingTitle,
  maxHeightFactor: 0.9,
  dialogSize: AppDialogSize.compact,
  builder: (_) => WordTimingPage(metadata: metadata),
);

class WordTimingPage extends ConsumerStatefulWidget {
  const WordTimingPage({super.key, required this.metadata});

  final PlayerMetadataController metadata;

  @override
  ConsumerState<WordTimingPage> createState() => _WordTimingPageState();
}

class _WordTimingPageState extends ConsumerState<WordTimingPage> {
  /// The song the page opened for, whatever plays next.
  late final _lyrics = widget.metadata.lyrics;
  late final _song = wordTimesKey(_lyrics);
  late WordTimingLanguage? _language = ref
      .read(wordTimingProvider.notifier)
      .languageOf(_lyrics);
  bool _leaving = false;

  void _start() {
    final language = _language;
    if (language == null || !identical(widget.metadata.lyrics, _lyrics)) return;
    unawaited(
      ref.read(wordTimingProvider.notifier).start(widget.metadata, language),
    );
  }

  Future<void> _chooseLanguage() async {
    final picked = await SheetFlow.choose<String>(
      context,
      (_) => WordTimingLanguagePage(selected: _language?.language),
    );
    final pack = picked == null ? null : wordTimingPackFor(picked);
    if (pack == null || !mounted) return;
    setState(() => _language = (pack: pack, language: picked));
  }

  /// The words light up behind the page, so it makes way.
  void _done() {
    if (_leaving || !mounted) return;
    _leaving = true;
    final navigator = Navigator.of(context);
    if (ModalRoute.of(context)?.isCurrent ?? false) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final tokens = context.tokens;
    ref.listen(
      wordTimingProvider.select((state) => state.songs[_song]?.missed),
      (_, missed) {
        if (missed == false) _done();
      },
    );
    final (job, problem) = ref.watch(
      wordTimingProvider.select((state) => (state.job, state.problem)),
    );
    final mine = job?.song == _song;
    final busy = job != null && mine;
    final failed = !busy && problem?.song == _song ? problem!.kind : null;
    final language = _language;
    final pack = language?.pack;
    final here =
        pack != null &&
        ref.watch(wordTimingPacksProvider.select((packs) => packs.has(pack)));
    final waits = pack == null;

    final Widget action;
    if (busy) {
      final received = ref.watch(
        wordTimingPacksProvider.select(
          (packs) => packs.loading[job.pack.id] ?? 0,
        ),
      );
      final loads = job.step == WordTimingStep.download;
      action = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PromptProgress(
            value: loads ? received / job.pack.size : null,
            label: loads
                ? '${formatMegabytes(received)} / ${formatBytes(job.pack.size)}'
                : l10n.wordTimingListening,
            semanticsLabel: l10n.wordTimingTitle,
          ),
          SizedBox(height: tokens.gapLg),
          ExpressiveButton(
            key: const ValueKey('word-timing-cancel'),
            tonal: true,
            onPressed: ref.read(wordTimingProvider.notifier).cancel,
            child: Text(l10n.dialogCancel),
          ),
        ],
      );
    } else {
      action = ExpressiveButton(
        key: const ValueKey('word-timing-start'),
        onPressed: waits ? null : _start,
        icon: Icon(here ? Icons.graphic_eq : Icons.download_outlined),
        child: Text(here ? l10n.wordTimingListen : l10n.dialogDownload),
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(0, tokens.gapSm, 0, tokens.gapXl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: tokens.gapXl),
            child: const WordTimingPicture(),
          ),
          SizedBox(height: tokens.gapXl),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: tokens.gapXl),
            child: EasedSize(
              child: Text(
                busy
                    ? l10n.wordTimingBusy
                    : failed != null
                    ? wordTimingProblemText(l10n, failed)
                    : l10n.wordTimingAbout,
                key: const ValueKey('word-timing-text'),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: failed != null ? theme.colorScheme.onSurface : quiet,
                ),
              ),
            ),
          ),
          SizedBox(height: tokens.gapLg),
          if (!busy) ...[
            AppSheetOptions(
              children: [
                AppSheetOption(
                  key: const ValueKey('word-timing-language'),
                  leading: const Icon(Icons.language_rounded),
                  title: Text(l10n.wordTimingSongLanguage),
                  subtitle: Text(switch ((language?.language, pack)) {
                    (final code?, _) => wordTimingLanguageName(code),
                    (_, final pack?) => pack.names,
                    _ => l10n.setupLanguageTitle,
                  }),
                  trailing: const AppIcon(Icons.chevron_right_rounded),
                  onTap: _chooseLanguage,
                ),
              ],
            ),
            SizedBox(height: tokens.gapLg),
          ],
          Padding(
            // As wide as the row over it.
            padding: EdgeInsets.symmetric(
              horizontal: materialRefreshedLayout(context) && !busy
                  ? tokens.gapLg
                  : tokens.gapXl,
            ),
            child: action,
          ),
          if (!busy && pack != null && !here) ...[
            SizedBox(height: tokens.gapSm),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: tokens.gapXl),
              child: Text(
                '${pack.names} · ${formatBytes(pack.size)}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: quiet),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The languages a song can be sung in, answered with the code picked.
class WordTimingLanguagePage extends ConsumerStatefulWidget {
  const WordTimingLanguagePage({super.key, this.selected});

  final String? selected;

  @override
  ConsumerState<WordTimingLanguagePage> createState() =>
      _WordTimingLanguagePageState();
}

class _WordTimingLanguagePageState extends ConsumerState<WordTimingLanguagePage>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  late String? _selected = widget.selected;

  /// Those that need no download first, each part by its English name.
  late final _codes = () {
    final packs = ref.read(wordTimingPacksProvider);
    List<String> of(bool here) =>
        [
          for (final pack in wordTimingPacks)
            if (packs.has(pack) == here) ...pack.languages,
        ]..sort(
          (a, b) =>
              wordTimingEnglishName(a).compareTo(wordTimingEnglishName(b)),
        );
    return [...of(true), ...of(false)];
  }();

  @override
  Widget build(BuildContext context) => AppScrollableSheet(
    builder: (context, controller) => AppBottomSheet(
      title: context.l10n.wordTimingSongLanguage,
      child: ListView.builder(
        controller: controller,
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: _codes.length,
        itemBuilder: (context, index) {
          final code = _codes[index];
          final name = wordTimingLanguageName(code);
          final english = wordTimingEnglishName(code);
          return ConnectedGroupRow(
            index: index,
            count: _codes.length,
            child: AppSheetOption.choice(
              key: ValueKey('word-timing-language-$code'),
              title: Text(name),
              subtitle: name == english ? null : Text(english),
              selected: code == _selected,
              onTap: () => settleThen(
                () => SheetFlow.answer(context, code),
                show: () => _selected = code,
              ),
            ),
          );
        },
      ),
    ),
  );
}
