import 'dart:math' as math;

import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:flutter/material.dart';

/// Boutique receipt PNG summary card («Ticket Sobremesa Atlántica»).
///
/// Always rendered on crisp warm ivory paper (`#FAF6EE`) with an Atlantic Ink
/// (`#112233`) header, split-circle monogram, olive «CUENTA CUADRADA» stamp,
/// and micro-serrated bottom edge so it looks unmistakable in both Light and
/// Dark WhatsApp chats after image compression.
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

  static const Color _paper = AppTheme.boutiquePaper;
  static const Color _ink = AppTheme.atlanticInk;
  static const Color _mutedInk = Color(0xFF556270);
  static const Color _rule = Color(0xFFE2D9C8);
  static const Color _vermut = AppTheme.brandSeed;
  static const Color _olive = AppTheme.balancedGreen;
  static const Color _amber = AppTheme.pendingAmber;

  @override
  Widget build(BuildContext context) {
    final outerBg = context.amitasColors.canvas;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(24),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Atlantic Ink editorial ticket header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
              color: _ink,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const AmitasMark(
                        size: 24,
                        primaryColor: Color(0xFFF2643D),
                        secondaryColor: Color(0xFFFAF6EE),
                        sparkColor: Color(0xFF34D399),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'A MITAS',
                        style: TextStyle(
                          color: Color(0xCCFAF6EE),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.6,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _formatDate(bill.createdAt),
                        style: const TextStyle(
                          color: Color(0xBBFAF6EE),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          bill.title.trim().isEmpty ? 'Cuenta' : bill.title,
                          style: const TextStyle(
                            color: Color(0xFFFFFDF9),
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _vermut,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          summary.grandTotal.format(),
                          style: AppTheme.tabularPriceStyle(
                            const TextStyle(fontSize: 15),
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Warm boutique paper receipt body
            Container(
              color: _paper,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (summary.participantShares.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        'Sin comensales asignados todavía.',
                        style: TextStyle(color: _mutedInk),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    for (var i = 0; i < summary.participantShares.length; i++)
                      _SummaryDinerBlock(
                        share: summary.participantShares[i],
                        showDivider: i < summary.participantShares.length - 1,
                      ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: _DashedReceiptRule(color: _rule),
                  ),
                  _TotalsRow(
                    label: 'Subtotal',
                    value: summary.itemsSubtotal.format(),
                  ),
                  if (!summary.discountTotal.isZero) ...[
                    const SizedBox(height: 5),
                    _TotalsRow(
                      label: 'Descuento',
                      value: summary.discountTotal.format(),
                      valueColor: _olive,
                    ),
                  ],
                  if (!summary.tipTotal.isZero) ...[
                    const SizedBox(height: 5),
                    _TotalsRow(
                      label: 'Propina',
                      value: '+${summary.tipTotal.format()}',
                      valueColor: _vermut,
                    ),
                  ],
                  const SizedBox(height: 10),
                  _TotalsRow(
                    label: 'TOTAL CUENTA',
                    value: summary.grandTotal.format(),
                    isEmphasized: true,
                  ),
                  if (!summary.isFullyAssigned) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFCF0DD),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Pendiente por asignar: '
                        '${summary.unassignedTotal.format()}',
                        style: AppTheme.tabularPriceStyle(
                          const TextStyle(fontSize: 12.5),
                          color: _amber,
                        ),
                      ),
                    ),
                  ] else if (summary.participantShares.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Center(
                      child: Transform.rotate(
                        angle: -5 * math.pi / 180,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: _olive, width: 1.6),
                            color: const Color(0xFFE2F4EC),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.verified_rounded,
                                size: 14,
                                color: _olive,
                              ),
                              SizedBox(width: 5),
                              Text(
                                'CUENTA CUADRADA',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1,
                                  color: _olive,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AmitasMark(
                        size: 14,
                        primaryColor: _vermut,
                        secondaryColor: _ink,
                        sparkColor: _olive,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Dividido al céntimo con A Mitas',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _mutedInk,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            TicketSerratedEdge(
              paperColor: _paper,
              backdropColor: outerBg,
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

class _DashedReceiptRule extends StatelessWidget {
  const _DashedReceiptRule({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final count = (constraints.maxWidth / 9).floor().clamp(6, 80);
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < count; i++)
              Container(
                width: 4.5,
                height: 1.3,
                color: color,
              ),
          ],
        );
      },
    );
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
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                share.participant.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: BillSummaryCard._ink,
                ),
              ),
            ),
            Text(
              share.total.format(),
              style: AppTheme.tabularPriceStyle(
                const TextStyle(fontSize: 16.5),
                fontWeight: FontWeight.w800,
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
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: BillSummaryCard._mutedInk,
                            ),
                          ),
                        ),
                        Text(
                          alloc.amount.format(),
                          style: AppTheme.tabularPriceStyle(
                            const TextStyle(fontSize: 12.5),
                            fontWeight: FontWeight.w600,
                            color: BillSummaryCard._mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!share.discountShare.isZero)
                  _AdjustmentSubRow(
                    label: 'Descuento proporcional',
                    value: share.discountShare.format(),
                    color: BillSummaryCard._olive,
                  ),
                if (!share.tipShare.isZero)
                  _AdjustmentSubRow(
                    label: 'Propina proporcional',
                    value: '+${share.tipShare.format()}',
                    color: BillSummaryCard._vermut,
                  ),
              ],
            ),
          ),
        if (showDivider)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 11),
            child: Divider(height: 1, color: BillSummaryCard._rule),
          ),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            value,
            style: AppTheme.tabularPriceStyle(
              const TextStyle(fontSize: 12.5),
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
    final textStyle = TextStyle(
      fontSize: isEmphasized ? 15.5 : 13.5,
      fontWeight: isEmphasized ? FontWeight.w900 : FontWeight.w600,
      letterSpacing: isEmphasized ? 0.3 : 0,
      color: isEmphasized ? BillSummaryCard._ink : BillSummaryCard._mutedInk,
    );

    return Row(
      children: [
        Expanded(child: Text(label, style: textStyle)),
        Text(
          value,
          style: AppTheme.tabularPriceStyle(
            textStyle,
            fontWeight: isEmphasized ? FontWeight.w900 : FontWeight.w700,
            color: valueColor ?? textStyle.color,
          ),
        ),
      ],
    );
  }
}
