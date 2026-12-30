import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/providers/word_timing_provider.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/lyrics_translation_languages.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/lyrics_editor_sheet.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/lyrics_translation_editor_sheet.dart';
import 'package:mornye/widgets/lyrics_accessibility.dart';
import 'package:mornye/widgets/lyrics_options_activity.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/sheet_choice_settle.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/song_menu/menu_kind.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';
import 'package:mornye/widgets/song_mixer/song_parts_sheet.dart';
import 'package:mornye/widgets/word_timing/word_timing_page.dart';

final _log = AppLogger('LyricsOptions');

/// The localized message for a translation failure. Raw errors never reach
/// the user.
String lyricsAiErrorMessage(AppLocalizations l10n, LyricsAiErrorKind kind) =>
    switch (kind) {
      LyricsAiErrorKind.notConfigured => l10n.lyricsAiErrorNotConfigured,
      LyricsAiErrorKind.invalidKey => l10n.lyricsAiErrorInvalidKey,
      LyricsAiErrorKind.rateLimited => l10n.lyricsAiErrorRateLimited,
      LyricsAiErrorKind.quota => l10n.lyricsAiErrorQuota,
      LyricsAiErrorKind.network => l10n.lyricsAiErrorNetwork,
      LyricsAiErrorKind.timeout => l10n.lyricsAiErrorTimeout,
      LyricsAiErrorKind.modelNotFound => l10n.lyricsAiErrorModelNotFound,
      LyricsAiErrorKind.refused => l10n.lyricsAiErrorRefused,
      LyricsAiErrorKind.truncated => l10n.lyricsAiErrorTruncated,
      LyricsAiErrorKind.badResponse => l10n.lyricsAiErrorBadResponse,
      LyricsAiErrorKind.service => l10n.lyricsAiErrorService,
      LyricsAiErrorKind.noLyrics => l10n.lyricsAiErrorNoLyrics,
    };

String lyricsAiProviderName(AppLocalizations l10n, LyricsAiProvider provider) =>
    provider.brandName ?? l10n.lyricsAiProviderCustom;

/// Picks a target language: rows that apply on tap. [appDefaultLabel] adds
/// a first row, returned as an empty code, that follows the app language.
Future<String?> showLyricsLanguagePicker(
  BuildContext context, {
  required String title,
  String? subtitle,
  required String selected,
  String? appDefaultLabel,
}) => showAppModalBottomSheet<String>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => LyricsLanguagePage(
    title: title,
    subtitle: subtitle,
    selected: selected,
    appDefaultLabel: appDefaultLabel,
  ),
);

/// The languages of [showLyricsLanguagePicker] as a step of a [SheetFlow],
/// answered with the code picked.
class LyricsLanguagePage extends StatelessWidget {
  const LyricsLanguagePage({
    super.key,
    required this.title,
    this.subtitle,
    required this.selected,
    this.appDefaultLabel,
  });

  final String title;
  final String? subtitle;
  final String selected;
  final String? appDefaultLabel;

  @override
  Widget build(BuildContext context) => AppScrollableSheet(
    keyboardInside: true,
    builder: (context, controller) => AppBottomSheet(
      title: title,
      subtitle: subtitle,
      child: _LyricsLanguageList(
        controller: controller,
        selected: selected,
        appDefaultLabel: appDefaultLabel,
      ),
    ),
  );
}

/// The language rows. In the Material style the check moves to the row
/// picked before the sheet closes.
class _LyricsLanguageList extends StatefulWidget {
  const _LyricsLanguageList({
    required this.controller,
    required this.selected,
    required this.appDefaultLabel,
  });

  final ScrollController controller;
  final String selected;
  final String? appDefaultLabel;

  @override
  State<_LyricsLanguageList> createState() => _LyricsLanguageListState();
}

class _LyricsLanguageListState extends State<_LyricsLanguageList>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  late String _selected = widget.selected;

  void _choose(String code) => settleThen(
    () => SheetFlow.answer(context, code),
    show: () => _selected = code,
  );

  @override
  Widget build(BuildContext context) {
    final appDefaultLabel = widget.appDefaultLabel;
    final offset = appDefaultLabel == null ? 0 : 1;
    final count = lyricsTranslationLanguages.length + offset;
    return ListView.builder(
      controller: widget.controller,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: count,
      itemBuilder: (context, index) {
        final language = index < offset
            ? null
            : lyricsTranslationLanguages[index - offset];
        return ConnectedGroupRow(
          index: index,
          count: count,
          child: language == null
              ? AppSheetOption.choice(
                  title: Text(appDefaultLabel!),
                  selected: _selected.isEmpty,
                  onTap: () => _choose(''),
                )
              : AppSheetOption.choice(
                  key: ValueKey('lyrics-language-${language.code}'),
                  title: Text(language.nativeName),
                  subtitle: language.nativeName == language.englishName
                      ? null
                      : Text(language.englishName),
                  selected: language.code == _selected,
                  onTap: () => _choose(language.code),
                ),
        );
      },
    );
  }
}

