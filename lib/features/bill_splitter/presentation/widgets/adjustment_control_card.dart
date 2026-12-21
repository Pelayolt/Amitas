import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Modern proportional tip and discount control card using our sliding pill
/// switcher, crisp quick-percentage pills, and haptic slider.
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
    final colors = context.amitasColors;
    final isLocked = widget.bill.isLocked;
    final isTip = _selectedKind == AdjustmentKind.tip;
    final currentPercent =
        isTip ? _currentTipPercent : _currentDiscountPercent;
    final maxPercent = isTip ? 25 : 50;
    final activeAmount =
        isTip ? widget.summary.tipTotal : widget.summary.discountTotal;
    final isFixed = isTip
        ? widget.bill.tip is FixedAmountAdjustment
        : widget.bill.discount is FixedAmountAdjustment;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: SlidingPillSwitcher<AdjustmentKind>(
                    height: 40,
                    selected: _selectedKind,
                    options: const [
                      PillOption(value: AdjustmentKind.tip, label: 'Propina'),
                      PillOption(
                        value: AdjustmentKind.discount,
                        label: 'Descuento',
                      ),
                    ],
                    onChanged: (next) => setState(() => _selectedKind = next),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  isTip ? '+${activeAmount.format()}' : activeAmount.format(),
                  style: AppTheme.tabularPriceStyle(
                    const TextStyle(fontSize: 17),
                    fontWeight: FontWeight.w800,
                    color: isTip ? colors.vermut : colors.success,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    '$currentPercent %',
                    style: AppTheme.tabularPriceStyle(
                      const TextStyle(fontSize: 14),
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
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
                            if (intPercent != currentPercent) {
                              HapticFeedback.selectionClick();
                            }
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
                  style: IconButton.styleFrom(
                    backgroundColor:
                        isFixed ? colors.vermutSoft : colors.inset,
                    foregroundColor: isFixed ? colors.vermut : colors.ink,
                    minimumSize: const Size(38, 38),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: isLocked ? null : () => _promptFixedAmount(isTip),
                  icon: const Icon(Icons.euro_rounded, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final preset in const [0, 5, 10, 15])
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text('$preset %'),
                    selected: currentPercent == preset && !isFixed,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: currentPercent == preset && !isFixed
                          ? colors.vermut
                          : colors.ink,
                    ),
                    onSelected: isLocked
                        ? null
                        : (_) {
                            HapticFeedback.selectionClick();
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
