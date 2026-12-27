import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopHairline, DesktopTextAction;
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/metadata_candidate_tile.dart';
import 'package:mornye/widgets/metadata_editor_fields.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;

/// Lets a person pick the online result a song is updated from. Results that
/// fit come first; the rest stay folded under Other results, since a search
/// for a common title also returns other songs. Asked by a page of a sheet it
/// is the next one.
Future<Map<String, dynamic>?> showReEnrichCandidateSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> candidates,
  required String title,
  String? subtitle,
  required String Function(String providerId) providerName,
}) => SheetFlow.choose<Map<String, dynamic>>(
  context,
  (_) => reEnrichCandidatePage(
    candidates: candidates,
    title: title,
    subtitle: subtitle,
    providerName: providerName,
  ),
  otherwise: () => showAppBottomSheet<Map<String, dynamic>>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    title: title,
    subtitle: subtitle,
    maxHeightFactor: 0.82,
    builder: (_) =>
        _candidateList(candidates: candidates, providerName: providerName),
  ),
);

/// [showReEnrichCandidateSheet] as a step of a [SheetFlow].
Widget reEnrichCandidatePage({
  required List<Map<String, dynamic>> candidates,
  required String title,
  String? subtitle,
  required String Function(String providerId) providerName,
}) => AppBottomSheet(
  title: title,
  subtitle: subtitle,
  maxHeightFactor: 0.82,
  child: _candidateList(candidates: candidates, providerName: providerName),
);

Widget _candidateList({
  required List<Map<String, dynamic>> candidates,
  required String Function(String providerId) providerName,
}) => Builder(
  builder: (context) => _CandidateList(
    candidates: candidates,
    providerName: providerName,
    onPick: (candidate) => SheetFlow.answer(context, candidate),
  ),
);

/// Names a result's source by its extension's display name. Built-in
/// catalogs are not extensions and show their id, capitalized.
String Function(String providerId) reEnrichProviderNames(
  ExtensionState extensions,
) => (providerId) {
  final name = extensions.extensions
      .where((extension) => extension.id == providerId)
      .firstOrNull
      ?.displayName;
  if (name != null && name.trim().isNotEmpty) return name;
  if (providerId.isEmpty) return providerId;
  return providerId[0].toUpperCase() + providerId.substring(1);
};

/// The line naming where [candidate] comes from and how well it fits.
String reEnrichCandidateSource(
  BuildContext context,
  Map<String, dynamic> candidate,
  String Function(String providerId) providerName,
) {
  final provider = candidate['provider_id']?.toString().trim() ?? '';
  final match = switch (reEnrichCandidateMatch(candidate)) {
    ReEnrichMatch.exact => context.l10n.reEnrichMatchExact,
    ReEnrichMatch.strong => context.l10n.reEnrichMatchStrong,
    ReEnrichMatch.weak => context.l10n.reEnrichMatchWeak,
    ReEnrichMatch.other || ReEnrichMatch.none => '',
  };
  return [
    if (provider.isNotEmpty) providerName(provider),
    match,
  ].where((part) => part.isNotEmpty).join(' · ');
}

class _CandidateList extends StatefulWidget {
  final List<Map<String, dynamic>> candidates;
  final String Function(String providerId) providerName;
  final ValueChanged<Map<String, dynamic>> onPick;

  const _CandidateList({
    required this.candidates,
    required this.providerName,
    required this.onPick,
  });

  @override
  State<_CandidateList> createState() => _CandidateListState();
}

class _CandidateListState extends State<_CandidateList> {
  late final List<Map<String, dynamic>> _likely = [
    for (final candidate in widget.candidates)
      if (reEnrichCandidateMatch(candidate).likely) candidate,
  ];
  late final List<Map<String, dynamic>> _others = [
    for (final candidate in widget.candidates)
      if (!reEnrichCandidateMatch(candidate).likely) candidate,
  ];
  late bool _showOthers = _likely.isEmpty;

