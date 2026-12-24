import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/equalizer_filter_text.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/services/playback_equalizer.dart';

/// What went wrong with the stored equalizer settings.
enum EqualizerStorageError { read, save }

class EqualizerState {
  const EqualizerState({
    this.settings = const EqualizerSettings(),
    this.presets = const [],
    this.error,
  });
  final EqualizerSettings settings;
  final List<EqualizerPreset> presets;
  final EqualizerStorageError? error;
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
  static const storageKey = 'playback_equalizer_v1';

  /// The most custom presets kept, as [savePreset] enforces.
  static const maxPresets = 100;
  int _revision = 0;
  bool _disposed = false;
  EqualizerState? _pending;
  bool _saving = false;
  Timer? _saveTimer;
  late Future<void> _loading;
  final _deletedPresets = <String>{};

  @override
  EqualizerState build() {
    ref.onDispose(() {
      _disposed = true;
      _saveTimer?.cancel();
      if (!_saving && _pending != null) unawaited(_save());
    });
    _loading = _load();
    return const EqualizerState();
  }

  /// Reads the stored form; throws when it is damaged.
  static EqualizerState _parse(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return EqualizerState(
      settings: EqualizerSettings.fromJson(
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
      if (_disposed || raw == null) return;
      final stored = _parse(raw);
      if (revision == _revision) {
        state = stored;
      } else {
        final merged = {
          for (final preset in stored.presets) preset.name: preset,
          for (final preset in state.presets) preset.name: preset,
        };
        for (final name in _deletedPresets) {
          merged.remove(name);
        }
        state = EqualizerState(
          settings: state.settings,
          presets: merged.values.take(100).toList(),
        );
        _pending = state;
      }
      playbackEqualizer.value = state.settings;
    } catch (_) {
      if (!_disposed && revision == _revision) {
        state = const EqualizerState(error: EqualizerStorageError.read);
      }
    }
  }

  /// Completes once the saved settings were read (or failed to read).
  Future<void> ensureLoaded() => _loading;

  void update(EqualizerSettings settings) => _commit(settings, state.presets);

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

  /// Puts back the curve and presets of a backup, as they are stored. A
  /// preset made here under another name stays; a damaged entry changes
  /// nothing.
  Future<void> restoreFromBackup(String saved) async {
    await _loading;
    if (_disposed) return;
    final EqualizerState restored;
    try {
      restored = _parse(saved);
    } catch (_) {
      return;
    }
    final names = {for (final preset in restored.presets) preset.name};
    _deletedPresets.removeAll(names);
    _commit(
      restored.settings,
      [
        ...restored.presets,
        ...state.presets.where((preset) => !names.contains(preset.name)),
      ].take(maxPresets).toList(),
    );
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
    _revision++;
    state = EqualizerState(
      settings: settings,
      presets: identical(presets, state.presets)
          ? presets
          : List.unmodifiable(presets),
    );
    playbackEqualizer.value = settings;
    _pending = state;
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
        _pending = null;
        if (!await prefs.setString(storageKey, value)) {
          throw StateError('Write failed');
        }
      }
    } catch (_) {
      if (!_disposed) {
        state = EqualizerState(
          settings: state.settings,
          presets: state.presets,
          error: EqualizerStorageError.save,
        );
      }
    } finally {
      _saving = false;
    }
  }

  String _serialize(EqualizerState snapshot) => jsonEncode({
    'settings': snapshot.settings.toJson(),
    'presets': snapshot.presets.map((v) => v.toJson()).toList(),
  });
}
