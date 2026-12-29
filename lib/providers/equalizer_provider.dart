import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/equalizer_filter_text.dart';
import 'package:mornye/models/equalizer_output.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/headphone_correction.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart'
    show lyricsOutputSourceProvider;
import 'package:mornye/services/lyrics_output.dart' show LyricsOutput;
import 'package:mornye/services/playback_equalizer.dart';

/// What went wrong with the stored equalizer settings.
enum EqualizerStorageError { read, save }

class EqualizerState {
  const EqualizerState({
    this.general = const EqualizerSettings(),
    this.presets = const [],
    this.outputs = const {},
    this.headphones = const {},
    this.output,
    this.error,
  });

  /// The setting of every output without its own.
  final EqualizerSettings general;
  final List<EqualizerPreset> presets;

  /// The outputs with their own setting by key, bound longest ago first.
  final Map<String, EqualizerOutput> outputs;

  /// The headphones chosen for an output by its key, chosen longest ago
  /// first. A computer, whose output is not known, has one for all.
  final Map<String, HeadphoneCorrection> headphones;

  /// The output music plays on now; null where it is not known, such as on
  /// a computer.
  final LyricsOutput? output;
  final EqualizerStorageError? error;

  /// The own setting of the output playing now, if it has one.
  EqualizerOutput? get own => outputs[output?.key];

  /// The listener's setting that plays, which is also the one the page edits.
  EqualizerSettings get settings => own?.settings ?? general;

  /// Where [headphones] keeps the pair playing now; null on the device's own
  /// speaker, which has no pair to correct.
  String? get headphonesKey => switch (output) {
    null => EqualizerController.unknownOutputKey,
    LyricsOutput(builtIn: true) => null,
    final output => output.key,
  };

  /// The headphones playing now, if their correction was chosen.
  HeadphoneCorrection? get correction => headphones[headphonesKey];

  /// [settings] with the headphones' correction under them, as an engine
  /// plays them.
  EqualizerSettings get playing => switch (correction) {
    HeadphoneCorrection(enabled: true, :final filters) => settings.copyWith(
      correction: filters,
    ),
    _ => settings,
  };
}

/// Saving or importing a preset while [EqualizerController.maxPresets] other
/// presets exist.
class EqualizerPresetLimit extends FormatException {
  const EqualizerPresetLimit() : super('Maximum 100 custom presets.');
}

final equalizerProvider = NotifierProvider<EqualizerController, EqualizerState>(
  EqualizerController.new,
);

class EqualizerController extends Notifier<EqualizerState> {
  /// The general setting and the presets.
  static const storageKey = 'playback_equalizer_v1';

  /// The outputs with their own setting (see [encodeEqualizerOutputs]).
  static const outputsStorageKey = 'playback_equalizer_outputs_v1';

  /// The headphones of each output (see [encodeHeadphoneCorrections]).
  static const headphonesStorageKey = 'playback_equalizer_headphones_v1';

  /// The key of headphones chosen where the output is not known.
  static const unknownOutputKey = 'any';

  /// The most custom presets kept, as [savePreset] enforces.
  static const maxPresets = 100;
  int _revision = 0;
  bool _disposed = false;
  EqualizerState? _pending;
  bool _saving = false;
  Timer? _saveTimer;
  late Future<void> _loading;
  final _deletedPresets = <String>{};

  /// [EqualizerState.outputs] as they were last read or written.
  Map<String, EqualizerOutput> _storedOutputs = const {};

  /// [EqualizerState.headphones] as they were last read or written.
  Map<String, HeadphoneCorrection> _storedHeadphones = const {};

  bool _comparing = false;

  @override
  EqualizerState build() {
    // Heard from the source itself, as a provider's news can wait for a
    // frame, which a phone in a pocket does not draw.
    final source = ref.watch(lyricsOutputSourceProvider);
    void outputChanged() => _follow(source.value);
    source.addListener(outputChanged);
    ref.onDispose(() {
      source.removeListener(outputChanged);
      _disposed = true;
      _saveTimer?.cancel();
      if (!_saving && _pending != null) unawaited(_save());
    });
    _loading = _load();
    return EqualizerState(output: source.value);
  }

  /// Plays the setting of [output], the one music plays on from now on.
  void _follow(LyricsOutput? output) {
    if (output == state.output) return;
    state = EqualizerState(
      general: state.general,
      presets: state.presets,
      outputs: state.outputs,
      headphones: state.headphones,
      output: output,
      error: state.error,
    );
    _play();
  }

