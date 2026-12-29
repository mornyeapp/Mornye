import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/radio/radio_actions.dart';
import 'package:mornye/widgets/radio/radio_services.dart';

/// The chosen country's name: the one last heard, or its code, until the
/// directory names it, null for worldwide.
final _radioCountryNameProvider = Provider.autoDispose<String?>((ref) {
  final code = ref.watch(radioPopularCountryCodeProvider);
  if (code.isEmpty) return null;
  final name = ref.watch(
    radioCountriesProvider.select((async) {
      for (final country in async.value ?? const <RadioCountry>[]) {
        if (country.code.toUpperCase() == code) return country.name;
      }
      return null;
    }),
  );
  final kept = PageChoices.radioCountryName(code);
  if (name == null) return kept ?? code;
  if (name != kept) PageChoices.setRadioCountryName(code, name);
  return name;
});

/// What the country button reads.
String radioCountryLabel(BuildContext context, WidgetRef ref) =>
    ref.watch(_radioCountryNameProvider) ?? context.l10n.radioWorldwide;

/// The heading over the chosen country's popular stations.
String radioPopularTitle(BuildContext context, WidgetRef ref) {
  final l10n = context.l10n;
  final code = ref.watch(radioPopularCountryCodeProvider);
  return code.isEmpty
      ? l10n.radioPopularWorldwide
      : code == ref.watch(radioListenerCountryProvider)
      ? l10n.radioPopularNearYou
      : l10n.radioPopularIn(radioCountryLabel(context, ref));
}

/// Asks for the country whose popular stations the page shows.
Future<void> chooseRadioCountry(BuildContext context, WidgetRef ref) async {
  final countries = ref.read(radioPopularCountryProvider.notifier);
  final chosen = await showRadioCountryPicker(
    context,
    selected: ref.read(radioPopularCountryCodeProvider),
  );
  if (chosen != null) countries.choose(chosen.toUpperCase());
}

/// The country before the genre pills in Material: an assist chip in the
/// unselected pills' quiet fill that opens the country picker.
class RadioCountryPill extends StatelessWidget {
  const RadioCountryPill({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Reduced motion takes the theme's still chip, as the genre pills do.
    if (!materialExpressiveEnabled(context)) {
      return ActionChip(
        avatar: AppIcon.adaptive(
          Icons.public,
          size: 18,
          color: colors.onSurfaceVariant,
        ),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 4),
            AppIcon.adaptive(
              Icons.expand_more,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
        onPressed: onPressed,
      );
    }
    return MaterialExpressiveScope(
      child: Builder(
        builder: (context) {
          final m3e = M3ETheme.of(context);
          return M3ETheme(
            data: m3e.copyWith(
              colorScheme: m3e.colorScheme.copyWith(
                surfaceContainerLow: colors.surfaceContainerLow,
                primary: colors.onSurfaceVariant,
              ),
              chipTheme: m3e.chipTheme.copyWith(
                cornerRadius: m3e.chipTheme.height / 2,
                elevatedElevation: 0,
              ),
            ),
            child: M3EChip(
              label: label,
              leading: const AppIcon.adaptive(Icons.public, size: 18),
              trailing: const AppIcon.adaptive(Icons.expand_more, size: 18),
              elevated: true,
              onPressed: onPressed,
            ),
          );
        },
      ),
    );
  }
}
