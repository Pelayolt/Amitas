import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:flutter/material.dart';

/// Proportional tip and discount slider card rendered cleanly without
/// performing any financial arithmetic in the widget layer.
class AdjustmentControlCard extends StatefulWidget {
  /// Creates an [AdjustmentControlCard].
  const AdjustmentControlCard({
    required this.bill,
    required this.summary,
    required this.onTipPercentChanged,
    required this.onDiscountPercentChanged,
    required this.onFixedTipSet,
    required this.onFixedDiscountSet,
    super.key,
  });

  /// Current bill state.
  final Bill bill;

  /// Latest resolved split summary showing exact tip/discount totals.
  final BillSplitSummary summary;

  /// Invoked with integer percent (`0..25`) for proportional tip.
  final ValueChanged<int> onTipPercentChanged;

  /// Invoked with integer percent (`0..50`) for proportional discount.
  final ValueChanged<int> onDiscountPercentChanged;

  /// Invoked when entering a fixed tip amount.
  final ValueChanged<Money?> onFixedTipSet;

  /// Invoked when entering a fixed discount amount.
  final ValueChanged<Money?> onFixedDiscountSet;

  @override
  State<AdjustmentControlCard> createState() => _AdjustmentControlCardState();
}

class _AdjustmentControlCardState extends State<AdjustmentControlCard> {
  AdjustmentKind _selectedKind = AdjustmentKind.tip;

  int get _currentTipPercent {
    final tip = widget.bill.tip;
    if (tip is PercentageAdjustment) {
      return (tip.basisPoints ~/ 100).clamp(0, 25);
    }
    return 0;
  }

  int get _currentDiscountPercent {
    final discount = widget.bill.discount;
    if (discount is PercentageAdjustment) {
      return (discount.basisPoints ~/ 100).clamp(0, 50);
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLocked = widget.bill.isLocked;
    final isTip = _selectedKind == AdjustmentKind.tip;
    final currentPercent =
        isTip ? _currentTipPercent : _currentDiscountPercent;
    final maxPercent = isTip ? 25 : 50;
    final activeAmount =
        isTip ? widget.summary.tipTotal : widget.summary.discountTotal;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: SegmentedButton<AdjustmentKind>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: AdjustmentKind.tip,
                        label: Text('Propina'),
                      ),
                      ButtonSegment(
                        value: AdjustmentKind.discount,
                        label: Text('Descuento'),
                      ),
                    ],
                    selected: {_selectedKind},
                    onSelectionChanged: (selection) {
                      setState(() => _selectedKind = selection.first);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  isTip
                      ? '+${activeAmount.format()}'
                      : activeAmount.format(),
                  style: AppTheme.tabularPriceStyle(
                    theme.textTheme.titleMedium,
                    color: isTip
                        ? theme.colorScheme.primary
                        : AppTheme.balancedGreen,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '$currentPercent %',
                  style: AppTheme.tabularPriceStyle(theme.textTheme.labelLarge),
                ),
                Expanded(
                  child: Slider(
                    value: currentPercent.toDouble(),
                    max: maxPercent.toDouble(),
                    divisions: maxPercent,
                    label: '$currentPercent %',
                    onChanged: isLocked
                        ? null
                        : (value) {
                            final intPercent = value.round();
                            if (isTip) {
                              widget.onTipPercentChanged(intPercent);
                            } else {
                              widget.onDiscountPercentChanged(intPercent);
                            }
                          },
                  ),
                ),
                IconButton(
                  tooltip: 'Importe fijo (€)',
                  onPressed: isLocked ? null : () => _promptFixedAmount(isTip),
                  icon: const Icon(Icons.euro_rounded, size: 20),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final preset in const [0, 5, 10, 15])
                  ChoiceChip(
                    label: Text('$preset %'),
                    selected: currentPercent == preset &&
                        (isTip
                            ? widget.bill.tip is! FixedAmountAdjustment
                            : widget.bill.discount is! FixedAmountAdjustment),
                    onSelected: isLocked
                        ? null
                        : (_) {
                            if (isTip) {
                              widget.onTipPercentChanged(preset);
                            } else {
                              widget.onDiscountPercentChanged(preset);
                            }
                          },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _promptFixedAmount(bool isTip) async {
    final parsed = await showDialog<Money>(
      context: context,
      builder: (_) => _FixedAmountDialog(
        isTip: isTip,
        currencyCode: widget.bill.currencyCode,
      ),
    );

    if (parsed == null) return;
    if (isTip) {
      widget.onFixedTipSet(parsed);
    } else {
      widget.onFixedDiscountSet(parsed);
    }
  }
}

class _FixedAmountDialog extends StatefulWidget {
  const _FixedAmountDialog({
    required this.isTip,
    required this.currencyCode,
  });

  final bool isTip;
  final String currencyCode;

  @override
  State<_FixedAmountDialog> createState() => _FixedAmountDialogState();
}

class _FixedAmountDialogState extends State<_FixedAmountDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isTip ? 'Propina fija' : 'Descuento fijo'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Importe (${widget.currencyCode})',
          hintText: '5,00',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final value = Money.tryParse(
              _controller.text,
              currencyCode: widget.currencyCode,
            );
            if (value != null && !value.isNegative) {
              Navigator.of(context).pop(value);
            }
          },
          child: const Text('Aplicar'),
        ),
      ],
    );
  }
}