typedef PlayerOptionsColors = ({Color on, Color fill});

/// A round player options button's glyph and fill: a light veil at rest,
/// nearly solid while its menu or editor is open. Material eases between.
class PlayerOptionsTint extends StatelessWidget {
  const PlayerOptionsTint({
    super.key,
    required this.colorScheme,
    required this.open,
    this.mark,
    required this.builder,
  });

  final ColorScheme colorScheme;
  final bool open;

  /// In place of the veil, for something the button keeps in sight.
  final PlayerOptionsColors? mark;
  final Widget Function(
    BuildContext context,
    Color foreground,
    Color background,
  )
  builder;

  @override
  Widget build(BuildContext context) {
    final on = colorScheme.onSurface;
    final colors = open
        ? (on: colorScheme.surface, fill: on.withValues(alpha: 0.85))
        : mark ?? (on: on, fill: on.withValues(alpha: 0.16));
    if (!materialRefreshedLayout(context)) {
      return builder(context, colors.on, colors.fill);
    }
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<PlayerOptionsColors>(
      tween: _OptionsColorsTween(end: colors),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, colors, _) => builder(context, colors.on, colors.fill),
    );
  }
}

class _OptionsColorsTween extends Tween<PlayerOptionsColors> {
  _OptionsColorsTween({super.end});

  @override
  PlayerOptionsColors lerp(double t) => (
    on: Color.lerp(begin!.on, end!.on, t)!,
    fill: Color.lerp(begin!.fill, end!.fill, t)!,
  );
}

/// The menu over the player's lyrics: the mixer, pronunciation and
/// translation toggles, AI translation once a provider is set up, and the
/// timing of synced lyrics. Hidden when it would offer nothing.
class LyricsOptionsButton extends ConsumerStatefulWidget {
  const LyricsOptionsButton({
    super.key,
    required this.metadata,
    required this.colorScheme,
    this.translationOwner,
    this.onOpenChanged,
  });

  final PlayerMetadataController metadata;
  final ColorScheme colorScheme;

  /// The screen that cancels a translation it started when it closes.
  final Object? translationOwner;

  /// Reports the menu opening and closing, so auto-hiding controls wait.
  final ValueChanged<bool>? onOpenChanged;

  @override
  ConsumerState<LyricsOptionsButton> createState() =>
      _LyricsOptionsButtonState();
}

class _LyricsOptionsButtonState extends ConsumerState<LyricsOptionsButton> {
  bool _open = false;
  bool _hidden = false;
  bool _hovered = false;
  bool _focused = false;
  bool _canHide = false;
  Timer? _hideTimer;
  ValueListenable<(int, bool)>? _activity;
  ParsedLyrics? _lastLyrics;

  /// The mixer the menu opens; null where the song cannot be taken apart.
  SongMixerController? _mixer;

  /// Whether a part of the song is turned down, which the button shows.
  bool _mixed = playbackSongLevels.value != SongLevels.whole;

  @override
  void initState() {
    super.initState();
    playbackSongLevels.addListener(_onLevels);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final activity = LyricsOptionsActivity.maybeOf(context);
    if (identical(activity, _activity)) return;
    _activity?.removeListener(_reveal);
    _activity = activity;
    _activity?.addListener(_reveal);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    playbackSongLevels.removeListener(_onLevels);
    _activity?.removeListener(_reveal);
    super.dispose();
  }

