import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const linkFirewallPromptShownKey = 'link_desktop_firewall_prompt_shown';
final _log = AppLogger('MornyeLink');

/// This preference records only that the explanation appeared. It says
/// nothing about the actual firewall rules, which are managed by Windows.
Future<bool> shouldExplainLinkFirewall() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(linkFirewallPromptShownKey) != true;
  } on Object catch (error) {
    _log.w('Could not read the firewall prompt preference: $error');
    return false;
  }
}

Future<void> markLinkFirewallPromptShown() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(linkFirewallPromptShownKey, true)) {
      _log.w('Could not save the firewall prompt preference');
    }
  } on Object catch (error) {
    _log.w('Could not save the firewall prompt preference: $error');
  }
}

/// Windows owns the first-listen prompt. If it already has a decision for
/// this app, the user can review it in Control Panel's Allowed apps page.
final linkFirewallSettingsProvider = Provider<Future<bool> Function()?>(
  (ref) => Platform.isWindows ? _openAllowedApps : null,
);

Future<bool> _openAllowedApps() async {
  final root = Platform.environment['SystemRoot'];
  if (root == null || !p.isAbsolute(root)) return false;
  try {
    final result = await Process.run(
      p.join(root, 'System32', 'control.exe'),
      const [
        '/name',
        'Microsoft.WindowsFirewall',
        '/page',
        'pageConfigureApps',
      ],
    );
    return result.exitCode == 0;
  } on ProcessException {
    return false;
  }
}
