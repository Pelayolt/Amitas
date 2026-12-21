import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Compact modern reconciliation capsule showing animated assignment progress
/// and remaining balance until the bill settles at `0,00 €`.
class BalanceStatusBar extends StatelessWidget {
  /// Creates a [BalanceStatusBar].
  const BalanceStatusBar({
    required this.summary,
    required this.canDistributeOrphans,
    required this.onDistributeOrphans,
    super.key,
  });

  /// Current exact split summary.
  final BillSplitSummary summary;

  /// Whether the host can distribute orphan items across diners right now.
  final bool canDistributeOrphans;

  /// Callback invoked when tapping "Repartir resto".
  final VoidCallback onDistributeOrphans;

  double get _assignedProgress {
    final total = summary.itemsSubtotal.cents;
    if (total <= 0) return summary.isFullyAssigned ? 1 : 0;
    final assigned = total - summary.unassignedTotal.cents;
    // Clamp robustly when tip/discount adjustments exist.
    if (summary.isFullyAssigned) return 1;
    final raw = (assigned / total).clamp(0.0, 0.98);
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final isBalanced = summary.isFullyAssigned;
    final accentColor = isBalanced ? colors.success : colors.pending;
    final bgColor = isBalanced ? colors.successSoft : colors.pendingSoft;

    final count = summary.unassignedItemsCount;
    final itemLabel = count == 1 ? '1 artículo' : '$count artículos';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accentColor.withAlpha(64)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Icon(
                    isBalanced
                        ? Icons.check_circle_rounded
                        : Icons.pie_chart_outline_rounded,
                    key: ValueKey(isBalanced),
                    color: accentColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    isBalanced
                        ? 'Cuenta cuadrada · 0,00 € por asignar'
                        : 'Faltan ${summary.unassignedTotal.format()} '
                            'por asignar ($itemLabel)',
                    style: AppTheme.tabularPriceStyle(
                      Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 13,
                          ),
                      color: accentColor,
                    ),
                  ),
                ),
                if (!isBalanced && canDistributeOrphans) ...[
                  const SizedBox(width: 8),
                  Material(
                    color: accentColor.withAlpha(32),
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        onDistributeOrphans();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.groups_rounded,
                              size: 15,
                              color: accentColor,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Repartir resto',
                              style: TextStyle(
                                color: accentColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 4,
                color: accentColor.withAlpha(36),
                alignment: Alignment.centerLeft,
                child: AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  widthFactor: _assignedProgress,
                  child: Container(
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
