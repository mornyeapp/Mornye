import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/headphone_correction.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/screens/equalizer/equalizer_line.dart';
import 'package:mornye/screens/equalizer/sound_shape.dart';
import 'package:mornye/services/headphones/autoeq_directory.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:url_launcher/url_launcher.dart';

final autoEqDirectoryProvider = Provider<AutoEqDirectory>(
  (ref) => AutoEqDirectory.instance,
);

/// The curve a pair of headphones has by itself: what its correction takes
/// away, the other way round.
Float64List headphoneCurve(List<EqualizerFilter> correction) =>
    Float64List.fromList([
      for (final gain in EqualizerSettings.sampleFilters(
        correction,
        SoundAxis.frequencies,
      ))
        -gain,
    ]);

/// Lets the listener pick their headphones, so the equalizer evens them out.
/// Completes with the pair picked from the list, or null.
Future<HeadphoneCorrection?> showHeadphonesSheet(BuildContext context) =>
    showAppBottomSheet<HeadphoneCorrection>(
      context: context,
      useRootNavigator: true,
      title: context.l10n.headphonesTitle,
      maxHeightFactor: .9,
      builder: (_) => const _HeadphonesSheet(),
    );

class _HeadphonesSheet extends ConsumerStatefulWidget {
  const _HeadphonesSheet();

  @override
  ConsumerState<_HeadphonesSheet> createState() => _HeadphonesSheetState();
}

class _HeadphonesSheetState extends ConsumerState<_HeadphonesSheet> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  HeadphoneIndex? _index;
  List<HeadphoneModel> _found = const [];
  AutoEqFailure? _failure;

  /// The profile being fetched.
  String? _fetching;

  /// Set once a pair was picked: the sheet leaves as it looked.
  (HeadphoneCorrection?, LyricsOutput?)? _left;

  AutoEqDirectory get _directory => ref.read(autoEqDirectoryProvider);

  @override
  void initState() {
    super.initState();
    _take(_directory.loaded);
    if (_index == null) unawaited(_load());
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _take(HeadphoneIndex? index) {
    _index = index;
    _found = index?.search(_query.text) ?? const [];
  }

  Future<void> _load() async {
    try {
      final index = await _directory.index();
      if (mounted) setState(() => _take(index));
    } on AutoEqException catch (error) {
      if (mounted) setState(() => _failure = error.failure);
    }
  }

  void _retry() {
    setState(() => _failure = null);
    unawaited(_load());
  }

  void _search(String query) {
    setState(() => _found = _index?.search(query) ?? const []);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _clear() {
    _query.clear();
    _search('');
  }

  /// Fetches [profile] and plays it. A pair from the list ends the sheet;
  /// another measurement of the same pair keeps it open.
  Future<void> _choose(
    HeadphoneModel model,
    HeadphoneProfile profile, {
    bool closes = true,
  }) async {
    if (_fetching != null) return;
    setState(() {
      _fetching = profile.path;
      _failure = null;
    });
    try {
      final correction = await _directory.correction(model, profile);
      if (!mounted) return;
      if (closes) {
        final state = ref.read(equalizerProvider);
        setState(() => _left = (state.correction, state.output));
      }
      ref.read(equalizerProvider.notifier).setHeadphones(correction);
      if (closes) return Navigator.pop(context, correction);
    } on AutoEqException catch (error) {
      if (mounted) setState(() => _failure = error.failure);
    } finally {
      if (mounted && _left == null) setState(() => _fetching = null);
    }
  }

  Future<void> _credit() async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(AutoEqDirectory.siteUrl),
        mode: LaunchMode.inAppBrowserView,
      );
    } on Object {
      // Reported below.
    }
    if (!opened && mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.announcementUnableToOpenLink),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = ref.watch(
      equalizerProvider.select((state) => (state.correction, state.output)),
    );
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
    return AnimatedSwitcher(
      duration: fade.duration,
      switchInCurve: fade.curve,
      switchOutCurve: fade.leaving,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(
        key: ValueKey(_index == null),
        child: _content(context, _left ?? shown),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    (HeadphoneCorrection?, LyricsOutput?) shown,
  ) {
    final (correction, output) = shown;
    final l10n = context.l10n;
    final index = _index;
    final failure = _failure;
    final searching = _query.text.trim().isNotEmpty;
    final height = math.min(620.0, MediaQuery.sizeOf(context).height * .74);
    final credit = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Center(
        child: ExpressiveButton(
          text: true,
          onPressed: _credit,
          icon: const AppIcon(Icons.open_in_new, size: 18),
          child: Text(l10n.headphonesData),
        ),
      ),
    );
    final note = failure == null
        ? null
        : SettingsInfoCard(
            message: failure == AutoEqFailure.offline
                ? l10n.headphonesOffline
                : l10n.headphonesUnavailable,
            icon: Icons.error_outline,
            tone: SettingsInfoTone.error,
            action: index == null
                ? ExpressiveButton(
                    tonal: true,
                    onPressed: _retry,
                    child: Text(l10n.dialogRetry),
                  )
                : null,
          );
    final chosen = correction == null || searching
        ? null
        : _ChosenPair(
            correction: correction,
            model: index?.models
                .where((model) => model.name == correction.model)
                .firstOrNull,
            fetching: _fetching,
            onSource: (model, profile) =>
                _choose(model, profile, closes: false),
          );
    if (index == null) {
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?chosen,
            note ??
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 56),
                  child: Center(child: AppLoadingIndicator(size: 48)),
                ),
            credit,
          ],
        ),
      );
    }
    final connected =
        correction != null || searching || output == null || output.builtIn
        ? null
        : index.matching(output.name);
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: AppSearchField(
              controller: _query,
              hintText: l10n.headphonesSearch,
              clearTooltip: l10n.dialogClear,
              samplesBackdrop: false,
              autofocus: isDesktopPlatform,
              onChanged: _search,
              onClear: _clear,
            ),
          ),
          Expanded(
            child: CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (note != null) SliverToBoxAdapter(child: note),
                if (chosen != null) SliverToBoxAdapter(child: chosen),
                if (connected != null) ...[
                  SliverToBoxAdapter(
                    child: SettingsSectionHeader(
                      title: l10n.headphonesConnected,
                    ),
                  ),
                  _models([connected]),
                ],
                if (_found.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(32, 40, 32, 40),
                      child: Text(
                        l10n.headphonesNone(_query.text.trim()),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: SettingsSectionHeader(
                      title: searching
                          ? l10n.headphonesFound(_found.length)
                          : correction == null
                          ? l10n.headphonesAll
                          : l10n.headphonesAnother,
                    ),
                  ),
                  _models(_found),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
              ],
            ),
          ),
          credit,
        ],
      ),
    );
  }

  Widget _models(List<HeadphoneModel> models) => SliverSettingsGroup(
    margin: EdgeInsets.symmetric(
      horizontal: settingsHorizontalInset(context, 0),
      vertical: 4,
    ),
    itemCount: models.length,
    itemBuilder: (context, i) {
      final model = models[i];
      final [first, ...others] = model.profiles;
      return SettingsItem(
        key: ValueKey(model.plain),
        title: model.name,
        subtitle: others.isEmpty
            ? context.l10n.headphonesMeasuredByOne(first.source)
            : context.l10n.headphonesMeasuredByMore(
                first.source,
                others.length,
              ),
        showChevron: false,
        showDivider: i < models.length - 1,
        busy: _fetching == first.path,
        onTap: () => _choose(model, first),
      );
    },
  );
}

