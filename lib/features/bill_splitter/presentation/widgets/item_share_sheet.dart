import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_state.dart';
import 'package:amitas/features/receipt_scanner/presentation/widgets/item_editor_sheet.dart';
import 'package:flutter/material.dart';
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
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${item.quantity}x · ${item.totalPrice.format()}'
                            '${isPerUnit ? ' · Quedan '
                                '${detail.remainingUnits}' : ''}',
                            style: AppTheme.tabularPriceStyle(
                              Theme.of(context).textTheme.bodyMedium,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isLocked) ...[
                      IconButton(
                        tooltip: 'Editar plato',
                        onPressed: () => _editItem(context, cubit, item),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: 'Eliminar plato',
                        onPressed: () {
                          cubit.removeItem(item.id);
                          Navigator.of(context).pop();
                        },
                        icon: Icon(
                          Icons.delete_outline,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
                if (item.quantity > 1 && !isLocked) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<ItemAllocationMode>(
                    segments: const [
                      ButtonSegment(
                        value: ItemAllocationMode.perUnit,
                        label: Text('Por unidades'),
                      ),
                      ButtonSegment(
                        value: ItemAllocationMode.shared,
                        label: Text('Compartido al centro'),
                      ),
                    ],
                    selected: {item.allocationMode},
                    onSelectionChanged: (selection) {
                      cubit.updateItem(
                        item.copyWith(allocationMode: selection.first),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 14),
                if (state.bill.participants.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Añade comensales en la barra superior para repartir '
                      'este plato.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  if (!isLocked && !isPerUnit)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () =>
                            _assignToEveryone(cubit, state.bill, item.id),
                        icon: const Icon(Icons.groups_rounded, size: 18),
                        label: const Text('Compartir entre todos'),
                      ),
                    ),
                  for (final participant in state.bill.participants)
                    _ParticipantShareRow(
                      participantName: participant.name,
                      initials: participant.initials,
                      avatarColor:
                          AppTheme.avatarColorFor(participant.colorIndex),
                      shares: state.bill.sharesFor(
                        itemId: item.id,
                        participantId: participant.id,
                      ),
                      allocatedText: detail
                              .amountByParticipantId[participant.id]
                              ?.format() ??
                          '0,00 €',
                      canIncrement: !isLocked &&
                          (!isPerUnit || detail.remainingUnits > 0),
                      canDecrement: !isLocked &&
                          state.bill.sharesFor(
                                itemId: item.id,
                                participantId: participant.id,
                              ) >
                              0,
                      onSetShares: (nextShares) {
                        cubit.setItemClaim(
                          itemId: item.id,
                          participantId: participant.id,
                          selected: nextShares > 0,
                          shares: nextShares,
                        );
                      },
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: avatarColor,
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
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
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  allocatedText,
                  style: AppTheme.tabularPriceStyle(
                    Theme.of(context).textTheme.bodySmall,
                    color: shares > 0
                        ? avatarColor
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: canDecrement ? () => onSetShares(shares - 1) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          SizedBox(
            width: 28,
            child: Text(
              '$shares',
              textAlign: TextAlign.center,
              style: AppTheme.tabularPriceStyle(
                Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          IconButton(
            onPressed: canIncrement ? () => onSetShares(shares + 1) : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }
}
