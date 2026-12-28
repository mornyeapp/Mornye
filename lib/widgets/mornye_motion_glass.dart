import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// One backdrop filter for blur and body color. Each surface retains its
/// filter while its geometry changes.
class MornyeMotionGlass extends StatefulWidget {
  const MornyeMotionGlass({
    required this.sigma,
    required this.tint,
    required this.saturation,
    required this.bodyShade,
    required this.fallback,
    super.key,
  });

  static final _program = ValueNotifier<ui.FragmentProgram?>(null);
  static Future<void>? _preparation;

  static Future<void> prepare() => _preparation ??= _load();

  static Future<void> _load() async {
    _program.value = await ui.FragmentProgram.fromAsset(
      'assets/shaders/mornye_motion_glass.frag',
    );
  }

  final double sigma;
  final Color tint;
  final double saturation;
  final double bodyShade;
  final Widget fallback;

  @override
  State<MornyeMotionGlass> createState() => _MornyeMotionGlassState();
}

class _MornyeMotionGlassState extends State<MornyeMotionGlass> {
  (double, Color, double, double)? _parameters;
  ui.ImageFilter? _filter;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: MornyeMotionGlass._program,
    builder: (context, program, _) => _buildBackdrop(context, program),
  );

  Widget _buildBackdrop(BuildContext context, ui.FragmentProgram? program) {
    if (program == null || !ui.ImageFilter.isShaderFilterSupported) {
      return widget.fallback;
    }
    final sigma = widget.sigma;
    final tint = widget.tint;
    final parameters = (sigma, tint, widget.saturation, widget.bodyShade);
    if (parameters != _parameters) {
      _parameters = parameters;
      // The engine supplies the input size and backdrop sampler.
      final shader = program.fragmentShader()
        ..setFloat(2, tint.r)
        ..setFloat(3, tint.g)
        ..setFloat(4, tint.b)
        ..setFloat(5, tint.a)
        ..setFloat(6, widget.saturation)
        ..setFloat(7, widget.bodyShade);
      // Color first: with a shader after the blur the engine draws the whole
      // screen once more.
      _filter = ui.ImageFilter.compose(
        outer: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        inner: ui.ImageFilter.shader(shader, filterQuality: FilterQuality.low),
      );
    }
    return BackdropFilter.grouped(
      filter: _filter!,
      child: const SizedBox.expand(),
    );
  }
}
