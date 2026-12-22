import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/network_offline_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/network_upload_actions.dart';

const _progress = LinkOfflineProgress(
  done: 3,
  total: 12,
  title: 'Example song',
);

class _Offline extends NetworkOfflineNotifier {
  _Offline([this._onCancel]);

  final void Function()? _onCancel;

  @override
  LinkOfflineProgress? build() => _progress;

  @override
  void cancel() => _onCancel?.call();
}

class _Upload extends NetworkUploadNotifier {
  _Upload([this._onCancel]);

  final void Function()? _onCancel;

  @override
  NetworkUploadStatus? build() => const NetworkUploadStatus(_progress);

  @override
  void cancel() => _onCancel?.call();
}

Future<void> _open(
  WidgetTester tester, {
  required bool mornye,
  required List<Override> overrides,
  required Future<void> Function(BuildContext, WidgetRef) open,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => open(context, ref),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('saving offline shows the progress prompt with Cancel', (
    tester,
  ) async {
    var cancels = 0;
    final offline = _Offline(() => cancels++);
    await _open(
      tester,
      mornye: false,
      overrides: [networkOfflineProvider.overrideWith(() => offline)],
      open: (context, ref) => saveNetworkOffline(context, ref, const []),
    );
    expect(find.byType(PromptSheet), findsOneWidget);
    expect(find.textContaining('Another save is still running'), findsOne);
    final bar = tester.widget<PromptProgress>(find.byType(PromptProgress));
    expect(bar.value, closeTo(0.25, 0.001));
    expect(bar.label, '3 / 12');
    expect(bar.detail, 'Example song');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(cancels, 1);
  });

  testWidgets('uploading shows the same prompt with its own title', (
    tester,
  ) async {
    var cancels = 0;
    final upload = _Upload(() => cancels++);
    await _open(
      tester,
      mornye: false,
      overrides: [networkUploadProvider.overrideWith(() => upload)],
      open: (context, ref) => showNetworkUploadProgress(context),
    );
    expect(find.byType(PromptSheet), findsOneWidget);
    expect(find.text('3 / 12'), findsOneWidget);
    // The task bar is the Material wave, not a straight line.
    final bar = tester.widget<AppProgressIndicator>(
      find.descendant(
        of: find.byType(PromptProgress),
        matching: find.byType(AppProgressIndicator),
      ),
    );
    expect(bar.wavy, isTrue);
    expect(find.byType(M3EProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(cancels, 1);
  });

  testWidgets('Mornye keeps its plain progress sheet', (tester) async {
    await _open(
      tester,
      mornye: true,
      overrides: [networkOfflineProvider.overrideWith(_Offline.new)],
      open: (context, ref) => saveNetworkOffline(context, ref, const []),
    );
    expect(find.byType(PromptSheet), findsNothing);
    expect(find.textContaining('Another save is still running'), findsOne);
    expect(find.byType(AppSheetOption), findsOneWidget);
  });
}
