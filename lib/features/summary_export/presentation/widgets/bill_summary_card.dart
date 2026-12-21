import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:flutter/material.dart';

/// High-contrast visual receipt summary card designed to be rendered inside a
/// `RepaintBoundary` and exported as a clean PNG for WhatsApp.
class BillSummaryCard extends StatelessWidget {
  /// Creates a [BillSummaryCard].
  const BillSummaryCard({
    required this.bill,
    required this.summary,
    super.key,
  });

  /// Source bill metadata.
  final Bill bill;

  /// Pre-computed penny-exact split summary.
  final BillSplitSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE6DED6)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(14),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: const BoxDecoration(
                color: AppTheme.brandSeed,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bill.title.trim().isEmpty ? 'Cuenta' : bill.title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatDate(bill.createdAt),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withAlpha(220),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(42),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      summary.grandTotal.format(),
                      style: AppTheme.tabularPriceStyle(
                        theme.textTheme.titleMedium,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (summary.participantShares.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Sin comensales asignados todavía.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    for (var i = 0; i < summary.participantShares.length; i++)
                      _SummaryDinerBlock(
                        share: summary.participantShares[i],
                        showDivider: i < summary.participantShares.length - 1,
                      ),
                  const Divider(height: 28),
                  _TotalsRow(
                    label: 'Subtotal',
                    value: summary.itemsSubtotal.format(),
                  ),
                  if (!summary.discountTotal.isZero) ...[
                    const SizedBox(height: 4),
                    _TotalsRow(
                      label: 'Descuento',
                      value: summary.discountTotal.format(),
                      valueColor: AppTheme.balancedGreen,
                    ),
                  ],
                  if (!summary.tipTotal.isZero) ...[
                    const SizedBox(height: 4),
                    _TotalsRow(
                      label: 'Propina',
                      value: '+${summary.tipTotal.format()}',
                      valueColor: AppTheme.brandSeed,
                    ),
                  ],
                  const SizedBox(height: 8),
                  _TotalsRow(
                    label: 'TOTAL CUENTA',
                    value: summary.grandTotal.format(),
                    isEmphasized: true,
                  ),
                  if (!summary.isFullyAssigned) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.pendingAmber.withAlpha(25),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Pendiente por asignar: '
                        '${summary.unassignedTotal.format()}',
                        style: AppTheme.tabularPriceStyle(
                          theme.textTheme.bodySmall,
                          color: AppTheme.pendingAmber,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.receipt_long_rounded,
                        size: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Dividido al céntimo con A Mitas',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day/$month/${local.year}';
  }
}

class _SummaryDinerBlock extends StatelessWidget {
  const _SummaryDinerBlock({
    required this.share,
    required this.showDivider,
  });

  final ParticipantShare share;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = AppTheme.avatarColorFor(share.participant.colorIndex);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: color,
              child: Text(
                share.participant.initials,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                share.participant.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              share.total.format(),
              style: AppTheme.tabularPriceStyle(
                theme.textTheme.titleMedium,
                color: color,
              ),
            ),
          ],
        ),
        if (share.allocations.isNotEmpty ||
            !share.discountShare.isZero ||
            !share.tipShare.isZero)
          Padding(
            padding: const EdgeInsets.only(left: 42, top: 6),
            child: Column(
              children: [
                for (final alloc in share.allocations)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            alloc.totalItemShares > 1
                                ? '${alloc.itemName} '
                                    '(${alloc.shares}/${alloc.totalItemShares})'
                                : alloc.itemName,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text(
                          alloc.amount.format(),
                          style: AppTheme.tabularPriceStyle(
                            theme.textTheme.bodySmall,
                            fontWeight: FontWeight.w500,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!share.discountShare.isZero)
                  _AdjustmentSubRow(
                    label: 'Descuento proporcional',
                    value: share.discountShare.format(),
                    color: AppTheme.balancedGreen,
                  ),
                if (!share.tipShare.isZero)
                  _AdjustmentSubRow(
                    label: 'Propina proporcional',
                    value: '+${share.tipShare.format()}',
                    color: AppTheme.brandSeed,
                  ),
              ],
            ),
          ),
        if (showDivider) const Divider(height: 20),
      ],
    );
  }
}

class _AdjustmentSubRow extends StatelessWidget {
  const _AdjustmentSubRow({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
          Text(
            value,
            style: AppTheme.tabularPriceStyle(
              theme.textTheme.bodySmall,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalsRow extends StatelessWidget {
  const _TotalsRow({
    required this.label,
    required this.value,
    this.isEmphasized = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool isEmphasized;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = isEmphasized
        ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)
        : theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );

    return Row(
      children: [
        Expanded(child: Text(label, style: textStyle)),
        Text(
          value,
          style: AppTheme.tabularPriceStyle(
            textStyle,
            fontWeight: isEmphasized ? FontWeight.w800 : FontWeight.w600,
            color: valueColor ?? textStyle?.color,
          ),
        ),
      ],
    );
  }
}
