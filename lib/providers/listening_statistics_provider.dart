import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/services/listening_statistics.dart';

final listeningSummaryProvider = FutureProvider.autoDispose
    .family<ListeningSummary, ({int days, int year})>((ref, period) async {
      await listeningRecorder.flush();
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final start = period.days == 0
          ? DateTime(period.year)
          : DateTime(now.year, now.month, now.day - period.days + 1);
      final end = period.days == 0 ? DateTime(period.year + 1) : tomorrow;
      return ListeningStatisticsStore.instance.load(start, end);
    });

/// A window of the record as the touch page's chart shows it.
final listeningChartProvider = FutureProvider.autoDispose
    .family<ListeningChart, ListeningWindow>((ref, window) async {
      await listeningRecorder.flush();
      return ListeningStatisticsStore.instance.read(
        (db) => readListeningChart(db, window, DateTime.now()),
      );
    });

/// The same window with what each of its bars is made of, for a computer's
/// chart, where any run of bars can be chosen.
final listeningSpansProvider = FutureProvider.autoDispose
    .family<ListeningSpans, ListeningWindow>((ref, window) async {
      final chart = await ref.watch(listeningChartProvider(window).future);
      return ListeningStatisticsStore.instance.read(
        (db) => readListeningSpans(db, chart, DateTime.now()),
      );
    });

/// The songs and artists of a day or a month chosen in the chart.
final listeningBarProvider = FutureProvider.autoDispose
    .family<ListeningSummary, ({DateTime start, DateTime end})>(
      (ref, bar) => ListeningStatisticsStore.instance.load(bar.start, bar.end),
    );
