import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_state.dart';
import 'package:amitas/features/receipt_scanner/presentation/widgets/item_editor_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Opens a tactile bottom sheet to split a single dish among multiple diners
/// (1/N shares or unit counts) and edit/delete the item live.
Future<void> showItemShareSheet(
  BuildContext context, {
  required String itemId,
}) {
  final cubit = context.read<BillSplitterCubit>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: _ItemShareSheetBody(itemId: itemId),
    ),
  );
}

class _ItemShareSheetBody extends StatelessWidget {
  const _ItemShareSheetBody({required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;

    return BlocBuilder<BillSplitterCubit, BillSplitterState>(
      builder: (context, state) {
        if (state is! BillSplitterActive) return const SizedBox.shrink();
        final item = state.bill.findItemById(itemId);
        if (item == null) return const SizedBox.shrink();

        final cubit = context.read<BillSplitterCubit>();
        final detail = state.summary.itemDetails.firstWhere(
          (d) => d.item.id == item.id,
        );
        final isPerUnit =
            item.allocationMode == ItemAllocationMode.perUnit &&
            item.quantity > 1;
        final isLocked = state.bill.isLocked;

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${item.quantity}x · ${item.totalPrice.format()}'
                            '${isPerUnit ? ' · Quedan '
                                '${detail.remainingUnits}' : ''}',
                            style: AppTheme.tabularPriceStyle(
                              Theme.of(context).textTheme.bodyMedium,
                              color: colors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isLocked) ...[
                      IconButton(
                        tooltip: 'Editar plato',
                        style: IconButton.styleFrom(
                          backgroundColor: colors.inset,
                          foregroundColor: colors.ink,
                        ),
                        onPressed: () => _editItem(context, cubit, item),
                        icon: const Icon(Icons.edit_outlined, size: 19),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Eliminar plato',
                        style: IconButton.styleFrom(
                          backgroundColor:
                              Theme.of(context).colorScheme.errorContainer,
                          foregroundColor: Theme.of(context).colorScheme.error,
                        ),
                        onPressed: () {
                          HapticFeedback.mediumImpact();
                          cubit.removeItem(item.id);
                          Navigator.of(context).pop();
                        },
                        icon: const Icon(Icons.delete_outline, size: 19),
                      ),
                    ],
                  ],
                ),
                if (item.quantity > 1 && !isLocked) ...[
                  const SizedBox(height: 14),
                  SlidingPillSwitcher<ItemAllocationMode>(
                    selected: item.allocationMode,
                    options: const [
                      PillOption(
                        value: ItemAllocationMode.perUnit,
                        label: 'Por unidades',
                      ),
                      PillOption(
                        value: ItemAllocationMode.shared,
                        label: 'Compartido al centro',
                      ),
                    ],
                    onChanged: (mode) {
                      cubit.updateItem(item.copyWith(allocationMode: mode));
                    },
                  ),
                ],
                const SizedBox(height: 16),
                if (state.bill.participants.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.inset,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      'Añade comensales en la barra superior para repartir '
                      'este plato.',
                      style: TextStyle(color: colors.inkMuted),
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  if (!isLocked && !isPerUnit)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          _assignToEveryone(cubit, state.bill, item.id);
                        },
                        icon: const Icon(Icons.groups_rounded, size: 18),
                        label: const Text('Compartir entre todos'),
                      ),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.inset.withAlpha(140),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        for (var i = 0;
                            i < state.bill.participants.length;
                            i++) ...[
                          _ParticipantShareRow(
                            participantName: state.bill.participants[i].name,
                            initials: state.bill.participants[i].initials,
                            avatarColor: AppTheme.avatarColorFor(
                              state.bill.participants[i].colorIndex,
                            ),
                            shares: state.bill.sharesFor(
                              itemId: item.id,
                              participantId: state.bill.participants[i].id,
                            ),
                            allocatedText: detail
                                    .amountByParticipantId[
                                        state.bill.participants[i].id]
                                    ?.format() ??
                                '0,00 €',
                            canIncrement: !isLocked &&
                                (!isPerUnit || detail.remainingUnits > 0),
                            canDecrement: !isLocked &&
                                state.bill.sharesFor(
                                      itemId: item.id,
                                      participantId:
                                          state.bill.participants[i].id,
                                    ) >
                                    0,
                            onSetShares: (nextShares) {
                              HapticFeedback.selectionClick();
                              cubit.setItemClaim(
                                itemId: item.id,
                                participantId: state.bill.participants[i].id,
                                selected: nextShares > 0,
                                shares: nextShares,
                              );
                            },
                          ),
                          if (i < state.bill.participants.length - 1)
                            Divider(height: 1, color: colors.hairline),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editItem(
    BuildContext context,
    BillSplitterCubit cubit,
    BillItem item,
  ) async {
    final result = await showItemEditorSheet(
      context,
      existingItem: item,
      currencyCode: item.totalPrice.currencyCode,
    );
    if (result == null) return;
    cubit.updateItem(
      item.copyWith(
        name: result.name,
        totalPrice: result.totalPrice,
        quantity: result.quantity,
        allocationMode: result.allocationMode,
      ),
    );
  }

  void _assignToEveryone(
    BillSplitterCubit cubit,
    Bill bill,
    String itemId,
  ) {
    for (final participant in bill.participants) {
      cubit.setItemClaim(
        itemId: itemId,
        participantId: participant.id,
        selected: true,
      );
    }
  }
}

class _ParticipantShareRow extends StatelessWidget {
  const _ParticipantShareRow({
    required this.participantName,
    required this.initials,
    required this.avatarColor,
    required this.shares,
    required this.allocatedText,
    required this.canIncrement,
    required this.canDecrement,
    required this.onSetShares,
  });

  final String participantName;
  final String initials;
  final Color avatarColor;
  final int shares;
  final String allocatedText;
  final bool canIncrement;
  final bool canDecrement;
  final ValueChanged<int> onSetShares;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: avatarColor,
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  participantName,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
                Text(
                  allocatedText,
                  style: AppTheme.tabularPriceStyle(
                    const TextStyle(fontSize: 12.5),
                    color: shares > 0 ? avatarColor : colors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  onPressed:
                      canDecrement ? () => onSetShares(shares - 1) : null,
                  icon: const Icon(Icons.remove_rounded, size: 18),
                ),
                SizedBox(
                  width: 26,
                  child: Text(
                    '$shares',
                    textAlign: TextAlign.center,
                    style: AppTheme.tabularPriceStyle(
                      const TextStyle(fontSize: 15),
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  onPressed:
                      canIncrement ? () => onSetShares(shares + 1) : null,
                  icon: const Icon(Icons.add_rounded, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
