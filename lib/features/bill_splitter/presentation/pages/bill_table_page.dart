import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/core/theme/theme_mode_cubit.dart';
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
import 'package:amitas/features/receipt_scanner/presentation/widgets/item_editor_sheet.dart';
import 'package:amitas/features/summary_export/presentation/pages/summary_export_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Main tactile table screen designed with the **«Sobremesa Atlántica»**
/// visual system:
/// - Clean AppBar with live pulsing QR pill (no green P2P banner clutter!)
/// - Animated reconciliation progress capsule
/// - Instagram Stories–inspired circular diners strip
/// - Animated sliding pill mode switcher
/// - Tactile dish cards with 4px side accent bar, haptics & explicit split CTA
/// - High-contrast floating bottom dock that morphs to green when settled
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
            final splitterCubit = context.read<BillSplitterCubit>();
            switch (p2pState) {
              case P2pHostStarting(:final inviteLink):
                if (inviteLink != null) {
                  splitterCubit.attachP2pCredentials(
                    roomId: inviteLink.roomId,
                    secretKey: inviteLink.secretKey,
                  );
                }
              case P2pHostActive(:final snapshot):
                splitterCubit
                  ..attachP2pCredentials(
                    roomId: snapshot.inviteLink.roomId,
                    secretKey: snapshot.inviteLink.secretKey,
                  )
                  ..applyRemoteBill(snapshot.bill);
              case P2pHostInactive() || P2pHostError():
                break;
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
    final colors = context.amitasColors;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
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
                Icon(Icons.lock_rounded, size: 17, color: colors.vermut),
              ],
            ],
          ),
        ),
        actions: [
          BlocBuilder<P2pHostCubit, P2pHostState>(
            builder: (context, p2pState) => _LiveQrActionButton(
              state: p2pState,
              onPressed: () {
                HapticFeedback.lightImpact();
                final p2pCubit = context.read<P2pHostCubit>();
                if (p2pCubit.state is P2pHostInactive ||
                    p2pCubit.state is P2pHostError) {
                  p2pCubit.startSession(bill: bill);
                } else if (p2pCubit.state.healthStatus ==
                    P2pHealthStatus.offline) {
                  p2pCubit.handleAppResumed(bill);
                }
                showInviteTableQrSheet(
                  context,
                  bill: bill,
                  p2pHostCubit: p2pCubit,
                );
              },
            ),
          ),
          const SizedBox(width: 6),
          _TableTopBarMenu(
            isLocked: bill.isLocked,
            onToggleLock: cubit.toggleLock,
          ),
          const SizedBox(width: 10),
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
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                SlidingPillSwitcher<String>(
                  selected: state.strategy.id,
                  options: const [
                    PillOption(
                      value: 'by_item',
                      label: 'Por platos',
                      icon: Icons.checklist_rounded,
                    ),
                    PillOption(
                      value: 'equal',
                      label: 'A partes iguales',
                      icon: Icons.balance_rounded,
                    ),
                  ],
                  onChanged: (selectedId) {
                    cubit.setStrategy(
                      selectedId == 'equal'
                          ? const EqualSplitStrategy()
                          : const ByItemSplitStrategy(),
                    );
                  },
                ),
                if (bill.participants.isEmpty && !isEqualMode) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: colors.inset,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: colors.vermutSoft,
                          child: Icon(
                            Icons.touch_app_rounded,
                            size: 17,
                            color: colors.vermut,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Añade comensales arriba y toca sus platos con '
                            'un pulgar para repartir al céntimo.',
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.inkMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                for (final detail in summary.itemDetails) ...[
                  _BillItemTile(
                    bill: bill,
                    detail: detail,
                    isEqualMode: isEqualMode,
                    activeParticipantId: state.activeParticipantId,
                    onTapItem: () {
                      HapticFeedback.selectionClick();
                      if (isEqualMode || state.activeParticipantId == null) {
                        showItemShareSheet(context, itemId: detail.item.id);
                      } else {
                        cubit.tapItemForActiveParticipant(detail.item.id);
                      }
                    },
                    onOpenShareSheet: () {
                      HapticFeedback.lightImpact();
                      showItemShareSheet(context, itemId: detail.item.id);
                    },
                  ),
                  const SizedBox(height: 10),
                ],
                if (!bill.isLocked) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _promptAddItem(context, cubit, bill),
                      icon: const Icon(Icons.add_circle_outline_rounded),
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
      bottomNavigationBar: _FloatingSummaryDock(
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

/// Compact AppBar QR pill displaying the **real** P2P connection health:
/// - **Green**: genuinely active (`relays > 0` or live WebRTC guests > 0).
/// - **Yellow/Amber**: starting or reconnecting relays.
/// - **Red**: inactive, offline (`0 relays & 0 guests`), or errored.
class _TableTopBarMenu extends StatelessWidget {
  const _TableTopBarMenu({
    required this.isLocked,
    required this.onToggleLock,
  });

  final bool isLocked;
  final VoidCallback onToggleLock;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeCubit = context.read<ThemeModeCubit?>();

    return PopupMenuButton<String>(
      tooltip: 'Menú',
      offset: const Offset(0, 46),
      color: colors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.hairline),
      ),
      onSelected: (value) {
        HapticFeedback.lightImpact();
        if (value == 'lock') {
          onToggleLock();
        } else if (value == 'theme') {
          themeCubit?.toggle(Theme.of(context).brightness);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          value: 'lock',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isLocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                size: 19,
                color: isLocked ? colors.vermut : colors.ink,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  isLocked ? 'Desbloquear cuenta' : 'Bloquear cuenta',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (themeCubit != null)
          PopupMenuItem<String>(
            value: 'theme',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isDark ? Icons.wb_sunny_rounded : Icons.nightlight_round,
                  size: 19,
                  color: colors.ink,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    isDark ? 'Modo día' : 'Modo noche',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: colors.inset,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.menu_rounded,
          size: 20,
          color: colors.ink,
        ),
      ),
    );
  }
}

class _LiveQrActionButton extends StatelessWidget {
  const _LiveQrActionButton({
    required this.state,
    required this.onPressed,
  });

  final P2pHostState state;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final errorColor = Theme.of(context).colorScheme.error;
    final errorSoft = Theme.of(context).colorScheme.errorContainer;
    final health = state.healthStatus;
    final guestCount = switch (state) {
      P2pHostActive(:final snapshot) => snapshot.connectedGuestCount,
      _ => 0,
    };

    final (dotColor, bgColor, fgColor, borderColor, tooltip) = switch (health) {
      P2pHealthStatus.live => (
          colors.success,
          colors.successSoft,
          colors.success,
          colors.success.withAlpha(110),
          'Mesa P2P activa · $guestCount '
              '${guestCount == 1 ? 'invitado' : 'invitados'}',
        ),
      P2pHealthStatus.connecting => (
          colors.pending,
          colors.pendingSoft,
          colors.pending,
          colors.pending.withAlpha(115),
          'Iniciando o reconectando conexión P2P...',
        ),
      P2pHealthStatus.offline => (
          errorColor,
          errorSoft,
          errorColor,
          errorColor.withAlpha(120),
          'Sin conexión P2P · Toca para reconectar',
        ),
      P2pHealthStatus.inactive => (
          errorColor,
          colors.inset,
          colors.ink,
          colors.hairline,
          'Mesa P2P inactiva · Toca para abrir QR e invitar',
        ),
    };

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 8.5,
                  height: 8.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dotColor,
                    boxShadow: health == P2pHealthStatus.live ||
                            health == P2pHealthStatus.connecting
                        ? [
                            BoxShadow(
                              color: dotColor.withAlpha(140),
                              blurRadius: 6,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.qr_code_2_rounded,
                  size: 18,
                  color: fgColor,
                ),
                if (health == P2pHealthStatus.live && guestCount > 0) ...[
                  const SizedBox(width: 4),
                  Text(
                    '$guestCount',
                    style: AppTheme.tabularPriceStyle(
                      const TextStyle(fontSize: 12.5),
                      fontWeight: FontWeight.w800,
                      color: fgColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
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
    final colors = context.amitasColors;
    final item = detail.item;
    final isPerUnit =
        item.allocationMode == ItemAllocationMode.perUnit && item.quantity > 1;
    final activeHasClaim = activeParticipantId != null &&
        detail.amountByParticipantId.containsKey(activeParticipantId);

    final assignedParticipants = [
      for (final p in bill.participants)
        if (detail.amountByParticipantId.containsKey(p.id)) p,
    ];

    final activeColor = activeParticipantId != null
        ? bill.participants
            .where((p) => p.id == activeParticipantId)
            .map((p) => AppTheme.avatarColorFor(p.colorIndex))
            .firstOrNull
        : null;

    final stripeColor = activeHasClaim && activeColor != null
        ? activeColor
        : assignedParticipants.isNotEmpty
            ? AppTheme.avatarColorFor(assignedParticipants.first.colorIndex)
            : colors.hairline;

    final cardFill = activeHasClaim && activeColor != null
        ? Color.alphaBlend(activeColor.withAlpha(18), colors.card)
        : colors.card;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: cardFill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: activeHasClaim && activeColor != null
              ? activeColor.withAlpha(110)
              : colors.hairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTapItem,
            onLongPress: onOpenShareSheet,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: assignedParticipants.isNotEmpty ? 4.5 : 0,
                    color: stripeColor,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    if (item.quantity > 1)
                                      Container(
                                        margin: const EdgeInsets.only(right: 7),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.inset,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${item.quantity}x',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: colors.ink,
                                          ),
                                        ),
                                      ),
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        style: theme.textTheme.bodyLarge
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.2,
                                          color: colors.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 5,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (assignedParticipants.isEmpty)
                                      Text(
                                        'Sin asignar',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.pending,
                                          fontWeight: FontWeight.w700,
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
                                          color: colors.pendingSoft,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          detail.remainingUnits == 1
                                              ? 'Falta 1 ud.'
                                              : 'Faltan '
                                                  '${detail.remainingUnits}'
                                                  ' uds.',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colors.pending,
                                            fontWeight: FontWeight.w800,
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
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                item.totalPrice.format(),
                                style: AppTheme.tabularPriceStyle(
                                  theme.textTheme.titleMedium?.copyWith(
                                    fontSize: 16,
                                  ),
                                  fontWeight: FontWeight.w800,
                                  color: colors.ink,
                                ),
                              ),
                              if (!detail.isFullyAssigned && !isEqualMode)
                                Text(
                                  '-${detail.unassignedAmount.format()}',
                                  style: AppTheme.tabularPriceStyle(
                                    const TextStyle(fontSize: 11.5),
                                    color: colors.pending,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(width: 6),
                          // Explicit >=44px target for splitting/editing dish.
                          IconButton(
                            tooltip: 'Repartir o editar plato',
                            style: IconButton.styleFrom(
                              backgroundColor: colors.inset,
                              foregroundColor: colors.inkMuted,
                              minimumSize: const Size(38, 38),
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: onOpenShareSheet,
                            icon: const Icon(Icons.tune_rounded, size: 18),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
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
      padding: const EdgeInsets.fromLTRB(4, 2.5, 8, 2.5),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 8.5,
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
          const SizedBox(width: 5),
          Text(
            shares > 1 ? '${participant.name} ×$shares' : participant.name,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// High-contrast floating bottom dock (zero `BackdropFilter` for solid 60 fps)
/// whose CTA button morphs from Vermut to Olive/Mint once the bill balances.
class _FloatingSummaryDock extends StatelessWidget {
  const _FloatingSummaryDock({
    required this.bill,
    required this.summary,
  });

  final Bill bill;
  final BillSplitSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final isBalanced = summary.isFullyAssigned;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctaBg = isBalanced ? colors.success : colors.accentOnDark;
    final ctaFg = isBalanced
        ? (isDark ? const Color(0xFF0A1F16) : Colors.white)
        : colors.onAccentOnDark;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
          decoration: BoxDecoration(
            color: colors.dockSurface,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(42),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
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
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.dockOnSurface.withAlpha(175),
                      ),
                    ),
                    Text(
                      summary.grandTotal.format(),
                      style: AppTheme.tabularPriceStyle(
                        const TextStyle(fontSize: 21, letterSpacing: -0.5),
                        fontWeight: FontWeight.w800,
                        color: colors.dockOnSurface,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: ctaBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SummaryExportPage(
                            bill: bill,
                            summary: summary,
                          ),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isBalanced
                                ? Icons.check_rounded
                                : Icons.ios_share_rounded,
                            size: 18,
                            color: ctaFg,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            'Resumen y compartir',
                            style: TextStyle(
                              color: ctaFg,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
