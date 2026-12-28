import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show activeRemotePlaybackProvider;
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cast_device_picker.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart'
    show LinkDevicesPage, showLinkDevicesSheet;
import 'package:mornye/widgets/output_waves_glyph.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sheet_pages.dart';

enum _OutputChoice { system, cast, otherCast, disconnect, linkDevices }

/// The glyph for this device's own outputs: the pointer under rings on iOS
/// and in the Mornye style, the speaker group in Material on Android.
Widget systemOutputGlyph(BuildContext context, {double? size, Color? color}) =>
    defaultTargetPlatform == TargetPlatform.iOS || context.isMornye
    ? OutputWavesGlyph(size: size, color: color)
    : AppIcon(Icons.speaker_group_outlined, size: size, color: color);

/// One sheet for both kinds of output: the system's routes (Android's
/// output switcher, or AirPlay and Bluetooth on iOS) and casting. Android
/// opens Google's device dialog for Google Cast and the app's list for the
/// other kinds; iOS lists every kind in the app.
class AudioOutputButton extends StatefulWidget {
  const AudioOutputButton({
    super.key,
    this.color,
    this.backgroundColor,
    this.width = 48,
    this.onPickerChanged,
    this.output,
    this.linkDevices = false,
    this.builder,
  });

  final Color? color;

  /// Draws the button in a shape of its own, such as a player's own look.
  final Widget Function(Widget icon, String tooltip, VoidCallback open)?
  builder;

  /// Also leads to a paired computer: the sheet lists its Devices row and
  /// the button shows the computer while it plays, for a player without a
  /// Devices button of its own.
  final bool linkDevices;

  /// Fills a pill [width] wide behind the icon, as Material's player footer
  /// does beside its shuffle and repeat group; transparent when null.
  final Color? backgroundColor;
  final double width;
  final ValueChanged<bool>? onPickerChanged;

  /// The Cast session; [CastOutput.instance] when null.
  final CastOutput? output;

  @override
  State<AudioOutputButton> createState() => _AudioOutputButtonState();
}

class _AudioOutputButtonState extends State<AudioOutputButton> {
  static const _systemChannel = MethodChannel('com.zarz.mornye/audio_output');
  bool _opening = false;

  CastOutput get _output => widget.output ?? CastOutput.instance;

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _showPicker() async {
    if (_opening) return;
    _opening = true;
    widget.onPickerChanged?.call(true);
    var opened = false;
    _OutputChoice? chosen;
    try {
      final output = _output;
      // With Google's dialog, the Cast row is Google Cast only and a second
      // row lists the other kinds in the app.
      final split = output.nativePicker;
      final choice = await SheetFlow.run(context, (flow) async {
        final options = _optionsStep(flow, output, split);
        while (true) {
          final choice = chosen = await options.ask();
          if (!await _showPageOf(flow, choice, output)) return choice;
        }
      });
      if (choice == null || !mounted) return;
      switch (choice) {
        case _OutputChoice.system:
          opened = await _systemChannel.invokeMethod<bool>('show') ?? false;
        case _OutputChoice.cast:
          await LocalNetworkAccess.instance.ensureGranted();
          await initMusicPlayer();
          opened = await output.showPicker();
        case _OutputChoice.disconnect:
          await output.command('disconnect');
          opened = true;
        case _OutputChoice.otherCast || _OutputChoice.linkDevices:
          opened = true;
      }
    } on PlatformException {
      // Show a visible failure instead of leaving an unresponsive control.
    } on MissingPluginException {
      // The native bridge is not available on unsupported builds.
    } on LocalNetworkPermissionException {
      // The picker can be opened again after network access is granted.
    } on Object catch (error) {
      AppLogger('AudioOutput').w('Could not open output picker: $error');
    } finally {
      _opening = false;
      // Also from a button a rotation removed: the player still waits.
      widget.onPickerChanged?.call(false);
    }
    if (mounted && !opened) {
      showAppSnackBar(
        context,
        content: Text(switch (chosen) {
          null ||
          _OutputChoice.system => context.l10n.nowPlayingAudioOutputUnavailable,
          // Only Google's dialog depends on Google Play services.
          _OutputChoice.cast when _output.nativePicker =>
            context.l10n.audioOutputCastUnavailable,
          _ => context.l10n.audioOutputCastNetworkUnavailable,
        }),
      );
    }
  }

  /// The first page: which kind of output.
  SheetStep<_OutputChoice> _optionsStep(
    SheetFlow flow,
    CastOutput output,
    bool split,
  ) {
    Widget options() => Consumer(
      builder: (context, ref, _) => ListenableBuilder(
        listenable: output,
        builder: (context, _) => _options(context, ref, output, split),
      ),
    );
    final title = context.l10n.nowPlayingAudioOutput;
    return flow.step<_OutputChoice>(
      (_) => AppBottomSheet(title: title, child: options()),
      otherwise: () => showAppBottomSheet<_OutputChoice>(
        context: context,
        title: title,
        builder: (_) => options(),
      ),
    );
  }