  /// Hands the engines what plays now. The same settings and correction as
  /// before are not handed over again.
  void _play() {
    if (_comparing) return;
    final next = state.playing;
    final now = playbackEqualizer.value;
    if (next.correction.isNotEmpty &&
        identical(next.correction, now.correction) &&
        identical(state.settings, _played)) {
      return;
    }
    _played = state.settings;
    playbackEqualizer.value = next;
  }

  /// The listener's settings in [playbackEqualizer] now.
  EqualizerSettings? _played;

  /// Plays the song without the equalizer until called with false, for a
  /// comparison. Nothing is saved.
  void compare(bool without) {
    if (without == _comparing) return;
    _comparing = without;
    if (without) {
      _played = null;
      playbackEqualizer.value = state.playing.bypassed;
    } else {
      _play();
    }
  }

  /// The state with these changes and, unless given, no [error].
  EqualizerState _changed({
    EqualizerSettings? general,
    List<EqualizerPreset>? presets,
    Map<String, EqualizerOutput>? outputs,
    Map<String, HeadphoneCorrection>? headphones,
    EqualizerStorageError? error,
  }) => EqualizerState(
    general: general ?? state.general,
    presets: presets ?? state.presets,
    outputs: outputs ?? state.outputs,
    headphones: headphones ?? state.headphones,
    output: state.output,
    error: error,
  );

  /// Whether the general setting was changed before it was read.
  bool get _editedEarly => !identical(state.general, const EqualizerSettings());

  /// Takes the [stored] outputs in. An edit made before they were known
  /// belongs to the output playing now, if that has its own setting.
  void _loadOutputs(Map<String, EqualizerOutput> stored) {
    _storedOutputs = stored;
    final own = stored[state.output?.key];
    final early = state.outputs;
    state = own != null && _editedEarly && early.isEmpty
        ? _changed(
            general: const EqualizerSettings(),
            outputs: {
              ...stored,
              own.output.key: EqualizerOutput(own.output, state.general),
            },
          )
        : _changed(outputs: early.isEmpty ? stored : {...stored, ...early});
    if (_pending != null) _pending = state;
    _play();
  }

  /// Takes the [stored] headphones in, under those chosen before they were
  /// known.
  void _loadHeadphones(Map<String, HeadphoneCorrection> stored) {
    _storedHeadphones = stored;
    final early = state.headphones;
    state = _changed(
      headphones: early.isEmpty ? stored : {...stored, ...early},
    );
    if (_pending != null) _pending = state;
    _play();
  }

