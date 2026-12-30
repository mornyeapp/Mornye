import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import '../integration_test/performance_probe.dart';

FrameTiming _frame(int buildUs, int rasterUs, {int at = 0}) => FrameTiming(
  vsyncStart: at,
  buildStart: at,
  buildFinish: at + buildUs,
  rasterStart: at + buildUs,
  rasterFinish: at + buildUs + rasterUs,
  rasterFinishWallTime: at + buildUs + rasterUs,
);

void main() {
  test('short phases can still leave gaps in continuous motion', () {
    final frames = [
      for (final at in [0, 8333, 16667, 33334, 41667]) _frame(900, 800, at: at),
    ];
    expect(
      summarizeFrameBudget(frames, refreshHz: 120)['over_budget_frames'],
      0,
    );
    final spacing = summarizeFrameSpacing(frames, refreshHz: 120);
    expect(spacing['intervals'], 4);
    expect(spacing['over_1_5_periods'], 1);
    expect(spacing['max_ms'], 16.667);
    expect(summarizeFrameSpacing(frames, refreshHz: 60)['over_1_5_periods'], 0);
    expect(summarizeFrameSpacing([], refreshHz: 0)['max_ms'], 0);
  });

  test('90 and 120 Hz expose frames that fit the 60 Hz reference', () {
    final frames = [
      _frame(7000, 7000),
      _frame(10000, 10000),
      _frame(15000, 4000),
    ];
    final at60 = summarizeFrameBudget(frames, refreshHz: 60);
    final at90 = summarizeFrameBudget(frames, refreshHz: 90);
    final at120 = summarizeFrameBudget(frames, refreshHz: 120);
    expect(at60['over_budget_frames'], 0);
    expect(at90['over_budget_frames'], 1);
    expect(at120['over_budget_frames'], 2);
    expect(at120['build_over_budget_frames'], 2);
    expect(at120['raster_over_budget_frames'], 1);
    expect(at120['over_budget_percent'], closeTo(200 / 3, 0.001));
    expect(at60['total_over_budget_frames'], 2);
  });

  test('reports a 60 Hz cadence separately from a 120 Hz display', () {
    final frames = [
      for (final at in [10, 16676, 33343, 50010, 83343])
        _frame(900, 800, at: at),
    ];
    final spacing = summarizeFrameSpacing(frames, refreshHz: 120);
    expect(spacing['refresh_hz'], 120);
    expect(spacing['median_ms'], 16.667);
    expect(spacing['over_1_5_periods'], 4);
    expect(spacing['over_1_5_by_hz'], {'60': 1, '90': 3, '120': 4});
    expect(spacing['vsync_us'], [10, 16676, 33343, 50010, 83343]);
    expect(
      summarizeFrameSpacing([frames.first], refreshHz: 120)['median_ms'],
      0,
    );
  });

  test('idle reports and invalid refresh rates stay finite', () {
    for (final hz in [0.0, -1.0, double.nan, double.infinity]) {
      final summary = summarizeFrameBudget([], refreshHz: hz);
      expect(summary['refresh_hz'], 60);
      expect(summary['over_budget_frames'], 0);
      expect(summary['over_budget_percent'], 0);
      expect(summary['budget_ms'], closeTo(1000 / 60, 0.001));
    }
  });
}
