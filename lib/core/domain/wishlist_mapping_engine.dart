enum MatchMode {
  noneMarked,
  noWishlist,
  fullCoverCombo,
  progressFill,
}

class WishCandidate {
  const WishCandidate({
    required this.id,
    required this.title,
    required this.priceCents,
    required this.isPrimary,
  });

  final String id;
  final String title;
  final int priceCents;
  final bool isPrimary;
}

class SingleWishRatio {
  const SingleWishRatio({
    required this.item,
    required this.ratio,
  });

  final WishCandidate item;
  final double ratio;
}

class WishlistMatchResult {
  const WishlistMatchResult({
    required this.mode,
    required this.avoidableTotalCents,
    this.coveredItems = const [],
    this.remainderCents = 0,
    this.focusItem,
    this.progressRatio = 0.0,
    this.allComparisons = const [],
  });

  final MatchMode mode;
  final int avoidableTotalCents;
  final List<WishCandidate> coveredItems;
  final int remainderCents;
  final WishCandidate? focusItem;
  final double progressRatio;
  final List<SingleWishRatio> allComparisons;
}

/// Maps avoidable spending in integer cents to the user's active Wishlist items.
class WishlistMappingEngine {
  const WishlistMappingEngine._();

  static WishlistMatchResult compute(
    int avoidableTotalCents,
    List<WishCandidate> activeWishes,
  ) {
    if (avoidableTotalCents <= 0) {
      return const WishlistMatchResult(
        mode: MatchMode.noneMarked,
        avoidableTotalCents: 0,
      );
    }

    final validWishes = activeWishes.where((w) => w.priceCents > 0).toList();
    if (validWishes.isEmpty) {
      return WishlistMatchResult(
        mode: MatchMode.noWishlist,
        avoidableTotalCents: avoidableTotalCents,
        remainderCents: avoidableTotalCents,
      );
    }

    final allComparisons = validWishes
        .map((w) => SingleWishRatio(
              item: w,
              ratio: avoidableTotalCents / w.priceCents,
            ))
        .toList()
      ..sort((a, b) {
        if (a.item.isPrimary != b.item.isPrimary) {
          return a.item.isPrimary ? -1 : 1;
        }
        return (a.ratio - 1.0).abs().compareTo((b.ratio - 1.0).abs());
      });

    final primary = validWishes.where((w) => w.isPrimary).firstOrNull;
    final covered = <WishCandidate>[];
    var remaining = avoidableTotalCents;

    if (primary != null && primary.priceCents <= remaining) {
      covered.add(primary);
      remaining -= primary.priceCents;
    }

    final othersDesc = validWishes.where((w) => !covered.contains(w)).toList()
      ..sort((a, b) => b.priceCents.compareTo(a.priceCents));

    for (final wish in othersDesc) {
      if (covered.length >= 3) break;
      if (wish.priceCents <= remaining) {
        covered.add(wish);
        remaining -= wish.priceCents;
      }
    }

    if (covered.isNotEmpty) {
      final uncovered = validWishes.where((w) => !covered.contains(w)).toList();
      WishCandidate? nextTarget;
      if (remaining > 0 && uncovered.isNotEmpty) {
        nextTarget = uncovered.where((w) => w.isPrimary).firstOrNull ??
            (uncovered..sort((a, b) => a.priceCents.compareTo(b.priceCents)))
                .first;
      }
      return WishlistMatchResult(
        mode: MatchMode.fullCoverCombo,
        avoidableTotalCents: avoidableTotalCents,
        coveredItems: covered,
        remainderCents: remaining,
        focusItem: nextTarget,
        progressRatio:
            nextTarget != null ? remaining / nextTarget.priceCents : 0.0,
        allComparisons: allComparisons,
      );
    }

    final nearest = (List<WishCandidate>.from(validWishes)
          ..sort((a, b) => a.priceCents.compareTo(b.priceCents)))
        .first;
    final focus = (primary != null &&
            (avoidableTotalCents / primary.priceCents) >= 0.05)
        ? primary
        : nearest;

    return WishlistMatchResult(
      mode: MatchMode.progressFill,
      avoidableTotalCents: avoidableTotalCents,
      remainderCents: avoidableTotalCents,
      focusItem: focus,
      progressRatio: avoidableTotalCents / focus.priceCents,
      allComparisons: allComparisons,
    );
  }
}
