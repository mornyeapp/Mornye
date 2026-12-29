import 'dart:async';

import 'package:mornye/providers/extension_provider.dart';

/// The native part, up as soon as [ready] completes.
class FakeExtensionBackend extends ExtensionNotifier {
  FakeExtensionBackend([this.ready]);

  final Future<void>? ready;

  @override
  ExtensionState build() => const ExtensionState();

  @override
  Future<void> ensureInitialized() async => await ready;
}