  void _onLevels() {
    final mixed = playbackSongLevels.value != SongLevels.whole;
    if (mixed != _mixed) setState(() => _mixed = mixed);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_canHide ||
        _hidden ||
        _open ||
        _hovered ||
        _focused ||
        _activity?.value.$2 == true) {
      return;
    }
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      setState(() => _hidden = true);
    });
  }

  void _reveal() {
    if (_hidden) setState(() => _hidden = false);
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    final job = ref.watch(lyricsTranslationProvider.select((s) => s.job));
    ref.watch(lyricsTranslationProvider.select((s) => s.results));
    final selectedSettings = ref.watch(
      settingsProvider.select(
        (s) => (
          provider: s.lyricsAiProvider,
          model: lyricsAiModelFor(s),
          baseUrl: s.lyricsAiBaseUrl,
          autoHideA11y: s.autoHideLyricsControlsWithAccessibility,
          autoSave: s.lyricsTranslationAutoSave,
          romanize: s.lyricsRomanize,
          romanizeMain: s.lyricsRomanizedMainLine,
          locale: s.locale,
          translationLang: s.lyricsTranslationLanguage,
          secondLang: s.lyricsTranslationSecondLanguage,
        ),
      ),
    );
    final apiKey =
        ref.watch(lyricsAiKeyProvider(selectedSettings.provider)).value ?? '';
    final ready = lyricsAiReady(ref.read(settingsProvider), apiKey);
    final mixer = SongMixerScope.maybeOf(context);
    _mixer = mixer != null && ref.watch(songMixerAvailableProvider)
        ? mixer
        : null;
    final mixing = _mixer != null && (_mixer!.open || _mixed);
    // Which languages are here decides what the word by word row does.
    final listens = ref.watch(wordTimingProvider.select((state) => state.job));
    ref.watch(
      wordTimingPacksProvider.select(
        (packs) => (packs.installed, packs.percentOf(listens?.pack)),
      ),
    );
    final packs = ref.read(wordTimingPacksProvider);
    final listening = wordTimingJobText(context.l10n, listens, packs);
    final fetched = listens?.step == WordTimingStep.download
        ? packs.percentOf(listens?.pack) / 100
        : null;
    // The model of the mixer, on its way without its sheet.
    final parts = ref.watch(
      songPartsModelProvider.select(
        (model) => model.isOnItsWay ? (model.checking, model.progress) : null,
      ),
    );
    _fetching = _mixer == null || parts == null
        ? null
        : (
            parts.$1
                ? context.l10n.songPartsChecking
                : context.l10n.wordTimingDownloading(
                    ((parts.$2 ?? 0) * 100).floor(),
                  ),
            parts.$2,
          );
    ref.listen(
      wordTimingProvider.select((state) => state.problem),
      (_, problem) => _tellTiming(problem),
    );
    // The button sits over lyric text, so it fades whether or not the
    // player's own controls stay. Accessible navigation keeps it unless
    // hiding was chosen there.
    final autoHide =
        !isAndroidTv &&
        (!LyricsAccessibility.accessibleNavigationOf(context) ||
            selectedSettings.autoHideA11y);
    final options = ListenableBuilder(
      listenable: widget.metadata,
      builder: (context, _) {
        final button = _buildButton(
          context,
          job,
          ready,
          // Songs timed by the settings need no attention.
          listening != null &&
                  listens!.asked &&
                  listens.song == wordTimesKey(widget.metadata.lyrics)
              ? (listening, fetched)
              : _fetching,
        );
        // It stays while it says that a part is turned down.
        final canHide =
            autoHide && button != null && _activity != null && !mixing;
        final lyrics = widget.metadata.lyrics;
        if (_canHide != canHide || !identical(_lastLyrics, lyrics)) {
          _canHide = canHide;
          _lastLyrics = lyrics;
          _hidden = false;
          _scheduleHide();
        }
        if (button == null) return _faded(null);
        return _faded(
          Focus(
            onFocusChange: (focused) {
              _focused = focused;
              _reveal();
            },
            child: MouseRegion(
              onEnter: (_) {
                _hovered = true;
                _reveal();
              },
              onExit: (_) {
                _hovered = false;
                _scheduleHide();
              },
              child: PlayerLyricsControlsVisibility(
                hidden: _hidden,
                child: button,
              ),
            ),
          ),
        );
      },
    );
    return SongMixerAnchor(mixer: _mixer, child: options);
  }

  /// Leaves while the next song's lyrics load, and comes back with them.
  Widget _faded(Widget? button) {
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
    return IgnorePointer(
      ignoring: button == null,
      child: ExcludeSemantics(
        excluding: button == null,
        child: AnimatedSwitcher(
          duration: motion.duration,
          switchInCurve: motion.curve,
          switchOutCurve: motion.leaving,
          child: button ?? const SizedBox.shrink(key: ValueKey(0)),
        ),
      ),
    );
  }

  /// What to say of the mixer's model on its way, and how far it is.
  (String, double?)? _fetching;

  Widget? _buildButton(
    BuildContext context,
    LyricsTranslationJob? job,
    bool ready,
    (String, double?)? listening,
  ) {
    final metadata = widget.metadata;
    if (metadata.loading || metadata.lyrics.isEmpty) {
      return _mixer == null ? null : _mixerButton(context);
    }
    final canEdit = canEditPlayerLyrics(metadata);
    final canChoose = canChoosePlayerLyrics(metadata);
    final original = metadata.lyrics;
    final lyrics = ref
        .read(lyricsTranslationProvider.notifier)
        .display(original);
    final source = LyricsTranslationSource.cached(original);
    // The offline romanization can be hidden too, though it is never saved.
    final pronunciation = ref
        .read(lyricsTranslationProvider.notifier)
        .shown(original)
        .lines
        .any((line) => line.romanization?.trim().isNotEmpty == true);
    final translation = lyricsHaveTranslation(lyrics);
    final translating = job != null && job.sourceHash == source.hash;
    final canTranslate = ready && !source.isEmpty && job == null;
    final canSaveTranslation =
        metadata.canSaveTranslations &&
        !translating &&
        lyricsTranslationUnsaved(original, lyrics);
    // A translation can be written or edited by hand whether or not an AI
    // provider is set up, as long as the song has lines to translate and
    // the translation can be saved with it.
    final canEditTranslation =
        metadata.canSaveTranslations && !source.isEmpty && !translating;
    // Synced lyrics can always be timed, for this song or every song.
    final timing = original.synced;
    if (canSaveTranslation &&
        ref.read(settingsProvider).lyricsTranslationAutoSave) {
      _scheduleAutoSave(lyrics);
    }
    final words = WordTiming.canTime(metadata);
    final language =
        pronunciation ||
        translation ||
        canTranslate ||
        translating ||
        canEditTranslation;
    if (_mixer != null) {
      if (_mixer!.open || !language && !timing && !canChoose && !canEdit) {
        return _mixerButton(context);
      }
    } else if (!language && !timing && !canChoose) {
      return canEdit ? _editButton(context) : null;
    }
    final percent = ((job?.progress ?? 0) * 100).round();
    // Without language choices, or with more than those, a language glyph
    // would mislead.
    final languageOnly = language && _mixer == null;
    return _openTint(
      context,
      (buttonContext, foreground, background) => AppIconButton.filledTonal(
        key: ValueKey(
          languageOnly ? 'lyrics-language-options' : 'lyrics-options',
        ),
        tooltip: translating
            ? context.l10n.nowPlayingTranslatingLyrics(percent)
            : listening != null
            ? listening.$1
            : languageOnly
            ? context.l10n.nowPlayingLyricsLanguageOptions
            : context.l10n.lyricsOffsetOptions,
        icon: translating || listening != null
            ? _ring(
                translating
                    ? (job.done == 0 ? null : job.progress)
                    : listening!.$2,
                foreground,
              )
            : languageOnly
            ? const AppIcon.adaptive(Icons.translate_rounded)
            : const AppIcon.adaptive(Icons.tune_rounded),
        isSelected: _mixer == null ? null : _mixed,
        style: IconButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: background,
        ),
        onPressed: () => _showMenu(
          buttonContext,
          original: original,
          pronunciation: pronunciation,
          translation: translation,
          canTranslate: canTranslate,
          translating: translating,
          canSaveTranslation: canSaveTranslation,
          canEditTranslation: canEditTranslation,
          canChoose: canChoose,
          canEdit: canEdit,
          timing: timing,
          words: words,
        ),
      ),
    );
  }

  Widget _ring(double? value, Color color) => SizedBox.square(
    dimension: 20,
    child: AppProgressIndicator.circular(
      key: const ValueKey('lyrics-translation-progress'),
      value: value,
      color: color,
      strokeWidth: 2.5,
      wavy: false,
    ),
  );

  /// The button while the mixer is all it opens, or is open to be closed.
  Widget _mixerButton(BuildContext context) => _openTint(
    context,
    (context, foreground, background) => Semantics(
      expanded: _mixer?.open,
      child: AppIconButton.filledTonal(
        key: const ValueKey('lyrics-options'),
        tooltip: _fetching?.$1 ?? context.l10n.songMixerTitle,
        icon: _fetching == null || (_mixer?.open ?? false)
            ? const AppIcon.adaptive(Icons.tune_rounded)
            : _ring(_fetching!.$2, foreground),
        isSelected: _mixed || (_mixer?.open ?? false),
        style: IconButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: background,
        ),
        onPressed: () {
          final mixer = _mixer;
          if (mixer == null) return;
          mixer.open
              ? mixer.close()
              : unawaited(openSongMixer(context, ref, mixer));
        },
      ),
    ),
  );

  /// The button alone when editing is the only option, as for plain lyrics.
  Widget _editButton(BuildContext context) => _openTint(
    context,
    (context, foreground, background) => AppIconButton.filledTonal(
      key: const ValueKey('lyrics-edit'),
      tooltip: context.l10n.lyricsEditTitle,
      icon: const AppIcon.adaptive(Icons.edit_note),
      style: IconButton.styleFrom(
        foregroundColor: foreground,
        backgroundColor: background,
      ),
      onPressed: _edit,
    ),
  );

  Widget _openTint(
    BuildContext context,
    Widget Function(BuildContext context, Color foreground, Color background)
    builder,
  ) {
    final mixer = _mixer;
    final style = mixer == null
        ? null
        : MixerStyle.of(context, widget.colorScheme);
    return PlayerOptionsTint(
      colorScheme: widget.colorScheme,
      open: _open,
      mark: style == null
          ? null
          : mixer!.open
          ? style.open
          : _mixed
          ? style.changed
          : null,
      builder: builder,
    );
  }

  Future<void> _edit() async {
    _setOpen(true);
    try {
      await openLyricsEditor(context, widget.metadata);
    } finally {
      _setOpen(false);
    }
  }

  void _setOpen(bool open) {
    if (!mounted) {
      // Rebuilt away (a song loading) while open: the player still waits.
      if (!open) widget.onOpenChanged?.call(false);
      return;
    }
    setState(() => _open = open);
    _reveal();
    widget.onOpenChanged?.call(open);
  }

  Future<void> _showMenu(
    BuildContext buttonContext, {
    required ParsedLyrics original,
    required bool pronunciation,
    required bool translation,
    required bool canTranslate,
    required bool translating,
    required bool canSaveTranslation,
    required bool canEditTranslation,
    required bool canChoose,
    required bool canEdit,
    required bool timing,
    required bool words,
  }) async {
    final settings = ref.read(settingsProvider);
    final l10n = context.l10n;
    final translations = ref.read(lyricsTranslationProvider.notifier);
    final target = translations.targetFor(original);
    final inTarget = translations.inTargetLanguage(original);
    final showsBoth = settings.playerShowPronunciation;
    final romanizedMain = settings.lyricsRomanizedMainLine;
    final mix = songLevelsLabel(l10n, playbackSongLevels.value);
    final actions = <(String, String, IconData)>[
      if (_mixer != null) ('mixer', l10n.songMixerTitle, Icons.mic),
      if (pronunciation) ...[
        // The line under the main one: the original while they are swapped.
        (
          'pronunciation',
          romanizedMain
              ? (showsBoth
                    ? l10n.nowPlayingHideOriginal
                    : l10n.nowPlayingShowOriginal)
              : (showsBoth
                    ? l10n.nowPlayingHidePronunciation
                    : l10n.nowPlayingShowPronunciation),
          romanizedMain
              ? (showsBoth
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined)
              : (showsBoth
                    ? Icons.voice_over_off_outlined
                    : Icons.record_voice_over_outlined),
        ),
        (
          'mainLine',
          romanizedMain
              ? l10n.lyricsOriginalMainLine
              : l10n.lyricsRomanizedMainLine,
          Icons.swap_vert_rounded,
        ),
      ],
      if (translation)
        (
          'translation',
          settings.playerShowTranslation
              ? l10n.nowPlayingHideTranslation
              : l10n.nowPlayingShowTranslation,
          Icons.translate_rounded,
        ),
      if (translating)
        (
          'cancelTranslation',
          l10n.nowPlayingCancelTranslation,
          Icons.close_rounded,
        )
      else if (canTranslate) ...[
        // The language from settings applies at once; the picker is only
        // for another language. Lyrics already in it, or translated into
        // it, only offer the picker.
        if (!inTarget)
          (
            'translate',
            l10n.nowPlayingTranslateLyricsTo(target.nativeName),
            Icons.auto_awesome_outlined,
          ),
        (
          'translateInto',
          inTarget
              ? l10n.nowPlayingTranslateInto
              : l10n.nowPlayingTranslateOtherLanguage,
          Icons.language_rounded,
        ),
      ],
      if (canSaveTranslation)
        ('saveTranslation', l10n.nowPlayingSaveTranslation, Icons.save_alt),
      if (canEditTranslation)
        (
          'editTranslation',
          translation
              ? l10n.lyricsTranslationEditTitle
              : l10n.lyricsTranslationAddTitle,
          Icons.edit_outlined,
        ),
      if (words) ('words', l10n.wordTimingTitle, Icons.graphic_eq),
      if (timing) ('timing', l10n.lyricsOffset, Icons.timer_outlined),
      if (canChoose) ('choose', l10n.lyricsPickerTitle, Icons.manage_search),
      if (canEdit) ('edit', l10n.lyricsEditTitle, Icons.edit_note),
    ];
    _setOpen(true);
    // What a row opens keeps the player's controls visible until it closes.
    try {
      final anchor = mornyeMenuAnchor(buttonContext);
      if (materialRefreshedLayout(context)) {
        await _showSongMenu(buttonContext, original, actions, anchor, mix);
        return;
      }
      final wordState = words ? _wordState(original) : null;
      final wordInfo = wordState == null
          ? null
          : wordState.running ?? (wordState.on ? l10n.wordTimingDone : null);
      var menuWidth = 240.0;
      for (final (_, label, _) in actions) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(fontSize: 15),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        if (painter.width + 80 > menuWidth) menuWidth = painter.width + 80;
        painter.dispose();
      }
      final String? action;
      if (context.isMornye) {
        // The mixer is about the song; the rest is about its lyrics.
        final groups = [
          for (final mixer in [true, false])
            actions.where((action) => (action.$1 == 'mixer') == mixer),
        ];
        action = await showMornyeContextMenu<String>(
          context: buttonContext,
          anchor: anchor,
          preferAbove: true,
          maxWidth: menuWidth,
          builder: (menuContext) => MornyeContextMenu(
            dense: true,
            groups: [
              for (final group in groups)
                if (group.isNotEmpty)
                  [
                    for (final (value, label, icon) in group)
                      MornyeMenuAction(
                        icon: icon,
                        label: label,
                        subtitle: switch (value) {
                          'mixer' => _mixed ? mix : null,
                          'words' => wordInfo,
                          _ => null,
                        },
                        selected: value == 'words' && wordState!.on,
                        onPressed: () => Navigator.of(menuContext).pop(value),
                      ),
                  ],
            ],
          ),
        );
      } else {
        action = await showAppMenuPopup<String>(
          context: buttonContext,
          preferAbove: true,
          fallbackAnchor: anchor,
          items: [
            for (final (value, label, icon) in actions)
              AppMenuItem(
                value: value,
                label: label,
                subtitle: value == 'words' ? wordInfo : null,
                leading: AppIcon(icon, size: 20),
              ),
          ],
        );
      }
      if (action != null) await _run(action, original);
    } finally {
      _setOpen(false);
    }
  }

  /// Material's menu of [actions]: what a row opens is its next page.
  Future<void> _showSongMenu(
    BuildContext buttonContext,
    ParsedLyrics original,
    List<(String, String, IconData)> actions,
    Rect? anchor,
    String mix,
  ) async {
    Future<void>? work;
    await showSongMenu(
      buttonContext,
      at: anchor?.topRight,
      aboveEnd: true,
      lifts: false,
      menu: (_, menuRef) => SongMenu(
        subject: switch (widget.metadata.item) {
          final item? => MenuSubject(
            title: item.title,
            subtitle: item.artist,
            art: item.artUri?.toString(),
            icon: Icons.lyrics_outlined,
          ),
          null => null,
        },
        flat: true,
        groups: [
          [
            for (final (value, label, icon) in actions)
              if (value == 'words')
                _wordRow(
                  menuRef,
                  original,
                  icon,
                  label,
                  () => work = _run(value, original),
                )
              else
                ContextMenuAction(
                  icon: icon,
                  label: label,
                  value: value == 'mixer' ? mix : null,
                  kind: switch (value) {
                    'mixer' ||
                    'pronunciation' ||
                    'mainLine' ||
                    'translation' => MenuKind.value,
                    'timing' => MenuKind.hostedValue,
                    'translateInto' => MenuKind.asks,
                    // Too wide for the panel beside a computer's menu.
                    'choose' => MenuKind.roomyValue,
                    'edit' || 'editTranslation' => MenuKind.roomyTool,
                    _ => null,
                  },
                  onSelected: () => work = _run(value, original),
                ),
          ],
        ],
      ),
    );
    await work;
  }

  /// The word by word row: a switch where the song can be timed at once,
  /// else the way to the page that gets its language.
  ContextMenuAction _wordRow(
    WidgetRef ref,
    ParsedLyrics original,
    IconData icon,
    String label,
    VoidCallback onSelected,
  ) {
    ref.watch(wordTimingPacksProvider);
    ref.watch(wordTimingProvider);
    final words = _wordState(original);
    return ContextMenuAction(
      icon: icon,
      label: label,
      value: words.running ?? (words.on ? context.l10n.wordTimingDone : null),
      switched: words.asks ? null : words.on,
      kind: words.asks ? MenuKind.hostedTool : MenuKind.tool,
      onSelected: onSelected,
    );
  }

  /// What the word by word row stands for: whether the times are [on],
  /// whether it [asks] on its page first, and what is [running].
  ({bool on, bool asks, String? running}) _wordState(ParsedLyrics original) {
    final timing = ref.read(wordTimingProvider.notifier);
    final job = ref.read(wordTimingProvider).job;
    if (job != null && job.asked && job.song == wordTimesKey(original)) {
      final packs = ref.read(wordTimingPacksProvider);
      final step = wordTimingJobText(context.l10n, job, packs);
      return (on: false, asks: true, running: step);
    }
    final times = timing.timesOf(original);
    if (times != null && !times.missed) {
      return (on: times.shown, asks: false, running: null);
    }
    final pack = timing.languageOf(original)?.pack;
    final here = pack != null && ref.read(wordTimingPacksProvider).has(pack);
    return (on: false, asks: times != null || !here, running: null);
  }

  Future<void> _wordByWord(ParsedLyrics original) async {
    final words = _wordState(original);
    if (words.asks) return showWordTimingPage(context, widget.metadata);
    final timing = ref.read(wordTimingProvider.notifier);
    if (timing.timesOf(original) != null) {
      return timing.show(original, !words.on);
    }
    final language = timing.languageOf(original);
    if (language != null) unawaited(timing.start(widget.metadata, language));
  }

  /// Says what stopped the timing where no page does.
  void _tellTiming(({String song, WordTimingProblem kind})? problem) {
    if (problem == null || _open || !mounted) return;
    if (problem.song != wordTimesKey(widget.metadata.lyrics)) return;
    showAppSnackBar(
      context,
      content: Text(wordTimingProblemText(context.l10n, problem.kind)),
    );
  }

  /// Does what a row of the menu says; done once what it opened has closed.
  Future<void> _run(String action, ParsedLyrics original) async {
    if (!mounted) return;
    final settings = ref.read(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    switch (action) {
      case 'mixer':
        // A phone's menu lies where the mixer opens, so it leaves first.
        if (materialPhoneLayout(context) &&
            !MediaQuery.disableAnimationsOf(context)) {
          await Future<void>.delayed(
            MotionPace.duration(const Duration(milliseconds: 160)),
          );
          if (!mounted) return;
        }
        if (_mixer case final mixer?) {
          unawaited(openSongMixer(context, ref, mixer));
        }
      case 'pronunciation':
        notifier.setPlayerShowPronunciation(!settings.playerShowPronunciation);
      case 'mainLine':
        // The original moves under the romanization, so that line shows.
        final romanizedMain = settings.lyricsRomanizedMainLine;
        if (!romanizedMain && !settings.playerShowPronunciation) {
          notifier.setPlayerShowPronunciation(true);
        }
        notifier.setLyricsRomanizedMainLine(!romanizedMain);
      case 'translation':
        notifier.setPlayerShowTranslation(!settings.playerShowTranslation);
      case 'cancelTranslation':
        ref.read(lyricsTranslationProvider.notifier).cancel();
      case 'saveTranslation':
        unawaited(_saveTranslation());
      case 'words':
        await _wordByWord(original);
      case 'timing':
        final item = widget.metadata.item;
        await showLyricsTimingSheet(
          context,
          songKey: songLyricsOffsetKeyOf(item),
          songTitle: item?.title,
        );
      case 'choose':
        await choosePlayerLyrics(context, widget.metadata);
      case 'edit':
        await openLyricsEditor(context, widget.metadata);
      case 'editTranslation':
        await openLyricsTranslationEditor(context, widget.metadata);
      case 'translate':
        unawaited(_translate(original));
      case 'translateInto':
        // The menu may be open again before the translation is there.
        if (await _chooseLanguage(original)) unawaited(_translate(original));
    }
  }

  /// Songs a save is writing to, across every player view: two views of one
  /// song must not both save the same translation.
  static final _savingSources = <String>{};

  /// Translations already saved automatically here, or tried once.
  final _autoSaved = <(String, ParsedLyrics)>{};

  /// Saves [shown] once it is on screen, when the settings ask for that.
  void _scheduleAutoSave(ParsedLyrics shown) {
    final source = widget.metadata.source;
    if (source == null || _savingSources.contains(source)) return;
    if (_autoSaved.length > 32) _autoSaved.clear();
    if (!_autoSaved.add((source, shown))) return;
    scheduleMicrotask(() {
      if (mounted) unawaited(_saveTranslation(automatic: true));
    });
  }

  /// Saves the translation and pronunciation the player shows with the
  /// song, so they play offline and travel with it: in the song's own lyrics
  /// or a `.mlrc` file next to it, as the settings choose. An automatic save
  /// stays quiet; one that fails is only logged.
  Future<void> _saveTranslation({bool automatic = false}) async {
    final metadata = widget.metadata;
    final source = metadata.source;
    if (source == null || !_savingSources.add(source)) return;
    final l10n = context.l10n;
    final saveTo = ref.read(settingsProvider).lyricsTranslationSaveTo;
    final shown = ref
        .read(lyricsTranslationProvider.notifier)
        .display(metadata.lyrics);
    String message;
    try {
      // Only SMB and WebDAV network songs can be rewritten in place.
      if (source.startsWith('network://') &&
          !await NetworkStorageService.instance.canEditFile(source)) {
        message = l10n.lyricsEditReadOnly;
      } else {
        final target = await metadata.saveShownLyrics(
          shown,
          preferSidecar: saveTo == lyricsTranslationSaveToMlrc,
        );
        message = target == LyricsSaveTarget.sidecar
            ? l10n.nowPlayingTranslationSavedMlrc
            : l10n.nowPlayingTranslationSaved;
      }
    } on LyricsSaveUnsupported {
      message = l10n.lyricsEditReadOnly;
    } catch (error) {
      _log.w('Could not save the lyrics translation: $error');
      message = l10n.lyricsEditSaveFailed;
    } finally {
      _savingSources.remove(source);
    }
    if (!automatic && mounted) {
      showAppSnackBar(context, content: Text(message));
    }
  }

  /// Picks the language [lyrics] are translated into, which stays with this
  /// song alone. False when none was picked.
  Future<bool> _chooseLanguage(ParsedLyrics lyrics) async {
    final l10n = context.l10n;
    final translations = ref.read(lyricsTranslationProvider.notifier);
    final provider = LyricsAiProvider.fromId(
      ref.read(settingsProvider).lyricsAiProvider,
    );
    final picked = await showLyricsLanguagePicker(
      context,
      title: l10n.lyricsTranslateSheetTitle,
      subtitle: l10n.lyricsTranslateSheetSubtitle(
        lyricsAiProviderName(l10n, provider),
      ),
      selected: translations.songLanguage(lyrics) ?? '',
      appDefaultLabel: l10n.lyricsTranslateSongDefault(
        translations.settingsTargetFor(lyrics).nativeName,
      ),
    );
    if (picked == null || !mounted) return false;
    translations.chooseSongLanguage(lyrics, picked);
    return true;
  }

  /// Translates into the song's language, and says what went wrong.
  Future<void> _translate(ParsedLyrics lyrics) async {
    final translations = ref.read(lyricsTranslationProvider.notifier);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final code = translations.targetFor(lyrics).code;
    if (!ref.read(settingsProvider).playerShowTranslation) {
      settingsNotifier.setPlayerShowTranslation(true);
    }
    final outcome = await ref
        .read(lyricsTranslationProvider.notifier)
        .translate(lyrics, language: code, owner: widget.translationOwner);
    if (!mounted || outcome.cancelled || outcome.busy) return;
    final error = outcome.error;
    final message = error != null
        ? lyricsAiErrorMessage(context.l10n, error)
        : outcome.unchanged
        ? context.l10n.lyricsTranslateAlreadyIn(
            lyricsTranslationLanguageFor(code)?.nativeName ?? code,
          )
        : outcome.missing > 0
        ? context.l10n.lyricsTranslatePartial(outcome.missing)
        : null;
    if (message != null) showAppSnackBar(context, content: Text(message));
  }
}
