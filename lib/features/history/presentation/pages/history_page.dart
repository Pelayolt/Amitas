import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/bill_splitter/presentation/pages/bill_table_page.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/history/presentation/cubit/history_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Displays locally persisted bills stored offline in Drift/SQLite.
class HistoryPage extends StatelessWidget {
  /// Creates a [HistoryPage].
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Historial offline')),
      body: BlocBuilder<HistoryCubit, HistoryState>(
        builder: (context, state) {
          return switch (state) {
            HistoryInitial() || HistoryLoading() => const Center(
                child: CircularProgressIndicator(),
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
                      Icon(
                        Icons.history_rounded,
                        size: 54,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Aún no has guardado ninguna cuenta',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Todas las cuentas se guardan 100 % en tu móvil, '
                        'sin nube ni registro.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            HistoryLoaded(:final entries) => ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: entries.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  return _HistoryEntryCard(
                    entry: entry,
                    onOpen: () => _openBill(context, entry.id),
                    onDelete: () =>
                        context.read<HistoryCubit>().deleteBill(entry.id),
                  );
                },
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

class _HistoryEntryCard extends StatelessWidget {
  const _HistoryEntryCard({
    required this.entry,
    required this.onOpen,
    required this.onDelete,
  });

  final SavedBillEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localDate = entry.createdAt.toLocal();
    final dateText = '${localDate.day.toString().padLeft(2, '0')}/'
        '${localDate.month.toString().padLeft(2, '0')}/${localDate.year}';

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        onTap: onOpen,
        title: Row(
          children: [
            Expanded(
              child: Text(
                entry.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (entry.isLocked)
              const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.lock_rounded, size: 16),
              ),
          ],
        ),
        subtitle: Text(
          '$dateText · ${entry.itemCount} art. · '
          '${entry.participantCount} comensales',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              entry.grandTotal.format(),
              style: AppTheme.tabularPriceStyle(theme.textTheme.titleMedium),
            ),
            IconButton(
              tooltip: 'Eliminar del historial',
              onPressed: onDelete,
              icon: Icon(
                Icons.delete_outline,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
