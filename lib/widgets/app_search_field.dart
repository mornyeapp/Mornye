import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';

/// The standard search field used by top-level app surfaces.
///
/// Keeping the decoration here prevents Settings, Store, and future search
/// surfaces from drifting into slightly different shapes and colors.
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.clearTooltip,
    this.onChanged,
    required this.onClear,
    this.onSubmitted,
    this.prefixIcon,
    this.suffixIcon,
    this.focusNode,
    this.autofocus = false,
    this.samplesBackdrop = true,
    this.compact = false,
    this.besideToolbar = false,
  });

  /// The height of a [compact] Mornye desktop toolbar field.
  static const compactHeight = 36.0;

  /// The height of a Mornye toolbar's glass buttons.
  static const toolbarHeight = 44.0;

  final TextEditingController controller;
  final String hintText;
  final String clearTooltip;
  final ValueChanged<String>? onChanged;
  final VoidCallback onClear;
  final ValueChanged<String>? onSubmitted;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final FocusNode? focusNode;
  final bool autofocus;

  /// See [MornyeGlass.samplesBackdrop]: false where the field scrolls over
  /// the plain page background.
  final bool samplesBackdrop;

  /// A pointer-sized field for a desktop toolbar.
  final bool compact;

  /// The field shares its row with a toolbar's glass buttons: in Mornye it
  /// is as tall as they are ([toolbarHeight]). Material keeps its height.
  final bool besideToolbar;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final level = !compact && mornye && besideToolbar;
    final fixed = compact || level;
    final height = MediaQuery.textScalerOf(
      context,
    ).scale(compact ? compactHeight : toolbarHeight);
    final glassRadius = fixed ? height / 2 : 28.0;
    final radius = BorderRadius.circular(
      mornye ? glassRadius : context.tokens.radiusSheet,
    );

    final field = ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        textInputAction: TextInputAction.search,
        style: compact
            ? Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14)
            : null,
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: compact
              ? Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  color: colorScheme.onSurfaceVariant,
                )
              : null,
          isDense: fixed,
          // The default 48pt icon slot would make the field taller.
          prefixIconConstraints: compact
              ? BoxConstraints.tightFor(height: height)
              : level
              ? BoxConstraints.tightFor(width: 48, height: height)
              : null,
          suffixIconConstraints: compact
              ? BoxConstraints.tightFor(height: height)
              : level
              ? BoxConstraints.tightFor(width: 48, height: height)
              : null,
          prefixIcon:
              prefixIcon ??
              AppIcon(mornye ? CupertinoIcons.search : Icons.search),
          suffixIcon:
              suffixIcon ??
              (value.text.isEmpty
                  ? null
                  : AppIconButton(
                      tooltip: clearTooltip,
                      icon: AppIcon(
                        mornye
                            ? CupertinoIcons.clear_circled_solid
                            : Icons.clear,
                      ),
                      onPressed: () {
                        controller.clear();
                        onClear();
                      },
                    )),
          // Expressive search bar: an outline-free tonal pill. Focus keeps a
          // visible 2dp ring.
          border: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: mornye
                ? BorderSide.none
                : BorderSide(color: colorScheme.primary, width: 2),
          ),
          filled: true,
          fillColor: mornye
              ? Colors.transparent
              : colorScheme.surfaceContainerHigh,
          contentPadding: compact
              ? const EdgeInsets.symmetric(horizontal: 8, vertical: 8)
              : level
              ? const EdgeInsets.symmetric(horizontal: 20, vertical: 11)
              : const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        ),
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
      ),
    );
    if (!mornye) return field;
    return Consumer(
      builder: (context, ref, child) => MornyeGlass.navigation(
        radius: glassRadius,
        blurEnabled: ref.watch(mornyeBlurEnabledProvider),
        samplesBackdrop: samplesBackdrop,
        child: child!,
      ),
      child: fixed ? SizedBox(height: height, child: field) : field,
    );
  }
}
