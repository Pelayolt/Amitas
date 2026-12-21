import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/by_item_split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/equal_split_strategy.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_state.dart';
import 'package:amitas/features/bill_splitter/presentation/widgets/adjustment_control_card.dart';
import 'package:amitas/features/bill_splitter/presentation/widgets/balance_status_bar.dart';
import 'package:amitas/features/bill_splitter/presentation/widgets/diners_strip.dart';
import 'package:amitas/features/bill_splitter/presentation/widgets/item_share_sheet.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_cubit.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_state.dart';
import 'package:amitas/features/p2p_session/presentation/widgets/invite_table_qr_sheet.dart';
import 'package:amitas/features/p2p_session/presentation/widgets/live_session_banner.dart';
import 'package:amitas/features/receipt_scanner/presentation/widgets/item_editor_sheet.dart';
import 'package:amitas/features/summary_export/presentation/pages/summary_export_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Main tactile table screen featuring:
/// - Fixed top reconciliation bar ("Faltan X,XX € por asignar")
/// - Quick diner avatar chips for 1-thumb assignment
/// - Dish list with live avatar presence badges & multi-diner share sheet
/// - Proportional tip/discount slider
/// - Host superpowers (live edit, orphan distribution, lock bill)
/// - Live Mode 2 WebRTC P2P Host lifecycle bridge (`AppLifecycleState.resumed`)
class BillTablePage extends StatelessWidget {
  /// Creates a [BillTablePage].
  const BillTablePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<P2pHostCubit>(
      create: (_) => sl<P2pHostCubit>(),
      child: const _BillTableHostBridge(),
    );
  }
}

class _BillTableHostBridge extends StatefulWidget {
  const _BillTableHostBridge();

  @override
  State<_BillTableHostBridge> createState() => _BillTableHostBridgeState();
}

class _BillTableHostBridgeState extends State<_BillTableHostBridge>
    with WidgetsBindingObserver {
  bool _wasBackgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final billState = context.read<BillSplitterCubit>().state;
    if (billState is! BillSplitterActive) return;

    final p2pCubit = context.read<P2pHostCubit>();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      p2pCubit.handleAppPaused(billState.bill);
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      p2pCubit.handleAppResumed(billState.bill);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<P2pHostCubit, P2pHostState>(
          listener: (context, p2pState) {
            if (p2pState case P2pHostActive(:final snapshot)) {
              context
                  .read<BillSplitterCubit>()
                  .applyRemoteBill(snapshot.bill);
            }
          },
        ),
        BlocListener<BillSplitterCubit, BillSplitterState>(
          listener: (context, billState) {
            if (billState is! BillSplitterActive) return;
            context.read<P2pHostCubit>().syncLocalBill(billState.bill);

            if (billState.transientError != null ||
                billState.transientNotice != null) {
              final messenger = ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar();
              if (billState.transientError != null) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(billState.transientError!.message),
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                );
              } else if (billState.transientNotice != null) {
                messenger.showSnackBar(
                  SnackBar(content: Text(billState.transientNotice!)),
                );
              }
              context.read<BillSplitterCubit>().clearTransientFeedback();
            }
          },
        ),
      ],
      child: BlocBuilder<BillSplitterCubit, BillSplitterState>(
        builder: (context, state) {
          return switch (state) {
            BillSplitterEmpty() => Scaffold(
                appBar: AppBar(title: const Text('A Mitas')),
                body: const Center(
                  child: Text('No hay ninguna cuenta activa.'),
                ),
              ),
            BillSplitterActive() => _ActiveTableScaffold(state: state),
          };
        },
      ),
    );
  }
}

class _ActiveTableScaffold extends StatelessWidget {
  const _ActiveTableScaffold({required this.state});