  List<Widget> _rows(List<Map<String, dynamic>> candidates) {
    final mornye = context.isMornye;
    return [
      for (var index = 0; index < candidates.length; index++) ...[
        // Material groups set rows apart with gaps, Mornye with hairlines.
        if (mornye && index > 0)
          Divider(
            height: 1,
            indent: 88,
            endIndent: 16,
            color: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
        MetadataCandidateTile(
          candidate: candidates[index],
          source: reEnrichCandidateSource(
            context,
            candidates[index],
            widget.providerName,
          ),
          onTap: () => widget.onPick(candidates[index]),
        ),
      ],
    ];
  }

  /// The list on a computer panel: 13 pt headings over plain rows set apart
  /// by hairlines past their covers, and Cancel at the bottom end.
  Widget _desktop(BuildContext context) {
    final l10n = context.l10n;
    final gutter = context.tokens.gapXl;
    List<Widget> rows(List<Map<String, dynamic>> candidates) => [
      for (var index = 0; index < candidates.length; index++) ...[
        if (index > 0) const DesktopHairline(indent: _desktopTextStart),
        MetadataCandidateTile(
          candidate: candidates[index],
          source: reEnrichCandidateSource(
            context,
            candidates[index],
            widget.providerName,
          ),
          onTap: () => widget.onPick(candidates[index]),
        ),
      ],
    ];
    return Column(
      key: const ValueKey('re-enrich-candidates-desktop'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.symmetric(horizontal: gutter),
            children: [
              if (_likely.isNotEmpty) ...[
                DesktopSheetHeading(l10n.reEnrichBestMatches, top: 4),
                ...rows(_likely),
              ],
              if (_others.isNotEmpty) ...[
                DesktopSheetHeading(
                  _likely.isEmpty
                      ? l10n.reEnrichNoCloseMatch
                      : l10n.reEnrichOtherResults,
                  top: _likely.isEmpty ? 4 : 18,
                ),
                if (_showOthers)
                  ...rows(_others)
                else
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DesktopTextAction(
                      label: l10n.reEnrichShowOtherResults(_others.length),
                      onPressed: () => setState(() => _showOthers = true),
                    ),
                  ),
              ],
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: l10n.dialogCancel,
                onPressed: () => Navigator.maybePop(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Where a row's title starts, past its 48 pt cover.
  static const double _desktopTextStart = 48 + 12;

  /// The list in the refreshed Material look: every row a sheet option whose
  /// box gives, and the other results unfolding in place as the sheet takes
  /// their height, not in one frame.
  Widget _refreshed(BuildContext context) {
    final l10n = context.l10n;
    final others = _showOthers
        ? MetadataEditorOptions(children: _rows(_others))
        : MetadataEditorOptions(
            children: [
              AppSheetOption(
                leading: const Icon(Icons.expand_more),
                title: Text(l10n.reEnrichShowOtherResults(_others.length)),
                onTap: () => setState(() => _showOthers = true),
              ),
            ],
          );
    final swap = StepSwap(value: _showOthers, step: 0, child: others);
    final size = AppMotion.surface(context);
    return ListView(
      // The sheet is as tall as its results, up to its cap.
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (_likely.isNotEmpty) ...[
          SettingsSectionHeader(title: l10n.reEnrichBestMatches),
          MetadataEditorOptions(children: _rows(_likely)),
        ],
        if (_others.isNotEmpty) ...[
          SettingsSectionHeader(
            title: _likely.isEmpty
                ? l10n.reEnrichNoCloseMatch
                : l10n.reEnrichOtherResults,
          ),
          if (size.duration == Duration.zero)
            swap
          else
            AnimatedSize(
              duration: size.duration,
              curve: size.curve,
              alignment: Alignment.topCenter,
              child: swap,
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (context.isMornye && isDesktopPlatform) return _desktop(context);
    if (materialRefreshedLayout(context)) return _refreshed(context);
    return ListView(
      // The sheet is as tall as its results, up to its cap.
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (_likely.isNotEmpty) ...[
          SettingsSectionHeader(title: l10n.reEnrichBestMatches),
          MetadataEditorOptions(children: _rows(_likely)),
        ],
        if (_others.isNotEmpty) ...[
          SettingsSectionHeader(
            title: _likely.isEmpty
                ? l10n.reEnrichNoCloseMatch
                : l10n.reEnrichOtherResults,
          ),
          if (_showOthers)
            MetadataEditorOptions(children: _rows(_others))
          else
            MetadataEditorOptions(
              children: [
                ListTile(
                  leading: const AppIcon.adaptive(Icons.expand_more),
                  title: Text(l10n.reEnrichShowOtherResults(_others.length)),
                  onTap: () => setState(() => _showOthers = true),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
