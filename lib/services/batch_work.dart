import 'package:flutter/foundation.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/update_progress_notifications.dart';

/// One user-started operation, from confirmation until the current file and
/// any database writes have finished. Waiting for a review is a separate step.
class BatchWork {
  BatchWork({
    required this.title,
    required this.total,
    required this.l10n,
    this.single = false,
    this.onCancel,
    this.onProgress,
    NotificationService? notifications,
  }) : _notifications = notifications ?? NotificationService();

  final String title;
  final int total;
  final AppLocalizations l10n;

  /// Also keep a single expensive file running, such as a lossless conversion.
  final bool single;
  final VoidCallback? onCancel;
  final void Function(int current, String? detail)? onProgress;
  final NotificationService _notifications;
  // A second operation must not stop the first one, including when the
  // first is still finishing a file after Cancel.
  static int _sequence = 0;
  final int _id = 0x4D420000 + _sequence++;
  String get _kind => 'batch_$_id';
  bool get _enabled => total > 1 || (single && total == 1);
  late final _progress = UpdateProgressNotifications(_show);
  String? _detail;
  String _cover = '';

  /// The covers of the last few songs, the newest at the end.
  final _covers = <String>[];
  int _current = 0;
  int _percent = -1;
  bool _cancelled = false;
  bool _finished = false;
  bool get cancelled => _cancelled;

  /// Optional operation-specific outcome, including skipped or failed songs.
  String? summary;
  bool failed = false;

  /// Some songs did not get through, as [summary] says.
  bool incomplete = false;

  void cancel() {
    if (_cancelled || _finished) return;
    _cancelled = true;
    onCancel?.call();
  }

  /// A remote worker stopped independently. Do not send a second stop request.
  void markStopped() => _cancelled = true;

  /// [current] is the one-based item being processed. Only completed work
  /// fills the bar, so the last file starting cannot signal completion.
  /// [cover] is the song's, for the notice.
  void update({
    required int current,
    String? detail,
    double? fraction,
    String? cover,
  }) {
    if (_finished || cancelled || total <= 0) return;
    final index = current.clamp(1, total);
    final percent = (100 * (fraction ?? (index - 1) / total)).floor().clamp(
      0,
      99,
    );
    if (_current == index && _detail == detail && _percent == percent) return;
    _current = index;
    _percent = percent;
    _detail = detail;
    _cover = cover ?? '';
    if (_cover.isNotEmpty) {
      _covers
        ..remove(_cover)
        ..add(_cover);
      if (_covers.length > 3) _covers.removeAt(0);
    }
    onProgress?.call(index, detail);
    if (_enabled) _progress.update(index, percent);
  }

  Future<void> _show(int current, int percent) async {
    final detail = _detail;
    await _notifications.showBatchProgress(
      kind: _kind,
      id: _id,
      title: title,
      body: [
        '$current / $total  •  $percent%',
        if (detail != null && detail.isNotEmpty) detail,
      ].join('\n'),
      detail: [
        '$current/$total',
        if (detail != null && detail.isNotEmpty) detail,
      ].join(' • '),
      progress: percent,
      step: (cover: _cover, done: current - 1, total: total),
    );
  }

  Future<T> run<T>(Future<T> Function() action) async {
    if (!_enabled) {
      try {
        return await action();
      } finally {
        _finished = true;
      }
    }
    try {
      await _notifications.beginBackgroundWork(
        _kind,
        title: title,
        onCancel: cancel,
      );
    } catch (error) {
      debugPrint('Could not start batch notification: $error');
    }
    try {
      return await action();
    } catch (_) {
      failed = true;
      rethrow;
    } finally {
      _finished = true;
      await _progress.finish();
      try {
        await _notifications.endBackgroundWork(
          _kind,
          success: !cancelled && !failed,
        );
      } catch (error) {
        debugPrint('Could not close batch notification: $error');
      }
      final status = cancelled
          ? l10n.linkFileJobCancelled
          : failed
          ? l10n.linkDownloadStatusFailed
          : l10n.linkFileJobCompleted;
      try {
        final actionTitle = title.replaceFirst(RegExp(r'(\.{3}|…)$'), '');
        await _notifications.showBatchResult(
          id: _id,
          title: '$status • $actionTitle',
          body:
              summary ??
              l10n.linkFileJobProgress(
                cancelled || failed ? (_current - 1).clamp(0, total) : total,
                total,
              ),
          covers: _covers.reversed.toList(),
        );
      } catch (error) {
        debugPrint('Could not show batch result: $error');
      }
    }
  }
}
