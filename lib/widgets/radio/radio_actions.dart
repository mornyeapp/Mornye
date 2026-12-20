import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/settings_group.dart';

final _log = AppLogger('RadioView');

/// Adds the stations of a picked `.m3u`, `.m3u8` or `.pls` file to the
/// listener's stations and says how many were new.
Future<void> importRadioStations(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final files = ref.read(radioStationFilesProvider);
  final notifier = ref.read(radioProvider.notifier);
  void say(String text) {
    if (context.mounted) showAppSnackBar(context, content: Text(text));
  }

  final RadioPickedFile? picked;
  try {
    picked = await files.pick();
  } catch (error) {
    _log.w('Could not read a station list: $error');
    say(l10n.radioImportFailed);
    return;
  }
  if (picked == null) return;
  final stations = parseStationList(picked.text);
  if (stations.isEmpty) {
    say(l10n.radioImportNoStations);
    return;
  }
  try {
    say(l10n.radioImported(await notifier.importStations(stations)));
  } catch (error, stack) {
    _log.e('Could not save imported stations', error, stack);
    say(l10n.radioImportFailed);
  }
}

/// Writes the listener's stations as an M3U file they save or share.
Future<void> exportRadioStations(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  if (ref.read(radioProvider).favorites.isEmpty) {
    showAppSnackBar(context, content: Text(l10n.radioExportEmpty));
    return;
  }
  final files = ref.read(radioStationFilesProvider);
  final box = context.findRenderObject();
  final origin = box is RenderBox && box.hasSize
      ? AdaptiveUiScale.windowRectOf(context, box)
      : null;
  try {
    final text = await ref.read(radioProvider.notifier).exportFavoritesM3u();
    await files.export(text, origin: origin);
  } catch (error, stack) {
    _log.e('Could not export stations', error, stack);
    if (context.mounted) {
      showAppSnackBar(context, content: Text(l10n.radioExportFailed));
    }
  }
}

/// Picks the country whose popular stations are listed: a country code,
/// an empty code for worldwide, or null when the sheet is dismissed.
Future<String?> showRadioCountryPicker(
  BuildContext context, {
  required String selected,
}) => showAppScrollableBottomSheet<String>(
  context: context,
  title: context.l10n.radioChooseCountry,
  builder: (sheetContext, controller) =>
      _CountryPicker(selected: selected, controller: controller),
);

class _CountryPicker extends ConsumerStatefulWidget {
  const _CountryPicker({required this.selected, required this.controller});

  final String selected;
  final ScrollController controller;

  @override
  ConsumerState<_CountryPicker> createState() => _CountryPickerState();
}

class _CountryPickerState extends ConsumerState<_CountryPicker> {
  final _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final countries = ref.watch(radioCountriesProvider);
    final query = _filter.text.trim().toLowerCase();
    final list = [
      for (final country in countries.value ?? const <RadioCountry>[])
        if (query.isEmpty || country.name.toLowerCase().contains(query))
          country,
    ];
    final showWorldwide =
        query.isEmpty || l10n.radioWorldwide.toLowerCase().contains(query);
    final rows = [
      if (showWorldwide)
        (code: '', name: l10n.radioWorldwide, count: null as int?),
      for (final country in list)
        (code: country.code, name: country.name, count: country.stationCount),
    ];
    return CustomScrollView(
      controller: widget.controller,
      shrinkWrap: true,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.gapLg,
              tokens.gapSm,
              tokens.gapLg,
              tokens.gapSm,
            ),
            child: AppSearchField(
              controller: _filter,
              hintText: l10n.radioSearchCountries,
              clearTooltip: l10n.dialogClear,
              samplesBackdrop: false,
              compact: true,
              onChanged: (_) => setState(() {}),
              onClear: () => setState(_filter.clear),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            return ConnectedGroupRow(
              key: ValueKey('country:${row.code}'),
              index: index,
              count: rows.length,
              child: AppSheetOption.choice(
                title: Text(row.name),
                subtitle: row.count == null
                    ? null
                    : Text(l10n.radioStationCount(row.count!)),
                selected: row.code == widget.selected,
                onTap: () => Navigator.of(context).pop(row.code),
              ),
            );
          },
        ),
        if (countries.isLoading && !countries.hasValue)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(tokens.gapXl),
              child: const Center(child: AppLoadingIndicator()),
            ),
          )
        else if (countries.hasError && !countries.hasValue)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: tokens.gapLg),
              child: RadioDirectoryErrorView(
                error: countries.error,
                title: l10n.radioListLoadFailed,
                compact: true,
                onRetry: () => ref.invalidate(radioCountriesProvider),
              ),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: tokens.gapLg)),
      ],
    );
  }
}
