part of 'desktop_commands.dart';

const desktopPlayerCommands = {
  DesktopCommand.playPause,
  DesktopCommand.previous,
  DesktopCommand.next,
  DesktopCommand.volumeUp,
  DesktopCommand.volumeDown,
  DesktopCommand.lyrics,
  DesktopCommand.shuffle,
  DesktopCommand.repeat,
};

final desktopBindings = DesktopBindings();

class DesktopBindingsScope extends InheritedNotifier<DesktopBindings> {
  DesktopBindingsScope({super.key, required super.child})
    : super(notifier: desktopBindings);
}

// Native runners use the Win32 MOD_* mask on the window channel.
int _modifiers(SingleActivator key) =>
    (key.alt ? 1 : 0) |
    (key.control ? 2 : 0) |
    (key.shift ? 4 : 0) |
    (key.meta ? 8 : 0);

bool _same(SingleActivator? a, SingleActivator? b) => a == null || b == null
    ? a == b
    : a.trigger == b.trigger && _modifiers(a) == _modifiers(b);

int? _scanCode(PhysicalKeyboardKey physical, TargetPlatform platform) {
  final map = switch (platform) {
    TargetPlatform.windows => kWindowsToPhysicalKey,
    TargetPlatform.macOS => kMacOsToPhysicalKey,
    TargetPlatform.linux => kLinuxToPhysicalKey,
    _ => const <int, PhysicalKeyboardKey>{},
  };
  for (final entry in map.entries) {
    if (entry.value == physical) return entry.key;
  }
  return null;
}

enum ShortcutProblem { reserved, duplicate, unavailable }

class DesktopBindings extends ChangeNotifier {
  static const prefsKey = 'desktop_shortcuts_v1';
  final _local = <DesktopCommand, SingleActivator?>{};
  final _global = <DesktopCommand, (SingleActivator, PhysicalKeyboardKey)>{};
  final _failed = <DesktopCommand>{};
  LinuxGlobalShortcuts? _portal;
  Map<String, String> _descriptions = const {};
  int _portalRevision = 0;

  String? portalLabel(DesktopCommand command) {
    final label = _descriptions[command.name];
    return label == null || label.isEmpty ? null : label;
  }

  bool _active = false;
  bool _recording = false;
  bool get recording => _recording;
  set recording(bool value) {
    if (_recording == value) return;
    _recording = value;
    notifyListeners();
  }

  int revision = 0;

  bool failed(DesktopCommand command) => _failed.contains(command);
  SingleActivator? globalKey(DesktopCommand command) => _global[command]?.$1;
  bool customized(DesktopCommand command) => _local.containsKey(command);

  // A new default must yield to shortcuts saved before the update.
  bool _hasSavedKey(SingleActivator key) =>
      _local.values.any((local) => _same(local, key)) ||
      _global.values.any((binding) => _same(binding.$1, key));

  void _changed() {
    revision++;
    _shortcutBindings.clear();
    notifyListeners();
  }

  /// Takes the keys in [saved], the stored text of a backup. Keys of another
  /// system leave this computer's own as they are.
  Future<void> restoreFromBackup(String saved) async {
    try {
      final data = jsonDecode(saved);
      if (data is! Map || data['platform'] != defaultTargetPlatform.name) {
        return;
      }
    } on FormatException {
      return;
    }
    final active = _active;
    // Releases the global keys in use before the new ones are taken.
    await activate(false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, saved);
    restore(prefs);
    await activate(active);
  }

