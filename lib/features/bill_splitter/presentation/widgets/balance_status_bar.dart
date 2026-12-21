import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:flutter/material.dart';

/// Fixed top reconciliation bar showing remaining unassigned balance and
/// item count until the bill balances at `0,00 €`.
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

  @override
  Widget build(BuildContext context) {
    final isBalanced = summary.isFullyAssigned;
    final accentColor =
        isBalanced ? AppTheme.balancedGreen : AppTheme.pendingAmber;
    final bgColor = isBalanced
        ? AppTheme.balancedGreen.withAlpha(26)
        : AppTheme.pendingAmber.withAlpha(28);

    final count = summary.unassignedItemsCount;
    final itemLabel = count == 1 ? '1 artículo' : '$count artículos';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          bottom: BorderSide(color: accentColor.withAlpha(70)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isBalanced
                ? Icons.check_circle_rounded
                : Icons.pending_actions_rounded,
            color: accentColor,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isBalanced
                  ? 'Cuenta cuadrada · 0,00 € por asignar'
                  : 'Faltan ${summary.unassignedTotal.format()} por asignar '
                      '($itemLabel)',
              style: AppTheme.tabularPriceStyle(
                Theme.of(context).textTheme.bodyMedium,
                color: accentColor,
              ),
            ),
          ),
          if (!isBalanced && canDistributeOrphans) ...[
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: onDistributeOrphans,
              style: TextButton.styleFrom(
                foregroundColor: accentColor,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.groups_rounded, size: 18),
              label: const Text('Repartir resto'),
            ),
          ],
        ],
      ),
    );
  }
}