  /// Shows the app's own list for [choice] in the same sheet, and returns
  /// once it is left. False for a choice that has none.
  Future<bool> _showPageOf(
    SheetFlow flow,
    _OutputChoice? choice,
    CastOutput output,
  ) async {
    final WidgetBuilder page;
    final Future<void> Function() sheet;
    switch (choice) {
      case _OutputChoice.cast when !output.nativePicker:
        page = (_) => CastDevicePage(output: output);
        sheet = () => showCastDevicePicker(context, output: output);
      case _OutputChoice.otherCast:
        // Finding receivers from the app needs local network access.
        await LocalNetworkAccess.instance.ensureGranted();
        page = (_) => CastDevicePage(output: output, kinds: CastKind.others);
        sheet = () => showCastDevicePicker(
          context,
          output: output,
          kinds: CastKind.others,
        );
      case _OutputChoice.linkDevices:
        page = (_) => const LinkDevicesPage();
        sheet = () => showLinkDevicesSheet(context);
      default:
        return false;
    }
    await flow
        .step<Object>(
          page,
          otherwise: () async {
            if (mounted) await sheet();
            return null;
          },
        )
        .ask();
    return true;
  }

  /// The rows of the output sheet: this device, casting and, with
  /// [AudioOutputButton.linkDevices], the paired computer.
  Widget _options(
    BuildContext context,
    WidgetRef ref,
    CastOutput output,
    bool split,
  ) {
    final l10n = context.l10n;
    final client = widget.linkDevices
        ? ref.watch(linkPhoneClientProvider)
        : null;
    final remote = client == null
        ? null
        : ref.watch(activeRemotePlaybackProvider);
    final other = output.kind != CastKind.cast;
    final castLive = output.connected && (!split || !other);
    final otherLive = split && output.connected && other;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetOptions(
          children: [
            AppSheetOption(
              title: Text(
                _ios ? l10n.audioOutputAirPlay : l10n.audioOutputSystem,
              ),
              leading: systemOutputGlyph(context),
              onTap: () => SheetFlow.answer(context, _OutputChoice.system),
            ),
            AppSheetOption(
              key: const ValueKey('audio-output-cast'),
              title: Text(
                castLive
                    ? output.deviceName ?? l10n.audioOutputCast
                    : l10n.audioOutputCast,
              ),
              subtitle: Text(
                l10n.audioOutputCastDescription(
                  castKindNames(l10n, split ? {CastKind.cast} : null),
                ),
              ),
              leading: Icon(castLive ? Icons.cast_connected : Icons.cast),
              onTap: () => SheetFlow.answer(context, _OutputChoice.cast),
            ),
            if (split)
              AppSheetOption(
                key: const ValueKey('audio-output-cast-other'),
                title: Text(
                  otherLive
                      ? output.deviceName ?? l10n.audioOutputCastOther
                      : l10n.audioOutputCastOther,
                ),
                subtitle: Text(
                  l10n.audioOutputCastDescription(
                    castKindNames(l10n, CastKind.others),
                  ),
                ),
                leading: Icon(
                  otherLive ? Icons.cast_connected : Icons.speaker_outlined,
                ),
                onTap: () => SheetFlow.answer(context, _OutputChoice.otherCast),
              ),
            // The paired computer, which can play in this phone's place.
            if (client != null)
              AppSheetOption(
                key: const ValueKey('audio-output-link'),
                title: Text(l10n.linkDevicesTitle),
                subtitle: Text(
                  remote == null
                      ? linkDesktopName(client)
                      : l10n.linkPlayingOn(remote.name),
                ),
                leading: const Icon(Icons.computer),
                onTap: () =>
                    SheetFlow.answer(context, _OutputChoice.linkDevices),
              ),
            if (output.connected)
              AppSheetOption(
                key: const ValueKey('audio-output-stop'),
                title: Text(l10n.audioOutputStopCasting),
                leading: const Icon(Icons.stop_circle_outlined),
                onTap: () =>
                    SheetFlow.answer(context, _OutputChoice.disconnect),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();
    return switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => ListenableBuilder(
        listenable: _output,
        builder: (context, _) => _button(context),
      ),
      _ => const SizedBox.shrink(),
    };
  }

  Widget _button(BuildContext context) {
    if (widget.linkDevices) {
      return Consumer(
        builder: (context, ref, _) => _iconButton(
          context,
          computer: ref.watch(activeRemotePlaybackProvider) != null,
        ),
      );
    }
    return _iconButton(context);
  }

  /// [computer] while the paired computer plays in this phone's place.
  Widget _iconButton(BuildContext context, {bool computer = false}) {
    Widget icon = computer
        ? Icon(context.adaptiveIcon(Icons.computer))
        : _output.connected
        ? Icon(context.adaptiveIcon(Icons.cast_connected))
        : systemOutputGlyph(context);
    if (materialRefreshedLayout(context)) {
      // Material eases from one output's glyph to the next.
      final swap = AppMotion.effectsFast(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      icon = AnimatedSwitcher(
        duration: swap.duration,
        switchInCurve: swap.curve,
        switchOutCurve: swap.leaving,
        child: KeyedSubtree(
          key: ValueKey((computer, _output.connected)),
          child: symbolIconWidget(icon),
        ),
      );
    }
    if (widget.builder case final builder?) {
      return builder(icon, context.l10n.nowPlayingAudioOutput, _showPicker);
    }
    if (widget.backgroundColor case final background?) {
      return ExpressiveIconButton(
        tooltip: context.l10n.nowPlayingAudioOutput,
        width: widget.width,
        foregroundColor: widget.color,
        backgroundColor: background,
        icon: icon,
        onPressed: _showPicker,
      );
    }
    return AppIconButton(
      tooltip: context.l10n.nowPlayingAudioOutput,
      color: widget.color,
      icon: icon,
      onPressed: _showPicker,
    );
  }
}
