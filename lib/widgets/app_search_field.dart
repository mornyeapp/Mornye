import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show DesktopNoWindowDrag, desktopWindowActive;
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_form.dart';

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

  /// The height of a [compact] field in the desktop Settings form, where
  /// the other controls are 22 pt.
  static const formHeight = 22.0;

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
    // A Mornye phone's fields are the reference app's 44 pt everywhere.
    final level = !compact && mornye && (besideToolbar || !isDesktopPlatform);
    final fixed = compact || level;
    final form = compact && mornye && MornyeSettingsForm.of(context);
    // A Mornye toolbar field's placeholder and glass, which render as the
    // reference's #afafaf and #b8b8b8 in a dark window.
    final toolbar = compact && mornye && !form;
    final darkToolbar = toolbar && colorScheme.brightness == Brightness.dark;
    final hintColor = darkToolbar
        ? const Color(0xff9e9e9e)
        : colorScheme.onSurfaceVariant;
    final glassColor = darkToolbar
        ? const Color(0xffa9a9a9)
        : colorScheme.onSurfaceVariant;
    final height = MediaQuery.textScalerOf(
      context,
    ).scale(form ? formHeight : (compact ? compactHeight : toolbarHeight));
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
            ? Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontSize: mornye ? 13 : 14)
            : null,
        decoration: InputDecoration(
          hintText: hintText,
          // A Mornye toolbar sets its placeholder in semibold, as the
          // reference's toolbar fields.
          hintStyle: compact
              ? Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontSize: mornye ? 13 : 14,
                  fontWeight: toolbar ? FontWeight.w600 : null,
                  color: hintColor,
                )
              : null,
          isDense: fixed,
          // The default 48pt icon slot would make the field taller. A
          // caller's own icon or row of actions keeps its width.
          prefixIconConstraints: compact
              ? BoxConstraints.tightFor(height: height)
              : level
              ? BoxConstraints.tightFor(
                  width: prefixIcon == null ? 48 : null,
                  height: height,
                )
              : null,
          suffixIconConstraints: compact
              ? BoxConstraints.tightFor(height: height)
              : level
              ? BoxConstraints.tightFor(
                  width: suffixIcon == null ? 48 : null,
                  height: height,
                )
              : null,
          prefixIcon:
              prefixIcon ??
              (compact && mornye
                  ? Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: form ? 7 : 10,
                        end: 3,
                      ),
                      child: AppIcon(
                        CupertinoIcons.search,
                        size: form ? 12 : 15.5,
                        color: form ? null : glassColor,
                      ),
                    )
                  : AppIcon(mornye ? CupertinoIcons.search : Icons.search)),
          suffixIcon:
              suffixIcon ??
              (value.text.isEmpty
                  ? null
                  : AppIconButton(
                      tooltip: clearTooltip,
                      style: form
                          ? IconButton.styleFrom(
                              fixedSize: Size.square(height),
                              minimumSize: Size.square(height),
                              padding: EdgeInsets.zero,
                              iconSize: 13,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            )
                          : null,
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
              ? EdgeInsets.symmetric(horizontal: 8, vertical: form ? 3 : 8)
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
    if (compact) {
      return _CompactFieldFrame(
        child: SizedBox(height: height, child: field),
      );
    }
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

/// A Mornye toolbar field: a filled capsule like the toolbar's discs, with
/// a focus ring that closes in on it from a wider, faint ring.
class _CompactFieldFrame extends StatefulWidget {
  const _CompactFieldFrame({required this.child});

  final Widget child;

  @override
  State<_CompactFieldFrame> createState() => _CompactFieldFrameState();
}

class _CompactFieldFrameState extends State<_CompactFieldFrame>
    with SingleTickerProviderStateMixin {
  late final _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  void _focusChanged(bool focused) {
    if (!focused) {
      _ring.value = 0;
    } else if (MediaQuery.disableAnimationsOf(context)) {
      _ring.value = 1;
    } else {
      _ring.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    final ringColor = Color.lerp(colorScheme.primary, Colors.white, 0.3)!;
    // In the title bar row, a drag on the field selects its text instead of
    // moving the window.
    return DesktopNoWindowDrag(
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: _focusChanged,
        child: AnimatedBuilder(
          animation: _ring,
          builder: (context, child) {
            final t = Curves.easeOut.transform(_ring.value);
            return DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: _ring.value == 0
                  ? const BoxDecoration()
                  : ShapeDecoration(
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: ringColor.withValues(alpha: 0.5 * t),
                          width: 3.5,
                          // Starts 24pt out and settles on the edge.
                          strokeAlign:
                              BorderSide.strokeAlignOutside +
                              (1 - t) * 24 / 1.75,
                        ),
                      ),
                    ),
              child: child,
            );
          },
          // An inactive window flattens the fill, as it does the discs.
          child: ValueListenableBuilder<bool>(
            valueListenable: desktopWindowActive,
            child: widget.child,
            builder: (context, active, child) => DecoratedBox(
              decoration: ShapeDecoration(
                color: colorScheme.onSurface.withValues(
                  alpha: (dark ? 0.1 : 0.05) * (active ? 1 : 0.6),
                ),
                shape: StadiumBorder(
                  side: BorderSide(
                    color: Colors.black.withValues(alpha: dark ? 0.6 : 0.1),
                    width: 0.5,
                  ),
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