/// The pair that is evened out now: on or off, by whose measurement, or no
/// longer.
class _ChosenPair extends ConsumerWidget {
  const _ChosenPair({
    required this.correction,
    required this.model,
    required this.fetching,
    required this.onSource,
  });

  final HeadphoneCorrection correction;

  /// Its entry in the list, once that is there.
  final HeadphoneModel? model;
  final String? fetching;
  final void Function(HeadphoneModel model, HeadphoneProfile profile) onSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final notifier = ref.read(equalizerProvider.notifier);
    final on = correction.enabled;
    final sources = model?.profiles ?? const <HeadphoneProfile>[];
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return SettingsGroup(
      connected: true,
      children: [
        MergeSemantics(
          child: InkWell(
            onTap: () => notifier.setHeadphonesEnabled(!on),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                12,
                12,
                tokens.rowPaddingH,
                12,
              ),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(tokens.radiusControl),
                      child: ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: SizedBox.square(
                          dimension: 52,
                          child: SoundPicture(
                            curve: headphoneCurve(correction.filters),
                            color: on ? colors.primary : colors.outline,
                            level: .55,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          correction.model,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          on ? l10n.headphonesEvened : l10n.audioInfoOff,
                          style: quiet,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AppSwitch(
                    value: on,
                    onChanged: notifier.setHeadphonesEnabled,
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.rowPaddingH,
            12,
            tokens.rowPaddingH,
            14,
          ),
          child: SizedBox(
            width: double.infinity,
            child: sources.length < 2
                ? Text(l10n.headphonesMeasuredByOne(correction.source))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Text(l10n.headphonesMeasuredBy, style: quiet),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final profile in sources)
                            AppChoiceChip(
                              singleChoice: true,
                              label: Text(profile.source),
                              selected:
                                  profile.path == (fetching ?? correction.path),
                              onSelected: (_) {
                                if (profile.path != correction.path) {
                                  onSource(model!, profile);
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
        SettingsItem(
          icon: context.isMornye ? null : Icons.close,
          iconColor: colors.error,
          title: l10n.dialogRemove,
          titleColor: colors.error,
          showChevron: false,
          showDivider: false,
          onTap: () => notifier.setHeadphones(null),
        ),
      ],
    );
  }
}