  final BillSplitterActive state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<BillSplitterCubit>();
    final bill = state.bill;
    final summary = state.summary;
    final isEqualMode = state.strategy is EqualSplitStrategy;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: bill.isLocked
              ? null
              : () => _promptRenameBill(context, cubit, bill.title),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  bill.title,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (bill.isLocked) ...[
                const SizedBox(width: 6),
                const Icon(Icons.lock_rounded, size: 18),
              ],
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Invitar a la mesa (QR / Enlace P2P)',
            onPressed: () {
              final p2pCubit = context.read<P2pHostCubit>();
              if (p2pCubit.state is P2pHostInactive ||
                  p2pCubit.state is P2pHostError) {
                p2pCubit.startSession(bill: bill);
              }
              showInviteTableQrSheet(
                context,
                bill: bill,
                p2pHostCubit: p2pCubit,
              );
            },
            icon: const Icon(Icons.qr_code_2_rounded),
          ),
          IconButton(
            tooltip: bill.isLocked ? 'Desbloquear cuenta' : 'Bloquear cuenta',
            onPressed: cubit.toggleLock,
            icon: Icon(
              bill.isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
              color: bill.isLocked ? AppTheme.brandSeed : null,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          BalanceStatusBar(
            summary: summary,
            canDistributeOrphans:
                !bill.isLocked && !isEqualMode && bill.participants.isNotEmpty,
            onDistributeOrphans: cubit.distributeUnassignedItems,
          ),
          BlocBuilder<P2pHostCubit, P2pHostState>(
            builder: (context, p2pState) => LiveSessionBanner(
              state: p2pState,
              onShowQr: () => showInviteTableQrSheet(
                context,
                bill: bill,
                p2pHostCubit: context.read<P2pHostCubit>(),
              ),
              onReconnect: () =>
                  context.read<P2pHostCubit>().handleAppResumed(bill),
              onStopSession: () => context.read<P2pHostCubit>().stopSession(),
            ),
          ),
          DinersStrip(
            participants: bill.participants,
            summary: summary,
            activeParticipantId: state.activeParticipantId,
            isLocked: bill.isLocked,
            onSelectParticipant: cubit.selectParticipant,
            onAddParticipant: () => _promptAddParticipant(context, cubit),
            onRemoveParticipant: (participant) =>
                _confirmRemoveParticipant(context, cubit, participant),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: 'by_item',
                            label: Text('Por platos'),
                            icon: Icon(Icons.checklist_rounded, size: 18),
                          ),
                          ButtonSegment(
                            value: 'equal',
                            label: Text('A partes iguales'),
                            icon: Icon(Icons.balance_rounded, size: 18),
                          ),
                        ],
                        selected: {state.strategy.id},
                        onSelectionChanged: (selection) {
                          final selectedId = selection.first;
                          cubit.setStrategy(
                            selectedId == 'equal'
                                ? const EqualSplitStrategy()
                                : const ByItemSplitStrategy(),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                if (bill.participants.isEmpty && !isEqualMode) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: theme.colorScheme.primaryContainer.withAlpha(110),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(
                            Icons.touch_app_rounded,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Añade comensales arriba y toca sus platos con '
                              'un pulgar para repartir al céntimo.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                for (final detail in summary.itemDetails) ...[
                  _BillItemTile(
                    bill: bill,
                    detail: detail,
                    isEqualMode: isEqualMode,
                    activeParticipantId: state.activeParticipantId,
                    onTapItem: () {
                      if (isEqualMode || state.activeParticipantId == null) {
                        showItemShareSheet(context, itemId: detail.item.id);
                      } else {
                        cubit.tapItemForActiveParticipant(detail.item.id);
                      }
                    },
                    onOpenShareSheet: () =>
                        showItemShareSheet(context, itemId: detail.item.id),
                  ),
                  const SizedBox(height: 8),
                ],
                if (!bill.isLocked) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _promptAddItem(context, cubit, bill),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Añadir plato a la cuenta'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                AdjustmentControlCard(
                  bill: bill,
                  summary: summary,
                  onTipPercentChanged: cubit.setTipPercent,
                  onDiscountPercentChanged: cubit.setDiscountPercent,
                  onFixedTipSet: cubit.setFixedTip,
                  onFixedDiscountSet: cubit.setFixedDiscount,
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _BottomSummaryBar(
        bill: bill,
        summary: summary,
      ),
    );
  }

  Future<void> _promptAddParticipant(
    BuildContext context,
    BillSplitterCubit cubit,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _TextInputDialog(
        title: 'Nuevo comensal',
        labelText: 'Nombre o apodo',
        hintText: 'Ej. Ana, Brais, Carmen...',
        confirmLabel: 'Añadir',
        capitalization: TextCapitalization.words,
      ),
    );

    if (name != null && name.trim().isNotEmpty) {
      cubit.addParticipant(name);
    }
  }

  Future<void> _confirmRemoveParticipant(
    BuildContext context,
    BillSplitterCubit cubit,
    Participant participant,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('¿Quitar a ${participant.name}?'),
        content: const Text(
          'Se liberarán todos los platos asignados a esta persona.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      cubit.removeParticipant(participant.id);
    }
  }

  Future<void> _promptAddItem(
    BuildContext context,
    BillSplitterCubit cubit,
    Bill bill,
  ) async {
    final result = await showItemEditorSheet(
      context,
      currencyCode: bill.currencyCode,
    );
    if (result == null) return;
    cubit.addItem(
      name: result.name,
      totalPrice: result.totalPrice,
      quantity: result.quantity,
      allocationMode: result.allocationMode,
    );
  }

  Future<void> _promptRenameBill(
    BuildContext context,
    BillSplitterCubit cubit,
    String currentTitle,
  ) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _TextInputDialog(
        title: 'Nombre de la cuenta',
        initialValue: currentTitle,
        hintText: 'Ej. Pulpería O Faro',
        confirmLabel: 'Guardar',
      ),
    );

    if (updated != null && updated.trim().isNotEmpty) {
      cubit.updateTitle(updated);
    }
  }
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.confirmLabel,
    this.initialValue = '',
    this.labelText,
    this.hintText,
    this.capitalization = TextCapitalization.sentences,
  });

  final String title;
  final String confirmLabel;
  final String initialValue;
  final String? labelText;
  final String? hintText;
  final TextCapitalization capitalization;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: widget.capitalization,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _BillItemTile extends StatelessWidget {
  const _BillItemTile({
    required this.bill,
    required this.detail,
    required this.isEqualMode,
    required this.activeParticipantId,
    required this.onTapItem,
    required this.onOpenShareSheet,
  });

  final Bill bill;
  final ItemSplitDetail detail;
  final bool isEqualMode;
  final String? activeParticipantId;
  final VoidCallback onTapItem;
  final VoidCallback onOpenShareSheet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = detail.item;
    final isPerUnit =
        item.allocationMode == ItemAllocationMode.perUnit && item.quantity > 1;
    final activeHasClaim = activeParticipantId != null &&
        detail.amountByParticipantId.containsKey(activeParticipantId);

    final assignedParticipants = [
      for (final p in bill.participants)
        if (detail.amountByParticipantId.containsKey(p.id)) p,
    ];

    return Card(
      color: activeHasClaim
          ? theme.colorScheme.primaryContainer.withAlpha(65)
          : Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTapItem,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (item.quantity > 1)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${item.quantity}x',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            item.name,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (assignedParticipants.isEmpty)
                          Text(
                            'Sin asignar',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppTheme.pendingAmber,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        else
                          for (final p in assignedParticipants)
                            _DinerPresencePill(
                              participant: p,
                              shares: isEqualMode
                                  ? 1
                                  : bill.sharesFor(
                                      itemId: item.id,
                                      participantId: p.id,
                                    ),
                            ),
                        if (!isEqualMode &&
                            isPerUnit &&
                            detail.remainingUnits > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.pendingAmber.withAlpha(30),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              detail.remainingUnits == 1
                                  ? 'Falta 1 ud.'
                                  : 'Faltan ${detail.remainingUnits} uds.',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AppTheme.pendingAmber,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    item.totalPrice.format(),
                    style: AppTheme.tabularPriceStyle(
                      theme.textTheme.titleMedium,
                    ),
                  ),
                  if (!detail.isFullyAssigned && !isEqualMode)
                    Text(
                      '-${detail.unassignedAmount.format()}',
                      style: AppTheme.tabularPriceStyle(
                        theme.textTheme.labelSmall,
                        color: AppTheme.pendingAmber,
                      ),
                    ),
                ],
              ),
              IconButton(
                tooltip: 'Repartir o editar plato',
                onPressed: onOpenShareSheet,
                icon: const Icon(Icons.tune_rounded, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DinerPresencePill extends StatelessWidget {
  const _DinerPresencePill({
    required this.participant,
    required this.shares,
  });

  final Participant participant;
  final int shares;

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.avatarColorFor(participant.colorIndex);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(32),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 8,
            backgroundColor: color,
            child: Text(
              participant.initials,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 8,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            shares > 1 ? '${participant.name} ×$shares' : participant.name,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomSummaryBar extends StatelessWidget {
  const _BottomSummaryBar({
    required this.bill,
    required this.summary,
  });

  final Bill bill;
  final BillSplitSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(
              color: theme.colorScheme.outlineVariant.withAlpha(130),
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total cuenta',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    summary.grandTotal.format(),
                    style: AppTheme.tabularPriceStyle(
                      theme.textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SummaryExportPage(
                      bill: bill,
                      summary: summary,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.ios_share_rounded, size: 20),
              label: const Text('Resumen y compartir'),
            ),
          ],
        ),
      ),
    );
  }
}