  /// Reads the stored form; throws when it is damaged.
  static ({EqualizerSettings general, List<EqualizerPreset> presets}) _parse(
    String raw,
  ) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return (
      general: EqualizerSettings.fromJson(
        Map<String, dynamic>.from(data['settings'] as Map),
      ),
      presets: (data['presets'] as List? ?? const [])
          .take(maxPresets)
          .map(
            (v) =>
                EqualizerPreset.fromJson(Map<String, dynamic>.from(v as Map)),
          )
          .toList(growable: false),
    );
  }

  Future<void> _load() async {
    final revision = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      final outputs = decodeEqualizerOutputs(
        prefs.getString(outputsStorageKey),
      );
      final headphones = decodeHeadphoneCorrections(
        prefs.getString(headphonesStorageKey),
      );
      if (_disposed) return;
      if (outputs.isNotEmpty) _loadOutputs(outputs);
      if (headphones.isNotEmpty) _loadHeadphones(headphones);
      if (raw == null) return;
      final stored = _parse(raw);
      if (revision == _revision) {
        state = _changed(general: stored.general, presets: stored.presets);
      } else {
        final merged = {
          for (final preset in stored.presets) preset.name: preset,
          for (final preset in state.presets) preset.name: preset,
        };
        for (final name in _deletedPresets) {
          merged.remove(name);
        }
        state = _changed(
          general: _editedEarly ? null : stored.general,
          presets: merged.values.take(100).toList(),
        );
        _pending = state;
      }
      _play();
    } catch (_) {
      if (!_disposed && revision == _revision) {
        state = _changed(error: EqualizerStorageError.read);
      }
    }
  }

  /// Completes once the saved settings were read (or failed to read).
  Future<void> ensureLoaded() => _loading;

  /// Changes the setting that plays: the output's own, else the general one.
  void update(EqualizerSettings settings) => _commit(settings, state.presets);

  /// Gives the output playing now its own setting, starting as what plays.
  void bindOutput() {
    final output = state.output;
    if (output == null || state.own != null) return;
    _keep(
      _changed(
        outputs: _capped({
          ...state.outputs,
          output.key: EqualizerOutput(output, state.settings),
        }),
      ),
    );
  }

  /// [outputs] without those bound longest ago past [kMaxEqualizerOutputs].
  static Map<String, EqualizerOutput> _capped(
    Map<String, EqualizerOutput> outputs,
  ) {
    while (outputs.length > kMaxEqualizerOutputs) {
      outputs.remove(outputs.keys.first);
    }
    return outputs;
  }

  /// Forgets the setting kept under [key]; its output follows the general
  /// one again.
  void forgetOutput(String key) {
    if (!state.outputs.containsKey(key)) return;
    _keep(_changed(outputs: {...state.outputs}..remove(key)));
  }

  /// Corrects the headphones playing now with [correction], or no longer with
  /// null. A pair chosen while the equalizer is off turns it on.
  void setHeadphones(HeadphoneCorrection? correction) {
    final key = state.headphonesKey;
    if (key == null) return;
    final headphones = {...state.headphones}..remove(key);
    if (correction != null) headphones[key] = correction;
    while (headphones.length > kMaxHeadphoneCorrections) {
      headphones.remove(headphones.keys.first);
    }
    final turnsOn = correction?.enabled == true && !state.settings.enabled;
    if (!turnsOn) return _keep(_changed(headphones: headphones));
    final own = state.own;
    final settings = state.settings.copyWith(enabled: true);
    _keep(
      _changed(
        headphones: headphones,
        general: own == null ? settings : null,
        outputs: own == null
            ? null
            : {
                ...state.outputs,
                own.output.key: EqualizerOutput(own.output, settings),
              },
      ),
    );
  }

  /// Rests the correction of the headphones playing now, or takes it up
  /// again.
  void setHeadphonesEnabled(bool enabled) {
    final correction = state.correction;
    if (correction == null || correction.enabled == enabled) return;
    setHeadphones(correction.withEnabled(enabled));
  }

  /// Replaces the custom presets with [presets] (Mornye Link sound sync).
  /// The curve playing now stays as it is.
  void replacePresets(List<EqualizerPreset> presets) {
    final names = {for (final preset in presets) preset.name};
    for (final preset in state.presets) {
      if (!names.contains(preset.name)) _deletedPresets.add(preset.name);
    }
    _deletedPresets.removeAll(names);
    _commit(state.settings, presets.take(maxPresets).toList());
  }

  /// Puts back the general curve and the presets of a backup, as they are
  /// stored. A preset made here under another name stays; a damaged entry
  /// changes nothing.
  Future<void> restoreFromBackup(String saved) async {
    await _loading;
    if (_disposed) return;
    final ({EqualizerSettings general, List<EqualizerPreset> presets}) restored;
    try {
      restored = _parse(saved);
    } catch (_) {
      return;
    }
    final names = {for (final preset in restored.presets) preset.name};
    _deletedPresets.removeAll(names);
    _keep(
      _changed(
        general: restored.general,
        presets: List.unmodifiable(
          [
            ...restored.presets,
            ...state.presets.where((preset) => !names.contains(preset.name)),
          ].take(maxPresets),
        ),
      ),
    );
  }

  /// Puts back the outputs of a backup, as they are stored. An output bound
  /// only on this device keeps its setting.
  Future<void> restoreOutputsFromBackup(String saved) async {
    await _loading;
    final restored = decodeEqualizerOutputs(saved);
    if (_disposed || restored.isEmpty) return;
    _keep(_changed(outputs: _capped({...state.outputs, ...restored})));
  }

  /// Puts back the headphones of a backup, as they are stored. A pair chosen
  /// only on this device stays.
  Future<void> restoreHeadphonesFromBackup(String saved) async {
    await _loading;
    final restored = decodeHeadphoneCorrections(saved);
    if (_disposed || restored.isEmpty) return;
    final headphones = {...state.headphones, ...restored};
    while (headphones.length > kMaxHeadphoneCorrections) {
      headphones.remove(headphones.keys.first);
    }
    _keep(_changed(headphones: headphones));
  }

  void applyPreset(EqualizerPreset preset) =>
      update(state.settings.withToneOf(preset.settings));

  void savePreset(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 80) {
      throw const FormatException('Preset name must contain 1–80 characters.');
    }
    final next = state.presets.where((v) => v.name != trimmed).toList();
    if (next.length >= maxPresets) throw const EqualizerPresetLimit();
    _deletedPresets.remove(trimmed);
    _commit(state.settings, [
      ...next,
      EqualizerPreset(trimmed, state.settings),
    ]);
  }

  void deletePreset(String name) {
    _deletedPresets.add(name);
    _commit(
      state.settings,
      state.presets.where((v) => v.name != name).toList(),
    );
  }

  String exportPreset(String name) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': 'mornye-equalizer',
        'version': 1,
        ...EqualizerPreset(name, state.settings).toJson(),
      });

  /// The filters playing now as a plain text filter list.
  String exportFilters() => EqualizerFilterText.format(state.settings);

  /// Whether [importFile] takes [source] as a preset file of the app rather
  /// than a plain text filter list.
  static bool isPresetFile(String source) => source.trimLeft().startsWith('{');

  /// Takes a preset file of the app or a plain text filter list. Returns how
  /// many filters of the list were of a kind the equalizer has none of.
  int importFile(String source) {
    if (isPresetFile(source)) {
      importPreset(source);
      return 0;
    }
    return importFilters(source);
  }

  /// Plays the filters of a plain text filter list. A list that names its
  /// own preamp carries its headroom, so none is added on top.
  int importFilters(String source) {
    if (source.length > 65536) {
      throw const FormatException('Preset file is too large.');
    }
    final text = EqualizerFilterText.parse(source);
    final preamp = text.preamp;
    update(
      state.settings.copyWith(
        parametric: true,
        filters: text.filters,
        preamp: preamp?.clamp(-24.0, 12.0),
        autoHeadroom: preamp == null ? null : false,
      ),
    );
    return text.skipped;
  }

  void importPreset(String source) {
    if (source.length > 65536) {
      throw const FormatException('Preset file is too large.');
    }
    final decoded = jsonDecode(source);
    if (decoded is! Map ||
        (decoded['format'] != 'mornye-equalizer' &&
            decoded['format'] != 'spotiflac-equalizer') ||
        decoded['version'] != 1) {
      throw const FormatException('Unsupported equalizer preset.');
    }
    final preset = EqualizerPreset.fromJson(Map<String, dynamic>.from(decoded));
    final others = state.presets.where((v) => v.name != preset.name).toList();
    if (others.length >= maxPresets) throw const EqualizerPresetLimit();
    _deletedPresets.remove(preset.name);
    _commit(preset.settings.copyWith(enabled: state.settings.enabled), [
      ...others,
      preset,
    ]);
  }

  void _commit(EqualizerSettings settings, List<EqualizerPreset> presets) {
    final own = state.own;
    _keep(
      _changed(
        general: own == null ? settings : null,
        outputs: own == null || identical(settings, own.settings)
            ? null
            : {
                ...state.outputs,
                own.output.key: EqualizerOutput(own.output, settings),
              },
        presets: identical(presets, state.presets)
            ? presets
            : List.unmodifiable(presets),
      ),
    );
  }

  /// Takes [next] over, plays it and saves it shortly after.
  void _keep(EqualizerState next) {
    _revision++;
    state = next;
    _play();
    _pending = next;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), () {
      if (!_saving) unawaited(_save());
    });
  }

  Future<void> _save() async {
    _saving = true;
    try {
      await _loading;
      final prefs = await SharedPreferences.getInstance();
      while (_pending != null) {
        final value = _serialize(_pending!);
        final outputs = _pending!.outputs;
        final headphones = _pending!.headphones;
        _pending = null;
        Future<void> write(String key, String? value) async {
          if (!await (value == null
              ? prefs.remove(key)
              : prefs.setString(key, value))) {
            throw StateError('Write failed');
          }
        }

        await write(storageKey, value);
        if (!identical(outputs, _storedOutputs)) {
          await write(
            outputsStorageKey,
            outputs.isEmpty ? null : encodeEqualizerOutputs(outputs),
          );
          _storedOutputs = outputs;
        }
        if (!identical(headphones, _storedHeadphones)) {
          await write(
            headphonesStorageKey,
            headphones.isEmpty ? null : encodeHeadphoneCorrections(headphones),
          );
          _storedHeadphones = headphones;
        }
      }
    } catch (_) {
      if (!_disposed) {
        state = _changed(error: EqualizerStorageError.save);
      }
    } finally {
      _saving = false;
    }
  }

  String _serialize(EqualizerState snapshot) => jsonEncode({
    'settings': snapshot.general.toJson(),
    'presets': snapshot.presets.map((v) => v.toJson()).toList(),
  });
}
