import 'dart:math' as math;

class MagnitudeScaleResult {
  const MagnitudeScaleResult({
    required this.ratio,
    required this.overScale,
  });

  final double ratio;
  final bool overScale;
}

class SensoryTier {
  const SensoryTier({
    required this.level,
    required this.fontSize,
    required this.fontWeightIndex,
  });

  /// 1 (light) .. 4 (heavy)
  final int level;
  final double fontSize;
  final int fontWeightIndex;
}

/// Pure math engine for Worthly's power-law magnitude scale and 4-tier sensory feedback.
class MagnitudeScaleEngine {
  const MagnitudeScaleEngine._();

  static const int fallbackFullScaleCents = 60000; // ¥600 when budget is unset
  static const int fallbackSensoryAnchorCents = 20000; // ¥200 when budget is unset

  static int fullScaleCents(int monthlyBudgetCents) {
    if (monthlyBudgetCents <= 0) return fallbackFullScaleCents;
    return math.max(50000, (monthlyBudgetCents * 0.12).round());
  }

  static int sensoryAnchorCents(int monthlyBudgetCents) {
    if (monthlyBudgetCents <= 0) return fallbackSensoryAnchorCents;
    return math.max(10000, (monthlyBudgetCents * 0.035).round());
  }

  static MagnitudeScaleResult computeScale(
    int amountCents, {
    required int monthlyBudgetCents,
  }) {
    final full = fullScaleCents(monthlyBudgetCents);
    if (amountCents <= 0) {
      return const MagnitudeScaleResult(ratio: 0.04, overScale: false);
    }
    final raw = math.pow(amountCents / full, 0.62).toDouble();
    return MagnitudeScaleResult(
      ratio: raw.clamp(0.04, 1.0),
      overScale: amountCents > full,
    );
  }

  static SensoryTier computeSensoryTier(
    int amountCents, {
    required int monthlyBudgetCents,
  }) {
    final anchor = sensoryAnchorCents(monthlyBudgetCents);
    if (amountCents >= anchor * 3) {
      return const SensoryTier(level: 4, fontSize: 46, fontWeightIndex: 700);
    }
    if (amountCents >= anchor) {
      return const SensoryTier(level: 3, fontSize: 42, fontWeightIndex: 600);
    }
    if (amountCents >= (anchor * 0.25).round()) {
      return const SensoryTier(level: 2, fontSize: 38, fontWeightIndex: 500);
    }
    return const SensoryTier(level: 1, fontSize: 34, fontWeightIndex: 400);
  }
}
