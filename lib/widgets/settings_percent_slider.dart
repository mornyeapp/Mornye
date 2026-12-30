import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';

/// A slider row for a factor shown as a percentage, with a label at each
/// end and an explanation below. [onCommitted] runs when the slider is
/// released.
class SettingsPercentSlider extends StatefulWidget {
  const SettingsPercentSlider({
    super.key,
    required this.sliderKey,
    required this.title,
    required this.description,
    required this.lowLabel,
    required this.highLabel,
    required this.min,
    required this.max,
    required this.divisions,
    required this.saved,
    required this.onCommitted,
    this.enabled = true,
  });

  final Key sliderKey;
  final String title;
  final String description;
  final String lowLabel;
  final String highLabel;
  final double min;
  final double max;
  final int divisions;
  final double saved;
  final ValueChanged<double> onCommitted;

  /// False while another setting leaves the factor unused.
  final bool enabled;

  @override
  State<SettingsPercentSlider> createState() => _SettingsPercentSliderState();
}

class _SettingsPercentSliderState extends State<SettingsPercentSlider> {
  final _draft = ValueNotifier<double?>(null);

  @override
  void didUpdateWidget(SettingsPercentSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _draft.value = null;
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final format = NumberFormat.percentPattern(l10n.localeName);
    final enabled = widget.enabled;
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.rowPaddingH,
        vertical: tokens.rowPaddingV,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ValueListenableBuilder(
            valueListenable: _draft,
            builder: (_, draft, _) {
              final value = (draft ?? widget.saved).clamp(
                widget.min,
                widget.max,
              );
              final label = format.format(value);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SliderValueHeader(
                    title: widget.title,
                    value: label,
                    enabled: enabled,
                  ),
                  AppSlider(
                    key: widget.sliderKey,
                    value: value,
                    min: widget.min,
                    max: widget.max,
                    divisions: widget.divisions,
                    label: label,
                    semanticLabel: widget.title,
                    semanticFormatterCallback: format.format,
                    onChanged: enabled ? (value) => _draft.value = value : null,
                    onChangeEnd: enabled
                        ? (value) {
                            widget.onCommitted(value);
                            _draft.value = null;
                          }
                        : null,
                  ),
                ],
              );
            },
          ),
          DefaultTextStyle(
            style: theme.textTheme.bodySmall!.copyWith(
              color: enabled
                  ? theme.colorScheme.onSurfaceVariant
                  : theme.colorScheme.outline,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(widget.lowLabel)),
                SizedBox(width: tokens.gapMd),
                Expanded(
                  child: Text(widget.highLabel, textAlign: TextAlign.end),
                ),
              ],
            ),
          ),
          SizedBox(height: tokens.gapSm),
          Text(
            widget.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    return SettingsSearchTarget(
      label: widget.title,
      child: SliderHoldScope(child: content),
    );
  }
}