  void restore(SharedPreferences prefs) {
    final raw = prefs.getString(prefsKey);
    _local.clear();
    _global.clear();
    _failed.clear();
    if (raw != null) {
      try {
        final data = jsonDecode(raw);
        if (data is Map && data['platform'] == defaultTargetPlatform.name) {
          for (final command in DesktopCommand.values) {
            if (command == DesktopCommand.dismiss) continue;
            for (final global in [false, true]) {
              final row = data[(global ? 'global.' : '') + command.name];
              if (row is! List) continue;
              if (row.isEmpty && !global) {
                _local[command] = null;
              } else if (row case [
                final int id,
                final int mask,
                final int usb,
              ]) {
                final trigger = LogicalKeyboardKey.findKeyByKeyId(id);
                if (trigger == null || mask < 0 || mask > 15) continue;
                final key = SingleActivator(
                  trigger,
                  alt: mask & 1 != 0,
                  control: mask & 2 != 0,
                  shift: mask & 4 != 0,
                  meta: mask & 8 != 0,
                );
                if (!allowed(key, global: global)) continue;
                if (!global) {
                  _local[command] = key;
                } else if (desktopPlayerCommands.contains(command)) {
                  final physical = PhysicalKeyboardKey.findKeyByCode(usb);
                  if (physical != null) _global[command] = (key, physical);
                }
              }
            }
          }
        }
      } on FormatException {
        // Ignore a damaged preference and leave defaults in place.
      }
    }
    _changed();
  }

  static bool allowed(SingleActivator key, {required bool global}) {
    final trigger = key.trigger;
    if (trigger == LogicalKeyboardKey.escape ||
        trigger == LogicalKeyboardKey.tab ||
        LogicalKeyboardKey.isControlCharacter(trigger.keyLabel) ||
        LogicalKeyboardKey.collapseSynonyms({trigger}).any(
          (k) => const [
            LogicalKeyboardKey.shift,
            LogicalKeyboardKey.control,
            LogicalKeyboardKey.alt,
            LogicalKeyboardKey.meta,
            LogicalKeyboardKey.capsLock,
            LogicalKeyboardKey.numLock,
            LogicalKeyboardKey.fn,
          ].contains(k),
        )) {
      return false;
    }
    final modified = key.control || key.alt || key.meta;
    final function =
        trigger.keyId >= LogicalKeyboardKey.f1.keyId &&
        trigger.keyId <= LogicalKeyboardKey.f24.keyId;
    if (global && !modified && !function) return false;
    if (key.meta &&
        !key.control &&
        !key.alt &&
        !key.shift &&
        const [
          LogicalKeyboardKey.keyQ,
          LogicalKeyboardKey.keyW,
          LogicalKeyboardKey.keyH,
          LogicalKeyboardKey.keyM,
        ].contains(trigger)) {
      return false;
    }
    if ((key.meta || key.control) &&
        !key.alt &&
        !key.shift &&
        const [
          LogicalKeyboardKey.keyX,
          LogicalKeyboardKey.keyC,
          LogicalKeyboardKey.keyV,
          LogicalKeyboardKey.keyA,
          LogicalKeyboardKey.keyZ,
        ].contains(trigger)) {
      return false;
    }
    return true;
  }

  bool _taken(
    DesktopCommand command,
    SingleActivator key,
    bool global,
    TargetPlatform platform,
  ) {
    for (final other in DesktopCommand.values) {
      if ((global || other != command) &&
          desktopCommandShortcuts(other, platform).any((k) => _same(k, key))) {
        return true;
      }
      if ((!global || other != command) && _same(globalKey(other), key)) {
        return true;
      }
    }
    return List.generate(
      _destinationKeys.length,
      (i) => desktopDestinationShortcut(i + 1, platform),
    ).any((k) => _same(key, k));
  }

  Future<bool> _register(
    DesktopCommand command,
    (SingleActivator, PhysicalKeyboardKey)? binding,
  ) {
    if (binding == null) return setDesktopHotKey(command.index, -1, 0);
    final code = _scanCode(binding.$2, defaultTargetPlatform);
    if (code == null) return Future.value(false);
    return setDesktopHotKey(command.index, code, _modifiers(binding.$1));
  }

