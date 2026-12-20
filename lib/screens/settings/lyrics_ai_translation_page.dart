import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_translation_languages.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_lyrics.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

class LyricsAiTranslationPage extends ConsumerStatefulWidget {
  const LyricsAiTranslationPage({super.key});

  @override
  ConsumerState<LyricsAiTranslationPage> createState() =>
      _LyricsAiTranslationPageState();
}

class _LyricsAiTranslationPageState
    extends ConsumerState<LyricsAiTranslationPage> {
  bool _testing = false;
  int? _cachedCount;

  @override
  void initState() {
    super.initState();
    _loadCachedCount();
  }

  Future<void> _loadCachedCount() async {
    final count = await ref
        .read(lyricsTranslationProvider.notifier)
        .cachedCount();
    if (mounted) setState(() => _cachedCount = count);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showAppSnackBar(context, content: Text(message));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final form = MornyeSettingsForm.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final provider = LyricsAiProvider.fromId(settings.lyricsAiProvider);
    final apiKey =
        ref.watch(lyricsAiKeyProvider(provider.id)).value?.trim() ?? '';
    final defaultModel = provider.defaultModel;
    final target = lyricsTranslationLanguageFor(
      settings.lyricsTranslationLanguage,
    );
    final secondLanguage = lyricsTranslationLanguageFor(
      settings.lyricsTranslationSecondLanguage,
    );
    final appLanguage = lyricsTranslationTargetFor(
      settings.copyWith(lyricsTranslationLanguage: ''),
    );
    final ready = lyricsAiReady(settings, apiKey);
    // Why Test Connection is greyed, checked in the order of the rows.
    final testBlocker = ready
        ? null
        : provider == LyricsAiProvider.custom
        ? (isValidLyricsAiBaseUrl(settings.lyricsAiBaseUrl)
              ? l10n.lyricsAiTestNeedsModel
              : l10n.lyricsAiTestNeedsUrl)
        : apiKey.isEmpty
        ? l10n.lyricsAiTestNeedsKey
        : l10n.lyricsAiTestNeedsModel;
    // Material at every size: the short layout below.
    final phone = materialRefreshedLayout(context);
    // A row's description and its notes: Material takes the short
    // description and a line each, Mornye keeps paragraphs.
    String notes(String short, String full, [List<String> more = const []]) =>
        [phone ? short : full, ...more].join(phone ? '\n' : '\n\n');

    final custom = provider == LyricsAiProvider.custom;
    final providerRow = SettingsChoiceItem<LyricsAiProvider>(
      icon: Icons.auto_awesome_outlined,
      title: l10n.lyricsAiProvider,
      selected: provider,
      choices: _providerChoices(context),
      onSelected: (provider) =>
          ref.read(settingsProvider.notifier).setLyricsAiProvider(provider.id),
    );
    final baseUrlRow = SettingsItem(
      icon: Icons.dns_outlined,
      title: l10n.lyricsAiBaseUrl,
      subtitle: settings.lyricsAiBaseUrl.isEmpty
          ? l10n.lyricsAiNotSet
          : settings.lyricsAiBaseUrl,
      onTap: () => _editBaseUrl(settings.lyricsAiBaseUrl),
    );
    final keyRow = SettingsItem(
      key: const ValueKey('lyrics-ai-api-key'),
      icon: Icons.key_outlined,
      title: l10n.lyricsAiApiKey,
      subtitle: apiKey.isNotEmpty
          ? l10n.lyricsAiApiKeySaved(_keySuffix(apiKey))
          : provider.requiresKey
          ? l10n.lyricsAiNotSet
          : l10n.lyricsAiApiKeyOptional,
      onTap: () => _editKey(provider, apiKey),
    );
    final modelRow = SettingsItem(
      icon: Icons.memory_outlined,
      title: l10n.lyricsAiModel,
      subtitle: settings.lyricsAiModel.isNotEmpty
          ? settings.lyricsAiModel
          : defaultModel != null
          ? l10n.lyricsAiModelDefault(defaultModel)
          : l10n.lyricsAiNotSet,
      onTap: () => _editModel(provider, apiKey),
    );
    // Greyed while it cannot run; the subtitle says why.
    final testRow = SettingsDimmed(
      enabled: ready,
      child: SettingsItem(
        key: const ValueKey('lyrics-ai-test'),
        icon: Icons.network_check_outlined,
        title: l10n.lyricsAiTestConnection,
        subtitle: notes(
          l10n.lyricsAiTestConnectionSubtitle,
          l10n.lyricsAiTestConnectionSubtitle,
          [?testBlocker],
        ),
        trailing: _testing
            ? const AppLoadingIndicator(size: 24)
            // The spinner's place, so the text keeps its lines.
            : const SizedBox(width: 24),
        onTap: ready && !_testing ? () => _testConnection(apiKey) : null,
        showDivider: false,
      ),
    );
    final targetRow = SettingsItem(
      icon: Icons.language_outlined,
      title: l10n.lyricsAiTargetLanguage,
      subtitle: target == null
          ? l10n.lyricsAiTargetLanguageApp(appLanguage.nativeName)
          : target.nativeName,
      onTap: () async {
        final code = await showLyricsLanguagePicker(
          context,
          title: l10n.lyricsAiTargetLanguage,
          selected: target?.code ?? '',
          appDefaultLabel: l10n.lyricsAiTargetLanguageApp(
            appLanguage.nativeName,
          ),
        );
        if (code != null) {
          notifier.setLyricsTranslationLanguage(code);
        }
      },
    );
    final secondLanguageRow = SettingsItem(
      key: const ValueKey('lyrics-ai-second-language'),
      icon: Icons.translate_outlined,
      title: l10n.lyricsAiSecondLanguage,
      subtitle:
          secondLanguage?.nativeName ?? l10n.lyricsAiSecondLanguageSubtitle,
      onTap: () async {
        final code = await showLyricsLanguagePicker(
          context,
          title: l10n.lyricsAiSecondLanguage,
          subtitle: l10n.lyricsAiSecondLanguageSubtitle,
          selected: secondLanguage?.code ?? '',
          appDefaultLabel: l10n.lyricsAiSecondLanguageOff,
        );
        if (code != null) {
          notifier.setLyricsTranslationSecondLanguage(code);
        }
      },
    );
    final modeRow = SettingsChoiceItem<bool>(
      key: const ValueKey('lyrics-ai-mode'),
      icon: Icons.speed_outlined,
      title: l10n.lyricsAiMode,
      selected: settings.lyricsAiWordSync,
      choices: [
        AppChoice(
          false,
          Icons.bolt_outlined,
          l10n.lyricsAiModeFast,
          subtitle: l10n.lyricsAiModeFastDescription,
        ),
        AppChoice(
          true,
          Icons.lyrics_outlined,
          l10n.lyricsAiModeSynced,
          subtitle: l10n.lyricsAiModeSyncedDescription,
        ),
      ],
      onSelected: notifier.setLyricsAiWordSync,
    );
    final instructionRow = SettingsItem(
      icon: Icons.edit_note_outlined,
      title: l10n.lyricsAiInstruction,
      subtitle: settings.lyricsAiInstruction.isEmpty
          ? l10n.lyricsAiInstructionNone
          : settings.lyricsAiInstruction,
      onTap: () => _editInstruction(settings.lyricsAiInstruction),
    );
    final autoTranslateRow = SettingsSwitchItem(
      icon: Icons.bolt_outlined,
      title: l10n.lyricsAiAutoTranslate,
      subtitle: notes(
        l10n.lyricsAiAutoTranslateShort,
        l10n.lyricsAiAutoTranslateSubtitle,
      ),
      value: settings.lyricsAutoTranslate,
      onChanged: notifier.setLyricsAutoTranslate,
    );
    final romanizeRow = SettingsSwitchItem(
      key: const ValueKey('lyrics-ai-romanize'),
      icon: Icons.record_voice_over_outlined,
      title: l10n.lyricsAiRomanize,
      // The Romanize lyrics switch shows only with the built-in
      // player, so only then is it worth pointing at.
      subtitle:
          notes(l10n.lyricsAiRomanizeShort, l10n.lyricsAiRomanizeSubtitle, [
            if (!settings.lyricsRomanize && settings.usesBuiltInPlayer)
              l10n.lyricsAiRomanizeNeedsRomanize(l10n.lyricsRomanize),
          ]),
      // Romanization off in Lyrics settings turns it off here too.
      value: settings.lyricsRomanize && settings.lyricsAiRomanize,
      enabled: settings.lyricsRomanize,
      onChanged: notifier.setLyricsAiRomanize,
    );
    // Greyed with nothing to clear; the form's button is also
    // disabled while the count loads.
    final clearRow = SettingsDimmed(
      enabled: form ? (_cachedCount ?? 0) > 0 : _cachedCount != 0,
      child: SettingsItem(
        key: const ValueKey('lyrics-ai-clear'),
        icon: Icons.delete_outline,
        title: l10n.lyricsAiClearCache,
        subtitle: _cachedCount == null
            ? null
            : l10n.lyricsAiClearCacheSubtitle(_cachedCount!),
        onTap: (_cachedCount ?? 0) > 0 ? _clearCache : null,
        showDivider: false,
      ),
    );
    final saveToRow = SettingsChoiceItem<String>(
      key: const ValueKey('lyrics-ai-save-to'),
      icon: Icons.save_alt,
      title: l10n.lyricsAiSaveTo,
      subtitle: settings.lyricsTranslationSaveTo == lyricsTranslationSaveToMlrc
          ? l10n.lyricsAiSaveToMlrc
          : l10n.lyricsAiSaveToSongFile,
      selected: settings.lyricsTranslationSaveTo,
      choices: [
        AppChoice(
          lyricsTranslationSaveToSongFile,
          Icons.audio_file_outlined,
          l10n.lyricsAiSaveToSongFile,
          subtitle: l10n.lyricsAiSaveToSongFileDescription,
        ),
        AppChoice(
          lyricsTranslationSaveToMlrc,
          Icons.insert_drive_file_outlined,
          l10n.lyricsAiSaveToMlrc,
          subtitle: l10n.lyricsAiSaveToMlrcDescription,
        ),
      ],
      onSelected: notifier.setLyricsTranslationSaveTo,
    );
    final autoSaveRow = SettingsSwitchItem(
      icon: Icons.autorenew_rounded,
      title: l10n.lyricsAiAutoSave,
      subtitle: notes(
        l10n.lyricsAiAutoSaveShort,
        l10n.lyricsAiAutoSaveSubtitle,
      ),
      value: settings.lyricsTranslationAutoSave,
      onChanged: notifier.setLyricsTranslationAutoSave,
    );
    final downloadsRow = SettingsSwitchItem(
      key: const ValueKey('lyrics-ai-translate-downloads'),
      icon: Icons.download_for_offline_outlined,
      title: l10n.lyricsAiTranslateDownloads,
      subtitle: notes(
        l10n.lyricsAiTranslateDownloadsShort,
        l10n.lyricsAiTranslateDownloadsSubtitle,
      ),
      value: settings.lyricsTranslateDownloads,
      onChanged: notifier.setLyricsTranslateDownloads,
      showDivider: false,
    );

    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: l10n.lyricsAiTranslation),
            // Material: the drawing with the translation rows, the rare
            // ones behind Advanced and the notice as the provider's last row.
            if (phone) ...[
              SliverToBoxAdapter(
                child: SettingsSectionHeader(
                  title: l10n.lyricsAiSectionProvider,
                ),
              ),
              SliverToBoxAdapter(
                child: SettingsRevealGroup(
                  children: [
                    providerRow,
                    SettingsReveal(visible: custom, child: baseUrlRow),
                    keyRow,
                    modelRow,
                    testRow,
                    _NoticeRow(message: l10n.lyricsAiTranslationNoticeShort),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: SettingsSectionHeader(
                  title: l10n.lyricsAiSectionTranslation,
                ),
              ),
              SliverToBoxAdapter(
                child: SettingsRevealGroup(
                  advanced: [
                    instructionRow,
                    saveToRow,
                    autoSaveRow,
                    downloadsRow,
                    clearRow,
                  ],
                  advancedLabels: [
                    l10n.lyricsAiSaveTo,
                    l10n.lyricsAiClearCache,
                  ],
                  children: [
                    LyricsTranslationPreview(
                      translated: settings.lyricsAutoTranslate,
                      romanized:
                          settings.lyricsRomanize && settings.lyricsAiRomanize,
                      synced: settings.lyricsAiWordSync,
                    ),
                    autoTranslateRow,
                    targetRow,
                    secondLanguageRow,
                    modeRow,
                    romanizeRow,
                  ],
                ),
              ),
            ] else ...[
              SliverToBoxAdapter(
                child: SettingsInfoCard(
                  icon: Icons.privacy_tip_outlined,
                  message: l10n.lyricsAiTranslationNotice,
                ),
              ),
              ...settingsSectionSlivers(
                title: l10n.lyricsAiSectionProvider,
                children: [
                  providerRow,
                  if (custom) baseUrlRow,
                  keyRow,
                  modelRow,
                  testRow,
                ],
              ),
              ...settingsSectionSlivers(
                title: l10n.lyricsAiSectionTranslation,
                children: [
                  targetRow,
                  secondLanguageRow,
                  modeRow,
                  instructionRow,
                  autoTranslateRow,
                  romanizeRow,
                  clearRow,
                ],
              ),
              ...settingsSectionSlivers(
                title: l10n.lyricsAiSectionFiles,
                children: [saveToRow, autoSaveRow, downloadsRow],
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  static String _keySuffix(String key) =>
      key.length > 8 ? key.substring(key.length - 4) : '••••';

  List<AppChoice<LyricsAiProvider>> _providerChoices(BuildContext context) {
    final l10n = context.l10n;
    return [
      for (final provider in LyricsAiProvider.values)
        AppChoice(
          provider,
          switch (provider) {
            LyricsAiProvider.openAi => Icons.chat_bubble_outline,
            LyricsAiProvider.openRouter => Icons.alt_route_outlined,
            LyricsAiProvider.aimlApi => Icons.hub_outlined,
            LyricsAiProvider.gemini => Icons.diamond_outlined,
            LyricsAiProvider.anthropic => Icons.psychology_outlined,
            LyricsAiProvider.custom => Icons.dns_outlined,
          },
          lyricsAiProviderName(l10n, provider),
          subtitle: provider == LyricsAiProvider.custom
              ? l10n.lyricsAiProviderCustomSubtitle
              : null,
        ),
    ];
  }

  Future<void> _editBaseUrl(String current) async {
    final l10n = context.l10n;
    final value = await _showTextSheet(
      context,
      title: l10n.lyricsAiBaseUrl,
      initial: current,
      hint: 'http://localhost:11434/v1',
      keyboardType: TextInputType.url,
      validate: (value) => value.isEmpty || isValidLyricsAiBaseUrl(value)
          ? null
          : l10n.lyricsAiBaseUrlInvalid,
    );
    if (value != null) {
      ref
          .read(settingsProvider.notifier)
          .setLyricsAiBaseUrl(
            value.isEmpty ? '' : normalizeLyricsAiBaseUrl(value),
          );
    }
  }

  Future<void> _editKey(LyricsAiProvider provider, String current) async {
    final l10n = context.l10n;
    final value = await _showTextSheet(
      context,
      title: l10n.lyricsAiApiKey,
      subtitle: l10n.lyricsAiApiKeyDescription(
        lyricsAiProviderName(l10n, provider),
      ),
      initial: current,
      secret: true,
      clearable: true,
    );
    if (value == null || !mounted) return;
    final store = ref.read(lyricsAiKeyStoreProvider);
    try {
      if (value.isEmpty) {
        await store.delete(provider.id);
      } else {
        await store.write(provider.id, value);
      }
    } catch (error) {
      if (!mounted) return;
      _showMessage(l10n.snackbarError(context.friendlyError(error)));
    }
    if (mounted) ref.invalidate(lyricsAiKeyProvider(provider.id));
  }

  Future<void> _editInstruction(String current) async {
    final l10n = context.l10n;
    final value = await _showTextSheet(
      context,
      title: l10n.lyricsAiInstruction,
      initial: current,
      hint: l10n.lyricsAiInstructionHint,
      multiline: true,
      clearable: true,
    );
    if (value != null) {
      ref.read(settingsProvider.notifier).setLyricsAiInstruction(value);
    }
  }

  Future<void> _editModel(LyricsAiProvider provider, String apiKey) async {
    final settings = ref.read(settingsProvider);
    final l10n = context.l10n;
    final loadBlocker =
        provider == LyricsAiProvider.custom &&
            !isValidLyricsAiBaseUrl(settings.lyricsAiBaseUrl)
        ? l10n.lyricsAiTestNeedsUrl
        : provider.requiresKey && apiKey.isEmpty
        ? l10n.lyricsAiTestNeedsKey
        : null;
    final value = await showAppScrollableBottomSheet<String>(
      context: context,
      title: l10n.lyricsAiModel,
      builder: (sheetContext, controller) => _ModelSheet(
        scrollController: controller,
        initial: settings.lyricsAiModel,
        defaultModel: provider.defaultModel,
        loadBlocker: loadBlocker,
        loadModels: loadBlocker != null
            ? null
            : () => ref
                  .read(lyricsTranslationProvider.notifier)
                  .listModels(lyricsAiConfigFor(settings, apiKey: apiKey)),
      ),
    );
    if (value != null) {
      ref.read(settingsProvider.notifier).setLyricsAiModel(value);
    }
  }

  Future<void> _testConnection(String apiKey) async {
    setState(() => _testing = true);
    final l10n = context.l10n;
    try {
      await ref
          .read(lyricsTranslationProvider.notifier)
          .testConnection(
            lyricsAiConfigFor(ref.read(settingsProvider), apiKey: apiKey),
          );
      _showMessage(l10n.lyricsAiTestSuccess);
    } on LyricsAiException catch (error) {
      _showMessage(lyricsAiErrorMessage(l10n, error.kind));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _clearCache() async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.lyricsAiClearCacheConfirm,
      message: l10n.lyricsAiClearCacheMessage,
      confirmLabel: l10n.dialogClear,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(lyricsTranslationProvider.notifier).clearCache();
    _showMessage(l10n.lyricsAiClearCacheDone);
    await _loadCachedCount();
  }
}

/// What happens to translated lyrics, as a quiet row in its group's fill.
class _NoticeRow extends StatelessWidget {
  const _NoticeRow({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.rowPaddingH,
        vertical: tokens.rowPaddingVCompact,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(Icons.privacy_tip_outlined, size: 24, color: color),
          SizedBox(width: tokens.rowIconGap),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// A sheet with one text field. Returns the trimmed text, an empty string
/// when cleared, or null when cancelled.
Future<String?> _showTextSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required String initial,
  String? hint,
  bool secret = false,
  bool multiline = false,
  bool clearable = false,
  TextInputType? keyboardType,
  String? Function(String value)? validate,
}) => showAppScrollableBottomSheet<String>(
  context: context,
  title: title,
  subtitle: subtitle,
  dialogSize: AppDialogSize.compact,
  builder: (sheetContext, scrollController) => _TextSheetBody(
    scrollController: scrollController,
    initial: initial,
    hint: hint,
    secret: secret,
    multiline: multiline,
    clearable: clearable,
    keyboardType: keyboardType,
    validate: validate,
  ),
);

class _TextSheetBody extends StatefulWidget {
  const _TextSheetBody({
    required this.scrollController,
    required this.initial,
    this.hint,
    this.secret = false,
    this.multiline = false,
    this.clearable = false,
    this.keyboardType,
    this.validate,
  });

  final ScrollController scrollController;
  final String initial;
  final String? hint;
  final bool secret;
  final bool multiline;
  final bool clearable;
  final TextInputType? keyboardType;
  final String? Function(String value)? validate;

  @override
  State<_TextSheetBody> createState() => _TextSheetBodyState();
}

class _TextSheetBodyState extends State<_TextSheetBody> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  /// The text the error is about; an edit or a paste answers it.
  String? _rejected;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_error != null && _controller.text != _rejected) {
        setState(() => _error = null);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    final error = widget.validate?.call(value);
    if (error != null) {
      _rejected = _controller.text;
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, value);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final paste = widget.secret
        ? IconButton(
            tooltip: l10n.actionPaste,
            icon: const AppIcon(Icons.content_paste_outlined),
            onPressed: _paste,
          )
        : null;
    final field = context.isMornye
        ? CupertinoTextField(
            controller: _controller,
            autofocus: true,
            obscureText: widget.secret,
            autocorrect: !widget.secret,
            enableSuggestions: !widget.secret,
            enableIMEPersonalizedLearning: !widget.secret,
            keyboardType: widget.multiline
                ? TextInputType.multiline
                : widget.keyboardType,
            maxLines: widget.multiline ? 4 : 1,
            maxLength: widget.multiline ? 500 : null,
            placeholder: widget.hint,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: MornyeTheme.controlFill(context),
              borderRadius: BorderRadius.circular(12),
            ),
            style: theme.textTheme.bodyLarge,
            suffix: paste,
            onSubmitted: widget.multiline ? null : (_) => _save(),
          )
        // A key keeps its dedicated field, as other credentials do.
        : widget.secret
        ? TextField(
            controller: _controller,
            autofocus: true,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            keyboardType: widget.keyboardType,
            decoration: InputDecoration(
              hintText: widget.hint,
              errorText: _error,
              suffixIcon: paste,
            ),
            onSubmitted: (_) => _save(),
          )
        : AppTextField(
            controller: _controller,
            autofocus: true,
            hint: widget.hint,
            errorText: _error,
            keyboardType: widget.multiline
                ? TextInputType.multiline
                : widget.keyboardType,
            textInputAction: widget.multiline ? null : TextInputAction.done,
            maxLines: widget.multiline ? 4 : 1,
            maxLength: widget.multiline ? 500 : null,
            onSubmitted: widget.multiline ? null : (_) => _save(),
          );
    final actions = [
      if (widget.clearable)
        AppDialogAction(
          isDestructive: true,
          onPressed: () => Navigator.pop(context, ''),
          child: Text(l10n.dialogClear),
        ),
      AppDialogAction(
        onPressed: () => Navigator.pop(context),
        child: Text(l10n.dialogCancel),
      ),
      AppDialogAction(
        filled: true,
        onPressed: _save,
        child: Text(l10n.dialogSave),
      ),
    ];
    return SingleChildScrollView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field,
          // Material fields show the error themselves.
          if (_error != null && context.isMornye)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, top: 6),
              child: Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: actions,
          ),
        ],
      ),
    );
  }
}

