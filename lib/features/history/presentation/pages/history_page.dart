import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/pages/bill_table_page.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/history/presentation/cubit/history_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Displays locally persisted bills stored offline in Drift/SQLite using a
/// clean WhatsApp-style grouped list.
class HistoryPage extends StatelessWidget {
  /// Creates a [HistoryPage].
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Historial offline')),
      body: BlocBuilder<HistoryCubit, HistoryState>(
        builder: (context, state) {
          return switch (state) {
            HistoryInitial() || HistoryLoading() => Center(
                child: CircularProgressIndicator(color: colors.vermut),
              ),
            HistoryError(:final failure) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(failure.message, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () =>
                            context.read<HistoryCubit>().loadHistory(),
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
            HistoryLoaded(:final entries) when entries.isEmpty => Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AmitasMark(size: 54),
                      const SizedBox(height: 18),
                      Text(
                        'Aún no has guardado ninguna cuenta',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Todas las cuentas se guardan 100 % en tu móvil, '
                        'sin nube ni registro.',
                        style: TextStyle(color: colors.inkMuted),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            HistoryLoaded(:final entries) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: colors.hairline),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Column(
                        children: [
                          for (var i = 0; i < entries.length; i++) ...[
                            _HistoryEntryRow(
                              entry: entries[i],
                              onOpen: () => _openBill(context, entries[i].id),
                              onDelete: () {
                                HapticFeedback.lightImpact();
                                context
                                    .read<HistoryCubit>()
                                    .deleteBill(entries[i].id);
                              },
                            ),
                            if (i < entries.length - 1)
                              Divider(
                                height: 1,
                                indent: 68,
                                endIndent: 16,
                                color: colors.hairline,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
          };
        },
      ),
    );
  }

  Future<void> _openBill(BuildContext context, String billId) async {
    final result = await context.read<HistoryCubit>().loadBillById(billId);
    if (!context.mounted) return;

    switch (result) {
      case Success(:final value):
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => BlocProvider<BillSplitterCubit>(
              create: (_) => sl<BillSplitterCubit>()..loadBill(value),
              child: const BillTablePage(),
            ),
          ),
        );
      case Err(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failure.message),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
    }
  }
}

class _HistoryEntryRow extends StatelessWidget {
  const _HistoryEntryRow({
    required this.entry,
    required this.onOpen,
    required this.onDelete,
  });

  final SavedBillEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final localDate = entry.createdAt.toLocal();
    final dateText = '${localDate.day.toString().padLeft(2, '0')}/'
        '${localDate.month.toString().padLeft(2, '0')}/${localDate.year}';

    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      onTap: onOpen,
      leading: CircleAvatar(
        radius: 20,
        backgroundColor: colors.inset,
        child: Icon(
          entry.isLocked ? Icons.lock_rounded : Icons.receipt_long_rounded,
          size: 18,
          color: colors.vermut,
        ),
      ),
      title: Text(
        entry.title,
        style: TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          color: colors.ink,
        ),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '$dateText · ${entry.itemCount} art. · '
        '${entry.participantCount} comensales',
        style: TextStyle(fontSize: 12.5, color: colors.inkMuted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            entry.grandTotal.format(),
            style: AppTheme.tabularPriceStyle(
              const TextStyle(fontSize: 15.5),
              fontWeight: FontWeight.w800,
              color: colors.ink,
            ),
          ),
          IconButton(
            tooltip: 'Eliminar del historial',
            onPressed: onDelete,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: colors.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}
