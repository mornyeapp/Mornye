import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/smart_playlist.dart';
import 'package:mornye/providers/smart_playlist_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/smart_playlist_labels.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/smart_rule_sheet.dart';

final _log = AppLogger('SmartPlaylistEditor');

/// Opens the editor for a new smart playlist, or for [playlist], and says
/// so once one is saved.
Future<SmartPlaylist?> openSmartPlaylistEditor(
  BuildContext context, {
  SmartPlaylist? playlist,
}) async {
  final saved = await pushPage<SmartPlaylist>(
    context,
    (_) => SmartPlaylistEditorScreen(playlist: playlist),
  );
  if (saved != null && context.mounted) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.smartPlaylistSaved(saved.name)),
    );
  }
  return saved;
}

/// Names a smart playlist and sets its rules: which songs it takes, whether
/// they must match every rule or any one, and how many match now. Pops with
/// the saved [SmartPlaylist].
class SmartPlaylistEditorScreen extends ConsumerStatefulWidget {
  const SmartPlaylistEditorScreen({super.key, this.playlist});

  /// The saved playlist to edit. Null starts a new one.
  final SmartPlaylist? playlist;

  /// How long the rules rest before their songs are counted.
  static const previewDelay = Duration(milliseconds: 350);

  @override
  ConsumerState<SmartPlaylistEditorScreen> createState() =>
      _SmartPlaylistEditorScreenState();
}