/// Model id entry with an optional list from the provider's catalog.
/// Returns the chosen id, an empty string for the default, or null.
class _ModelSheet extends StatefulWidget {
  const _ModelSheet({
    required this.scrollController,
    required this.initial,
    required this.defaultModel,
    required this.loadModels,
    this.loadBlocker,
  });

  final ScrollController scrollController;
  final String initial;
  final String? defaultModel;

  /// Null while the provider is missing its key or server.
  final Future<List<String>> Function()? loadModels;

  /// Why the model list can't load yet, shown under its greyed button.
  final String? loadBlocker;

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  late final _controller = TextEditingController(text: widget.initial);
  List<String>? _models;
  bool _loading = false;
  String? _message;

  /// Whether [_message] asks for a model ID; typing one answers it.
  bool _asksForModel = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_asksForModel && _controller.text.trim().isNotEmpty) {
        setState(() {
          _asksForModel = false;
          _message = null;
        });
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final load = widget.loadModels;
    if (load == null || _loading) return;
    setState(() {
      _loading = true;
      _asksForModel = false;
      _message = null;
    });
    final l10n = context.l10n;
    try {
      final models = await load();
      if (!mounted) return;
      setState(() {
        _models = models;
        if (models.isEmpty) _message = l10n.lyricsAiModelsEmpty;
      });
    } on LyricsAiException catch (error) {
      if (mounted) {
        setState(() => _message = lyricsAiErrorMessage(l10n, error.kind));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _save() {
    final value = _controller.text.trim();
    if (value.isEmpty && widget.defaultModel == null) {
      setState(() {
        _asksForModel = true;
        _message = context.l10n.lyricsAiModelNeeded;
      });
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final current = _controller.text.trim().isEmpty
        ? widget.defaultModel
        : _controller.text.trim();
    final actions = [
      if (widget.defaultModel != null)
        AppDialogAction(
          onPressed: () => Navigator.pop(context, ''),
          child: Text(l10n.lyricsAiModelUseDefault),
        ),
      AppDialogAction(
        onPressed: () => Navigator.pop(context),
        child: Text(l10n.dialogCancel),
      ),
      AppDialogAction(
        filled: true,
        onPressed: _save,
        child: Text(l10n.dialogSave),
      ),
    ];
    // Sized to its content, like the other settings sheets; a loaded
    // model list grows it up to the sheet's limit and scrolls.
    return SingleChildScrollView(
      controller: widget.scrollController,
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: context.isMornye
                ? CupertinoTextField(
                    controller: _controller,
                    autocorrect: false,
                    enableSuggestions: false,
                    placeholder: widget.defaultModel ?? l10n.lyricsAiModelHint,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: MornyeTheme.controlFill(context),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    style: theme.textTheme.bodyLarge,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                  )
                // Model ids keep keyboard correction off.
                : AppTextField(
                    controller: _controller,
                    autocorrect: false,
                    label: l10n.lyricsAiModelHint,
                    hint: widget.defaultModel,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ),
          if ((widget.loadModels != null || widget.loadBlocker != null) &&
              _models == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ExpressiveButton(
                  tonal: true,
                  onPressed: _loading || widget.loadModels == null
                      ? null
                      : _load,
                  icon: _loading
                      ? const AppLoadingIndicator(size: 18)
                      : const Icon(Icons.list_alt_outlined),
                  child: Text(l10n.lyricsAiModelLoad),
                ),
              ),
            ),
          if (widget.loadBlocker != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(
                widget.loadBlocker!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(
                _message!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (_models?.isNotEmpty ?? false)
            AppSheetOptions(
              children: [
                for (final model in _models!)
                  AppSheetOption.choice(
                    title: Text(model),
                    selected: model == current,
                    onTap: () => Navigator.pop(context, model),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
