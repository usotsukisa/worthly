import 'package:flutter/services.dart';
import '../domain/magnitude_scale_engine.dart';

/// Silent 4-tier adaptive haptic service anchored to monthly budget.
class MagnitudeHapticsService {
  const MagnitudeHapticsService._();

  static const instance = MagnitudeHapticsService._();

  Future<void> triggerKeyTap({required bool enabled}) async {
    if (!enabled) return;
    await HapticFeedback.selectionClick();
  }

  Future<void> triggerTierCross(
    SensoryTier tier, {
    required bool enabled,
  }) async {
    if (!enabled) return;
    switch (tier.level) {
      case 1:
        await HapticFeedback.selectionClick();
      case 2:
        await HapticFeedback.lightImpact();
      case 3:
        await HapticFeedback.mediumImpact();
      case 4:
        await HapticFeedback.heavyImpact();
    }
  }

  Future<void> triggerCommit(
    SensoryTier tier, {
    required bool enabled,
  }) async {
    if (!enabled) return;
    switch (tier.level) {
      case 1:
        await HapticFeedback.lightImpact();
      case 2:
        await HapticFeedback.mediumImpact();
      case 3:
        await HapticFeedback.heavyImpact();
      case 4:
        // Heavy double-pulse weight feel for significant single-entry amounts.
        await HapticFeedback.heavyImpact();
        await Future<void>.delayed(const Duration(milliseconds: 55));
        await HapticFeedback.heavyImpact();
    }
  }
}