class _SmartPlaylistEditorScreenState
    extends ConsumerState<SmartPlaylistEditorScreen> {
  late final _name = TextEditingController(text: widget.playlist?.name ?? '');
  late SmartRuleMatch _match =
      widget.playlist?.rules.match ?? SmartRuleMatch.all;
  late final List<SmartRule> _rules = [...?widget.playlist?.rules.rules];
  late SmartPlaylistRules _previewed = _current;
  Timer? _previewTimer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(_onNameChanged);
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _onNameChanged() => setState(() {});

  SmartPlaylistRules get _current =>
      SmartPlaylistRules(match: _match, rules: List.unmodifiable(_rules));

  bool get _hasChanges =>
      _name.text.trim() != (widget.playlist?.name ?? '').trim() ||
      _current != (widget.playlist?.rules ?? const SmartPlaylistRules());

  /// Applies [change] and counts again once the rules have rested.
  void _setRules(VoidCallback change) {
    setState(change);
    _previewTimer?.cancel();
    _previewTimer = Timer(SmartPlaylistEditorScreen.previewDelay, () {
      if (mounted) setState(() => _previewed = _current);
    });
  }

  Future<void> _close() async {
    if (_busy) return;
    if (_hasChanges && !await showDiscardChangesDialog(context)) return;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _editRule(List<SmartRuleField> fields, [int? index]) async {
    final rule = await showSmartRuleSheet(
      context,
      fields: fields,
      rule: index == null ? null : _rules[index],
    );
    if (rule == null || !mounted) return;
    _setRules(() {
      if (index == null) {
        _rules.add(rule);
      } else if (index < _rules.length) {
        _rules[index] = rule;
      }
    });
  }

  Future<void> _save() async {
    final backend = ref.read(smartPlaylistBackendProvider);
    if (backend == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final rules = _current;
    setState(() => _busy = true);
    try {
      final issues = await backend.validate(rules);
      if (!mounted) return;
      if (issues.isNotEmpty) {
        // Mark the rules now rather than after the preview's pause.
        _previewTimer?.cancel();
        setState(() => _previewed = rules);
        return;
      }
      final saved = await backend.save(
        SmartPlaylist(
          id: widget.playlist?.id ?? '',
          name: _name.text.trim(),
          rules: rules,
        ),
      );
      ref.invalidate(smartPlaylistsProvider);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (error, stack) {
      _log.e('Failed to save smart playlist', error, stack);
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.smartPlaylistSaveFailed),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final inset = wideListInset(context);
    final loadedFields = ref.watch(smartPlaylistFieldsProvider);
    final fields = editableSmartRuleFields(
      l10n,
      loadedFields.value ?? const [],
    );
    // Marks belong to the rules that were checked, not to a list that has
    // changed since.
    final resting = _previewed == _current;
    final preview = ref.watch(smartPlaylistPreviewProvider(_previewed));
    final issues = {
      if (resting)
        for (final issue in preview.value?.issues ?? const <SmartRuleIssue>[])
          issue.rule: issue,
    };
    final canEdit = fields.isNotEmpty && !_busy;
    final canSave =
        !_busy &&
        _name.text.trim().isNotEmpty &&
        _rules.isNotEmpty &&
        issues.isEmpty;

    return MornyeSettingsTheme(
      child: PopScope(
        canPop: !_busy && !_hasChanges,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_close());
        },
        child: Scaffold(
          body: CustomScrollView(
            slivers: [
              AppSliverHeader.page(
                title: widget.playlist == null
                    ? l10n.smartPlaylistNewTitle
                    : l10n.smartPlaylistEditTitle,
                onBack: _close,
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(24 + inset, 16, 24 + inset, 32),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsGroup(
                        margin: EdgeInsets.zero,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: TextField(
                              key: const ValueKey('smart-playlist-name'),
                              controller: _name,
                              enabled: !_busy,
                              maxLength: 80,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.done,
                              decoration: InputDecoration(
                                labelText: l10n.collectionPlaylistNameHint,
                                filled: false,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                                counterText: '',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(
                        l10n.smartPlaylistRules,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (loadedFields.hasError)
                        ErrorCard(
                          inline: true,
                          error: l10n.smartPlaylistFieldsFailed,
                          colorScheme: scheme,
                          onRetry: () =>
                              ref.invalidate(smartPlaylistFieldsProvider),
                        ),
                      // One rule has nothing to be combined with.
                      if (_rules.length > 1) ...[
                        SettingsSegmentedChoice<SmartRuleMatch>(
                          semanticLabel: l10n.smartPlaylistMatchLabel,
                          enabled: !_busy,
                          selected: _match,
                          options: [
                            SettingsSegmentOption(
                              value: SmartRuleMatch.all,
                              label: l10n.smartPlaylistMatchAll,
                            ),
                            SettingsSegmentOption(
                              value: SmartRuleMatch.any,
                              label: l10n.smartPlaylistMatchAny,
                            ),
                          ],
                          onChanged: (match) => _setRules(() => _match = match),
                        ),
                        const SizedBox(height: 12),
                      ],
                      SettingsGroup(
                        margin: EdgeInsets.zero,
                        children: [
                          for (final (index, rule) in _rules.indexed)
                            SettingsItem(
                              key: ValueKey('smart-rule-$index'),
                              title: smartRuleSentence(l10n, rule),
                              titleColor: issues.containsKey(index)
                                  ? scheme.error
                                  : null,
                              subtitle: switch (issues[index]) {
                                final issue? => smartRuleIssueLabel(
                                  l10n,
                                  issue,
                                ),
                                null => null,
                              },
                              trailing: AppIconButton(
                                icon: const AppIcon.adaptive(Icons.close),
                                tooltip: l10n.smartPlaylistRemoveRule,
                                onPressed: _busy
                                    ? null
                                    : () => _setRules(
                                        () => _rules.removeAt(index),
                                      ),
                              ),
                              onTap: canEdit
                                  ? () => _editRule(fields, index)
                                  : null,
                            ),
                          SettingsDimmed(
                            enabled: canEdit,
                            child: SettingsItem(
                              key: const ValueKey('smart-rule-add'),
                              icon: Icons.add,
                              showIconInMornye: true,
                              title: l10n.smartPlaylistAddRule,
                              trailing: const SizedBox.shrink(),
                              onTap: canEdit ? () => _editRule(fields) : null,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _MatchCount(
                        hasRules: _rules.isNotEmpty,
                        counting: !resting || preview.isLoading,
                        preview: preview,
                      ),
                      const SizedBox(height: 24),
                      AppActionButton(
                        onPressed: canSave ? _save : null,
                        icon: _busy
                            ? const AppLoadingIndicator(
                                size: 20,
                                strokeWidth: 2,
                              )
                            : const AppIcon.adaptive(Icons.check),
                        label: Text(
                          widget.playlist == null
                              ? l10n.actionCreate
                              : l10n.dialogSave,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }
}

/// How many songs the rules match, or why that is not known.
class _MatchCount extends StatelessWidget {
  const _MatchCount({
    required this.hasRules,
    required this.counting,
    required this.preview,
  });

  final bool hasRules;
  final bool counting;
  final AsyncValue<SmartPlaylistPreview> preview;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final busy = hasRules && counting;
    final text = switch (preview) {
      _ when !hasRules => l10n.smartPlaylistNoRules,
      _ when counting => l10n.smartPlaylistCounting,
      AsyncValue(hasError: true) => l10n.smartPlaylistPreviewFailed,
      AsyncValue(value: (:final int count, issues: _)) =>
        l10n.smartPlaylistMatches(count),
      _ => l10n.smartPlaylistPreviewIssues,
    };
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          SizedBox.square(
            dimension: 20,
            child: busy
                ? const AppLoadingIndicator(size: 16, strokeWidth: 2)
                : AppIcon.adaptive(
                    Icons.queue_music_outlined,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