  // BindShortcuts can only be called once per session. Keep the previous
  // session until the user accepts the new set in their desktop's dialog.
  Future<bool> _bindPortal(
    Map<DesktopCommand, SingleActivator> keys, {
    DesktopCommand? requiredKey,
  }) async {
    final revision = ++_portalRevision;
    final old = _portal;
    if (keys.isEmpty) {
      _portal = null;
      _descriptions = const {};
      await old?.close();
      return true;
    }
    LinuxGlobalShortcuts? candidate;
    try {
      final portal = candidate = LinuxGlobalShortcuts();
      void update(Map<String, String> labels) {
        if (_portal != portal) return;
        _descriptions = labels;
        _failed
          ..clear()
          ..addAll(keys.keys.where((c) => !labels.containsKey(c.name)));
        notifyListeners();
      }

      final labels = await portal.bind(
        {for (final entry in keys.entries) entry.key.name: entry.value},
        (name) {
          if (_portal != portal) return;
          final command = keys.keys.where((c) => c.name == name).firstOrNull;
          if (command != null) onDesktopHotKey?.call(command.index);
        },
        update,
      );
      if (revision != _portalRevision ||
          requiredKey != null && !labels.containsKey(requiredKey.name)) {
        return false;
      }
      _portal = portal;
      update(labels);
      await old?.close();
      return true;
    } on Object {
      return false;
    } finally {
      if (candidate != _portal) await candidate?.close();
    }
  }

  Future<void> activate(bool active) async {
    if (_active == active) return;
    _active = active;
    if (LinuxGlobalShortcuts.usePortal) {
      final ok = await _bindPortal({
        if (active)
          for (final entry in _global.entries) entry.key: entry.value.$1,
      });
      if (!ok && active && _active) {
        _failed.addAll(_global.keys);
        notifyListeners();
      }
      return;
    }
    final revision = this.revision;
    await Future.wait(
      _global.entries.map((entry) async {
        final ok = await _register(entry.key, active ? entry.value : null);
        if (_active != active || this.revision != revision) return;
        if (active && !ok) {
          _failed.add(entry.key);
        } else {
          _failed.remove(entry.key);
        }
      }),
    );
    if (_global.isNotEmpty) notifyListeners();
  }

  bool acceptsGlobal(DesktopCommand command) =>
      _active &&
      !recording &&
      _global.containsKey(command) &&
      !_failed.contains(command);

  Future<ShortcutProblem?> assign(
    DesktopCommand command,
    SingleActivator? key, {
    bool global = false,
    bool reset = false,
    PhysicalKeyboardKey? physical,
    TargetPlatform? platform,
  }) async {
    final target = platform ?? defaultTargetPlatform;
    if (command == DesktopCommand.dismiss ||
        global && !desktopPlayerCommands.contains(command)) {
      return ShortcutProblem.reserved;
    }
    final shortcuts = reset && !global
        ? _defaultCommandShortcuts(command, target)
        : <SingleActivator>[?key];
    for (final shortcut in shortcuts) {
      if (!allowed(shortcut, global: global)) return ShortcutProblem.reserved;
      if (_taken(command, shortcut, global, target)) {
        return ShortcutProblem.duplicate;
      }
    }
    if (global) {
      if (key != null && physical == null) return ShortcutProblem.unavailable;
      final binding = key == null ? null : (key, physical!);
      final old = _global[command];
      if (_active && LinuxGlobalShortcuts.usePortal) {
        final ok = await _bindPortal({
          for (final entry in _global.entries)
            if (entry.key != command) entry.key: entry.value.$1,
          command: ?key,
        }, requiredKey: key == null ? null : command);
        if (!ok) return ShortcutProblem.unavailable;
      } else if (_active &&
          !await _register(command, binding) &&
          binding != null) {
        // Native replacement can require releasing the old key first.
        if (old != null && !await _register(command, old)) {
          _failed.add(command);
          notifyListeners();
        }
        return ShortcutProblem.unavailable;
      }
      _failed.remove(command);
      if (binding == null) {
        _global.remove(command);
      } else {
        _global[command] = binding;
      }
    } else if (reset) {
      _local.remove(command);
    } else {
      _local[command] = key;
    }
    _changed();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      prefsKey,
      jsonEncode({
        'platform': defaultTargetPlatform.name,
        for (final entry in _local.entries)
          entry.key.name: entry.value == null
              ? <int>[]
              : [entry.value!.trigger.keyId, _modifiers(entry.value!), 0],
        for (final entry in _global.entries)
          'global.${entry.key.name}': [
            entry.value.$1.trigger.keyId,
            _modifiers(entry.value.$1),
            entry.value.$2.usbHidUsage,
          ],
      }),
    );
    return null;
  }
}
